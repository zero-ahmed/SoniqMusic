#import "SMTrackActions.h"
#import "SMAudioEngine.h"
#import "SMCompat.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface SMTrackActions () <PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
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
    SMTrackActions *mgr = [self sharedActions];
    mgr.pendingCoverTrack = track;
    mgr.hostVC = vc;

    if (@available(iOS 14.0, *)) {
        PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
        cfg.filter = [PHPickerFilter imagesFilter];
        cfg.selectionLimit = 1;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:cfg];
        picker.delegate = mgr;
        [vc presentViewController:picker animated:YES completion:nil];
    } else {
        UIImagePickerController *picker = [[UIImagePickerController alloc] init];
        picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
        picker.mediaTypes = @[SMUTIImage];
        picker.delegate = mgr;
        [vc presentViewController:picker animated:YES completion:nil];
    }
}

+ (void)pickCoverFromFilesForTrack:(SMTrack *)track fromViewController:(UIViewController *)vc {
    SMTrackActions *mgr = [self sharedActions];
    mgr.pendingCoverTrack = track;
    mgr.hostVC = vc;

    if (@available(iOS 14.0, *)) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
        picker.delegate = mgr;
        picker.allowsMultipleSelection = NO;
        [vc presentViewController:picker animated:YES completion:nil];
    } else {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[SMUTIImage] inMode:UIDocumentPickerModeImport];
        picker.delegate = mgr;
        [vc presentViewController:picker animated:YES completion:nil];
    }
}

+ (void)shareTrack:(SMTrack *)track fromViewController:(UIViewController *)vc sourceView:(UIView *)sourceView {
    if (!track) return;
    [self shareTracks:@[track] fromViewController:vc sourceView:sourceView];
}

+ (void)shareTracks:(NSArray<SMTrack *> *)tracks fromViewController:(UIViewController *)vc sourceView:(UIView *)sourceView {
    if (!tracks.count || !vc) return;
    NSMutableArray<NSURL *> *items = [NSMutableArray array];
    for (SMTrack *t in tracks) {
        if (t.fileURL) [items addObject:t.fileURL];
    }
    if (!items.count) return;
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:items
                                                                      applicationActivities:nil];
    if (avc.popoverPresentationController) {
        avc.popoverPresentationController.sourceView = sourceView ?: vc.view;
        avc.popoverPresentationController.sourceRect = sourceView ? sourceView.bounds : CGRectMake(vc.view.bounds.size.width / 2.0, vc.view.bounds.size.height / 2.0, 1, 1);
    }
    [vc presentViewController:avc animated:YES completion:nil];
}

+ (void)promptAddTracks:(NSArray<SMTrack *> *)tracks toAlbumFromViewController:(UIViewController *)vc sourceView:(UIView *)sourceView {
    if (!tracks.count || !vc) return;
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    NSArray<NSString *> *albums = [eng albumNames];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Add to Album"
                                                                message:(tracks.count == 1 ? tracks.firstObject.title : [NSString stringWithFormat:@"%lu selected songs", (unsigned long)tracks.count])
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"+ New Album..." style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UIAlertController *prompt = [UIAlertController alertControllerWithTitle:@"New Album"
                                                                        message:@"Enter album name"
                                                                 preferredStyle:UIAlertControllerStyleAlert];
        [prompt addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.placeholder = @"Album Name";
            tf.clearButtonMode = UITextFieldViewModeWhileEditing;
        }];
        [prompt addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [prompt addAction:[UIAlertAction actionWithTitle:@"Create & Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *ca) {
            NSString *name = prompt.textFields.firstObject.text;
            if ([eng createAlbumNamed:name]) {
                NSString *clean = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                for (SMTrack *t in tracks) {
                    [eng addTrack:t toAlbum:clean];
                }
            }
        }]];
        [vc presentViewController:prompt animated:YES completion:nil];
    }]];
    for (NSString *albumName in albums) {
        [ac addAction:[UIAlertAction actionWithTitle:albumName style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            for (SMTrack *t in tracks) {
                [eng addTrack:t toAlbum:albumName];
            }
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = sourceView ?: vc.view;
        ac.popoverPresentationController.sourceRect = sourceView ? sourceView.bounds : CGRectMake(vc.view.bounds.size.width / 2.0, vc.view.bounds.size.height / 2.0, 1, 1);
    }
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)promptDeleteTracks:(NSArray<SMTrack *> *)tracks fromViewController:(UIViewController *)vc completion:(void (^)(BOOL deleted))completion {
    if (!tracks.count || !vc) {
        if (completion) completion(NO);
        return;
    }
    NSString *title = (tracks.count == 1)
        ? [NSString stringWithFormat:@"Delete \"%@\"?", tracks.firstObject.title ?: @"Track"]
        : [NSString stringWithFormat:@"Delete %lu Songs?", (unsigned long)tracks.count];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:@"This permanently removes the file from your Soniq Music library."
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        if (completion) completion(NO);
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        BOOL ok = [[SMAudioEngine sharedEngine] deleteTracks:tracks];
        if (completion) completion(ok);
    }]];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)presentActionSheetForTrack:(SMTrack *)track
                fromViewController:(UIViewController *)vc
                        sourceView:(UIView *)sourceView {
    if (!track || !vc) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:track.title ?: @"Track"
                                                                message:nil
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    NSString *favTitle = track.isFavorite ? @"Remove Favorite" : @"Favorite Track";
    [ac addAction:[UIAlertAction actionWithTitle:favTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [[SMAudioEngine sharedEngine] toggleFavoriteForTrack:track];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Rename Track" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [SMTrackActions promptRenameForTrack:track fromViewController:vc];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Set Cover from Photos" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [SMTrackActions pickCoverFromPhotosForTrack:track fromViewController:vc];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Set Cover from Files" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [SMTrackActions pickCoverFromFilesForTrack:track fromViewController:vc];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Reset Cover" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [[SMAudioEngine sharedEngine] setCoverImage:nil forTrack:track];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Add to Album..." style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [SMTrackActions promptAddTracks:@[track] toAlbumFromViewController:vc sourceView:sourceView];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Share (AirDrop, LocalSend, Apps...)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [SMTrackActions shareTrack:track fromViewController:vc sourceView:sourceView];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Delete Song" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [SMTrackActions promptDeleteTracks:@[track] fromViewController:vc completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = sourceView ?: vc.view;
        ac.popoverPresentationController.sourceRect = sourceView ? sourceView.bounds : CGRectMake(vc.view.bounds.size.width / 2.0, vc.view.bounds.size.height / 2.0, 1, 1);
    }
    [vc presentViewController:ac animated:YES completion:nil];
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

    UIAction *albumAction = [UIAction actionWithTitle:@"Add to Album..."
                                                image:[UIImage systemImageNamed:@"text.badge.plus"]
                                           identifier:nil
                                              handler:^(__kindof UIAction *a) {
        [SMTrackActions promptAddTracks:@[track] toAlbumFromViewController:vc sourceView:sourceView];
    }];

    UIAction *shareAction = [UIAction actionWithTitle:@"Share (AirDrop, LocalSend, Apps...)"
                                                image:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                           identifier:nil
                                              handler:^(__kindof UIAction *a) {
        [SMTrackActions shareTrack:track fromViewController:vc sourceView:sourceView];
    }];

    UIAction *deleteAction = [UIAction actionWithTitle:@"Delete Song"
                                                 image:[UIImage systemImageNamed:@"trash"]
                                            identifier:nil
                                               handler:^(__kindof UIAction *a) {
        [SMTrackActions promptDeleteTracks:@[track] fromViewController:vc completion:nil];
    }];
    deleteAction.attributes = UIMenuElementAttributesDestructive;

    return [UIMenu menuWithTitle:track.title ?: @"" children:@[favAction, renameAction, coverMenu, albumAction, shareAction, deleteAction]];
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

#pragma mark - UIImagePickerControllerDelegate (iOS 9–13)

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<NSString *,id> *)info {
    [picker dismissViewControllerAnimated:YES completion:nil];
    SMTrack *targetTrack = self.pendingCoverTrack;
    self.pendingCoverTrack = nil;
    if (!targetTrack) return;
    UIImage *img = info[UIImagePickerControllerOriginalImage];
    if (img) {
        [[SMAudioEngine sharedEngine] setCoverImage:img forTrack:targetTrack];
    }
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    self.pendingCoverTrack = nil;
    [picker dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - UIDocumentPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self handlePickedCoverURL:urls.firstObject];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentAtURL:(NSURL *)url {
    [self handlePickedCoverURL:url];
}

- (void)handlePickedCoverURL:(NSURL *)url {
    SMTrack *targetTrack = self.pendingCoverTrack;
    self.pendingCoverTrack = nil;
    if (!url || !targetTrack) return;

    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (scoped) [url stopAccessingSecurityScopedResource];
    UIImage *img = data ? [UIImage imageWithData:data] : nil;
    if (img) {
        [[SMAudioEngine sharedEngine] setCoverImage:img forTrack:targetTrack];
    }
}

@end
