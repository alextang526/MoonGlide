#import "Settings.h"
#import "Controls.h"
#import "Display.h"
#import "Input.h"
#import <ServiceManagement/ServiceManagement.h>

// A fixed-width native preference pane. Only the selected page exists.
@interface MPView : NSView
@property(strong) NSColor *fill;
@end
@implementation MPView
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)rect {
    if (!_fill) return;
    [_fill setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:11 yRadius:11] fill];
}
@end

@interface MPRuler : NSView
@end
@implementation MPRuler
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)rect {
    [NSColor.windowBackgroundColor setFill];
    NSRectFill(rect);
    [[NSColor.labelColor colorWithAlphaComponent:0.045] setFill];
    NSRectFill(rect);
    NSDictionary *style = @{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium],
                            NSForegroundColorAttributeName:NSColor.secondaryLabelColor};
    for (int i=floor(NSMinY(rect)/40); i*40<NSMaxY(rect); i++) {
        int y = i*40+20;
        [[NSString stringWithFormat:@"%02d",i+1] drawAtPoint:NSMakePoint(16,y-8) withAttributes:style];
        [NSColor.separatorColor setFill];
        NSRectFill(NSMakeRect(52,y,NSWidth(self.bounds)-79,1));
    }
}
@end

@interface MPTab : NSButton
@end
@implementation MPTab
- (void)drawRect:(NSRect)rect {
    BOOL selected = self.state == NSControlStateValueOn;
    NSColor *ink = selected ? NSColor.controlAccentColor : NSColor.labelColor;
    if (selected || self.highlighted) {
        [[ink colorWithAlphaComponent:0.12] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:9 yRadius:9] fill];
    }
    NSImageSymbolConfiguration *tint = [NSImageSymbolConfiguration configurationWithPaletteColors:@[ink]];
    NSImage *icon = [self.image imageWithSymbolConfiguration:tint];
    [icon drawInRect:NSMakeRect(12+(20-icon.size.width)/2,(35-icon.size.height)/2,icon.size.width,icon.size.height)];
    [self.title drawAtPoint:NSMakePoint(43,8) withAttributes:@{NSFontAttributeName:self.font,NSForegroundColorAttributeName:ink}];
}
@end

static NSTextField *textAt(NSView *view, NSString *str, int x, int y, int width, CGFloat size, BOOL bold) {
    NSTextField *label = [NSTextField labelWithString:str];
    label.font = [NSFont systemFontOfSize:size weight:bold ? NSFontWeightSemibold : NSFontWeightRegular];
    label.frame = NSMakeRect(x, y, width, ceil(size * 1.5));
    if (size < 13) label.textColor = NSColor.secondaryLabelColor;
    [view addSubview:label];
    return label;
}

static NSButton *buttonAt(NSView *parent, NSString *title, int right, int y, id target, SEL action) {
    NSButton *button = [NSButton buttonWithTitle:title target:target action:action];
    [button sizeToFit];
    [button setFrameOrigin:NSMakePoint(right-NSWidth(button.frame), y)];
    [parent addSubview:button];
    return button;
}

@interface MPLevel : NSSlider
@property(strong) MPDisplay *monitor;
@property(strong) NSTextField *readout;
@end
@implementation MPLevel
@end

@implementation MPSettings {
    __weak MPControls *_controls;
    MPView *_body;
    NSArray<NSString *> *_titles;
    NSMutableArray<NSButton *> *_tabs;
    NSMutableArray<MPLevel *> *_levels;
    MPPage _page;
}

- (instancetype)initWithControls:(MPControls *)controls {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,704,524)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                  NSWindowStyleMaskFullSizeContentView backing:NSBackingStoreBuffered defer:NO];
    if (!(self = [super initWithWindow:window])) return nil;
    _controls = controls;
    window.title = NSLocalizedString(@"windowTitle", nil);
    window.titleVisibility = NSWindowTitleHidden;
    window.titlebarAppearsTransparent = YES;
    window.movableByWindowBackground = YES;
    window.releasedWhenClosed = NO;
    window.delegate = self;
    [window center];
    NSMenu *bar = [NSMenu new];
    NSMenu *appMenu = [NSMenu new];
    [bar addItemWithTitle:@"MoonGlide" action:NULL keyEquivalent:@""].submenu = appMenu;
    [appMenu addItemWithTitle:NSLocalizedString(@"settings", nil) action:@selector(showSettings:) keyEquivalent:@","].target = controls;
    [appMenu addItemWithTitle:NSLocalizedString(@"close", nil) action:@selector(performClose:) keyEquivalent:@"w"];
    [appMenu addItemWithTitle:NSLocalizedString(@"quit", nil) action:@selector(terminate:) keyEquivalent:@"q"].target = NSApp;
    NSApp.mainMenu = bar;

    MPView *canvas = [[MPView alloc] initWithFrame:window.contentView.bounds];
    canvas.fill = NSColor.windowBackgroundColor;
    window.contentView = canvas;
    NSVisualEffectView *sidebar = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0,0,178,524)];
    sidebar.material = NSVisualEffectMaterialSidebar;
    [window.contentView addSubview:sidebar];
    MPView *nav = [[MPView alloc] initWithFrame:sidebar.bounds];
    [sidebar addSubview:nav];
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(11,49,46,46);
    [nav addSubview:icon];
    textAt(nav, @"MoonGlide", 62, 61, 114, 16, YES);
    _titles = @[NSLocalizedString(@"general", nil), NSLocalizedString(@"displays", nil), NSLocalizedString(@"mouse", nil), NSLocalizedString(@"power", nil), NSLocalizedString(@"about", nil)];
    NSArray *symbols = @[@"gearshape", @"display", @"computermouse", @"bolt", @"info.circle"];
    _tabs = [NSMutableArray array];
    for (int i=0; i<_titles.count; ++i) {
        NSButton *tab = [MPTab buttonWithTitle:_titles[i]
            image:[NSImage imageWithSystemSymbolName:symbols[i] accessibilityDescription:nil]
            target:self action:@selector(selectPage:)];
        tab.frame = NSMakeRect(10,115+40*i,158,35);
        tab.bordered = NO;
        tab.bezelStyle = NSBezelStyleAccessoryBarAction;
        tab.imagePosition = NSImageLeading;
        tab.tag = i;
        tab.font = [NSFont systemFontOfSize:14 weight:NSFontWeightMedium];
        tab.accessibilityLabel = _titles[i];
        [nav addSubview:tab];
        [_tabs addObject:tab];
    }
    _body = [[MPView alloc] initWithFrame:NSMakeRect(206,0,470,524)];
    [window.contentView addSubview:_body];
    _levels = [NSMutableArray array];
    [self refresh];
    return self;
}

- (void)windowWillClose:(NSNotification *)note {
    // AppKit can retain an accessible window after close. Detach its page immediately.
    _body.subviews = @[];
    self.window.contentView.subviews = @[];
    self.window.delegate = nil;
    NSApp.mainMenu = nil;
    _controls.settings = nil;
}
- (void)selectPage:(NSButton *)button {
    if (_page == button.tag) return;
    _page = button.tag;
    [self refresh];
}

- (MPView *)group:(int)y height:(int)height {
    MPView *group = [[MPView alloc] initWithFrame:NSMakeRect(0,y,470,height)];
    group.fill = [NSColor.labelColor colorWithAlphaComponent:0.045];
    [_body addSubview:group];
    return group;
}

- (NSSwitch *)toggle:(NSView *)group title:(NSString *)title key:(NSString *)key y:(int)y {
    textAt(group,title,16,y+2,370,13,NO);
    NSSwitch *toggle = [NSSwitch new];
    [toggle sizeToFit];
    [toggle setFrameOrigin:NSMakePoint(453-NSWidth(toggle.frame),y)];
    toggle.accessibilityLabel = title;
    toggle.identifier = key;
    toggle.target = self;
    toggle.action = @selector(changed:);
    toggle.state = [NSUserDefaults.standardUserDefaults boolForKey:key];
    [group addSubview:toggle];
    return toggle;
}

- (void)changed:(NSSwitch *)sender {
    NSString *key = sender.identifier;
    BOOL enabled = sender.state == NSControlStateValueOn;
    if ([key isEqual:@"login"]) {
        [_controls toggleLogin:sender];
        sender.state = SMAppService.mainAppService.status == SMAppServiceStatusEnabled;
        return;
    }
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:key];
    if ([key isEqual:@"switchAudio"] && _controls.audioPreferenceChanged) _controls.audioPreferenceChanged();
    if ([key isEqual:@"smooth"] || [key isEqual:@"reverse"]) {
        [_controls.input setValue:@(enabled) forKey:key];
        for (MPLevel *level in _levels) level.enabled = _controls.input.smooth;
    }
}

- (void)updateReadout:(MPLevel *)slider {
    if (slider.monitor) {
        BOOL volume = [slider.identifier isEqual:@"volume"];
        slider.doubleValue = volume ? slider.monitor.volume : slider.monitor.brightness;
        slider.readout.stringValue = [NSString stringWithFormat:@"%.0f%%",100*slider.doubleValue/slider.maxValue];
    } else {
        NSString *format = [slider.identifier isEqual:@"speed"] ? @"%.1f×" :
                           [slider.identifier isEqual:@"step"] ? @"%.0f px" : @"%.0f ms";
        slider.readout.stringValue = [NSString stringWithFormat:format,slider.doubleValue];
    }
}

- (void)updateLevels {
    for (MPLevel *slider in _levels) if (slider.monitor) [self updateReadout:slider];
}

- (void)slide:(MPLevel *)slider {
    NSString *key = slider.identifier;
    if (slider.monitor) {
        BOOL volume = [key isEqual:@"volume"];
        int value = (int)round(slider.doubleValue);
        if (value != (volume ? slider.monitor.volume : slider.monitor.brightness))
            [_controls adjust:slider.monitor volume:volume value:value];
    } else {
        int scale = [key isEqual:@"speed"] ? 10 : 1;
        slider.doubleValue = round(slider.doubleValue*scale)/scale;
        [_controls.input setValue:@(slider.doubleValue) forKey:key];
        [NSUserDefaults.standardUserDefaults setDouble:slider.doubleValue forKey:key];
    }
    [self updateReadout:slider];
}

- (void)slider:(NSView *)group title:(NSString *)title key:(NSString *)key y:(int)y
       minimum:(double)minimum maximum:(double)maximum monitor:(MPDisplay *)monitor {
    textAt(group,title,16,y+3,95,13,NO);
    MPLevel *slider = [[MPLevel alloc] initWithFrame:NSMakeRect(112,y,267,24)];
    slider.monitor = monitor;
    slider.identifier = key;
    slider.minValue = minimum;
    slider.maxValue = maximum;
    slider.target = self;
    slider.action = @selector(slide:);
    slider.continuous = YES;
    slider.accessibilityLabel = monitor ? [NSString stringWithFormat:@"%@ %@",monitor.name,title] : title;
    if (!monitor) {
        slider.doubleValue = [[_controls.input valueForKey:key] doubleValue];
        slider.enabled = _controls.input.smooth;
    }
    slider.readout = textAt(group,@"",382,y+4,71,12,NO);
    slider.readout.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium];
    slider.readout.alignment = NSTextAlignmentRight;
    [self updateReadout:slider];
    [group addSubview:slider];
    [_levels addObject:slider];
}

- (void)general {
    MPView *startup = [self group:99 height:56];
    SMAppServiceStatus status = SMAppService.mainAppService.status;
    NSSwitch *login = [self toggle:startup title:status == SMAppServiceStatusRequiresApproval ?
        NSLocalizedString(@"loginApproval", nil) : NSLocalizedString(@"login", nil) key:@"login" y:16];
    login.state = status == SMAppServiceStatusEnabled;
    textAt(_body,NSLocalizedString(@"permissions", nil),2,187,320,13,YES);
    MPView *access = [self group:214 height:79];
    textAt(access,NSLocalizedString(@"accessibility", nil),16,14,208,13,YES);
    textAt(access,_controls.ready ? NSLocalizedString(@"accessOn", nil) : NSLocalizedString(@"accessOff", nil),16,42,310,12,NO);
    buttonAt(access,_controls.ready ? NSLocalizedString(@"systemSettings", nil) : NSLocalizedString(@"grantAccess", nil),458,23,_controls,@selector(authorize:));
    textAt(_body,NSLocalizedString(@"menuActions", nil),2,329,340,13,YES);
    MPView *shortcuts = [self group:356 height:102];
    textAt(shortcuts,NSLocalizedString(@"leftClick", nil),16,16,180,13,NO);
    NSPopUpButton *action = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(267,10,189,32) pullsDown:NO];
    [action addItemsWithTitles:@[NSLocalizedString(@"sleep", nil), NSLocalizedString(@"displaySleep", nil)]];
    action.lastItem.tag = 1;
    [action selectItemWithTag:_controls.leftClickDisplayOnly ? 1 : 0];
    action.accessibilityLabel = NSLocalizedString(@"leftClick", nil);
    action.target = _controls;
    action.action = @selector(changeLeftClick:);
    [shortcuts addSubview:action];
    textAt(shortcuts,NSLocalizedString(@"rightClick", nil),16,62,180,13,NO);
    textAt(shortcuts,NSLocalizedString(@"openMenu", nil),210,62,242,13,NO).alignment = NSTextAlignmentRight;
}

- (void)scan:(id)sender {
    [_controls reload];
}

- (void)monitors {
    buttonAt(_body,NSLocalizedString(@"detect", nil),470,44,self,@selector(scan:));
    int y = 96;
    for (MPDisplay *d in _controls.displays) {
        int height = d.maxVolume ? 122 : 84;
        MPView *box = [self group:y height:height];
        textAt(box,d.name,16,11,430,13,YES);
        if (d.maxBrightness)
            [self slider:box title:NSLocalizedString(@"brightness", nil) key:@"brightness" y:44 minimum:0 maximum:d.maxBrightness monitor:d];
        else textAt(box,NSLocalizedString(@"noBrightness", nil),16,44,420,12,NO);
        if (d.maxVolume)
            [self slider:box title:NSLocalizedString(@"volume", nil) key:@"volume" y:82 minimum:0 maximum:d.maxVolume monitor:d];
        y += height + 12;
    }
    if (!_controls.displays.count) {
        textAt([self group:y height:58],NSLocalizedString(@"noDisplay", nil),16,18,420,13,NO);
        y += 70;
    }
    MPView *keys = [self group:y+4 height:100];
    [self toggle:keys title:NSLocalizedString(@"useBrightness", nil) key:@"brightnessKeys" y:14];
    [self toggle:keys title:NSLocalizedString(@"useVolume", nil) key:@"volumeKeys" y:60];
    if (_controls.input.monitorRunning)
        textAt(_body,NSLocalizedString(@"monitorConflict", nil),2,y+116,466,12,NO);
}

- (void)resetMouse:(id)sender {
    for (NSString *key in @[@"speed",@"step",@"smoothing",@"smooth",@"reverse"]) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
        [_controls.input setValue:[NSUserDefaults.standardUserDefaults objectForKey:key] forKey:key];
    }
    [self refresh];
}

- (void)mouse {
    buttonAt(_body,NSLocalizedString(@"reset", nil),470,44,self,@selector(resetMouse:)).toolTip =
        NSLocalizedString(@"resetHelp", nil);
    MPView *box = [self group:94 height:226];
    [self toggle:box title:NSLocalizedString(@"smooth", nil) key:@"smooth" y:14];
    [self toggle:box title:NSLocalizedString(@"reverse", nil) key:@"reverse" y:56];
    [self slider:box title:NSLocalizedString(@"speed", nil) key:@"speed" y:104 minimum:0.5 maximum:6 monitor:nil];
    [self slider:box title:NSLocalizedString(@"smoothing", nil) key:@"smoothing" y:145 minimum:18 maximum:100 monitor:nil];
    [self slider:box title:NSLocalizedString(@"step", nil) key:@"step" y:186 minimum:5 maximum:100 monitor:nil];
    textAt(_body,NSLocalizedString(@"tryScroll", nil),2,341,120,13,YES);
    textAt(_body,_controls.input.mosRunning ? NSLocalizedString(@"mosConflict", nil) :
        (!_controls.ready ? NSLocalizedString(@"grantFirst", nil) : NSLocalizedString(@"tryHelp", nil)),
        130,342,338,12,NO).alignment = NSTextAlignmentRight;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,369,470,130)];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    scroll.wantsLayer = YES;
    scroll.layer.cornerRadius = 11;
    scroll.layer.masksToBounds = YES;
    scroll.documentView = [[MPRuler alloc] initWithFrame:NSMakeRect(0,0,470,4000)];
    [scroll.contentView scrollToPoint:NSMakePoint(0,1920)];
    [_body addSubview:scroll];
}

- (void)openTimer:(id)sender {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension"]];
}

- (void)limitChanged:(NSPopUpButton *)sender {
    [NSUserDefaults.standardUserDefaults setInteger:sender.selectedTag forKey:@"batteryLimit"];
}

- (void)power {
    NSNumber *minutes = _controls.sleepMinutes;
    NSString *value = !minutes ? NSLocalizedString(@"systemManaged", nil) : (minutes.integerValue == 0 ?
        NSLocalizedString(@"never", nil) : [NSString stringWithFormat:NSLocalizedString(@"minutes", nil),minutes]);
    MPView *automatic = [self group:98 height:64];
    textAt(automatic,[NSString stringWithFormat:NSLocalizedString(@"autoSleep", nil),value],16,22,286,13,NO);
    buttonAt(automatic,NSLocalizedString(@"lockScreen", nil),458,16,self,@selector(openTimer:));
    textAt(_body,NSLocalizedString(@"displaySleep", nil),2,189,380,13,YES);
    MPView *battery = [self group:216 height:67];
    textAt(battery,NSLocalizedString(@"batteryTime", nil),16,23,275,13,NO);
    NSPopUpButton *choices = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(311,17,145,32) pullsDown:NO];
    for (NSNumber *limit in @[@15,@30,@60,@0]) {
        [choices addItemWithTitle:limit.intValue == 0 ? NSLocalizedString(@"unlimited", nil) : (limit.intValue == 60 ?
            NSLocalizedString(@"hour", nil) : [NSString stringWithFormat:NSLocalizedString(@"minutes", nil),limit])];
        choices.lastItem.tag = limit.intValue;
    }
    [choices selectItemWithTag:[NSUserDefaults.standardUserDefaults integerForKey:@"batteryLimit"]];
    choices.accessibilityLabel = NSLocalizedString(@"batteryLabel", nil);
    choices.target = self;
    choices.action = @selector(limitChanged:);
    [battery addSubview:choices];
    textAt(_body,NSLocalizedString(@"batteryHelp", nil),3,294,464,12,NO);
    textAt(_body,NSLocalizedString(@"lidHelp", nil),3,316,465,12,NO);
    textAt(_body,NSLocalizedString(@"audio", nil),2,364,350,13,YES);
    MPView *audio = [self group:391 height:87];
    [self toggle:audio title:NSLocalizedString(@"switchAudio", nil) key:@"switchAudio" y:14];
    textAt(audio,NSLocalizedString(@"audioHelp", nil),16,52,430,12,NO);
}

- (void)openSite:(NSButton *)sender {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:sender.identifier]];
}

- (void)license:(NSButton *)sender {
    NSURL *url = [NSBundle.mainBundle URLForResource:sender.identifier withExtension:@"txt"];
    if (url) [NSWorkspace.sharedWorkspace openURL:url];
}

- (void)about {
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(179,98,112,112);
    [_body addSubview:icon];
    textAt(_body,@"MoonGlide",0,220,470,25,YES).alignment = NSTextAlignmentCenter;
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    NSString *version = [NSString stringWithFormat:NSLocalizedString(@"version", nil),info[@"CFBundleShortVersionString"],info[@"CFBundleVersion"]];
    textAt(_body,version,0,262,470,13,NO).alignment = NSTextAlignmentCenter;
    textAt(_body,NSLocalizedString(@"tagline", nil),0,312,470,13,NO).alignment = NSTextAlignmentCenter;
    textAt(_body,NSLocalizedString(@"licenseSummary", nil),0,341,470,12,NO).alignment = NSTextAlignmentCenter;
    NSButton *site = buttonAt(_body,NSLocalizedString(@"website", nil),0,380,self,@selector(openSite:));
    site.identifier = @"https://alextang526.github.io/MoonGlide-Site/";
    NSButton *support = buttonAt(_body,NSLocalizedString(@"support", nil),0,380,self,@selector(openSite:));
    support.identifier = [site.identifier stringByAppendingString:@"support/"];
    NSButton *terms = buttonAt(_body,NSLocalizedString(@"appLicense", nil),0,424,self,@selector(license:));
    terms.identifier = @"MoonGlide-LICENSE";
    NSButton *license = buttonAt(_body,NSLocalizedString(@"license", nil),0,424,self,@selector(license:));
    license.identifier = @"MonitorControl-LICENSE";
    for (NSArray<NSButton *> *row in @[@[site,support],@[terms,license]]) {
        CGFloat x = floor((NSWidth(_body.bounds) - NSWidth(row[0].frame) - NSWidth(row[1].frame) - 8) / 2);
        [row[0] setFrameOrigin:NSMakePoint(x,NSMinY(row[0].frame))];
        [row[1] setFrameOrigin:NSMakePoint(NSMaxX(row[0].frame)+8,NSMinY(row[1].frame))];
    }
}

- (void)refreshPage:(MPPage)page {
    if (_page == page) [self refresh];
}

- (void)refresh {
    _body.subviews = @[];
    [_levels removeAllObjects];
    for (NSButton *tab in _tabs) tab.state = tab.tag == _page;
    textAt(_body,_titles[_page],1,42,240,22,YES);
    switch (_page) {
        case MPGeneral: [self general]; break;
        case MPMonitors: [self monitors]; break;
        case MPMouse: [self mouse]; break;
        case MPPower: [self power]; break;
        case MPAbout: [self about]; break;
    }
}
@end
