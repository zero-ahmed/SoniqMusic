#import <UIKit/UIKit.h>

@interface SMMiniPlayerBar : UIView

@property (nonatomic, copy) dispatch_block_t onTap;

- (void)refresh;

@end
