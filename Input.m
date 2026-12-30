#import "Input.h"
#import <QuartzCore/CADisplayLink.h>
#import <IOKit/hidsystem/IOLLEvent.h>
#import <IOKit/hidsystem/ev_keymap.h>
#import <Carbon/Carbon.h>

static const int64_t wheelTag = 0x4d505752;

typedef struct {
    double remaining, velocity;
    BOOL moving;
} ScrollAxis;

static void addPixels(ScrollAxis *axis, int pixels) {
    if (axis->remaining * pixels < 0) *axis = (ScrollAxis){0};
    axis->remaining = fmax(-1200, fmin(1200, axis->remaining + pixels));
}

// Critically damped response. Round positions, not per-frame distances, so
// fractional movement accumulates without a final jump or lost pixels.
static int takePixels(ScrollAxis *axis, double elapsed, double smoothingMS) {
    if (!axis->remaining || elapsed <= 0) return 0;
    double step = elapsed * 1000 / smoothingMS;
    double before = axis->remaining;
    double decay = exp(-step);
    double change = (before - axis->velocity) * step;
    axis->velocity = (axis->velocity + change) * decay;
    axis->remaining = (before + change) * decay;
    // Keep the tail near 75 px/s on high-refresh screens. Retain subpixel
    // progress across frames and never force more than one pixel per tick.
    if (axis->moving) {
        double limit = fmax(0, fabs(before) - fmin(1, 75 * elapsed));
        if (fabs(axis->remaining) > limit) {
            axis->remaining = copysign(limit, before);
            if (fabs(axis->velocity) > limit) axis->velocity = axis->remaining;
        }
    }
    int pixels = (int)(lround(before) - lround(axis->remaining));
    if (pixels) axis->moving = YES;
    if (fabs(axis->remaining) < 0.5) *axis = (ScrollAxis){0};
    return pixels;
}

@implementation MPInput {
    CFMachPortRef _tap;
    CFRunLoopSourceRef _source;
    CADisplayLink *_link;
    CGPoint _origin;
    CGRect _scrollRegion;
    ScrollAxis _axes[2];
    CGEventFlags _flags;
    double _lastFrame;
}

- (void)checkConflicts {
    self.mosRunning = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.caldis.Mos"].count > 0;
    self.monitorRunning = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"app.monitorcontrol.MonitorControl"].count > 0;
    if (_mosRunning) [self stopScrolling];
}

- (void)stopScrolling {
    [_link invalidate];
    _link = nil;
    _scrollRegion = CGRectNull;
    _lastFrame = 0;
    _axes[0] = _axes[1] = (ScrollAxis){0};
}

- (void)tick:(CADisplayLink *)link {
    if (_link != link) return;
    double elapsed = link.targetTimestamp - (_lastFrame ?: link.timestamp);
    _lastFrame = link.targetTimestamp;
    elapsed = fmin(1.0/30, fmax(0, elapsed));
    int y = takePixels(&_axes[0], elapsed, _smoothing);
    int x = takePixels(&_axes[1], elapsed, _smoothing);
    if (x || y) {
        CGEventRef step = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 2, y, x);
        if (step) {
            // A fresh scroll event inherits the current pointer location.
            if (!CGRectContainsPoint(_scrollRegion, CGEventGetLocation(step))) {
                CFRelease(step);
                [self stopScrolling];
                return;
            }
            CGEventSetLocation(step, _origin);
            CGEventSetIntegerValueField(step, kCGEventSourceUserData, wheelTag);
            CGEventSetFlags(step, _flags);
            CGEventPost(kCGSessionEventTap, step);
            CFRelease(step);
        }
    }
    if (!_axes[0].remaining && !_axes[1].remaining) [self stopScrolling];
}

- (CGEventRef)wheel:(CGEventRef)event {
    if (_mosRunning || CGEventGetIntegerValueField(event, kCGEventSourceUserData) == wheelTag ||
        CGEventGetIntegerValueField(event, kCGScrollWheelEventIsContinuous) ||
        CGEventGetIntegerValueField(event, kCGScrollWheelEventScrollPhase) ||
        CGEventGetIntegerValueField(event, kCGScrollWheelEventMomentumPhase)) return event;
    CGEventFlags flags = CGEventGetFlags(event);
    if (!_smooth || (flags & (kCGEventFlagMaskControl | kCGEventFlagMaskCommand | kCGEventFlagMaskAlternate))) {
        [self stopScrolling];
        if (_reverse) {
            CGEventField vertical[] = {kCGScrollWheelEventDeltaAxis1, kCGScrollWheelEventPointDeltaAxis1,
                                      kCGScrollWheelEventFixedPtDeltaAxis1};
            for (int i = 0; i < 3; ++i)
                CGEventSetIntegerValueField(event, vertical[i], -CGEventGetIntegerValueField(event, vertical[i]));
        }
        return event;
    }
    CGPoint location = CGEventGetLocation(event);
    if (_link && (_flags != flags || !CGRectContainsPoint(_scrollRegion, location))) [self stopScrolling];
    NSScreen *screen = nil;
    if (!_link) {
        // Keep all coordinates in Quartz points. Allow slight hand jitter,
        // but clip the tolerance to the originating display at screen seams.
        for (NSScreen *candidate in NSScreen.screens) {
            CGRect bounds = CGDisplayBounds([candidate.deviceDescription[@"NSScreenNumber"] unsignedIntValue]);
            if (!CGRectContainsPoint(bounds, location)) continue;
            screen = candidate;
            _origin = location;
            _scrollRegion = CGRectIntersection(bounds, CGRectMake(location.x-4, location.y-4, 8, 8));
            break;
        }
        if (!screen) return event;
        _flags = flags;
    }
    BOOL moved = NO;
    for (int i = 0; i < 2; i++) {
        int64_t lines = CGEventGetIntegerValueField(event, kCGScrollWheelEventDeltaAxis1 + i);
        int64_t points = CGEventGetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1 + i);
        if (!points && !lines) continue;
        double distance = fmax(_step, fmin(180, fabs(points ? (double)points : lines * 10.0))) * _speed;
        int delta = copysign(round(distance), points ? points : lines);
        if (!i && _reverse) delta = -delta;
        addPixels(&_axes[i], delta);
        moved = YES;
    }
    if (!moved) return event;
    if (!_link) {
        _link = [screen displayLinkWithTarget:self selector:@selector(tick:)];
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    return NULL;
}

static CGEventRef receive(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    MPInput *input = (__bridge MPInput *)context;
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        [input stopScrolling];
        if (input->_tap) CGEventTapEnable(input->_tap, true);
    } else if (type == kCGEventScrollWheel) {
        return [input wheel:event];
    } else if (input.monitorRunning || !input.handleKey) {
        return event;
    } else if (type == kCGEventKeyDown) {
        // Apple brightness keys can arrive as virtual keys instead of NX_SYSDEFINED.
        int64_t code = CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
        if (code != 144 && code != 145 && code != kVK_F14 && code != kVK_F15) return event;
        CGEventFlags flags = CGEventGetFlags(event);
        if (flags & kCGEventFlagMaskAlternate) return event;
        if ((code == kVK_F14 || code == kVK_F15) &&
            (flags & (kCGEventFlagMaskCommand | kCGEventFlagMaskControl | kCGEventFlagMaskShift))) return event;
        int key = (code == 144 || code == kVK_F15) ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN;
        if (input.handleKey(key, YES, CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat))) return NULL;
    } else if ((int)type == NX_SYSDEFINED) {
        NSEvent *key = [NSEvent eventWithCGEvent:event];
        if (key.subtype == NX_SUBTYPE_AUX_CONTROL_BUTTONS && !(key.modifierFlags & NSEventModifierFlagOption)) {
            int state = (key.data1 >> 8) & 0xff;
            if ((state == NX_KEYDOWN || state == NX_KEYUP) &&
                input.handleKey((int)(key.data1 >> 16), state == NX_KEYDOWN, key.data1 & 1)) return NULL;
        }
    }
    return event;
}

- (BOOL)start {
    [self checkConflicts];
    if (!AXIsProcessTrusted()) { [self stop]; return NO; }
    if (_tap && CFMachPortIsValid(_tap)) {
        CGEventTapEnable(_tap, true);
        return YES;
    }
    [self stop];
    _tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
        CGEventMaskBit(kCGEventScrollWheel) | CGEventMaskBit(NX_SYSDEFINED) | CGEventMaskBit(kCGEventKeyDown),
        receive, (__bridge void *)self);
    if (!_tap) return NO;
    _source = CFMachPortCreateRunLoopSource(NULL, _tap, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes);
    return YES;
}

- (void)stop {
    [self stopScrolling];
    if (_source) { CFRunLoopSourceInvalidate(_source); CFRelease(_source); _source = NULL; }
    if (_tap) { CFMachPortInvalidate(_tap); CFRelease(_tap); _tap = NULL; }
}
@end
