#import <UIKit/UIKit.h>

@interface SMColorExtractor : NSObject

+ (void)extractPaletteFromImage:(UIImage *)image
                   fallbackSeed:(NSString *)seed
                     completion:(void (^)(UIColor *primary, UIColor *secondary, UIColor *deep))completion;

@end
