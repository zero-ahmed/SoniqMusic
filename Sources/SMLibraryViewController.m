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

typedef NS_ENUM(NSInteger, SMLibrarySegment) {
    SMLibrarySegmentSongs = 0,
    SMLibrarySegmentAlbums = 1
};

static UIImage *SMRoundedSquareThumbnail(UIImage *image, UIColor *fallbackColor, CGFloat size, CGFloat radius) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0);
    UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size, size) cornerRadius:radius];
    [clip addClip];
    if (image && image.size.width > 0 && image.size.height > 0) {
        // Aspect-fill center crop so album covers are NEVER stretched
        CGFloat scale = MAX(size / image.size.width, size / image.size.height);
        CGFloat drawW = image.size.width * scale;
        CGFloat drawH = image.size.height * scale;
        CGRect drawRect = CGRectMake((size - drawW) / 2.0, (size - drawH) / 2.0, drawW, drawH);
        [image drawInRect:drawRect];
    } else {
        [(fallbackColor ?: SMColorSystemPink()) setFill];
        UIRectFill(CGRectMake(0, 0, size, size));
    }
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}

@interface SMLibraryViewController () <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating, UIDocumentPickerDelegate, PHPickerViewControllerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) SMMiniPlayerBar *miniPlayer;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UISegmentedControl *segmentControl;
@property (nonatomic, strong) NSArray<SMTrack *> *displayedTracks;
@property (nonatomic, strong) NSArray<NSString *> *displayedAlbums;
@property (nonatomic, copy) NSString *activeAlbumName;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) SMLibraryPickerMode pickerMode;
@property (nonatomic, assign) SMLibrarySegment segment;
@property (nonatomic, strong) UIView *busyOverlay;
@property (nonatomic, strong) UIActivityIndicatorView *busySpinner;
@property (nonatomic, strong) UILabel *busyLabel;
@property (nonatomic, strong) UIView *selectionToolbar;
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedPaths;
@property (nonatomic, assign) BOOL isMultiSelecting;
@end

@implementation SMLibraryViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Library";
    self.view.backgroundColor = SMColorSystemBackground();
    self.selectedPaths = [NSMutableSet set];

    [self configureNavButtons];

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
    _tableView.contentInset = UIEdgeInsetsMake(0, 0, 96, 0);
    _tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, 96, 0);
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleTableLongPress:)];
    lp.minimumPressDuration = 0.45;
    [_tableView addGestureRecognizer:lp];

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

    [self setupSelectionToolbar];
    [self setupBusyOverlay];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadLibrary) name:SMAudioEngineDidUpdateLibraryNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadTableOnly) name:SMAudioEngineDidChangeTrackNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyUIMode) name:SMAudioEngineDidChangeUIModeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleSpeakerBlocked) name:SMAudioEngineDidBlockSpeakerNotification object:nil];

    [self applyUIMode];
    [[SMAudioEngine sharedEngine] scanOfflineLibrary];
}

- (void)configureNavButtons {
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
        UIAction *newAlbumAct = [UIAction actionWithTitle:@"New Album"
                                                    image:[UIImage systemImageNamed:@"rectangle.stack.badge.plus"]
                                               identifier:nil
                                                  handler:^(__kindof UIAction *a) {
            [self promptNewAlbum];
        }];
        UIMenu *importMenu = [UIMenu menuWithTitle:@"" children:@[audioAct, videoPhotosAct, videoFilesAct, newAlbumAct]];
        importBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"] menu:importMenu];
    } else {
        importBtn = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
                                                                  target:self
                                                                  action:@selector(importMenuFallbackTapped:)];
    }

    UIBarButtonItem *moreBtn = nil;
    if (@available(iOS 14.0, *)) {
        moreBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"] menu:[self buildLibraryMoreMenu]];
    } else {
        moreBtn = [[UIBarButtonItem alloc] initWithTitle:@"•••" style:UIBarButtonItemStylePlain target:self action:@selector(libraryMoreFallbackTapped:)];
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
    self.navigationItem.rightBarButtonItems = @[importBtn, moreBtn, eqBtn];

    if (self.activeAlbumName.length) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"‹ Albums"
                                                                                 style:UIBarButtonItemStylePlain
                                                                                target:self
                                                                                action:@selector(exitAlbumTapped)];
        self.title = self.activeAlbumName;
    } else {
        self.navigationItem.leftBarButtonItem = nil;
        self.title = @"Library";
    }
}

- (UIMenu *)buildLibraryMoreMenu API_AVAILABLE(ios(14.0)) {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    UIAction *selectAct = [UIAction actionWithTitle:@"Select Songs..."
                                              image:[UIImage systemImageNamed:@"checkmark.circle"]
                                         identifier:nil
                                            handler:^(__kindof UIAction *a) {
        [self enterMultiSelectWithPath:nil];
    }];
    UIAction *shareAllAct = [UIAction actionWithTitle:@"Share All Songs (AirDrop, Apps...)"
                                                image:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                           identifier:nil
                                              handler:^(__kindof UIAction *a) {
        [SMTrackActions shareTracks:self.displayedTracks fromViewController:self sourceView:self.view];
    }];
    UIAction *speakerAct = [UIAction actionWithTitle:@"Block Internal Speakers"
                                               image:[UIImage systemImageNamed:@"speaker.slash.fill"]
                                          identifier:nil
                                             handler:^(__kindof UIAction *a) {
        eng.blockInternalSpeaker = !eng.blockInternalSpeaker;
        [self configureNavButtons];
    }];
    speakerAct.state = eng.blockInternalSpeaker ? UIMenuElementStateOn : UIMenuElementStateOff;

    UIAction *classicAct = [UIAction actionWithTitle:@"Classic iPhone 4 UI"
                                               image:[UIImage systemImageNamed:@"iphone.homebutton"]
                                          identifier:nil
                                             handler:^(__kindof UIAction *a) {
        eng.classicUIEnabled = !eng.classicUIEnabled;
    }];
    classicAct.state = eng.classicUIEnabled ? UIMenuElementStateOn : UIMenuElementStateOff;

    return [UIMenu menuWithTitle:@"Library Options" children:@[selectAct, shareAllAct, speakerAct, classicAct]];
}

- (void)libraryMoreFallbackTapped:(UIBarButtonItem *)sender {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Library Options" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"Select Songs..." style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self enterMultiSelectWithPath:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Share All Songs (AirDrop, Apps...)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [SMTrackActions shareTracks:self.displayedTracks fromViewController:self sourceView:self.view];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:(eng.blockInternalSpeaker ? @"Allow Internal Speakers" : @"Block Internal Speakers") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        eng.blockInternalSpeaker = !eng.blockInternalSpeaker;
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:(eng.classicUIEnabled ? @"Switch to Modern iOS 18 UI" : @"Switch to Classic iPhone 4 UI") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        eng.classicUIEnabled = !eng.classicUIEnabled;
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) ac.popoverPresentationController.barButtonItem = sender;
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)handleSpeakerBlocked {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Internal Speaker Blocked"
                                                                message:@"Playback paused to avoid blasting audio out loud. Connect headphones/Bluetooth or turn off Speaker Block."
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Allow Speaker" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [SMAudioEngine sharedEngine].blockInternalSpeaker = NO;
        [self configureNavButtons];
        [[SMAudioEngine sharedEngine] play];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    if (self.presentedViewController == nil) {
        [self presentViewController:ac animated:YES completion:nil];
    }
}

- (void)applyUIMode {
    BOOL classic = [SMAudioEngine sharedEngine].classicUIEnabled;
    if (@available(iOS 11.0, *)) {
        self.navigationController.navigationBar.prefersLargeTitles = !classic;
    }
    if (classic) {
        self.view.backgroundColor = [UIColor colorWithRed:0.93 green:0.94 blue:0.96 alpha:1.0];
        self.tableView.backgroundColor = [UIColor colorWithRed:0.93 green:0.94 blue:0.96 alpha:1.0];
        self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
        self.navigationController.navigationBar.barTintColor = [UIColor colorWithRed:0.32 green:0.42 blue:0.56 alpha:1.0];
        self.navigationController.navigationBar.tintColor = [UIColor whiteColor];
    } else {
        self.view.backgroundColor = SMColorSystemBackground();
        self.tableView.backgroundColor = SMColorSystemBackground();
        self.navigationController.navigationBar.barStyle = UIBarStyleDefault;
        self.navigationController.navigationBar.barTintColor = nil;
        self.navigationController.navigationBar.tintColor = SMColorSystemPink();
    }
    [self configureNavButtons];
    [self.tableView reloadData];
}

- (void)setupSelectionToolbar {
    CGFloat W = self.view.bounds.size.width;
    _selectionToolbar = [[UIView alloc] initWithFrame:CGRectMake(12, self.view.bounds.size.height - 84, W - 24, 56)];
    _selectionToolbar.backgroundColor = SMColorSecondarySystemGroupedBackground();
    _selectionToolbar.layer.cornerRadius = 16.0;
    _selectionToolbar.layer.shadowColor = [UIColor blackColor].CGColor;
    _selectionToolbar.layer.shadowOpacity = 0.25f;
    _selectionToolbar.layer.shadowRadius = 10.0;
    _selectionToolbar.hidden = YES;

    NSArray *titles = @[@"All", @"Share", @"Album", @"Delete", @"Done"];
    SEL actions[] = { @selector(selectAllTapped), @selector(shareSelectedTapped), @selector(addSelectedToAlbumTapped), @selector(deleteSelectedTapped), @selector(exitMultiSelect) };
    CGFloat bw = (W - 24) / 5.0;
    for (int i = 0; i < 5; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(i * bw, 0, bw, 56);
        [b setTitle:titles[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        b.tintColor = (i == 3) ? [UIColor systemRedColor] : SMColorSystemPink();
        [b addTarget:self action:actions[i] forControlEvents:UIControlEventTouchUpInside];
        [_selectionToolbar addSubview:b];
    }
    [self.view addSubview:_selectionToolbar];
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
    self.selectionToolbar.frame = CGRectMake(12, H - bottomInset - 72, W - 24, 56);
    CGFloat bw = (W - 24) / 5.0;
    for (NSInteger i = 0; i < (NSInteger)self.selectionToolbar.subviews.count; i++) {
        self.selectionToolbar.subviews[i].frame = CGRectMake(i * bw, 0, bw, 56);
    }
    self.emptyLabel.center = CGPointMake(W / 2.0, H / 2.0);
}

- (UIView *)buildHeaderView {
    CGFloat W = self.view.bounds.size.width;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 102)];

    _segmentControl = [[UISegmentedControl alloc] initWithItems:@[@"Songs", @"Albums"]];
    _segmentControl.frame = CGRectMake(16, 6, W - 32, 32);
    _segmentControl.selectedSegmentIndex = 0;
    _segmentControl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_segmentControl addTarget:self action:@selector(segmentChanged:) forControlEvents:UIControlEventValueChanged];
    [header addSubview:_segmentControl];

    CGFloat btnW = (W - 44) / 2.0;
    UIButton *playBtn = [self makePillButton:@"Play" symbol:@"play.fill" frame:CGRectMake(16, 48, btnW, 44) action:@selector(playAllTapped)];
    UIButton *shufBtn = [self makePillButton:@"Shuffle" symbol:@"shuffle" frame:CGRectMake(28 + btnW, 48, btnW, 44) action:@selector(shuffleAllTapped)];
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

- (void)segmentChanged:(UISegmentedControl *)seg {
    self.segment = (SMLibrarySegment)seg.selectedSegmentIndex;
    self.activeAlbumName = nil;
    [self exitMultiSelect];
    [self configureNavButtons];
    [self reloadLibrary];
}

- (void)exitAlbumTapped {
    self.activeAlbumName = nil;
    [self exitMultiSelect];
    [self configureNavButtons];
    [self reloadLibrary];
}

- (void)promptNewAlbum {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"New Album" message:@"Enter a name for the new album" preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Album Name";
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Create" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *name = ac.textFields.firstObject.text;
        [[SMAudioEngine sharedEngine] createAlbumNamed:name];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)reloadLibrary {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    if (self.segment == SMLibrarySegmentAlbums && !self.activeAlbumName.length) {
        self.displayedAlbums = [eng albumNames];
        self.displayedTracks = @[];
        self.emptyLabel.text = @"No albums yet.\nTap + → New Album, or swipe a song to Add to Album.";
        self.emptyLabel.hidden = (self.displayedAlbums.count > 0);
    } else {
        NSArray<SMTrack *> *source = self.activeAlbumName.length ? [eng tracksInAlbum:self.activeAlbumName] : eng.library;
        if (!self.searchText.length) {
            self.displayedTracks = source;
        } else {
            NSPredicate *p = [NSPredicate predicateWithFormat:@"title CONTAINS[cd] %@ OR artist CONTAINS[cd] %@ OR formatBadge CONTAINS[cd] %@", self.searchText, self.searchText, self.searchText];
            self.displayedTracks = [source filteredArrayUsingPredicate:p];
        }
        self.emptyLabel.text = self.activeAlbumName.length
            ? @"This album is empty.\nSwipe left on any song in Songs to add it here."
            : @"No offline music found yet.\nTap + to import MP3, FLAC, OGG, WAV, M4A, or folders.";
        self.emptyLabel.hidden = (source.count > 0);
    }
    [self.tableView reloadData];
}

- (void)reloadTableOnly {
    [self.tableView reloadData];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.searchText = searchController.searchBar.text;
    [self reloadLibrary];
}

#pragma mark - Multi-Select (Hold to select & delete/share/album)

- (void)handleTableLongPress:(UILongPressGestureRecognizer *)lp {
    if (lp.state != UIGestureRecognizerStateBegan) return;
    if (self.segment == SMLibrarySegmentAlbums && !self.activeAlbumName.length) return;
    CGPoint pt = [lp locationInView:self.tableView];
    NSIndexPath *ip = [self.tableView indexPathForRowAtPoint:pt];
    if (!ip || ip.row >= (NSInteger)self.displayedTracks.count) return;
    SMTrack *t = self.displayedTracks[ip.row];
    [self enterMultiSelectWithPath:t.fileURL.path.stringByStandardizingPath];
}

- (void)enterMultiSelectWithPath:(NSString *)initialPath {
    self.isMultiSelecting = YES;
    [self.selectedPaths removeAllObjects];
    if (initialPath.length) [self.selectedPaths addObject:initialPath];
    self.miniPlayer.hidden = YES;
    self.selectionToolbar.hidden = NO;
    [self.tableView reloadData];
}

- (void)exitMultiSelect {
    self.isMultiSelecting = NO;
    [self.selectedPaths removeAllObjects];
    self.selectionToolbar.hidden = YES;
    self.miniPlayer.hidden = NO;
    [self.tableView reloadData];
}

- (NSArray<SMTrack *> *)selectedTrackObjects {
    NSMutableArray *res = [NSMutableArray array];
    for (SMTrack *t in self.displayedTracks) {
        if ([self.selectedPaths containsObject:t.fileURL.path.stringByStandardizingPath]) {
            [res addObject:t];
        }
    }
    return res;
}

- (void)selectAllTapped {
    if (self.selectedPaths.count == self.displayedTracks.count) {
        [self.selectedPaths removeAllObjects];
    } else {
        for (SMTrack *t in self.displayedTracks) {
            if (t.fileURL.path.length) [self.selectedPaths addObject:t.fileURL.path.stringByStandardizingPath];
        }
    }
    [self.tableView reloadData];
}

- (void)shareSelectedTapped {
    [SMTrackActions shareTracks:[self selectedTrackObjects] fromViewController:self sourceView:self.selectionToolbar];
}

- (void)addSelectedToAlbumTapped {
    [SMTrackActions promptAddTracks:[self selectedTrackObjects] toAlbumFromViewController:self sourceView:self.selectionToolbar];
}

- (void)deleteSelectedTapped {
    NSArray<SMTrack *> *sel = [self selectedTrackObjects];
    if (!sel.count) return;
    [SMTrackActions promptDeleteTracks:sel fromViewController:self completion:^(BOOL deleted) {
        if (deleted) [self exitMultiSelect];
    }];
}

#pragma mark - TableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.segment == SMLibrarySegmentAlbums && !self.activeAlbumName.length) {
        return self.displayedAlbums.count;
    }
    return self.displayedTracks.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.segment == SMLibrarySegmentAlbums && !self.activeAlbumName.length) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"AlbumCell"];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"AlbumCell"];
        }
        NSString *name = self.displayedAlbums[indexPath.row];
        NSArray<SMTrack *> *tracks = [[SMAudioEngine sharedEngine] tracksInAlbum:name];
        cell.textLabel.text = name;
        cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        cell.detailTextLabel.text = (tracks.count == 1) ? @"1 song" : [NSString stringWithFormat:@"%lu songs", (unsigned long)tracks.count];
        cell.detailTextLabel.textColor = SMColorSecondaryLabel();
        cell.imageView.image = SMRoundedSquareThumbnail([[SMAudioEngine sharedEngine] coverImageForAlbum:name], SMColorSystemPink(), 48.0, 8.0);
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"TrackCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"TrackCell"];
    }
    SMTrack *track = self.displayedTracks[indexPath.row];
    BOOL isCurrent = ([SMAudioEngine sharedEngine].currentTrack == track);
    NSString *stdPath = track.fileURL.path.stringByStandardizingPath;
    BOOL isSelected = (self.isMultiSelecting && [self.selectedPaths containsObject:stdPath]);

    cell.textLabel.text = track.title;
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:isCurrent ? UIFontWeightBold : UIFontWeightSemibold];
    cell.textLabel.textColor = isCurrent ? SMColorSystemPink() : SMColorLabel();

    NSString *playsStr = (track.listenCount == 1) ? @"1 play" : [NSString stringWithFormat:@"%ld plays", (long)track.listenCount];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@  •  %@  •  %@", track.artist, track.formatBadge, playsStr];
    cell.detailTextLabel.textColor = SMColorSecondaryLabel();

    cell.imageView.image = SMRoundedSquareThumbnail(track.artwork, track.primaryColor, 48.0, 8.0);

    if (self.isMultiSelecting) {
        cell.accessoryView = nil;
        cell.accessoryType = isSelected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        cell.tintColor = SMColorSystemPink();
        return cell;
    }

    cell.accessoryType = UITableViewCellAccessoryNone;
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

// Classic iOS 3-option swipe-left (like Sileo): Share, Add to Album, Delete
- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath API_AVAILABLE(ios(11.0)) {
    if (self.segment == SMLibrarySegmentAlbums && !self.activeAlbumName.length) {
        NSString *name = self.displayedAlbums[indexPath.row];
        UIContextualAction *delAlbum = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete" handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
            [[SMAudioEngine sharedEngine] deleteAlbumNamed:name];
            completionHandler(YES);
        }];
        return [UISwipeActionsConfiguration configurationWithActions:@[delAlbum]];
    }

    SMTrack *track = self.displayedTracks[indexPath.row];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];

    UIContextualAction *deleteAct = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete" handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [SMTrackActions promptDeleteTracks:@[track] fromViewController:self completion:^(BOOL deleted) {
            completionHandler(deleted);
        }];
    }];
    UIContextualAction *albumAct = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Album" handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [SMTrackActions promptAddTracks:@[track] toAlbumFromViewController:self sourceView:cell ?: tableView];
        completionHandler(YES);
    }];
    albumAct.backgroundColor = [UIColor colorWithRed:0.35 green:0.34 blue:0.84 alpha:1.0];

    UIContextualAction *shareAct = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Share" handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [SMTrackActions shareTrack:track fromViewController:self sourceView:cell ?: tableView];
        completionHandler(YES);
    }];
    shareAct.backgroundColor = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0];

    UISwipeActionsConfiguration *cfg = [UISwipeActionsConfiguration configurationWithActions:@[deleteAct, albumAct, shareAct]];
    cfg.performsFirstActionWithFullSwipe = NO;
    return cfg;
}

- (NSArray<UITableViewRowAction *> *)tableView:(UITableView *)tableView editActionsForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.segment == SMLibrarySegmentAlbums && !self.activeAlbumName.length) {
        NSString *name = self.displayedAlbums[indexPath.row];
        UITableViewRowAction *del = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive title:@"Delete" handler:^(UITableViewRowAction *action, NSIndexPath *ip) {
            [[SMAudioEngine sharedEngine] deleteAlbumNamed:name];
        }];
        return @[del];
    }

    SMTrack *track = self.displayedTracks[indexPath.row];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    UITableViewRowAction *del = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive title:@"Delete" handler:^(UITableViewRowAction *action, NSIndexPath *ip) {
        [SMTrackActions promptDeleteTracks:@[track] fromViewController:self completion:nil];
    }];
    UITableViewRowAction *album = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:@"Album" handler:^(UITableViewRowAction *action, NSIndexPath *ip) {
        [SMTrackActions promptAddTracks:@[track] toAlbumFromViewController:self sourceView:cell ?: tableView];
    }];
    album.backgroundColor = [UIColor colorWithRed:0.35 green:0.34 blue:0.84 alpha:1.0];
    UITableViewRowAction *share = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:@"Share" handler:^(UITableViewRowAction *action, NSIndexPath *ip) {
        [SMTrackActions shareTrack:track fromViewController:self sourceView:cell ?: tableView];
    }];
    share.backgroundColor = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0];
    return @[del, album, share];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.segment == SMLibrarySegmentAlbums && !self.activeAlbumName.length) {
        self.activeAlbumName = self.displayedAlbums[indexPath.row];
        [self configureNavButtons];
        [self reloadLibrary];
        return;
    }

    SMTrack *t = self.displayedTracks[indexPath.row];
    if (self.isMultiSelecting) {
        NSString *std = t.fileURL.path.stringByStandardizingPath;
        if ([self.selectedPaths containsObject:std]) {
            [self.selectedPaths removeObject:std];
        } else {
            [self.selectedPaths addObject:std];
        }
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        return;
    }

    NSInteger idx = [[SMAudioEngine sharedEngine].library indexOfObject:t];
    if (idx != NSNotFound) {
        [[SMAudioEngine sharedEngine] playTrackAtIndex:idx];
    }
}

#pragma mark - Actions

- (void)playAllTapped {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    if (self.displayedTracks.count == 0) return;
    eng.shuffleEnabled = NO;
    NSInteger idx = [eng.library indexOfObject:self.displayedTracks.firstObject];
    if (idx != NSNotFound) [eng playTrackAtIndex:idx];
}

- (void)shuffleAllTapped {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    if (self.displayedTracks.count == 0) return;
    eng.shuffleEnabled = YES;
    SMTrack *pick = self.displayedTracks[arc4random_uniform((uint32_t)self.displayedTracks.count)];
    NSInteger idx = [eng.library indexOfObject:pick];
    if (idx != NSNotFound) [eng playTrackAtIndex:idx];
}

- (void)rowMoreTapped:(UIButton *)sender {
    NSInteger row = sender.tag;
    if (row < 0 || row >= (NSInteger)self.displayedTracks.count) return;
    SMTrack *track = self.displayedTracks[row];
    [SMTrackActions presentActionSheetForTrack:track fromViewController:self sourceView:sender];
}

- (void)importMenuFallbackTapped:(UIBarButtonItem *)sender {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Add Music" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"Import Audio / Folders" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self importTapped];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Extract Audio from Video (Photos)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self extractVideoFromPhotos];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Extract Audio from Video (Files)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self extractVideoFromFiles];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"New Album" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self promptNewAlbum];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) ac.popoverPresentationController.barButtonItem = sender;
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
    np.modalPresentationStyle = UIModalPresentationFullScreen;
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
