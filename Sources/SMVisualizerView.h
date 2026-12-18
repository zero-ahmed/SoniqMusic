#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, SMVisualizerPosition) {
    SMVisualizerPositionBottom = 0,
    SMVisualizerPositionAroundArtwork = 1,
    SMVisualizerPositionHidden = 2
};

typedef NS_ENUM(NSInteger, SMVisualizerStyle) {
    SMVisualizerStyleBars = 0,
    SMVisualizerStyleGlowRings = 1
};

@interface SMVisualizerView : UIView

@property (nonatomic, assign) SMVisualizerPosition position;
@property (nonatomic, assign) SMVisualizerStyle style;
@property (nonatomic, assign) CGPoint artworkCenter;
@property (nonatomic, assign) CGFloat artworkRadius;
@property (nonatomic, assign) BOOL artworkIsRoundedCard;
@property (nonatomic, assign) CGSize artworkCardSize;
@property (nonatomic, assign) CGFloat artworkCornerRadius;
@property (nonatomic, assign, getter=isActive) BOOL active;

- (void)updateWithPrimaryColor:(UIColor *)primary secondaryColor:(UIColor *)secondary deepColor:(UIColor *)deep animated:(BOOL)animated;

@end
