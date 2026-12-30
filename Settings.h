#import <Cocoa/Cocoa.h>
@class MPControls;

typedef NS_ENUM(NSInteger, MPPage) {
    MPGeneral, MPMonitors, MPMouse, MPPower, MPAbout
};

@interface MPSettings : NSWindowController <NSWindowDelegate>
- (instancetype)initWithControls:(MPControls *)controls;
- (void)refreshPage:(MPPage)page;
- (void)updateLevels;
@end
