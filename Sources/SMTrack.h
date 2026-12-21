#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@interface SMTrack : NSObject

@property (nonatomic, strong) NSURL *fileURL;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *album;
@property (nonatomic, copy) NSString *formatBadge;
@property (nonatomic, assign) NSTimeInterval duration;
@property (nonatomic, strong) UIImage *artwork;
@property (nonatomic, strong) UIColor *primaryColor;
@property (nonatomic, strong) UIColor *secondaryColor;
@property (nonatomic, strong) UIColor *deepColor;
@property (nonatomic, assign) BOOL isFavorite;
@property (nonatomic, assign) NSInteger listenCount;

+ (instancetype)trackWithFileURL:(NSURL *)url;
+ (BOOL)isSupportedAudioExtension:(NSString *)ext;
+ (NSURL *)sidecarCoverURLForAudioURL:(NSURL *)audioURL;
+ (void)applySavedOverridesAndFavoriteToTrack:(SMTrack *)track;

@end
