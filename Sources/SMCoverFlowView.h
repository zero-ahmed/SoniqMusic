#import <UIKit/UIKit.h>
#import "SMTrack.h"

@interface SMCoverFlowView : UIView

@property (nonatomic, copy) void (^onDismiss)(void);
- (void)reloadTracks:(NSArray<SMTrack *> *)tracks selectedIndex:(NSInteger)index;
- (void)updatePlaybackState;

@end
