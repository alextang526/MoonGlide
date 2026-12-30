#import <Cocoa/Cocoa.h>

@interface MPDisplay : NSObject
@property(copy) NSString *name;
@property(strong) id service;
@property int brightness, maxBrightness, volume, maxVolume;
+ (NSArray<MPDisplay *> *)connectedDisplays;
- (void)readLevels;
- (BOOL)writeVolume:(BOOL)volume value:(int)value;
@end
