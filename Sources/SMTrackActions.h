#import <UIKit/UIKit.h>
#import "SMTrack.h"

@interface SMTrackActions : NSObject

+ (instancetype)sharedActions;

+ (void)promptRenameForTrack:(SMTrack *)track fromViewController:(UIViewController *)vc;
+ (void)pickCoverFromPhotosForTrack:(SMTrack *)track fromViewController:(UIViewController *)vc;
+ (void)pickCoverFromFilesForTrack:(SMTrack *)track fromViewController:(UIViewController *)vc;
+ (void)shareTrack:(SMTrack *)track fromViewController:(UIViewController *)vc sourceView:(UIView *)sourceView;
+ (void)shareTracks:(NSArray<SMTrack *> *)tracks fromViewController:(UIViewController *)vc sourceView:(UIView *)sourceView;
+ (void)promptAddTracks:(NSArray<SMTrack *> *)tracks toAlbumFromViewController:(UIViewController *)vc sourceView:(UIView *)sourceView;
+ (void)promptDeleteTracks:(NSArray<SMTrack *> *)tracks fromViewController:(UIViewController *)vc completion:(void (^)(BOOL deleted))completion;
+ (void)presentActionSheetForTrack:(SMTrack *)track
                fromViewController:(UIViewController *)vc
                        sourceView:(UIView *)sourceView;
+ (UIMenu *)actionMenuForTrack:(SMTrack *)track
            fromViewController:(UIViewController *)vc
                    sourceView:(UIView *)sourceView API_AVAILABLE(ios(14.0));

@end
