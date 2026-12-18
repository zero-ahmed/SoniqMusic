#import "SMTrackActions.h"
#import "SMAudioEngine.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface SMTrackActions () <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) SMTrack *pendingCoverTrack;
@property (nonatomic, weak) UIViewController *hostVC;
@end

@implementation SMTrackActions

+ (instancetype)sharedActions {
    static SMTrackActions *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[self alloc] init];
    });
    return inst;
}

+ (void)promptRenameForTrack:(SMTrack *)track fromViewController:(UIViewController *)vc {
    if (!track || !vc) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Rename Track"
                                                                message:@"Update song title and artist"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Song Title";
        tf.text = track.title;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Artist";
        tf.text = track.artist;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *t = ac.textFields[0].text;
        NSString *ar = ac.textFields[1].text;
        [[SMAudioEngine sharedEngine] renameTrack:track toTitle:t artist:ar];
    }]];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)pickCoverFromPhotosForTrack:(SMTrack *)track fromViewController:(UIViewController *)vc {
    if (@available(iOS 14.0, *)) {
        SMTrackActions *mgr = [self sharedActions];
        mgr.pendingCoverTrack = track;
        mgr.hostVC = vc;

        PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
        cfg.filter = [PHPickerFilter imagesFilter];
        cfg.selectionLimit = 1;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:cfg];
        picker.delegate = mgr;
        [vc presentViewController:picker animated:YES completion:nil];
    }
}

+ (void)pickCoverFromFilesForTrack:(SMTrack *)track fromViewController:(UIViewController *)vc {
    if (@available(iOS 14.0, *)) {
        SMTrackActions *mgr = [self sharedActions];
        mgr.pendingCoverTrack = track;
        mgr.hostVC = vc;

        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
        picker.delegate = mgr;
        picker.allowsMultipleSelection = NO;
        [vc presentViewController:picker animated:YES completion:nil];
    }
}

+ (void)shareTrack:(SMTrack *)track fromViewController:(UIViewController *)vc sourceView:(UIView *)sourceView {
    if (!track.fileURL || !vc) return;
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[track.fileURL]
                                                                      applicationActivities:nil];
    if (avc.popoverPresentationController) {
        avc.popoverPresentationController.sourceView = sourceView ?: vc.view;
        avc.popoverPresentationController.sourceRect = sourceView ? sourceView.bounds : CGRectMake(vc.view.bounds.size.width / 2.0, vc.view.bounds.size.height / 2.0, 1, 1);
    }
    [vc presentViewController:avc animated:YES completion:nil];
}

+ (UIMenu *)actionMenuForTrack:(SMTrack *)track
            fromViewController:(UIViewController *)vc
                    sourceView:(UIView *)sourceView API_AVAILABLE(ios(14.0)) {
    NSString *favTitle = track.isFavorite ? @"Remove Favorite" : @"Favorite Track";
    NSString *favIcon = track.isFavorite ? @"heart.slash" : @"heart.fill";
    UIAction *favAction = [UIAction actionWithTitle:favTitle
                                              image:[UIImage systemImageNamed:favIcon]
                                         identifier:nil
                                            handler:^(__kindof UIAction *a) {
        [[SMAudioEngine sharedEngine] toggleFavoriteForTrack:track];
    }];

    UIAction *renameAction = [UIAction actionWithTitle:@"Rename Track"
                                                 image:[UIImage systemImageNamed:@"pencil"]
                                            identifier:nil
                                               handler:^(__kindof UIAction *a) {
        [SMTrackActions promptRenameForTrack:track fromViewController:vc];
    }];

    UIAction *coverPhotos = [UIAction actionWithTitle:@"From Photos"
                                                image:[UIImage systemImageNamed:@"photo.fill"]
                                           identifier:nil
                                              handler:^(__kindof UIAction *a) {
        [SMTrackActions pickCoverFromPhotosForTrack:track fromViewController:vc];
    }];
    UIAction *coverFiles = [UIAction actionWithTitle:@"From Files"
                                               image:[UIImage systemImageNamed:@"folder.fill"]
                                          identifier:nil
                                             handler:^(__kindof UIAction *a) {
        [SMTrackActions pickCoverFromFilesForTrack:track fromViewController:vc];
    }];
    UIAction *coverReset = [UIAction actionWithTitle:@"Reset Cover"
                                               image:[UIImage systemImageNamed:@"trash"]
                                          identifier:nil
                                             handler:^(__kindof UIAction *a) {
        [[SMAudioEngine sharedEngine] setCoverImage:nil forTrack:track];
    }];
    coverReset.attributes = UIMenuElementAttributesDestructive;
    UIMenu *coverMenu = [UIMenu menuWithTitle:@"Set Cover Photo"
                                        image:[UIImage systemImageNamed:@"photo.on.rectangle"]
                                   identifier:nil
                                      options:0
                                     children:@[coverPhotos, coverFiles, coverReset]];

    UIAction *shareAction = [UIAction actionWithTitle:@"Share (LocalSend, Files...)"
                                                image:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                           identifier:nil
                                              handler:^(__kindof UIAction *a) {
        [SMTrackActions shareTrack:track fromViewController:vc sourceView:sourceView];
    }];

    return [UIMenu menuWithTitle:track.title ?: @"" children:@[favAction, renameAction, coverMenu, shareAction]];
}

#pragma mark - PHPickerViewControllerDelegate

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14.0)) {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *res = results.firstObject;
    SMTrack *targetTrack = self.pendingCoverTrack;
    self.pendingCoverTrack = nil;
    if (!res || !targetTrack) return;

    if ([res.itemProvider canLoadObjectOfClass:[UIImage class]]) {
        [res.itemProvider loadObjectOfClass:[UIImage class] completionHandler:^(__kindof id<NSItemProviderReading> object, NSError *error) {
            UIImage *img = (UIImage *)object;
            if (img) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[SMAudioEngine sharedEngine] setCoverImage:img forTrack:targetTrack];
                });
            }
        }];
    }
}

#pragma mark - UIDocumentPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    SMTrack *targetTrack = self.pendingCoverTrack;
    self.pendingCoverTrack = nil;
    NSURL *url = urls.firstObject;
    if (!url || !targetTrack) return;

    NSData *data = [NSData dataWithContentsOfURL:url];
    UIImage *img = data ? [UIImage imageWithData:data] : nil;
    if (img) {
        [[SMAudioEngine sharedEngine] setCoverImage:img forTrack:targetTrack];
    }
}

@end
