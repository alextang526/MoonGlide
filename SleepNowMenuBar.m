#import <Cocoa/Cocoa.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#import "Controls.h"
#import "Settings.h"
#import <IOKit/ps/IOPowerSources.h>
#import "Audio.h"
#import <SystemConfiguration/SystemConfiguration.h>

@interface AppDelegate : NSObject <NSApplicationDelegate>
@property(nonatomic, strong) NSStatusItem *statusItem;
@property(nonatomic, strong) MPControls *controls;
@property(nonatomic) IOPMAssertionID awakeAssertion;
@property(nonatomic) unsigned restoreMask;
@property(nonatomic) unsigned retries;
@property(nonatomic, strong) NSTimer *batteryTimer;
@property(nonatomic, strong) id batterySource;
@property(nonatomic, strong) NSTimer *idleTimer;
@property(nonatomic) SCDynamicStoreRef store;
@property(nonatomic) double timeout;
@property(nonatomic) BOOL preparing;
- (void)refreshTimerSetting;
- (void)updateBatteryLimit;
@end

@implementation AppDelegate

static NSString *const powerKey = @"State:/IOKit/PowerManagement/CurrentSettings";

static void powerChanged(SCDynamicStoreRef store, CFArrayRef keys, void *context) {
    [(__bridge AppDelegate *)context refreshTimerSetting];
}

static void sourceChanged(void *context) {
    [(__bridge AppDelegate *)context updateBatteryLimit];
}

- (BOOL)usingBattery {
    CFTypeRef snapshot = IOPSCopyPowerSourcesInfo();
    if (!snapshot) return NO;
    CFStringRef source = IOPSGetProvidingPowerSourceType(snapshot);
    BOOL battery = source && CFEqual(source, CFSTR(kIOPMBatteryPowerKey));
    CFRelease(snapshot);
    return battery;
}

- (void)updateBatteryLimit {
    if (!self.awakeAssertion) return;
    NSInteger minutes = [NSUserDefaults.standardUserDefaults integerForKey:@"batteryLimit"];
    if (!minutes || ![self usingBattery]) {
        [self.batteryTimer invalidate];
        self.batteryTimer = nil;
    } else if (!self.batteryTimer) {
        self.batteryTimer = [NSTimer timerWithTimeInterval:minutes * 60 target:self
            selector:@selector(batteryExpired:) userInfo:nil repeats:NO];
        [NSRunLoop.mainRunLoop addTimer:self.batteryTimer forMode:NSRunLoopCommonModes];
    }
}

- (void)releaseKeepAwake {
    [self.batteryTimer invalidate];
    self.batteryTimer = nil;
    if (self.batterySource) {
        CFRunLoopSourceInvalidate((__bridge CFRunLoopSourceRef)self.batterySource);
        self.batterySource = nil;
    }
    if (self.awakeAssertion) {
        IOPMAssertionRelease(self.awakeAssertion);
        self.awakeAssertion = kIOPMNullAssertionID;
    }
}

- (void)batteryExpired:(NSTimer *)timer {
    if (timer != self.batteryTimer) return;
    if (![self usingBattery]) { [self updateBatteryLimit]; return; }
    // Let macOS decide when to sleep. Restore monitor audio only after wake.
    [self releaseKeepAwake];
}

- (void)refreshTimerSetting {
    NSDictionary *settings = CFBridgingRelease(SCDynamicStoreCopyValue(NULL, (__bridge CFStringRef)powerKey));
    NSNumber *minutes = settings[@"Display Sleep Timer"];
    if (![self.controls.sleepMinutes isEqual:minutes]) {
        self.controls.sleepMinutes = minutes;
        [self.controls.settings refreshPage:MPPower];
    }
    if (self.timeout == minutes.doubleValue * 60) return;
    self.timeout = minutes.doubleValue * 60;
    if (self.preparing) [self allowIdleSleep:nil];
    [self scheduleIdleCheck];
}

- (double)idleSeconds {
    return CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGAnyInputEventType);
}

- (BOOL)displayBlocked {
    CFDictionaryRef status = NULL;
    if (IOPMCopyAssertionsStatus(&status) != kIOReturnSuccess) return YES;
    NSDictionary *flags = CFBridgingRelease(status);
    return [flags[@"PreventUserIdleDisplaySleep"] boolValue] || [flags[@"InternalPreventDisplaySleep"] boolValue];
}

- (void)checkAfter:(double)seconds {
    [self.idleTimer invalidate];
    self.idleTimer = [NSTimer scheduledTimerWithTimeInterval:seconds target:self
        selector:@selector(checkIdle:) userInfo:nil repeats:NO];
}

- (void)scheduleIdleCheck {
    [self.idleTimer invalidate];
    if (!self.timeout || self.awakeAssertion || ![NSUserDefaults.standardUserDefaults boolForKey:@"switchAudio"]
        || CGDisplayIsAsleep(CGMainDisplayID())) return;
    double remaining = self.timeout - [self idleSeconds] - 5;
    [self checkAfter:remaining > 0 ? remaining : 0.1];
}

- (void)checkIdle:(NSTimer *)timer {
    if (self.awakeAssertion || !self.timeout || CGDisplayIsAsleep(CGMainDisplayID())) return;
    double remaining = self.timeout - [self idleSeconds];
    if (self.preparing) {
        // Only watch for cancellation during the brief handoff to macOS.
        if (remaining <= 5 && remaining > -10 && ![self displayBlocked]) {
            [self checkAfter:0.5];
            return;
        }
        [self allowIdleSleep:nil];
    } else if (remaining > 0 && remaining <= 5 && ![self displayBlocked]) {
        if ([self routeToMac] && self.restoreMask) {
            self.preparing = YES;
            [self checkAfter:0.5];
            return;
        }
        [self allowIdleSleep:nil];
    }
    [self checkAfter:remaining > 5 ? remaining - 5 : MIN(60, self.timeout - 5)];
}

- (void)screenWoke:(NSNotification *)notification {
    [self.controls reload];
    [self allowIdleSleep:notification];
    [self scheduleIdleCheck];
}



- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self
                                                         selector:@selector(screenWoke:)
                                                             name:NSWorkspaceScreensDidWakeNotification
                                                           object:nil];
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSSquareStatusItemLength];

    NSButton *button = self.statusItem.button;
    NSImage *icon = [NSImage imageWithSystemSymbolName:@"moon.zzz.fill" accessibilityDescription:@"MoonGlide"];
    if (icon != nil) {
        button.image = icon;
        button.imagePosition = NSImageOnly;
    } else {
        button.title = @"Moon";
    }
    button.target = self;
    button.action = @selector(statusItemClicked:);
    [button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];

    self.controls = [MPControls new];
    self.controls.statusButton = button;
    [self.controls start];
    __weak AppDelegate *weakSelf = self;
    self.controls.audioPreferenceChanged = ^{
        if (weakSelf.preparing) [weakSelf allowIdleSleep:nil];
        [weakSelf scheduleIdleCheck];
    };
    if (!AXIsProcessTrusted()) {
        NSDictionary *prompt = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES};
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)prompt);
    }
    SCDynamicStoreContext context = {0, (__bridge void *)self, NULL, NULL, NULL};
    self.store = SCDynamicStoreCreate(NULL, CFSTR("MoonGlide"), powerChanged, &context);
    if (self.store) {
        SCDynamicStoreSetNotificationKeys(self.store, (__bridge CFArrayRef)@[powerKey], NULL);
        SCDynamicStoreSetDispatchQueue(self.store, dispatch_get_main_queue());
    }
    [self refreshTimerSetting];
}

- (NSMenu *)controlMenu {
    NSMenu *menu = [NSMenu new];
    NSMenuItem *sleep = [menu addItemWithTitle:NSLocalizedString(@"sleep", nil) action:@selector(sleepNow:) keyEquivalent:@""];
    sleep.target = self;
    sleep.image = [NSImage imageWithSystemSymbolName:@"moon" accessibilityDescription:nil];
    NSMenuItem *display = [menu addItemWithTitle:NSLocalizedString(@"displaySleep", nil) action:@selector(displaySleepNow:) keyEquivalent:@""];
    display.target = self;
    display.image = [NSImage imageWithSystemSymbolName:@"display" accessibilityDescription:nil];
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *settings = [menu addItemWithTitle:NSLocalizedString(@"settings", nil) action:@selector(showSettings:) keyEquivalent:@","];
    settings.target = self.controls;
    settings.image = [NSImage imageWithSystemSymbolName:@"gearshape" accessibilityDescription:nil];
    NSMenuItem *quit = [menu addItemWithTitle:NSLocalizedString(@"quit", nil) action:@selector(quit:) keyEquivalent:@"q"];
    quit.target = self;
    quit.image = [NSImage imageWithSystemSymbolName:@"power" accessibilityDescription:nil];
    return menu;
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    [self.controls showSettings:nil];
    return YES;
}

- (void)statusItemClicked:(id)sender {
    NSEvent *event = NSApp.currentEvent;
    if (event.type == NSEventTypeRightMouseUp) {
        // A mirrored menu bar can report a status button on the other display.
        // Capture the click before sizing the menu, in global AppKit coordinates.
        NSPoint point = NSEvent.mouseLocation;
        NSMenu *menu = [self controlMenu];
        for (NSScreen *screen in NSScreen.screens) {
            NSRect frame = screen.frame;
            if (!NSMouseInRect(point, frame, NO)) continue;
            CGFloat width = menu.size.width;
            point.x = MAX(NSMinX(frame) + 4, MIN(floor(point.x - width / 2), NSMaxX(frame) - width - 4));
            CGFloat bar = MAX(NSStatusBar.systemStatusBar.thickness, screen.safeAreaInsets.top);
            point.y = MIN(NSMaxY(screen.visibleFrame), NSMaxY(frame) - bar) - 3;
            break;
        }
        [menu popUpMenuPositioningItem:nil atLocation:point inView:nil];
        return;
    }

    if (event.type == NSEventTypeLeftMouseUp) {
        if (self.controls.leftClickDisplayOnly) [self displaySleepNow:sender];
        else [self sleepNow:sender];
    }
}

- (void)sleepNow:(id)sender {
    [self allowIdleSleep:nil];
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/pmset"];
    task.arguments = @[@"sleepnow"];
    [task launchAndReturnError:NULL];
}

- (void)displaySleepNow:(id)sender {
    if (self.awakeAssertion != kIOPMNullAssertionID) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    IOPMAssertionID assertion = kIOPMNullAssertionID;
    IOReturn result = IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep,
                                                kIOPMAssertionLevelOn,
                                                CFSTR("MoonGlide: keep Mac awake while display is off"),
                                                &assertion);
    if (result != kIOReturnSuccess) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = NSLocalizedString(@"awakeFailed", nil);
        alert.informativeText = NSLocalizedString(@"awakeHelp", nil);
        [alert runModal];
        return;
    }
    self.awakeAssertion = assertion;
    self.batterySource = CFBridgingRelease(IOPSCreateLimitedPowerNotification(sourceChanged, (__bridge void *)self));
    if (self.batterySource) CFRunLoopAddSource(CFRunLoopGetMain(),
        (__bridge CFRunLoopSourceRef)self.batterySource, kCFRunLoopCommonModes);
    [self updateBatteryLimit];

    [self.idleTimer invalidate];
    self.preparing = NO;
    if (![self routeToMac]) {
        [self audioFailure];
        return;
    }
    if (self.restoreMask)
        [self performSelector:@selector(turnOffDisplay) withObject:nil afterDelay:5];
    else
        [self turnOffDisplay];
}

- (BOOL)routeToMac {
    if (![NSUserDefaults.standardUserDefaults boolForKey:@"switchAudio"]) return YES;
    AudioDeviceID lg = device(LG, 0);
    AudioDeviceID mac = device(MacSpeaker, 0);
    for (unsigned i = 0; i < 2; i++) {
        if (lg && device(NULL, i) == lg) {
            if (!setRoute(i, mac)) {
                return NO;
            }
            self.restoreMask |= 1u << i;
        }
    }
    return YES;
}

- (void)audioFailure {
    [self allowIdleSleep:nil];
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = NSLocalizedString(@"audioFailed", nil);
    [alert runModal];
}

- (void)turnOffDisplay {
    if (self.restoreMask) {
        AudioDeviceID mac = device(MacSpeaker, 0);
        for (unsigned i = 0; i < 2; i++) {
            if ((self.restoreMask & (1u << i)) && (!mac || device(NULL, i) != mac)) {
                [self audioFailure];
                return;
            }
        }
    }
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/pmset"];
    task.arguments = @[@"displaysleepnow"];
    NSError *error = nil;
    if (![task launchAndReturnError:&error]) {
        [self allowIdleSleep:nil];
        [[NSAlert alertWithError:error] runModal];
        return;
    }
    [task waitUntilExit];
    if (task.terminationStatus != 0) {
        [self allowIdleSleep:nil];
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = NSLocalizedString(@"displayFailed", nil);
        alert.informativeText = NSLocalizedString(@"displayHelp", nil);
        [alert runModal];
    }
}

- (void)allowIdleSleep:(NSNotification *)notification {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    self.preparing = NO;
    self.retries = 15;
    [self restoreAudio];
    if (self.awakeAssertion != kIOPMNullAssertionID) {
        [self releaseKeepAwake];
        [self scheduleIdleCheck];
    }
}

- (void)restoreAudio {
    if (!self.restoreMask) return;
    AudioDeviceID lg = device(LG, 0);
    AudioDeviceID mac = device(MacSpeaker, 0);
    for (unsigned i = 0; i < 2; i++) {
        unsigned bit = 1u << i;
        if (!(self.restoreMask & bit)) continue;
        AudioDeviceID current = device(NULL, i);
        if (current && (current != mac || setRoute(i, lg)))
            self.restoreMask &= ~bit;
    }
    if (self.restoreMask && self.retries) {
        self.retries--;
        [self performSelector:@selector(restoreAudio) withObject:nil afterDelay:1];
    } else {
        self.restoreMask = 0;
    }
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [self.controls stop];
    [self allowIdleSleep:nil];
    [self.idleTimer invalidate];
    if (self.store) {
        SCDynamicStoreSetDispatchQueue(self.store, NULL);
        CFRelease(self.store);
        self.store = NULL;
    }
    [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self];
}

- (void)quit:(id)sender {
    [NSApp terminate:nil];
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        AppDelegate *delegate = [[AppDelegate alloc] init];
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [app run];
    }
    return 0;
}
