#import "Controls.h"
#import "Settings.h"
#import "Input.h"
#import "Display.h"
#import "Audio.h"
#import <ServiceManagement/ServiceManagement.h>
#import <IOKit/hidsystem/ev_keymap.h>

static NSTextField *label(NSString *text, NSRect frame, NSFont *font) {
    NSTextField *field = [NSTextField labelWithString:text];
    field.frame = frame;
    field.font = font;
    return field;
}

@implementation MPControls {
    dispatch_queue_t _queue;
    NSUInteger _revision;
    int _retry, _permissionChecks;
    AudioDeviceID _volumeOutput;
    NSPanel *_hud;
    NSTextField *_message;
}

- (BOOL)leftClickDisplayOnly {
    return [NSUserDefaults.standardUserDefaults boolForKey:@"leftClickDisplayOnly"];
}

- (void)updateStatusTip {
    NSString *action = self.leftClickDisplayOnly ? NSLocalizedString(@"displaySleep", nil) : NSLocalizedString(@"sleep", nil);
    self.statusButton.toolTip = [NSString stringWithFormat:NSLocalizedString(@"tooltip", nil),
        [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"], action];
}

- (void)changeLeftClick:(NSPopUpButton *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.selectedTag == 1 forKey:@"leftClickDisplayOnly"];
    [self updateStatusTip];
}

- (void)start {
    [self updateStatusTip];
    _queue = dispatch_queue_create("local.codex.MoonPower.display", DISPATCH_QUEUE_SERIAL);
    NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
    [settings registerDefaults:@{@"smooth":@YES, @"reverse":@YES, @"speed":@3.0,
        @"step":@32, @"smoothing":@72, @"batteryLimit":@30, @"switchAudio":@YES,
        @"brightnessKeys":@YES, @"volumeKeys":@YES}];
    _input = [MPInput new];
    _input.smooth = [settings boolForKey:@"smooth"];
    _input.reverse = [settings boolForKey:@"reverse"];
    _input.speed = [settings doubleForKey:@"speed"];
    _input.step = [settings doubleForKey:@"step"];
    _input.smoothing = [settings doubleForKey:@"smoothing"];
    __weak MPControls *weakSelf = self;
    _input.handleKey = ^BOOL(int key, BOOL down, BOOL repeat) {
        return [weakSelf key:key down:down repeat:repeat];
    };
    NSNotificationCenter *workspace = NSWorkspace.sharedWorkspace.notificationCenter;
    for (NSString *name in @[NSWorkspaceDidLaunchApplicationNotification, NSWorkspaceDidTerminateApplicationNotification]) {
        [workspace addObserver:self selector:@selector(appChanged:) name:name object:nil];
    }
    [workspace addObserver:self selector:@selector(settingsClosed:) name:NSWorkspaceDidDeactivateApplicationNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(screensChanged:)
        name:NSApplicationDidChangeScreenParametersNotification object:nil];
    [self scan];
    [self checkPermission];
}

- (void)stop {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self.settings close];
    [_input stop];
    _revision++;
}

- (void)checkPermission {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:_cmd object:nil];
    BOOL ready = _ready, mos = _input.mosRunning, monitor = _input.monitorRunning;
    _ready = [_input start];
    if (ready != _ready) [self.settings refreshPage:MPGeneral];
    if (ready != _ready || mos != _input.mosRunning) [self.settings refreshPage:MPMouse];
    if (monitor != _input.monitorRunning) [self.settings refreshPage:MPMonitors];
    if (!_ready && _permissionChecks++ < 60)
        [self performSelector:_cmd withObject:nil afterDelay:2];
}

- (void)authorize:(id)sender {
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES});
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
    _permissionChecks = 0;
    [self checkPermission];
}

- (void)settingsClosed:(NSNotification *)note {
    NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
    if ([app.bundleIdentifier isEqual:@"com.apple.systempreferences"]) {
        BOOL ready = _ready;
        [self checkPermission];
        if (ready == _ready) [self.settings refreshPage:MPGeneral];
    }
}

- (void)appChanged:(NSNotification *)note {
    NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
    BOOL monitor = [app.bundleIdentifier isEqual:@"app.monitorcontrol.MonitorControl"];
    if (monitor || [app.bundleIdentifier isEqual:@"com.caldis.Mos"]) [self checkPermission];
    if (monitor && [note.name isEqual:NSWorkspaceDidTerminateApplicationNotification]) [self reload];
}

- (void)screensChanged:(NSNotification *)note {
    _volumeOutput = 0;
    if (_displays) {
        _displays = nil;
        [self.settings refreshPage:MPMonitors];
    }
    [self reload];
}

- (void)reload {
    // A wake or cable change can deliver several notifications together.
    _retry = 0;
    _revision++;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(scan) object:nil];
    [self performSelector:@selector(scan) withObject:nil afterDelay:0.12];
}

- (void)scan {
    NSUInteger revision = ++_revision;
    dispatch_async(_queue, ^{
        NSArray *displays = [MPDisplay connectedDisplays];
        for (MPDisplay *d in displays) [d readLevels];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (revision != self->_revision) return;
            NSUInteger external = 0;
            for (NSScreen *screen in NSScreen.screens)
                if (!CGDisplayIsBuiltin([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue])) external++;
            BOOL retry = displays.count < external;
            for (MPDisplay *d in displays) {
                if (!d.maxBrightness || ([d.name isEqual:@"LG ULTRAFINE"] && !d.maxVolume)) retry = YES;
            }
            self->_displays = displays;
            [self.settings refreshPage:MPMonitors];
            if (retry && self->_retry++ < 5) [self performSelector:@selector(scan) withObject:nil afterDelay:2];
        });
    });
}

- (void)hideHUD { [_hud orderOut:nil]; }

- (void)show:(NSString *)text screen:(NSScreen *)screen {
    if (!_hud) {
        _hud = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 280, 44)
            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        _hud.level = NSStatusWindowLevel;
        _hud.ignoresMouseEvents = YES;
        _hud.opaque = NO;
        _hud.backgroundColor = NSColor.clearColor;
        _hud.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
        NSVisualEffectView *blur = [[NSVisualEffectView alloc] initWithFrame:_hud.contentView.bounds];
        blur.material = NSVisualEffectMaterialHUDWindow;
        blur.state = NSVisualEffectStateActive;
        blur.wantsLayer = YES;
        blur.layer.cornerRadius = 16;
        blur.layer.masksToBounds = YES;
        _message = label(@"", NSMakeRect(8, 12, 264, 20), [NSFont systemFontOfSize:14 weight:NSFontWeightMedium]);
        _message.alignment = NSTextAlignmentCenter;
        [blur addSubview:_message];
        _hud.contentView = blur;
    }
    _message.stringValue = text;
    [_hud setFrameOrigin:NSMakePoint(NSMidX(screen.frame) - 140, NSMinY(screen.visibleFrame) + 68)];
    [_hud orderFrontRegardless];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideHUD) object:nil];
    [self performSelector:@selector(hideHUD) withObject:nil afterDelay:0.95];
}

- (void)adjust:(MPDisplay *)d volume:(BOOL)volume value:(int)value {
    if (![_displays containsObject:d]) return;
    _revision++;
    if (volume) {
        if (d.volume && !value) [NSUserDefaults.standardUserDefaults setInteger:d.volume forKey:@"beforeMute"];
        d.volume = value;
    } else d.brightness = value;
    dispatch_async(_queue, ^{
        // Superseded slider positions need no hardware write.
        if ((volume ? d.volume : d.brightness) != value) return;
        if (![d writeVolume:volume value:value]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self show:NSLocalizedString(@"readFailed", nil) screen:NSScreen.mainScreen];
                [self reload];
            });
        }
    });
}

- (BOOL)key:(int)key down:(BOOL)down repeat:(BOOL)repeat {
    BOOL volume = key == NX_KEYTYPE_SOUND_UP || key == NX_KEYTYPE_SOUND_DOWN || key == NX_KEYTYPE_MUTE;
    if (!volume && key != NX_KEYTYPE_BRIGHTNESS_UP && key != NX_KEYTYPE_BRIGHTNESS_DOWN) return NO;
    if (![NSUserDefaults.standardUserDefaults boolForKey:volume ? @"volumeKeys" : @"brightnessKeys"]) return NO;
    if (volume) {
        // Resolve the unique LG once per press, but never ignore an output change.
        if (down && !repeat) _volumeOutput = device(LG, 0);
        AudioDeviceID lg = _volumeOutput;
        if (!down) _volumeOutput = 0;
        if (!lg || lg != device(NULL, 0)) return NO;
    }
    for (NSScreen *screen in NSScreen.screens) {
        if (volume ? ![screen.localizedName isEqual:@"LG ULTRAFINE"] : !NSPointInRect(NSEvent.mouseLocation, screen.frame)) continue;
        for (MPDisplay *d in _displays) {
            if (![screen.localizedName isEqual:d.name]) continue;
            int top = volume ? d.maxVolume : d.maxBrightness;
            if (!top) return NO;
            if (!down || (repeat && key == NX_KEYTYPE_MUTE)) return YES;
            int level = volume ? d.volume : d.brightness;
            int step = MAX(1, (int)round(top * (volume ? 0.01 : 0.0625)));
            if (key == NX_KEYTYPE_MUTE) {
                int saved = (int)[NSUserDefaults.standardUserDefaults integerForKey:@"beforeMute"];
                level = level ? 0 : (saved ?: step);
            } else level += (key == NX_KEYTYPE_SOUND_UP || key == NX_KEYTYPE_BRIGHTNESS_UP) ? step : -step;
            level = MAX(0, MIN(top, level));
            if (level != (volume ? d.volume : d.brightness)) {
                [self adjust:d volume:volume value:level];
                [self.settings updateLevels];
            }
            [self show:[NSString stringWithFormat:@"%@   ·   %@  %.0f%%", d.name, volume ? NSLocalizedString(@"volume", nil) : NSLocalizedString(@"brightness", nil),
                        100.0 * level / top] screen:screen];
            return YES;
        }
    }
    return NO;
}

- (void)showSettings:(id)sender {
    [self checkPermission];
    if (!self.settings) self.settings = [[MPSettings alloc] initWithControls:self];
    [NSApp activateIgnoringOtherApps:YES];
    [self.settings showWindow:sender];
    [self.settings.window makeKeyAndOrderFront:nil];
}

- (void)toggleLogin:(id)sender {
    SMAppService *login = SMAppService.mainAppService;
    if (login.status == SMAppServiceStatusRequiresApproval) {
        [SMAppService openSystemSettingsLoginItems];
        return;
    }
    NSError *error = nil;
    BOOL success = login.status == SMAppServiceStatusEnabled ?
        [login unregisterAndReturnError:&error] : [login registerAndReturnError:&error];
    if (!success && error) [[NSAlert alertWithError:error] runModal];
    if (login.status == SMAppServiceStatusRequiresApproval) [SMAppService openSystemSettingsLoginItems];
}
@end
