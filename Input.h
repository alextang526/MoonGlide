#import <Cocoa/Cocoa.h>

@interface MPInput : NSObject
@property BOOL smooth, reverse, mosRunning, monitorRunning;
@property double speed, step, smoothing;
@property(copy) BOOL (^handleKey)(int key, BOOL down, BOOL repeat);
- (BOOL)start;
- (void)stop;
- (void)checkConflicts;
@end
