#import "SMLibraryViewController.h"
#import "SMAudioEngine.h"
#import "SMMiniPlayerBar.h"
#import "SMNowPlayingViewController.h"
#import "SMEqualizerViewController.h"
#import "SMVideoImportViewController.h"
#import "SMTrackActions.h"
#import "SMCompat.h"
#import <MobileCoreServices/MobileCoreServices.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <PhotosUI/PhotosUI.h>

typedef NS_ENUM(NSInteger, SMLibraryPickerMode) {
    SMLibraryPickerModeAudio = 0,
    SMLibraryPickerModeVideo = 1
};

@interface SMLibraryViewController () <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating, UIDocumentPickerDelegate, PHPickerViewControllerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) SMMiniPlayerBar *miniPlayer;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray<SMTrack *> *displayedTracks;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) SMLibraryPickerMode pickerMode;
@property (nonatomic, strong) UIView *busyOverlay;
@property (nonatomic, strong) UIActivityIndicatorView *busySpinner;
@property (nonatomic, strong) UILabel *busyLabel;
@end

@implementation SMLibraryViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Library";
    self.view.backgroundColor = SMColorSystemBackground();
    if (@available(iOS 11.0, *)) {
        self.navigationController.navigationBar.prefersLargeTitles = YES;
    }
    self.navigationController.navigationBar.tintColor = SMColorSystemPink();

    UIBarButtonItem *importBtn = nil;
    if (@available(iOS 14.0, *)) {
        UIAction *audioAct = [UIAction actionWithTitle:@"Import Audio / Folders"
                                                 image:[UIImage systemImageNamed:@"music.note.list"]
                                            identifier:nil
                                               handler:^(__kindof UIAction *a) {
            [self importTapped];
        }];
        UIAction *videoPhotosAct = [UIAction actionWithTitle:@"Extract Audio from Video (Photos)"
                                                       image:[UIImage systemImageNamed:@"video.badge.plus"]
                                                  identifier:nil
                                                     handler:^(__kindof UIAction *a) {
            [self extractVideoFromPhotos];
        }];
        UIAction *videoFilesAct = [UIAction actionWithTitle:@"Extract Audio from Video (Files)"
                                                      image:[UIImage systemImageNamed:@"film"]
                                                 identifier:nil
                                                    handler:^(__kindof UIAction *a) {
            [self extractVideoFromFiles];
        }];
        UIMenu *importMenu = [UIMenu menuWithTitle:@"" children:@[audioAct, videoPhotosAct, videoFilesAct]];
        importBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"] menu:importMenu];
    } else {
        importBtn = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
                                                                  target:self
                                                                  action:@selector(importMenuFallbackTapped:)];
    }
    UIBarButtonItem *eqBtn = nil;
    if (@available(iOS 13.0, *)) {
        eqBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"slider.vertical.3"]
                                                 style:UIBarButtonItemStylePlain
                                                target:self
                                                action:@selector(eqTapped)];
    } else {
        eqBtn = [[UIBarButtonItem alloc] initWithTitle:@"EQ"
                                                 style:UIBarButtonItemStylePlain
                                                target:self
                                                action:@selector(eqTapped)];
    }
    self.navigationItem.rightBarButtonItems = @[importBtn, eqBtn];

    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    if (@available(iOS 9.1, *)) {
        search.obscuresBackgroundDuringPresentation = NO;
    }
    search.searchBar.placeholder = @"Songs, Artists, Formats";
    self.definesPresentationContext = YES;

    _tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 68.0;
    _tableView.contentInset = UIEdgeInsetsMake(0, 0, 88, 0);
    _tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, 88, 0);
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if (@available(iOS 11.0, *)) {
        self.navigationItem.searchController = search;
        _tableView.tableHeaderView = [self buildHeaderView];
    } else {
        [search.searchBar sizeToFit];
        UIView *hdr = [self buildHeaderView];
        CGRect f = hdr.frame;
        UIView *combo = [[UIView alloc] initWithFrame:CGRectMake(0, 0, f.size.width, search.searchBar.bounds.size.height + f.size.height)];
        [combo addSubview:search.searchBar];
        hdr.frame = CGRectMake(0, search.searchBar.bounds.size.height, f.size.width, f.size.height);
        [combo addSubview:hdr];
        _tableView.tableHeaderView = combo;
    }
    [self.view addSubview:_tableView];

    _emptyLabel = [[UILabel alloc] initWithFrame:CGRectMake(32, 0, self.view.bounds.size.width - 64, 100)];
    _emptyLabel.center = self.view.center;
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.textColor = SMColorSecondaryLabel();
    _emptyLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    _emptyLabel.text = @"No offline music found yet.\nTap + to import MP3, FLAC, OGG, WAV, M4A, or folders.";
    [self.view addSubview:_emptyLabel];

    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    _miniPlayer = [[SMMiniPlayerBar alloc] initWithFrame:CGRectMake(12, H - 84, W - 24, 62)];
    _miniPlayer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    __weak typeof(self) weakSelf = self;
    _miniPlayer.onTap = ^{
        [weakSelf presentNowPlaying];
    };
    [self.view addSubview:_miniPlayer];

    [self setupBusyOverlay];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadLibrary) name:SMAudioEngineDidUpdateLibraryNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadTableOnly) name:SMAudioEngineDidChangeTrackNotification object:nil];

    [[SMAudioEngine sharedEngine] scanOfflineLibrary];
}

- (void)setupBusyOverlay {
    CGFloat W = self.view.bounds.size.width;
    _busyOverlay = [[UIView alloc] initWithFrame:self.view.bounds];
    _busyOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _busyOverlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.42];
    _busyOverlay.hidden = YES;

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake((W - 190) / 2.0, 220, 190, 112)];
    card.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    card.backgroundColor = SMColorSecondarySystemGroupedBackground();
    card.layer.cornerRadius = 16.0;

    _busySpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:SMSpinnerStyleLarge()];
    _busySpinner.center = CGPointMake(95, 42);
    [card addSubview:_busySpinner];

    _busyLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 74, 166, 22)];
    _busyLabel.textAlignment = NSTextAlignmentCenter;
    _busyLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    _busyLabel.text = @"Loading Video...";
    [card addSubview:_busyLabel];

    [_busyOverlay addSubview:card];
    [self.view addSubview:_busyOverlay];
}

- (void)showBusyHUD:(NSString *)text {
    self.busyLabel.text = text ?: @"Loading...";
    UIView *host = self.navigationController.view ?: self.view;
    self.busyOverlay.frame = host.bounds;
    if (self.busyOverlay.superview != host) {
        [host addSubview:self.busyOverlay];
    }
    [host bringSubviewToFront:self.busyOverlay];
    self.busyOverlay.hidden = NO;
    [self.busySpinner startAnimating];
}

- (void)hideBusyHUD {
    [self.busySpinner stopAnimating];
    self.busyOverlay.hidden = YES;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat bottomInset = SMSafeAreaBottom(self.view);
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    self.miniPlayer.frame = CGRectMake(12, H - bottomInset - 72, W - 24, 62);
    self.emptyLabel.center = CGPointMake(W / 2.0, H / 2.0);
}

- (UIView *)buildHeaderView {
    CGFloat W = self.view.bounds.size.width;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 62)];
    CGFloat btnW = (W - 44) / 2.0;

    UIButton *playBtn = [self makePillButton:@"Play" symbol:@"play.fill" frame:CGRectMake(16, 8, btnW, 44) action:@selector(playAllTapped)];
    UIButton *shufBtn = [self makePillButton:@"Shuffle" symbol:@"shuffle" frame:CGRectMake(28 + btnW, 8, btnW, 44) action:@selector(shuffleAllTapped)];
    [header addSubview:playBtn];
    [header addSubview:shufBtn];
    return header;
}

- (UIButton *)makePillButton:(NSString *)title symbol:(NSString *)sym frame:(CGRect)frame action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    b.backgroundColor = SMColorSecondarySystemFill();
    b.tintColor = SMColorSystemPink();
    b.layer.cornerRadius = 12.0;
    b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    SMSetPillButtonContent(b, title, sym, [sym isEqualToString:@"play.fill"] ? @"▶" : @"⇄");
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)reloadLibrary {
    NSArray<SMTrack *> *all = [SMAudioEngine sharedEngine].library;
    if (!self.searchText.length) {
        self.displayedTracks = all;
    } else {
        NSPredicate *p = [NSPredicate predicateWithFormat:@"title CONTAINS[cd] %@ OR artist CONTAINS[cd] %@ OR formatBadge CONTAINS[cd] %@", self.searchText, self.searchText, self.searchText];
        self.displayedTracks = [all filteredArrayUsingPredicate:p];
    }
    self.emptyLabel.hidden = (all.count > 0);
    [self.tableView reloadData];
}

- (void)reloadTableOnly {
    [self.tableView reloadData];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.searchText = searchController.searchBar.text;
    [self reloadLibrary];
}

#pragma mark - TableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.displayedTracks.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"TrackCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"TrackCell"];
    }
    SMTrack *track = self.displayedTracks[indexPath.row];
    BOOL isCurrent = ([SMAudioEngine sharedEngine].currentTrack == track);

    cell.textLabel.text = track.title;
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:isCurrent ? UIFontWeightBold : UIFontWeightSemibold];
    cell.textLabel.textColor = isCurrent ? SMColorSystemPink() : SMColorLabel();

    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@  •  %@", track.artist, track.formatBadge];
    cell.detailTextLabel.textColor = SMColorSecondaryLabel();

    UIGraphicsBeginImageContextWithOptions(CGSizeMake(48, 48), NO, 0);
    UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 48, 48) cornerRadius:8];
    [clip addClip];
    if (track.artwork) {
        [track.artwork drawInRect:CGRectMake(0, 0, 48, 48)];
    } else {
        [(track.primaryColor ?: SMColorSystemPink()) setFill];
        UIRectFill(CGRectMake(0, 0, 48, 48));
    }
    cell.imageView.image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    UIView *acc = [[UIView alloc] initWithFrame:CGRectMake(0, 0, track.isFavorite ? 62 : 36, 36)];
    if (track.isFavorite) {
        if (@available(iOS 13.0, *)) {
            UIImageView *heart = [[UIImageView alloc] initWithFrame:CGRectMake(0, 9, 18, 18)];
            heart.contentMode = UIViewContentModeScaleAspectFit;
            heart.tintColor = SMColorSystemPink();
            heart.image = [UIImage systemImageNamed:@"heart.fill"];
            [acc addSubview:heart];
        } else {
            UILabel *heartLbl = [[UILabel alloc] initWithFrame:CGRectMake(0, 8, 18, 20)];
            heartLbl.text = @"♥";
            heartLbl.textColor = SMColorSystemPink();
            heartLbl.textAlignment = NSTextAlignmentCenter;
            [acc addSubview:heartLbl];
        }
    }

    UIButton *moreBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    moreBtn.frame = CGRectMake(track.isFavorite ? 24 : 0, 0, 36, 36);
    moreBtn.tintColor = SMColorSecondaryLabel();
    moreBtn.tag = indexPath.row;
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIFontWeightSemibold];
        [moreBtn setImage:[UIImage systemImageNamed:@"ellipsis" withConfiguration:cfg] forState:UIControlStateNormal];
    } else {
        [moreBtn setTitle:@"•••" forState:UIControlStateNormal];
    }
    if (@available(iOS 14.0, *)) {
        moreBtn.showsMenuAsPrimaryAction = YES;
        moreBtn.menu = [SMTrackActions actionMenuForTrack:track fromViewController:self sourceView:moreBtn];
    } else {
        [moreBtn addTarget:self action:@selector(rowMoreTapped:) forControlEvents:UIControlEventTouchUpInside];
    }
    [acc addSubview:moreBtn];
    cell.accessoryView = acc;

    return cell;
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point API_AVAILABLE(ios(13.0)) {
    SMTrack *track = self.displayedTracks[indexPath.row];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        if (@available(iOS 14.0, *)) {
            return [SMTrackActions actionMenuForTrack:track fromViewController:self sourceView:cell ?: tableView];
        }
        return nil;
    }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    SMTrack *t = self.displayedTracks[indexPath.row];
    NSInteger idx = [[SMAudioEngine sharedEngine].library indexOfObject:t];
    if (idx != NSNotFound) {
        [[SMAudioEngine sharedEngine] playTrackAtIndex:idx];
    }
}

#pragma mark - Actions

- (void)playAllTapped {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    if (eng.library.count == 0) return;
    eng.shuffleEnabled = NO;
    [eng playTrackAtIndex:0];
}

- (void)shuffleAllTapped {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    if (eng.library.count == 0) return;
    eng.shuffleEnabled = YES;
    [eng playTrackAtIndex:arc4random_uniform((uint32_t)eng.library.count)];
}

- (void)rowMoreTapped:(UIButton *)sender {
    NSInteger row = sender.tag;
    if (row < 0 || row >= (NSInteger)self.displayedTracks.count) return;
    SMTrack *track = self.displayedTracks[row];
    [SMTrackActions presentActionSheetForTrack:track fromViewController:self sourceView:sender];
}

- (void)importMenuFallbackTapped:(UIBarButtonItem *)sender {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Add Music"
                                                                message:nil
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"Import Audio / Folders" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self importTapped];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Extract Audio from Video (Photos)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self extractVideoFromPhotos];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Extract Audio from Video (Files)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self extractVideoFromFiles];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.barButtonItem = sender;
    }
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)importTapped {
    self.pickerMode = SMLibraryPickerModeAudio;
    if (@available(iOS 14.0, *)) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[UTTypeAudio, UTTypeFolder]
            asCopy:NO];
        picker.delegate = self;
        picker.allowsMultipleSelection = YES;
        [self presentViewController:picker animated:YES completion:nil];
    } else {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initWithDocumentTypes:@[SMUTIAudio, SMUTIFolder]
            inMode:UIDocumentPickerModeImport];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)extractVideoFromFiles {
    self.pickerMode = SMLibraryPickerModeVideo;
    if (@available(iOS 14.0, *)) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[UTTypeMovie, UTTypeVideo]
            asCopy:NO];
        picker.delegate = self;
        picker.allowsMultipleSelection = NO;
        [self presentViewController:picker animated:YES completion:nil];
    } else {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initWithDocumentTypes:@[SMUTIMovie, SMUTIVideo]
            inMode:UIDocumentPickerModeImport];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)extractVideoFromPhotos {
    if (@available(iOS 14.0, *)) {
        PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
        cfg.filter = [PHPickerFilter videosFilter];
        cfg.selectionLimit = 1;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:cfg];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    } else {
        UIImagePickerController *picker = [[UIImagePickerController alloc] init];
        picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
        picker.mediaTypes = @[SMUTIMovie];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<NSString *,id> *)info {
    NSURL *mediaURL = info[UIImagePickerControllerMediaURL];
    [self showBusyHUD:@"Loading Video..."];
    [picker dismissViewControllerAnimated:YES completion:^{
        [self hideBusyHUD];
        if (!mediaURL) return;
        NSString *ext = mediaURL.pathExtension.length ? mediaURL.pathExtension : @"mov";
        NSURL *tmpCopy = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                                                [NSString stringWithFormat:@"sm_vid_%@.%@", [NSUUID UUID].UUIDString, ext]]];
        BOOL copied = [[NSFileManager defaultManager] copyItemAtURL:mediaURL toURL:tmpCopy error:nil];
        NSURL *finalURL = copied ? tmpCopy : mediaURL;
        SMVideoImportViewController *vc = [[SMVideoImportViewController alloc] initWithVideoURL:finalURL
                                                                                 suggestedTitle:@"Extracted Audio"
                                                                            deleteVideoOnDealloc:copied
                                                                            stopSecurityOnDealloc:NO];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        nav.modalPresentationStyle = UIModalPresentationPageSheet;
        [self presentViewController:nav animated:YES completion:nil];
    }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14.0)) {
    PHPickerResult *res = results.firstObject;
    if (!res) {
        [picker dismissViewControllerAnimated:YES completion:nil];
        return;
    }

    NSItemProvider *provider = res.itemProvider;
    NSString *typeId = UTTypeMovie.identifier;
    if (![provider hasItemConformingToTypeIdentifier:typeId]) {
        typeId = provider.registeredTypeIdentifiers.firstObject;
    }
    if (!typeId) {
        [picker dismissViewControllerAnimated:YES completion:nil];
        return;
    }

    [self showBusyHUD:@"Loading Video..."];

    NSString *suggested = provider.suggestedName ?: @"Extracted Audio";
    dispatch_group_t grp = dispatch_group_create();
    __block NSURL *copiedURL = nil;

    dispatch_group_enter(grp);
    [picker dismissViewControllerAnimated:YES completion:^{
        dispatch_group_leave(grp);
    }];

    dispatch_group_enter(grp);
    [provider loadFileRepresentationForTypeIdentifier:typeId completionHandler:^(NSURL *url, NSError *error) {
        if (url && !error) {
            NSString *ext = url.pathExtension.length ? url.pathExtension : @"mov";
            NSURL *tmpCopy = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                                                    [NSString stringWithFormat:@"sm_vid_%@.%@", [NSUUID UUID].UUIDString, ext]]];
            NSError *copyErr = nil;
            if ([[NSFileManager defaultManager] copyItemAtURL:url toURL:tmpCopy error:&copyErr]) {
                copiedURL = tmpCopy;
            }
        }
        dispatch_group_leave(grp);
    }];

    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        [self hideBusyHUD];
        if (!copiedURL) return;
        SMVideoImportViewController *vc = [[SMVideoImportViewController alloc] initWithVideoURL:copiedURL
                                                                                 suggestedTitle:suggested
                                                                            deleteVideoOnDealloc:YES
                                                                            stopSecurityOnDealloc:NO];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        nav.modalPresentationStyle = UIModalPresentationPageSheet;
        [self presentViewController:nav animated:YES completion:nil];
    });
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self handlePickedDocumentURLs:urls];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentAtURL:(NSURL *)url {
    if (url) [self handlePickedDocumentURLs:@[url]];
}

- (void)handlePickedDocumentURLs:(NSArray<NSURL *> *)urls {
    if (self.pickerMode == SMLibraryPickerModeVideo) {
        NSURL *url = urls.firstObject;
        if (!url) return;
        [self showBusyHUD:@"Loading Video..."];
        BOOL scoped = [url startAccessingSecurityScopedResource];
        NSString *suggested = [[url lastPathComponent] stringByDeletingPathExtension];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self hideBusyHUD];
            SMVideoImportViewController *vc = [[SMVideoImportViewController alloc] initWithVideoURL:url
                                                                                     suggestedTitle:suggested
                                                                                deleteVideoOnDealloc:NO
                                                                                stopSecurityOnDealloc:scoped];
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
            nav.modalPresentationStyle = UIModalPresentationPageSheet;
            [self presentViewController:nav animated:YES completion:nil];
        });
    } else {
        [[SMAudioEngine sharedEngine] importFileURLs:urls];
    }
}

- (void)presentNowPlaying {
    SMNowPlayingViewController *np = [[SMNowPlayingViewController alloc] init];
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = np.sheetPresentationController;
        sheet.detents = @[[UISheetPresentationControllerDetent largeDetent]];
    }
    [self presentViewController:np animated:YES completion:nil];
}

- (void)eqTapped {
    SMEqualizerViewController *eq = [[SMEqualizerViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:eq];
    if (@available(iOS 15.0, *)) {
        nav.sheetPresentationController.detents = @[[UISheetPresentationControllerDetent largeDetent]];
        nav.sheetPresentationController.prefersGrabberVisible = YES;
    }
    [self presentViewController:nav animated:YES completion:nil];
}

@end
