#import "SMClassicLibraryViewController.h"
#import "SMClassicNowPlayingViewController.h"
#import "SMAudioEngine.h"
#import "SMEqualizerViewController.h"
#import "SMTrackActions.h"
#import "SMVideoImportViewController.h"
#import "SMCompat.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <PhotosUI/PhotosUI.h>

static UIImage *SMClassicSquareThumb(UIImage *img, UIColor *fallback, CGFloat size) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), YES, 0);
    if (img && img.size.width > 0 && img.size.height > 0) {
        CGFloat scale = MAX(size / img.size.width, size / img.size.height);
        CGFloat w = img.size.width * scale;
        CGFloat h = img.size.height * scale;
        [img drawInRect:CGRectMake((size - w) / 2.0, (size - h) / 2.0, w, h)];
    } else {
        [(fallback ?: [UIColor colorWithRed:0.25 green:0.35 blue:0.50 alpha:1.0]) setFill];
        UIRectFill(CGRectMake(0, 0, size, size));
    }
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}

static void SMStyleClassicNavBar(UINavigationBar *bar) {
    if (@available(iOS 11.0, *)) bar.prefersLargeTitles = NO;
    bar.barStyle = UIBarStyleBlack;
    bar.barTintColor = [UIColor colorWithRed:0.18 green:0.30 blue:0.46 alpha:1.0];
    bar.tintColor = [UIColor whiteColor];
    bar.translucent = NO;
    bar.titleTextAttributes = @{
        NSForegroundColorAttributeName: [UIColor whiteColor],
        NSFontAttributeName: [UIFont boldSystemFontOfSize:18]
    };
}

#pragma mark - Classic Songs View Controller

@interface SMClassicSongsVC : UITableViewController
@property (nonatomic, copy) NSString *albumFilter;
@property (nonatomic, strong) NSArray<SMTrack *> *tracks;
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedPaths;
@property (nonatomic, assign) BOOL selecting;
@end

@implementation SMClassicSongsVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.selectedPaths = [NSMutableSet set];
    self.title = self.albumFilter.length ? self.albumFilter : @"Songs";
    SMStyleClassicNavBar(self.navigationController.navigationBar);

    self.tableView.backgroundColor = [UIColor whiteColor];
    self.tableView.separatorColor = [UIColor colorWithWhite:0.86 alpha:1.0];
    self.tableView.rowHeight = 56.0;

    [self updateNavItems];

    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLongPress:)];
    lp.minimumPressDuration = 0.45;
    [self.tableView addGestureRecognizer:lp];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload) name:SMAudioEngineDidUpdateLibraryNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload) name:SMAudioEngineDidChangeTrackNotification object:nil];
    [self reload];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)updateNavItems {
    if (self.selecting) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Cancel" style:UIBarButtonItemStylePlain target:self action:@selector(exitSelect)];
        UIBarButtonItem *del = [[UIBarButtonItem alloc] initWithTitle:@"Delete" style:UIBarButtonItemStylePlain target:self action:@selector(deleteSelected)];
        UIBarButtonItem *shr = [[UIBarButtonItem alloc] initWithTitle:@"Share" style:UIBarButtonItemStylePlain target:self action:@selector(shareSelected)];
        UIBarButtonItem *alb = [[UIBarButtonItem alloc] initWithTitle:@"Album" style:UIBarButtonItemStylePlain target:self action:@selector(albumSelected)];
        self.navigationItem.rightBarButtonItems = @[del, shr, alb];
    } else {
        if (!self.albumFilter.length) {
            self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"iOS 18" style:UIBarButtonItemStylePlain target:self action:@selector(switchModern)];
        } else {
            self.navigationItem.leftBarButtonItem = nil;
        }
        self.navigationItem.rightBarButtonItems = @[[[UIBarButtonItem alloc] initWithTitle:@"Now Playing ›" style:UIBarButtonItemStylePlain target:self action:@selector(openNowPlaying)]];
    }
}

- (void)switchModern {
    [SMAudioEngine sharedEngine].classicUIEnabled = NO;
}

- (void)openNowPlaying {
    SMClassicTabBarController *tab = (SMClassicTabBarController *)self.tabBarController;
    if ([tab respondsToSelector:@selector(presentClassicNowPlaying)]) {
        [tab presentClassicNowPlaying];
    }
}

- (void)reload {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    self.tracks = self.albumFilter.length ? [eng tracksInAlbum:self.albumFilter] : eng.library;
    [self.tableView reloadData];
}

- (void)onLongPress:(UILongPressGestureRecognizer *)lp {
    if (lp.state != UIGestureRecognizerStateBegan) return;
    NSIndexPath *ip = [self.tableView indexPathForRowAtPoint:[lp locationInView:self.tableView]];
    if (!ip || ip.row >= (NSInteger)self.tracks.count) return;
    self.selecting = YES;
    [self.selectedPaths removeAllObjects];
    [self.selectedPaths addObject:self.tracks[ip.row].fileURL.path.stringByStandardizingPath];
    [self updateNavItems];
    [self.tableView reloadData];
}

- (void)exitSelect {
    self.selecting = NO;
    [self.selectedPaths removeAllObjects];
    [self updateNavItems];
    [self.tableView reloadData];
}

- (NSArray<SMTrack *> *)chosenTracks {
    NSMutableArray *arr = [NSMutableArray array];
    for (SMTrack *t in self.tracks) {
        if ([self.selectedPaths containsObject:t.fileURL.path.stringByStandardizingPath]) {
            [arr addObject:t];
        }
    }
    return arr;
}

- (void)shareSelected {
    [SMTrackActions shareTracks:[self chosenTracks] fromViewController:self sourceView:self.view];
}

- (void)albumSelected {
    [SMTrackActions promptAddTracks:[self chosenTracks] toAlbumFromViewController:self sourceView:self.view];
}

- (void)deleteSelected {
    NSArray *sel = [self chosenTracks];
    if (!sel.count) return;
    [SMTrackActions promptDeleteTracks:sel fromViewController:self completion:^(BOOL deleted) {
        if (deleted) [self exitSelect];
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.tracks.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ClassicSong"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ClassicSong"];
    }
    SMTrack *t = self.tracks[indexPath.row];
    BOOL isCur = ([SMAudioEngine sharedEngine].currentTrack == t);
    NSString *std = t.fileURL.path.stringByStandardizingPath;
    cell.textLabel.text = t.title;
    cell.textLabel.font = [UIFont boldSystemFontOfSize:16];
    cell.textLabel.textColor = isCur ? [UIColor colorWithRed:0.12 green:0.38 blue:0.78 alpha:1.0] : [UIColor blackColor];
    NSString *plays = (t.listenCount == 1) ? @"1 play" : [NSString stringWithFormat:@"%ld plays", (long)t.listenCount];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ — %@ (%@)", t.artist, t.formatBadge, plays];
    cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.42 alpha:1.0];
    cell.imageView.image = SMClassicSquareThumb(t.artwork, t.primaryColor, 44.0);
    if (self.selecting) {
        cell.accessoryType = [self.selectedPaths containsObject:std] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    } else {
        cell.accessoryType = isCur ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    SMTrack *t = self.tracks[indexPath.row];
    if (self.selecting) {
        NSString *std = t.fileURL.path.stringByStandardizingPath;
        if ([self.selectedPaths containsObject:std]) [self.selectedPaths removeObject:std];
        else [self.selectedPaths addObject:std];
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        return;
    }
    NSInteger idx = [[SMAudioEngine sharedEngine].library indexOfObject:t];
    if (idx != NSNotFound) {
        [[SMAudioEngine sharedEngine] playTrackAtIndex:idx];
        [self openNowPlaying];
    }
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath API_AVAILABLE(ios(11.0)) {
    SMTrack *t = self.tracks[indexPath.row];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        [SMTrackActions promptDeleteTracks:@[t] fromViewController:self completion:done];
    }];
    UIContextualAction *alb = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Album" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        [SMTrackActions promptAddTracks:@[t] toAlbumFromViewController:self sourceView:cell ?: tableView];
        done(YES);
    }];
    alb.backgroundColor = [UIColor colorWithRed:0.30 green:0.34 blue:0.65 alpha:1.0];
    UIContextualAction *shr = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Share" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        [SMTrackActions shareTrack:t fromViewController:self sourceView:cell ?: tableView];
        done(YES);
    }];
    shr.backgroundColor = [UIColor colorWithRed:0.12 green:0.44 blue:0.86 alpha:1.0];
    UISwipeActionsConfiguration *cfg = [UISwipeActionsConfiguration configurationWithActions:@[del, alb, shr]];
    cfg.performsFirstActionWithFullSwipe = NO;
    return cfg;
}

@end

#pragma mark - Classic Albums View Controller

@interface SMClassicAlbumsVC : UITableViewController
@property (nonatomic, strong) NSArray<NSString *> *albums;
@end

@implementation SMClassicAlbumsVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Albums";
    SMStyleClassicNavBar(self.navigationController.navigationBar);
    self.tableView.backgroundColor = [UIColor whiteColor];
    self.tableView.rowHeight = 60.0;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(newAlbum)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Now Playing ›" style:UIBarButtonItemStylePlain target:self action:@selector(openNowPlaying)];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload) name:SMAudioEngineDidUpdateLibraryNotification object:nil];
    [self reload];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)reload {
    self.albums = [[SMAudioEngine sharedEngine] albumNames];
    [self.tableView reloadData];
}

- (void)newAlbum {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"New Album" message:@"Enter album name" preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"Album Name"; }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Create" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [[SMAudioEngine sharedEngine] createAlbumNamed:ac.textFields.firstObject.text];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)openNowPlaying {
    SMClassicTabBarController *tab = (SMClassicTabBarController *)self.tabBarController;
    if ([tab respondsToSelector:@selector(presentClassicNowPlaying)]) [tab presentClassicNowPlaying];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.albums.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ClassicAlbum"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ClassicAlbum"];
    NSString *name = self.albums[indexPath.row];
    NSArray *tracks = [[SMAudioEngine sharedEngine] tracksInAlbum:name];
    cell.textLabel.text = name;
    cell.textLabel.font = [UIFont boldSystemFontOfSize:17];
    cell.detailTextLabel.text = (tracks.count == 1) ? @"1 song" : [NSString stringWithFormat:@"%lu songs", (unsigned long)tracks.count];
    cell.imageView.image = SMClassicSquareThumb([[SMAudioEngine sharedEngine] coverImageForAlbum:name], nil, 48.0);
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    SMClassicSongsVC *vc = [[SMClassicSongsVC alloc] initWithStyle:UITableViewStylePlain];
    vc.albumFilter = self.albums[indexPath.row];
    [self.navigationController pushViewController:vc animated:YES];
}

@end

#pragma mark - Classic More / Settings View Controller (Grouped iOS 5 style)

@interface SMClassicMoreVC : UITableViewController <UIDocumentPickerDelegate>
@end

@implementation SMClassicMoreVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"More";
    SMStyleClassicNavBar(self.navigationController.navigationBar);
    self.tableView.backgroundColor = [UIColor colorWithRed:0.84 green:0.86 blue:0.90 alpha:1.0];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 5 : 1; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    cell.textLabel.font = [UIFont boldSystemFontOfSize:15];
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"3D Cover Flow";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Equalizer & Bass Boost";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"Import Audio / Folders";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 3) {
            cell.textLabel.text = @"Share All Songs";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            cell.textLabel.text = eng.blockInternalSpeaker ? @"Block Internal Speakers: ON" : @"Block Internal Speakers: OFF";
            cell.accessoryType = eng.blockInternalSpeaker ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        }
    } else {
        cell.textLabel.text = @"Switch to Modern iOS 18 UI";
        cell.textLabel.textAlignment = NSTextAlignmentCenter;
        cell.textLabel.textColor = [UIColor colorWithRed:0.12 green:0.38 blue:0.78 alpha:1.0];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    if (indexPath.section == 1) {
        eng.classicUIEnabled = NO;
        return;
    }
    if (indexPath.row == 0) {
        SMClassicTabBarController *tab = (SMClassicTabBarController *)self.tabBarController;
        [tab presentClassicNowPlaying];
    } else if (indexPath.row == 1) {
        SMEqualizerViewController *eq = [[SMEqualizerViewController alloc] init];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:eq];
        [self presentViewController:nav animated:YES completion:nil];
    } else if (indexPath.row == 2) {
        if (@available(iOS 14.0, *)) {
            UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeAudio, UTTypeFolder] asCopy:NO];
            p.delegate = self;
            p.allowsMultipleSelection = YES;
            [self presentViewController:p animated:YES completion:nil];
        }
    } else if (indexPath.row == 3) {
        [SMTrackActions shareTracks:eng.library fromViewController:self sourceView:self.view];
    } else {
        eng.blockInternalSpeaker = !eng.blockInternalSpeaker;
        [tableView reloadData];
    }
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [[SMAudioEngine sharedEngine] importFileURLs:urls];
}

@end

#pragma mark - Classic iOS 5 Tab Bar Controller

@implementation SMClassicTabBarController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tabBar.barStyle = UIBarStyleBlack;
    self.tabBar.barTintColor = [UIColor colorWithWhite:0.08 alpha:1.0];
    self.tabBar.tintColor = [UIColor colorWithRed:0.32 green:0.70 blue:1.0 alpha:1.0];
    self.tabBar.translucent = NO;

    SMClassicSongsVC *songs = [[SMClassicSongsVC alloc] initWithStyle:UITableViewStylePlain];
    UINavigationController *songsNav = [[UINavigationController alloc] initWithRootViewController:songs];
    songsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Songs" image:nil tag:0];

    SMClassicAlbumsVC *albums = [[SMClassicAlbumsVC alloc] initWithStyle:UITableViewStylePlain];
    UINavigationController *albumsNav = [[UINavigationController alloc] initWithRootViewController:albums];
    albumsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Albums" image:nil tag:1];

    SMClassicMoreVC *more = [[SMClassicMoreVC alloc] initWithStyle:UITableViewStyleGrouped];
    UINavigationController *moreNav = [[UINavigationController alloc] initWithRootViewController:more];
    moreNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"More" image:nil tag:2];

    self.viewControllers = @[songsNav, albumsNav, moreNav];
    [[SMAudioEngine sharedEngine] scanOfflineLibrary];
}

- (void)presentClassicNowPlaying {
    SMClassicNowPlayingViewController *np = [[SMClassicNowPlayingViewController alloc] init];
    np.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:np animated:YES completion:nil];
}

@end
