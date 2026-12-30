// No real pmset, audio switches, login changes, or DDC writes.
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#import "Audio.h"
#import <IOKit/pwr_mgt/IOPMLib.h>
#import <ServiceManagement/ServiceManagement.h>
static int frames[160], count;
static CGPoint wheelPointer, postedPoint;
static CGEventRef testPixelEvent(CGEventSourceRef source, CGScrollEventUnit unit, uint32_t axes, int y, int x) {
    CGEventRef frame = CGEventCreateScrollWheelEvent(source, unit, axes, y, x);
    CGEventSetLocation(frame, wheelPointer);
    return frame;
}
static void collectFrame(CGEventTapLocation location, CGEventRef event) {
    postedPoint = CGEventGetLocation(event);
    assert(count < 160);
    frames[count++] = (int)CGEventGetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1);
}
#define CGEventCreateScrollWheelEvent testPixelEvent
#define CGEventPost collectFrame
#import "Input.m"
#undef CGEventPost
#undef CGEventCreateScrollWheelEvent
#import "Display.m"

static int current[] = {1,1};
static int outputLookups;
// The test host may have no LG display. Only mock the name for the volume checks.
static NSString *mockDisplayName(id obj, SEL cmd) { return @"LG ULTRAFINE"; }
static AudioDeviceID fakeDevice(CFStringRef uid, unsigned index) {
    if (uid == LG) outputLookups++;
    return uid ? (uid == LG ? 1 : 2) : current[index];
}
static BOOL fakeRoute(unsigned index, AudioDeviceID target) {
    current[index] = target;
    return YES;
}
static NSArray *arguments;
@interface FakeTask : NSObject
@property(strong) NSURL *executableURL;
@property(copy) NSArray *arguments;
@property int terminationStatus;
@end
@implementation FakeTask
- (BOOL)launchAndReturnError:(NSError **)error {
    assert([self.executableURL.path isEqual:@"/usr/bin/pmset"]);
    arguments = self.arguments;
    return YES;
}
- (void)waitUntilExit {}
@end
#define NSTask FakeTask
#define device fakeDevice
#define setRoute fakeRoute
#define AXIsProcessTrustedWithOptions(x) ((void)0)
#define main appMain
#import "Controls.m"
#import "Settings.m"
#import "SleepNowMenuBar.m"
#undef main

@interface FakeDisplay : MPDisplay
@end
@implementation FakeDisplay
- (BOOL)writeVolume:(BOOL)volume value:(int)value { return YES; }
@end

@interface FakeLogin : NSObject
@property SMAppServiceStatus status;
@end
@implementation FakeLogin
+ (id)mainAppService {
    static FakeLogin *login;
    if (!login) login = [FakeLogin new];
    return login;
}
- (BOOL)registerAndReturnError:(NSError **)error { self.status = SMAppServiceStatusEnabled; return YES; }
- (BOOL)unregisterAndReturnError:(NSError **)error { self.status = SMAppServiceStatusNotRegistered; return YES; }
@end

static BOOL ignoreTap(id self, SEL cmd) { return NO; }
static void ignoreHUD(id self, SEL cmd, id text, id screen) {}
static void testScrollCurve(int hz) {
    ScrollAxis axis = {0};
    int total = 0, last = 0;
    for (int i=0; i<hz; i++) {
        if (i == 0 || i == 3 || i == 6) addPixels(&axis, 105);
        int pixels = takePixels(&axis, 1.0/hz, 48);
        assert(pixels >= 0);
        total += pixels;
        if (pixels) last = pixels;
    }
    assert(total == 315 && last == 1 && axis.remaining == 0);
    addPixels(&axis, 105);
    assert(takePixels(&axis, 1.0/hz, 48) > 0);
    addPixels(&axis, -105);
    assert(takePixels(&axis, 1.0/hz, 48) < 0);
}

static void testScrollTail(void) {
    const int rates[] = {30, 60, 75, 90, 120, 144, 165, 240, 360, 480};
    const int distances[] = {3, 16, 32, 96, 105, 480, 1200};
    for (unsigned r = 0; r < sizeof(rates)/sizeof(*rates); r++) {
        for (int ms = 18; ms <= 100; ms++) {
            for (unsigned d = 0; d < sizeof(distances)/sizeof(*distances); d++) {
                for (int sign = -1; sign <= 1; sign += 2) {
                    ScrollAxis axis = {0};
                    addPixels(&axis, sign * distances[d]);
                    int sum = 0, last = -1;
                    for (int i = 0; i < 2 * rates[r] && axis.remaining; i++) {
                        int pixels = sign * takePixels(&axis, 1.0 / rates[r], ms);
                        assert(pixels >= 0);
                        if (pixels) {
                            if (last >= 0) assert(i - last <= (int)ceil(rates[r]/75.0));
                            last = i;
                        }
                        sum += pixels;
                    }
                    assert(!axis.remaining && sum == distances[d]);
                }
            }
        }
    }
    puts("PASS: no late pixels, exact travel, both directions, 18–100 ms and 30–480 Hz");
}

static void testRefreshTiming(void) {
    // One notch at the default settings should settle in about 400 ms,
    // including when the display changes its refresh rate mid-scroll.
    const int rates[] = {60, 75, 90, 120, 144, 165, 240, 360, 480, 0};
    for (unsigned r = 0; r < sizeof(rates)/sizeof(*rates); r++) {
        ScrollAxis axis = {0};
        addPixels(&axis, 96);
        double elapsed = 0, last = 0;
        int sum = 0;
        for (int i = 0; i < 480 && axis.remaining; i++) {
            int hz = rates[r] ?: (i%3 == 0 ? 60 : i%3 == 1 ? 120 : 240);
            double dt = 1.0/hz;
            elapsed += dt;
            int pixels = takePixels(&axis, dt, 72);
            if (!pixels) continue;
            assert(!last || elapsed-last < 0.0301);
            last = elapsed;
            sum += pixels;
        }
        assert(sum == 96 && last > 0.38 && last < 0.43);
        printf("  %3d Hz (0 = variable): %3.0f ms, %d px\n", rates[r], last*1000, sum);
    }
    puts("PASS: default notch timing at 60–480 Hz and variable refresh");
}

static void testWheel(void) {
    testRefreshTiming();
    testScrollTail();
    testScrollCurve(60);
    testScrollCurve(75);
    MPInput *input = [MPInput new];
    input.reverse = YES;
    input.speed = 3;
    input.step = 32;
    input.smoothing = 72;
    CGEventRef e = CGEventCreateScrollWheelEvent(NULL,kCGScrollEventUnitLine,2,1,2);
    CGEventSetFlags(e,0);
    assert([input wheel:e] == e);
    assert(CGEventGetIntegerValueField(e,kCGScrollWheelEventDeltaAxis1) == -1);
    assert(CGEventGetIntegerValueField(e,kCGScrollWheelEventDeltaAxis2) == 2);
    CFRelease(e);
    e = CGEventCreateScrollWheelEvent(NULL,kCGScrollEventUnitLine,2,1,0);
    CGEventSetFlags(e,0);
    wheelPointer = CGEventGetLocation(e);
    input.smooth = YES;
    input.mosRunning = YES;
    assert([input wheel:e] == e);
    input.mosRunning = NO;
    assert([input wheel:e] == NULL);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.7]];
    [input stop];
    CGEventSetIntegerValueField(e,kCGScrollWheelEventIsContinuous,1);
    assert([input wheel:e] == e);
    CFRelease(e);
    int sum = 0;
    for (int i=0; i<count; ++i) sum += frames[i];
    assert(sum == -96 && count > 5);
    assert(abs(frames[count-1]) == 1);
    if (count < 40) assert(abs(frames[0]) < abs(frames[2]));
    printf("PASS: %d live display frames, first %d, third %d, last %d, total %d px (no system posts)\n",
           count,frames[0],frames[2],frames[count-1],sum);
}
static void testScrollTarget(void) {
    MPInput *input = [MPInput new];
    input.smooth = YES;
    input.speed = 3;
    input.step = 32;
    input.smoothing = 75;
    CGEventRef e = CGEventCreateScrollWheelEvent(NULL,kCGScrollEventUnitLine,2,1,0);
    CGEventSetFlags(e,0);
    // Only the test event moves. No mouse input or scrolling reaches the desktop.
    CGRect primary = CGDisplayBounds(CGMainDisplayID());
    CGPoint start = CGPointMake(CGRectGetMidX(primary),CGRectGetMidY(primary));
    CGPoint other = CGPointMake(start.x+210,start.y+10);
    for (NSScreen *screen in NSScreen.screens) {
        CGRect frame = CGDisplayBounds([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue]);
        if (CGRectEqualToRect(frame,primary)) continue;
        other = CGPointMake(CGRectGetMidX(frame),CGRectGetMidY(frame));
        break;
    }
    for (int i=0; i<2; i++) {
        CGPoint origin = i ? other : start;
        CGPoint destination = i ? start : CGPointMake(start.x-150,start.y);
        count = 0;
        CGEventSetLocation(e,origin);
        wheelPointer = origin;
        for (int n=0; n<5; n++) assert(![input wheel:e]);
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.09]];
        assert(count > 0);
        int before = count;
        wheelPointer = destination;
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.08]];
        assert(count == before);
        wheelPointer = origin;
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        assert(count == before);
        CGEventSetLocation(e,destination);
        wheelPointer = CGPointMake(destination.x+1,destination.y);
        assert(![input wheel:e]);
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.65]];
        int total = 0;
        for (int j=before; j<count; j++) total += frames[j];
        assert(total == 96 && CGPointEqualToPoint(postedPoint,destination));
    }
    // A new notch can arrive in another pane before the next display tick.
    count = 0;
    CGEventSetLocation(e,start);
    assert(![input wheel:e]);
    wheelPointer = CGPointMake(start.x+100,start.y);
    CGEventSetLocation(e,wheelPointer);
    assert(![input wheel:e]);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.65]];
    int sum = 0;
    for (int i=0; i<count; ++i) sum += frames[i];
    assert(sum == 96 && CGPointEqualToPoint(postedPoint,wheelPointer));

    // Moving just one point over a display edge must beat jitter tolerance.
    count = 0;
    wheelPointer = CGPointMake(CGRectGetMaxX(primary), start.y);
    CGEventSetLocation(e,CGPointMake(wheelPointer.x-1,start.y));
    assert(![input wheel:e]);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.12]];
    assert(!count);
    [input stop];
    CFRelease(e);
    puts("PASS: no wheel carryover across panes or displays, no restart on return, anchored minor drift");
}

static void testBrightness(MPControls *controls) {
    MPInput *input = [controls valueForKey:@"input"];
    NSMutableArray *displays = [NSMutableArray array];
    FakeDisplay *target = nil;
    NSPoint mouse = NSEvent.mouseLocation;
    for (NSScreen *screen in NSScreen.screens) {
        FakeDisplay *d = [FakeDisplay new];
        d.name = screen.localizedName;
        d.brightness = 50;
        d.maxBrightness = 100;
        [displays addObject:d];
        if (NSPointInRect(mouse, screen.frame)) target = d;
    }
    assert(target);
    [controls setValue:displays forKey:@"displays"];
    // Feed only in-process test events. Do not post keys to the system.
    CGEventRef e = CGEventCreateKeyboardEvent(NULL, 144, true);
    CGEventSetFlags(e, kCGEventFlagMaskSecondaryFn);
    void *context = (__bridge void *)input;
    assert(receive(NULL, kCGEventKeyDown, e, context) == NULL && target.brightness == 56);
    CGEventSetIntegerValueField(e, kCGKeyboardEventKeycode, 145);
    assert(receive(NULL, kCGEventKeyDown, e, context) == NULL && target.brightness == 50);
    CGEventSetIntegerValueField(e, kCGKeyboardEventKeycode, 113);
    assert(receive(NULL, kCGEventKeyDown, e, context) == NULL && target.brightness == 56);
    CGEventSetIntegerValueField(e, kCGKeyboardEventKeycode, 107);
    assert(receive(NULL, kCGEventKeyDown, e, context) == NULL && target.brightness == 50);
    input.monitorRunning = YES;
    assert(receive(NULL, kCGEventKeyDown, e, context) == e);
    input.monitorRunning = NO;
    CGEventSetFlags(e, kCGEventFlagMaskAlternate);
    assert(receive(NULL, kCGEventKeyDown, e, context) == e);
    CGEventSetFlags(e, 0);
    for (NSNumber *code in @[@122, @120, @0]) {
        CGEventSetIntegerValueField(e, kCGKeyboardEventKeycode, code.intValue);
        assert(receive(NULL, kCGEventKeyDown, e, context) == e);
    }
    CFRelease(e);
    for (MPDisplay *d in displays) assert(d.brightness == 50);
    puts("PASS: brightness keys, F14/F15, pointer display, passthrough for plain F1/F2, Option, typing and MonitorControl");
}

@interface PortableMac : AppDelegate
@property BOOL unplugged;
@end
@implementation PortableMac
- (BOOL)usingBattery { return self.unplugged; }
@end

static void testBattery(PortableMac *app) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    assert([prefs integerForKey:@"batteryLimit"] == 30);
    for (NSNumber *limit in @[@15,@30,@60,@0]) {
        [prefs setInteger:limit.integerValue forKey:@"batteryLimit"];
        app.unplugged = NO;
        [app displaySleepNow:nil];
        assert(app.awakeAssertion && !app.batteryTimer);
        app.unplugged = YES;
        [app updateBatteryLimit];
        NSTimer *first = app.batteryTimer;
        if (limit.intValue) {
            assert(first.valid && fabs(first.fireDate.timeIntervalSinceNow - limit.intValue*60) < 2);
            [app updateBatteryLimit];
            assert(app.batteryTimer == first);
            app.unplugged = NO;
            [app updateBatteryLimit];
            assert(!first.valid && !app.batteryTimer && app.awakeAssertion);
            [app batteryExpired:first];
            assert(app.awakeAssertion);
            app.unplugged = YES;
            [app updateBatteryLimit];
            [app turnOffDisplay];
            [NSObject cancelPreviousPerformRequestsWithTarget:app];
            [app.batteryTimer fire];
            assert(!app.awakeAssertion && !app.batterySource && !app.batteryTimer);
            assert(current[0] == 2 && app.restoreMask == 3 && [arguments.firstObject isEqual:@"displaysleepnow"]);
        } else assert(!first && app.awakeAssertion);
        [app screenWoke:nil];
        assert(!app.awakeAssertion && !app.batteryTimer && current[0] == 1 && current[1] == 1);
    }
    [prefs removeObjectForKey:@"batteryLimit"];
    [prefs setBool:NO forKey:@"switchAudio"];
    [app displaySleepNow:nil];
    assert(app.batteryTimer && !app.restoreMask && current[0] == 1);
    [app screenWoke:nil];
    assert(!app.batteryTimer && !app.batterySource);
    [prefs removeObjectForKey:@"switchAudio"];
    puts("PASS: battery limits, AC transition, no forced sleep, wake cleanup, optional audio switching (simulated)");
}

@interface ScanCounter : MPControls
@property int scans;
@end
@implementation ScanCounter
- (void)scan { self.scans++; }
@end

static void testDisplayNotifications(void) {
    ScanCounter *controls = [ScanCounter new];
    for (int i=0; i<10; i++) [controls screensChanged:nil];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.25]];
    assert(controls.scans == 1);
    [controls reload];
    [controls stop];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.25]];
    assert(controls.scans == 1);
    puts("PASS: one scan for ten screen notifications, pending scan cancelled at exit");
}

static void testSettings(MPControls *controls) {
    __weak MPSettings *closed;
    __weak NSView *tab;
    __weak NSView *page;
    @autoreleasepool {
        assert(!controls.settings);
        MPSettings *s = [[MPSettings alloc] initWithControls:controls];
        controls.settings = s;
        closed = s;
        NSArray *tabs = [s valueForKey:@"tabs"];
        assert(tabs.count == 5);
        tab = tabs.firstObject;
        page = [s valueForKey:@"body"];
        for (NSButton *button in tabs) {
            [s selectPage:button];
            assert([[s valueForKey:@"page"] integerValue] == button.tag);
            NSView *body = [s valueForKey:@"body"];
            for (NSView *child in body.subviews) assert(NSContainsRect(body.bounds, child.frame));
            if (button.tag == MPAbout) {
                NSButton *previous = nil;
                int notices = 0;
                NSMutableSet *links = [NSMutableSet set];
                for (NSView *child in body.subviews) if ([child isKindOfClass:NSButton.class]) {
                    NSButton *button = (NSButton *)child;
                    if (previous) assert(!NSIntersectsRect(previous.frame, child.frame));
                    if (button.action == @selector(license:)) {
                        assert([NSBundle.mainBundle URLForResource:button.identifier withExtension:@"txt"]);
                        notices++;
                    }
                    if (button.action == NSSelectorFromString(@"openSite:")) {
                        assert(button.target == s);
                        [links addObject:button.identifier];
                    }
                    previous = button;
                }
                assert(notices == 2);
                assert(links.count == 2);
                assert([links containsObject:@"https://alextang526.github.io/MoonGlide-Site/"]);
                assert([links containsObject:@"https://alextang526.github.io/MoonGlide-Site/support/"]);
            }
            if (button.tag == 1) assert([[s valueForKey:@"levels"] count] == 2);
            if (button.tag == 2) {
                NSArray *levels = [s valueForKey:@"levels"];
                assert(levels.count == 3);
                MPLevel *duration = levels[1];
                [s selectPage:button];
                [s refreshPage:MPMonitors];
                [s refreshPage:MPPower];
                assert([[s valueForKey:@"levels"] objectAtIndex:1] == duration);
                duration.doubleValue = 65;
                [s slide:duration];
                assert(controls.input.smoothing == 65);
                NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
                [prefs setDouble:1.5 forKey:@"speed"];
                [prefs setDouble:19 forKey:@"step"];
                [prefs setBool:NO forKey:@"smooth"];
                [prefs setBool:NO forKey:@"reverse"];
                [prefs setInteger:15 forKey:@"batteryLimit"];
                [s resetMouse:nil];
                assert([prefs integerForKey:@"batteryLimit"] == 15);
                [prefs removeObjectForKey:@"batteryLimit"];
                for (NSString *key in @[@"smooth",@"reverse",@"step",@"smoothing",@"speed"])
                    assert([[prefs objectForKey:key] isEqual:[controls.input valueForKey:key]]);
                assert(controls.input.smoothing == 72 && controls.input.speed == 3 && controls.input.step == 32);
                assert(controls.input.smooth && controls.input.reverse);
            }
        }
        [s.window close];
        assert(!controls.settings);
    }
    assert(!closed && !tab && !page);
    puts("PASS: five settings pages, live mouse adjustments, defaults, controller released on close");
}

// Exercise the actual status item action without posting clicks or showing a menu.
static NSEvent *menuEvent;
static NSPoint pointer, anchor;
static CGFloat menuWidth;
static BOOL screenCoordinates;
static NSEvent *mockCurrentEvent(id obj, SEL sel) { return menuEvent; }
static NSPoint mockPointer(id obj, SEL sel) { return pointer; }
static BOOL recordMenu(NSMenu *menu, SEL sel, NSMenuItem *item, NSPoint point, NSView *view) {
    screenCoordinates = view == nil;
    anchor = point;
    menuWidth = menu.size.width;
    return NO;
}

static void testMenuLocation(AppDelegate *app) {
    Method event = class_getInstanceMethod(NSApp.class, @selector(currentEvent));
    Method mouse = class_getClassMethod(NSEvent.class, @selector(mouseLocation));
    Method popup = class_getInstanceMethod(NSMenu.class, @selector(popUpMenuPositioningItem:atLocation:inView:));
    IMP oldEvent = method_setImplementation(event, (IMP)mockCurrentEvent);
    IMP oldMouse = method_setImplementation(mouse, (IMP)mockPointer);
    IMP oldPopup = method_setImplementation(popup, (IMP)recordMenu);
    menuEvent = [NSEvent mouseEventWithType:NSEventTypeRightMouseUp location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil eventNumber:0 clickCount:1 pressure:0];
    for (NSScreen *screen in NSScreen.screens) {
        NSRect frame = screen.frame;
        CGFloat xs[] = {NSMinX(frame)+1, NSMidX(frame), NSMaxX(frame)-1};
        for (int i=0; i<3; ++i) {
            pointer = NSMakePoint(xs[i], NSMaxY(frame) - (i == 1 ? 0 : 12));
            screenCoordinates = NO;
            [app statusItemClicked:app.statusItem.button];
            assert(screenCoordinates && !arguments);
            assert(anchor.x >= NSMinX(frame) && anchor.x + menuWidth <= NSMaxX(frame));
            assert(anchor.y <= NSMaxY(screen.visibleFrame) && anchor.y > NSMinY(frame));
            if (i == 1) assert(fabs(anchor.x + menuWidth / 2 - pointer.x) < 1);
        }
    }
    method_setImplementation(popup, oldPopup);
    method_setImplementation(mouse, oldMouse);
    method_setImplementation(event, oldEvent);
    menuEvent = nil;
    printf("PASS: right-click anchors on %lu screens, including top and side edges, no sleep action\n", (unsigned long)NSScreen.screens.count);
}

static NSPopUpButton *leftClickPicker(MPControls *controls) {
    controls.settings = [[MPSettings alloc] initWithControls:controls];
    NSView *body = [controls.settings valueForKey:@"body"];
    for (NSView *group in body.subviews)
        for (NSView *view in group.subviews)
            if ([view isKindOfClass:NSPopUpButton.class]) return (NSPopUpButton *)view;
    return nil;
}

static void testLeftClick(AppDelegate *app) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    [prefs removeObjectForKey:@"leftClickDisplayOnly"];
    Method event = class_getInstanceMethod(NSApp.class, @selector(currentEvent));
    IMP oldEvent = method_setImplementation(event, (IMP)mockCurrentEvent);
    menuEvent = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil eventNumber:0 clickCount:1 pressure:0];
    NSPopUpButton *picker = leftClickPicker(app.controls);
    assert(picker.numberOfItems == 2 && [picker.titleOfSelectedItem isEqual:NSLocalizedString(@"sleep", nil)]);
    [app statusItemClicked:app.statusItem.button];
    assert([arguments.firstObject isEqual:@"sleepnow"]);
    arguments = nil;
    [picker selectItemWithTitle:NSLocalizedString(@"displaySleep", nil)];
    [picker sendAction:picker.action to:picker.target];
    assert(!arguments && [prefs boolForKey:@"leftClickDisplayOnly"]);
    assert([app.statusItem.button.toolTip containsString:NSLocalizedString(@"displaySleep", nil)]);
    [app.controls.settings close];
    picker = leftClickPicker(app.controls);
    assert([picker.titleOfSelectedItem isEqual:NSLocalizedString(@"displaySleep", nil)]);
    [app statusItemClicked:app.statusItem.button];
    assert(!arguments && app.awakeAssertion && app.restoreMask == 3);
    [app turnOffDisplay];
    assert([arguments.firstObject isEqual:@"displaysleepnow"]);
    [app screenWoke:nil];
    [picker selectItemWithTitle:NSLocalizedString(@"sleep", nil)];
    [picker sendAction:picker.action to:picker.target];
    [app statusItemClicked:app.statusItem.button];
    assert([arguments.firstObject isEqual:@"sleepnow"] && !app.awakeAssertion);
    assert([app.statusItem.button.toolTip containsString:NSLocalizedString(@"sleep", nil)]);
    [app.controls.settings close];
    [prefs removeObjectForKey:@"leftClickDisplayOnly"];
    method_setImplementation(event, oldEvent);
    arguments = nil;
    menuEvent = nil;
    puts("PASS: left-click default, picker persistence, tooltip, display-only handoff and switching back");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testWheel();
        testScrollTarget();
        testDisplayNotifications();
        method_setImplementation(class_getInstanceMethod(MPInput.class,@selector(start)),(IMP)ignoreTap);
        method_setImplementation(class_getInstanceMethod(MPControls.class,@selector(show:screen:)),(IMP)ignoreHUD);
        method_exchangeImplementations(class_getClassMethod(SMAppService.class,@selector(mainAppService)),
                                      class_getClassMethod(FakeLogin.class,@selector(mainAppService)));
        PortableMac *app = [PortableMac new];
        [app applicationDidFinishLaunching:[NSNotification notificationWithName:NSApplicationDidFinishLaunchingNotification object:NSApp]];
        assert(app.statusItem.button.image.isTemplate);
        MPControls *controls = app.controls;
        testBrightness(controls);
        FakeDisplay *d = [FakeDisplay new];
        d.name = @"LG ULTRAFINE"; d.maxVolume = 100; d.volume = 13; d.maxBrightness = 100; d.brightness = 50;
        [controls setValue:@[d] forKey:@"displays"];
        testSettings(controls);
        [controls setValue:@[d] forKey:@"displays"];
        testMenuLocation(app);
        testLeftClick(app);
        NSMenu *menu = [app controlMenu];
        NSString *lang = [NSUserDefaults.standardUserDefaults stringForKey:@"ExpectedLanguage"];
        BOOL english = [lang isEqual:@"en"];
        assert([[menu itemAtIndex:0].title isEqual:english ? @"Sleep Mac" : @"电脑休眠"]);
        assert([[menu itemAtIndex:1].title isEqual:english ? @"Turn Off Displays Only" : @"息屏并保持运行"]);
        assert([[menu itemAtIndex:3].title isEqual:english ? @"Settings…" : @"设置…"]);
        NSLog(@"Verified menu for %@",lang);
        assert(menu.numberOfItems == 5 && [menu itemAtIndex:2].separatorItem);
        assert([[menu itemAtIndex:3].keyEquivalent isEqual:@","] && [[menu itemAtIndex:4].keyEquivalent isEqual:@"q"]);
        assert(![menu itemWithTitle:NSLocalizedString(@"smooth", nil)] && ![menu itemWithTitle:NSLocalizedString(@"login", nil)]);
        [controls toggleLogin:nil];
        assert(SMAppService.mainAppService.status == SMAppServiceStatusEnabled);
        [controls toggleLogin:nil];
        assert(SMAppService.mainAppService.status == SMAppServiceStatusNotRegistered);
        Method displayName = class_getInstanceMethod(NSScreen.class, @selector(localizedName));
        IMP oldName = method_setImplementation(displayName, (IMP)mockDisplayName);
        outputLookups = 0;
        assert([controls key:NX_KEYTYPE_SOUND_UP down:YES repeat:NO] && d.volume == 14);
        for (int i = 0; i < 20; i++)
            assert([controls key:NX_KEYTYPE_SOUND_UP down:YES repeat:YES]);
        assert(d.volume == 34 && outputLookups == 1);
        current[0] = 2;
        assert(![controls key:NX_KEYTYPE_SOUND_UP down:YES repeat:YES] && d.volume == 34);
        [controls key:NX_KEYTYPE_SOUND_UP down:NO repeat:NO];
        current[0] = 1;
        d.volume = 14;
        assert([controls key:NX_KEYTYPE_MUTE down:YES repeat:NO] && d.volume == 0);
        assert([controls key:NX_KEYTYPE_MUTE down:YES repeat:NO] && d.volume == 14);
        assert(![controls key:NX_KEYTYPE_PLAY down:YES repeat:NO]);
        [app displaySleepNow:nil];
        assert(current[0]==2 && current[1]==2 && app.restoreMask == 3 && !arguments && app.awakeAssertion);
        assert(![controls key:NX_KEYTYPE_SOUND_DOWN down:YES repeat:NO]);
        method_setImplementation(displayName, oldName);
        [app turnOffDisplay];
        assert([arguments.firstObject isEqual:@"displaysleepnow"]);
        [app screenWoke:nil];
        assert(current[0]==1 && current[1]==1 && !app.awakeAssertion && !app.restoreMask);
        [app sleepNow:nil];
        assert([arguments.firstObject isEqual:@"sleepnow"]);
        testBattery(app);
        [app applicationWillTerminate:[NSNotification notificationWithName:NSApplicationWillTerminateNotification object:NSApp]];
        [[NSStatusBar systemStatusBar] removeStatusItem:app.statusItem];
        puts("PASS: menu, login on/off (mock), wheel/reverse, trackpad, conflicts, volume, mute, sleep and audio restoration (mock)");
    }
}
