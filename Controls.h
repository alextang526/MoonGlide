#import <Cocoa/Cocoa.h>
@class MPInput, MPDisplay, MPSettings;

@interface MPControls : NSObject
@property(nonatomic, readonly) MPInput *input;
@property(nonatomic, readonly) NSArray<MPDisplay *> *displays;
@property(nonatomic, readonly) BOOL ready;
@property(nonatomic, weak) NSButton *statusButton;
@property(nonatomic, readonly) BOOL leftClickDisplayOnly;
- (void)changeLeftClick:(NSPopUpButton *)sender;
@property(nonatomic, copy) void (^audioPreferenceChanged)(void);
@property(nonatomic, strong) MPSettings *settings;
@property(nonatomic, copy) NSNumber *sleepMinutes;
- (void)start;
- (void)stop;
- (void)showSettings:(id)sender;
- (void)toggleLogin:(id)sender;
- (void)authorize:(id)sender;
- (void)checkPermission;
- (void)reload;
- (void)adjust:(MPDisplay *)d volume:(BOOL)volume value:(int)value;
@end
