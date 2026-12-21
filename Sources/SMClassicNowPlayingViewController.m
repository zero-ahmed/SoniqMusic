#import "SMClassicNowPlayingViewController.h"
#import "SMAudioEngine.h"
#import "SMMetallicVolumeSlider.h"
#import "SMCoverFlowView.h"
#import "SMEqualizerViewController.h"
#import "SMTrackActions.h"
#import <AVKit/AVKit.h>

typedef NS_ENUM(NSInteger, SMClassicArtStyle) {
    SMClassicArtStyleSquare = 0,
    SMClassicArtStyleVinyl = 1,
    SMClassicArtStyleRound = 2,
    SMClassicArtStyleNone = 3
};

static NSString *const kSMClassicArtStyleKey = @"SoniqMusicClassicArtStyle";

static UIColor *SMClassicBrushedMetalColor(CGFloat baseWhite) {
    CGSize sz = CGSizeMake(128, 64);
    UIGraphicsBeginImageContextWithOptions(sz, YES, 1.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:baseWhite alpha:1.0].CGColor);
    CGContextFillRect(ctx, CGRectMake(0, 0, sz.width, sz.height));
    for (int y = 0; y < (int)sz.height; y++) {
        CGFloat jitter = ((y * 41) % 13 - 6) * 0.009;
        CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:(jitter > 0 ? 1.0 : 0.0) alpha:(0.03 + fabs(jitter))].CGColor);
        CGContextFillRect(ctx, CGRectMake(0, y, sz.width, 1));
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img ? [UIColor colorWithPatternImage:img] : [UIColor colorWithWhite:baseWhite alpha:1.0];
}

static UIImage *SMClassicGlossyThumbImage(void) {
    CGSize sz = CGSizeMake(18, 22);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    UIBezierPath *bar = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 1, 12, 20) cornerRadius:3];
    CGContextSaveGState(ctx);
    [bar addClip];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat colors[] = { 0.98, 0.99, 1.0, 1.0, 0.62, 0.65, 0.70, 1.0, 0.88, 0.90, 0.93, 1.0 };
    CGFloat locs[] = { 0.0, 0.52, 1.0 };
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, colors, locs, 3);
    CGColorSpaceRelease(cs);
    CGContextDrawLinearGradient(ctx, g, CGPointMake(0, 0), CGPointMake(0, 22), 0);
    CGGradientRelease(g);
    CGContextRestoreGState(ctx);
    [[UIColor colorWithWhite:0.15 alpha:0.9] setStroke];
    bar.lineWidth = 1.0;
    [bar stroke];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

@interface SMClassicNowPlayingViewController ()
@property (nonatomic, strong) UIView *topNavBar;
@property (nonatomic, strong) UIButton *backBtn;
@property (nonatomic, strong) UILabel *navArtistLabel;
@property (nonatomic, strong) UILabel *navTitleLabel;
@property (nonatomic, strong) UILabel *navAlbumLabel;
@property (nonatomic, strong) UIButton *optionsBtn;

@property (nonatomic, strong) UIView *scrubBar;
@property (nonatomic, strong) UILabel *elapsedLabel;
@property (nonatomic, strong) UILabel *remainingLabel;
@property (nonatomic, strong) UISlider *scrubber;
@property (nonatomic, strong) UIButton *repeatBtn;
@property (nonatomic, strong) UILabel *counterPlaysLabel;
@property (nonatomic, strong) UIButton *shuffleBtn;
@property (nonatomic, assign) BOOL isScrubbing;

@property (nonatomic, strong) UIView *artContainer;
@property (nonatomic, strong) UIImageView *artView;
@property (nonatomic, strong) UIView *vinylHole;
@property (nonatomic, strong) UIImageView *reflectionView;
@property (nonatomic, strong) CAGradientLayer *reflectionMask;
@property (nonatomic, assign) SMClassicArtStyle artStyle;

@property (nonatomic, strong) UIView *bottomConsole;
@property (nonatomic, strong) UIButton *prevBtn;
@property (nonatomic, strong) UIButton *playPauseBtn;
@property (nonatomic, strong) UIButton *nextBtn;
@property (nonatomic, strong) SMMetallicVolumeSlider *volumeSlider;
@property (nonatomic, strong) UILabel *routeLabel;
@property (nonatomic, strong) UIView *routeHost;

@property (nonatomic, strong) SMCoverFlowView *coverFlowView;
@property (nonatomic, strong) NSTimer *uiTimer;
@end

@implementation SMClassicNowPlayingViewController

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskPortrait | UIInterfaceOrientationMaskLandscape;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    self.artStyle = (SMClassicArtStyle)[[NSUserDefaults standardUserDefaults] integerForKey:kSMClassicArtStyleKey];

    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    CGFloat safeTop = 20.0;
    CGFloat safeBottom = 0.0;
    if (@available(iOS 11.0, *)) {
        safeTop = self.view.safeAreaInsets.top;
        safeBottom = self.view.safeAreaInsets.bottom;
    }
    CGFloat topY = MAX(20.0, safeTop);

    // 1. Classic iOS 5 glossy black top navigation bar
    _topNavBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, topY + 46)];
    _topNavBar.backgroundColor = SMClassicBrushedMetalColor(0.14);
    CAGradientLayer *navGloss = [CAGradientLayer layer];
    navGloss.frame = _topNavBar.bounds;
    navGloss.colors = @[
        (id)[UIColor colorWithWhite:0.38 alpha:0.65].CGColor,
        (id)[UIColor colorWithWhite:0.16 alpha:0.55].CGColor,
        (id)[UIColor colorWithWhite:0.03 alpha:0.88].CGColor
    ];
    navGloss.locations = @[@0.0, @0.49, @0.50];
    [_topNavBar.layer addSublayer:navGloss];
    UIView *navLine = [[UIView alloc] initWithFrame:CGRectMake(0, _topNavBar.bounds.size.height - 1, W, 1)];
    navLine.backgroundColor = [UIColor blackColor];
    [_topNavBar addSubview:navLine];
    [self.view addSubview:_topNavBar];

    _backBtn = [self makeGlossyBarButton:@"‹ List" frame:CGRectMake(8, topY + 8, 56, 30) action:@selector(backTapped)];
    [_topNavBar addSubview:_backBtn];

    _optionsBtn = [self makeGlossyBarButton:@"≡" frame:CGRectMake(W - 46, topY + 8, 38, 30) action:@selector(optionsTapped:)];
    _optionsBtn.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    [_topNavBar addSubview:_optionsBtn];

    _navArtistLabel = [[UILabel alloc] initWithFrame:CGRectMake(70, topY + 3, W - 140, 14)];
    _navArtistLabel.textAlignment = NSTextAlignmentCenter;
    _navArtistLabel.font = [UIFont boldSystemFontOfSize:11];
    _navArtistLabel.textColor = [UIColor colorWithWhite:0.78 alpha:1.0];
    _navArtistLabel.shadowColor = [UIColor blackColor];
    _navArtistLabel.shadowOffset = CGSizeMake(0, -1);
    [_topNavBar addSubview:_navArtistLabel];

    _navTitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(70, topY + 16, W - 140, 17)];
    _navTitleLabel.textAlignment = NSTextAlignmentCenter;
    _navTitleLabel.font = [UIFont boldSystemFontOfSize:14];
    _navTitleLabel.textColor = [UIColor whiteColor];
    _navTitleLabel.shadowColor = [UIColor blackColor];
    _navTitleLabel.shadowOffset = CGSizeMake(0, -1);
    [_topNavBar addSubview:_navTitleLabel];

    _navAlbumLabel = [[UILabel alloc] initWithFrame:CGRectMake(70, topY + 32, W - 140, 12)];
    _navAlbumLabel.textAlignment = NSTextAlignmentCenter;
    _navAlbumLabel.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightMedium];
    _navAlbumLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    [_topNavBar addSubview:_navAlbumLabel];

    // 2. Classic translucent dark scrubber ribbon directly under nav bar
    CGFloat scrubBarY = CGRectGetMaxY(_topNavBar.frame);
    _scrubBar = [[UIView alloc] initWithFrame:CGRectMake(0, scrubBarY, W, 62)];
    _scrubBar.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.90];
    UIView *scrubBottom = [[UIView alloc] initWithFrame:CGRectMake(0, 61, W, 1)];
    scrubBottom.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
    [_scrubBar addSubview:scrubBottom];
    [self.view addSubview:_scrubBar];

    _elapsedLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 10, 46, 18)];
    _elapsedLabel.font = [UIFont boldSystemFontOfSize:12];
    _elapsedLabel.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    _elapsedLabel.shadowColor = [UIColor blackColor];
    _elapsedLabel.shadowOffset = CGSizeMake(0, -1);
    [_scrubBar addSubview:_elapsedLabel];

    _remainingLabel = [[UILabel alloc] initWithFrame:CGRectMake(W - 56, 10, 46, 18)];
    _remainingLabel.textAlignment = NSTextAlignmentRight;
    _remainingLabel.font = [UIFont boldSystemFontOfSize:12];
    _remainingLabel.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    _remainingLabel.shadowColor = [UIColor blackColor];
    _remainingLabel.shadowOffset = CGSizeMake(0, -1);
    [_scrubBar addSubview:_remainingLabel];

    _scrubber = [[UISlider alloc] initWithFrame:CGRectMake(60, 4, W - 120, 28)];
    _scrubber.minimumTrackTintColor = [UIColor colorWithRed:0.22 green:0.56 blue:0.98 alpha:1.0];
    _scrubber.maximumTrackTintColor = [UIColor colorWithWhite:0.28 alpha:1.0];
    [_scrubber setThumbImage:SMClassicGlossyThumbImage() forState:UIControlStateNormal];
    [_scrubber addTarget:self action:@selector(scrubBegin) forControlEvents:UIControlEventTouchDown];
    [_scrubber addTarget:self action:@selector(scrubChanged) forControlEvents:UIControlEventValueChanged];
    [_scrubber addTarget:self action:@selector(scrubEnd) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    UITapGestureRecognizer *scrubTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(scrubberTapped:)];
    [_scrubber addGestureRecognizer:scrubTap];
    [_scrubBar addSubview:_scrubber];

    _repeatBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _repeatBtn.frame = CGRectMake(14, 34, 62, 22);
    _repeatBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [_repeatBtn setTitle:@"Repeat" forState:UIControlStateNormal];
    [_repeatBtn addTarget:self action:@selector(repeatTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scrubBar addSubview:_repeatBtn];

    _counterPlaysLabel = [[UILabel alloc] initWithFrame:CGRectMake(80, 34, W - 160, 22)];
    _counterPlaysLabel.textAlignment = NSTextAlignmentCenter;
    _counterPlaysLabel.font = [UIFont boldSystemFontOfSize:11.5];
    _counterPlaysLabel.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    [_scrubBar addSubview:_counterPlaysLabel];

    _shuffleBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _shuffleBtn.frame = CGRectMake(W - 76, 34, 62, 22);
    _shuffleBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [_shuffleBtn setTitle:@"Shuffle" forState:UIControlStateNormal];
    [_shuffleBtn addTarget:self action:@selector(shuffleTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scrubBar addSubview:_shuffleBtn];

    // 3. Bottom brushed-metal iOS 5 transport & tilt-reactive volume console
    CGFloat consoleH = 148.0 + safeBottom;
    _bottomConsole = [[UIView alloc] initWithFrame:CGRectMake(0, H - consoleH, W, consoleH)];
    _bottomConsole.backgroundColor = SMClassicBrushedMetalColor(0.18);
    CAGradientLayer *conGloss = [CAGradientLayer layer];
    conGloss.frame = _bottomConsole.bounds;
    conGloss.colors = @[
        (id)[UIColor colorWithWhite:0.34 alpha:0.55].CGColor,
        (id)[UIColor colorWithWhite:0.12 alpha:0.72].CGColor,
        (id)[UIColor colorWithWhite:0.03 alpha:0.94].CGColor
    ];
    conGloss.locations = @[@0.0, @0.38, @1.0];
    [_bottomConsole.layer addSublayer:conGloss];
    UIView *conTop = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 1)];
    conTop.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.32];
    [_bottomConsole addSubview:conTop];
    [self.view addSubview:_bottomConsole];

    _prevBtn = [self makeClassicTransportButton:@"⏮" frame:CGRectMake(W / 2.0 - 118, 12, 62, 46) action:@selector(prevTapped)];
    _playPauseBtn = [self makeClassicTransportButton:@"▶" frame:CGRectMake(W / 2.0 - 36, 8, 72, 54) action:@selector(playPauseTapped)];
    _playPauseBtn.titleLabel.font = [UIFont boldSystemFontOfSize:26];
    _nextBtn = [self makeClassicTransportButton:@"⏭" frame:CGRectMake(W / 2.0 + 56, 12, 62, 46) action:@selector(nextTapped)];
    [_bottomConsole addSubview:_prevBtn];
    [_bottomConsole addSubview:_playPauseBtn];
    [_bottomConsole addSubview:_nextBtn];

    // Gyroscope-reactive brushed-metal volume slider!
    _volumeSlider = [[SMMetallicVolumeSlider alloc] initWithFrame:CGRectMake(24, 72, W - 48, 30)];
    [_bottomConsole addSubview:_volumeSlider];

    // Classic audio output route pill
    _routeHost = [[UIView alloc] initWithFrame:CGRectMake((W - 190) / 2.0, 108, 190, 28)];
    _routeHost.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    _routeHost.layer.cornerRadius = 14;
    _routeHost.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
    _routeHost.layer.borderWidth = 0.8;
    _routeHost.layer.masksToBounds = YES;
    [_bottomConsole addSubview:_routeHost];

    _routeLabel = [[UILabel alloc] initWithFrame:CGRectMake(28, 0, 152, 28)];
    _routeLabel.font = [UIFont boldSystemFontOfSize:11];
    _routeLabel.textAlignment = NSTextAlignmentCenter;
    _routeLabel.textColor = [UIColor colorWithWhite:0.90 alpha:1.0];
    [_routeHost addSubview:_routeLabel];

    if (@available(iOS 11.0, *)) {
        AVRoutePickerView *rpv = [[AVRoutePickerView alloc] initWithFrame:CGRectMake(4, 1, 26, 26)];
        rpv.tintColor = [UIColor whiteColor];
        rpv.activeTintColor = [UIColor colorWithRed:0.30 green:0.70 blue:1.0 alpha:1.0];
        [_routeHost addSubview:rpv];
        AVRoutePickerView *ov = [[AVRoutePickerView alloc] initWithFrame:_routeHost.bounds];
        ov.alpha = 0.02;
        [_routeHost addSubview:ov];
    }

    // 4. Center Artwork & authentic glossy floor reflection
    CGFloat midTop = CGRectGetMaxY(_scrubBar.frame) + 12.0;
    CGFloat midH = CGRectGetMinY(_bottomConsole.frame) - midTop - 8.0;
    CGFloat artSize = fmin(W - 44.0, midH * 0.82);

    _artContainer = [[UIView alloc] initWithFrame:CGRectMake((W - artSize) / 2.0, midTop + (midH - artSize) / 2.0 - 12.0, artSize, artSize)];
    _artContainer.layer.shadowColor = [UIColor blackColor].CGColor;
    _artContainer.layer.shadowOpacity = 0.65f;
    _artContainer.layer.shadowRadius = 18.0;
    _artContainer.layer.shadowOffset = CGSizeMake(0, 10);
    [self.view addSubview:_artContainer];

    _artView = [[UIImageView alloc] initWithFrame:_artContainer.bounds];
    _artView.contentMode = UIViewContentModeScaleAspectFill;
    _artView.clipsToBounds = YES;
    _artView.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1.0];
    _artView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    _artView.layer.borderWidth = 1.0;
    [_artContainer addSubview:_artView];

    _vinylHole = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 32, 32)];
    _vinylHole.center = CGPointMake(artSize / 2.0, artSize / 2.0);
    _vinylHole.layer.cornerRadius = 16;
    _vinylHole.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.95];
    _vinylHole.layer.borderColor = [UIColor colorWithWhite:0.85 alpha:0.65].CGColor;
    _vinylHole.layer.borderWidth = 2.0;
    [_artContainer addSubview:_vinylHole];

    UITapGestureRecognizer *dblTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(doubleTapFavorite)];
    dblTap.numberOfTapsRequired = 2;
    [_artContainer addGestureRecognizer:dblTap];

    _reflectionView = [[UIImageView alloc] initWithFrame:CGRectMake(_artContainer.frame.origin.x, CGRectGetMaxY(_artContainer.frame) + 2, artSize, 52)];
    _reflectionView.contentMode = UIViewContentModeScaleAspectFill;
    _reflectionView.clipsToBounds = YES;
    _reflectionView.transform = CGAffineTransformMakeScale(1.0, -1.0);
    _reflectionView.alpha = 0.30;
    _reflectionMask = [CAGradientLayer layer];
    _reflectionMask.frame = _reflectionView.bounds;
    _reflectionMask.colors = @[
        (id)[UIColor colorWithWhite:0 alpha:0].CGColor,
        (id)[UIColor colorWithWhite:0 alpha:0.95].CGColor
    ];
    _reflectionView.layer.mask = _reflectionMask;
    [self.view addSubview:_reflectionView];

    // 5. Fullscreen 3D Cover Flow overlay (triggered on landscape rotation or from options)
    _coverFlowView = [[SMCoverFlowView alloc] initWithFrame:self.view.bounds];
    _coverFlowView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _coverFlowView.hidden = YES;
    __weak typeof(self) weakSelf = self;
    _coverFlowView.onDismiss = ^{
        weakSelf.coverFlowView.hidden = YES;
    };
    [self.view addSubview:_coverFlowView];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshTrack) name:SMAudioEngineDidChangeTrackNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshPlayback) name:SMAudioEngineDidChangePlaybackStateNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshTrack) name:SMAudioEngineDidUpdateLibraryNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateVinylSpin) name:UIApplicationDidBecomeActiveNotification object:nil];

    [self applyArtStyle];
    [self refreshTrack];
    [self refreshPlayback];
}

- (UIButton *)makeGlossyBarButton:(NSString *)title frame:(CGRect)frame action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    b.titleLabel.shadowColor = [UIColor blackColor];
    b.titleLabel.shadowOffset = CGSizeMake(0, -1);
    b.backgroundColor = [UIColor colorWithWhite:0.20 alpha:0.85];
    b.layer.cornerRadius = 5.0;
    b.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.85].CGColor;
    b.layer.borderWidth = 1.0;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIButton *)makeClassicTransportButton:(NSString *)title frame:(CGRect)frame action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor colorWithWhite:0.96 alpha:1.0] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:21];
    b.titleLabel.shadowColor = [UIColor blackColor];
    b.titleLabel.shadowOffset = CGSizeMake(0, -1);
    b.backgroundColor = [UIColor colorWithWhite:0.14 alpha:0.65];
    b.layer.cornerRadius = 8.0;
    b.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    b.layer.borderWidth = 0.8;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (!self.uiTimer) {
        self.uiTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(updateTime) userInfo:nil repeats:YES];
    }
    [self updateRoute];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self updateVinylSpin];
    [self.volumeSlider startMotionUpdates];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.volumeSlider stopMotionUpdates];
    [self.uiTimer invalidate];
    self.uiTimer = nil;
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    BOOL toLandscape = (size.width > size.height);
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
        if (toLandscape) {
            [self showCoverFlow];
        } else {
            self.coverFlowView.hidden = YES;
        }
    } completion:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)backTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)showCoverFlow {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    self.coverFlowView.frame = self.view.bounds;
    [self.coverFlowView reloadTracks:eng.library selectedIndex:MAX(0, eng.currentIndex)];
    self.coverFlowView.hidden = NO;
    [self.view bringSubviewToFront:self.coverFlowView];
}

- (void)applyArtStyle {
    CGFloat sz = self.artContainer.bounds.size.width;
    self.artContainer.hidden = (self.artStyle == SMClassicArtStyleNone);
    self.vinylHole.hidden = (self.artStyle != SMClassicArtStyleVinyl);
    self.reflectionView.hidden = (self.artStyle != SMClassicArtStyleSquare);
    self.artView.layer.cornerRadius = (self.artStyle == SMClassicArtStyleRound || self.artStyle == SMClassicArtStyleVinyl) ? (sz / 2.0) : 0.0;
    [self updateVinylSpin];
}

- (void)updateVinylSpin {
    CALayer *l = self.artView.layer;
    BOOL shouldSpin = (self.artStyle == SMClassicArtStyleVinyl && [SMAudioEngine sharedEngine].isPlaying);
    if (!shouldSpin) {
        [l removeAnimationForKey:@"classicVinylSpin"];
        return;
    }
    if ([l animationForKey:@"classicVinylSpin"]) return;
    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = @0;
    spin.toValue = @(M_PI * 2.0);
    spin.duration = 14.0;
    spin.repeatCount = HUGE_VALF;
    spin.removedOnCompletion = NO;
    [l addAnimation:spin forKey:@"classicVinylSpin"];
}

- (void)doubleTapFavorite {
    SMTrack *t = [SMAudioEngine sharedEngine].currentTrack;
    if (t) [[SMAudioEngine sharedEngine] toggleFavoriteForTrack:t];
}

- (void)refreshTrack {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    SMTrack *t = eng.currentTrack;
    if (!t) return;
    self.navArtistLabel.text = t.artist;
    self.navTitleLabel.text = t.title;
    self.navAlbumLabel.text = t.album;
    NSString *plays = (t.listenCount == 1) ? @"1 play" : [NSString stringWithFormat:@"%ld plays", (long)t.listenCount];
    self.counterPlaysLabel.text = [NSString stringWithFormat:@"%ld of %ld  •  %@", (long)(eng.currentIndex + 1), (long)eng.library.count, plays];
    if (t.artwork) {
        self.artView.image = t.artwork;
        self.reflectionView.image = t.artwork;
    } else {
        self.artView.image = nil;
        self.reflectionView.image = nil;
    }
    [self updateTime];
}

- (void)refreshPlayback {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    [self.playPauseBtn setTitle:(eng.isPlaying ? @"❚❚" : @"▶") forState:UIControlStateNormal];
    UIColor *blue = [UIColor colorWithRed:0.32 green:0.70 blue:1.0 alpha:1.0];
    UIColor *dim = [UIColor colorWithWhite:0.55 alpha:1.0];
    [self.shuffleBtn setTitleColor:(eng.shuffleEnabled ? blue : dim) forState:UIControlStateNormal];
    [self.repeatBtn setTitle:(eng.repeatMode == SMRepeatModeOne ? @"Repeat 1" : @"Repeat") forState:UIControlStateNormal];
    [self.repeatBtn setTitleColor:(eng.repeatMode != SMRepeatModeOff ? blue : dim) forState:UIControlStateNormal];
    [self updateVinylSpin];
}

- (NSString *)fmt:(NSTimeInterval)t {
    if (t < 0 || isnan(t)) t = 0;
    int s = (int)round(t);
    return [NSString stringWithFormat:@"%d:%02d", s / 60, s % 60];
}

- (void)updateTime {
    if (self.isScrubbing) return;
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    NSTimeInterval cur = [eng currentTime];
    NSTimeInterval dur = [eng duration];
    self.scrubber.maximumValue = (float)(dur > 0 ? dur : 1.0);
    self.scrubber.value = (float)cur;
    self.elapsedLabel.text = [self fmt:cur];
    self.remainingLabel.text = [NSString stringWithFormat:@"-%@", [self fmt:MAX(0, dur - cur)]];
    [self updateRoute];
}

- (void)updateRoute {
    self.routeLabel.text = [[SMAudioEngine sharedEngine] currentOutputRouteName];
}

- (void)scrubBegin { self.isScrubbing = YES; }
- (void)scrubChanged { self.elapsedLabel.text = [self fmt:self.scrubber.value]; }
- (void)scrubEnd {
    self.isScrubbing = NO;
    [[SMAudioEngine sharedEngine] seekToTime:self.scrubber.value];
}

- (void)scrubberTapped:(UITapGestureRecognizer *)tap {
    if (tap.state != UIGestureRecognizerStateEnded || self.isScrubbing) return;
    CGRect tr = [self.scrubber trackRectForBounds:self.scrubber.bounds];
    if (tr.size.width <= 0) return;
    CGFloat frac = fmax(0.0, fmin(1.0, ([tap locationInView:self.scrubber].x - tr.origin.x) / tr.size.width));
    float val = (float)frac * self.scrubber.maximumValue;
    [self.scrubber setValue:val animated:YES];
    [[SMAudioEngine sharedEngine] seekToTime:val];
}

- (void)playPauseTapped { [[SMAudioEngine sharedEngine] togglePlayPause]; }
- (void)prevTapped { [[SMAudioEngine sharedEngine] previousTrack]; }
- (void)nextTapped { [[SMAudioEngine sharedEngine] nextTrack]; }
- (void)shuffleTapped {
    [SMAudioEngine sharedEngine].shuffleEnabled = ![SMAudioEngine sharedEngine].shuffleEnabled;
    [self refreshPlayback];
}
- (void)repeatTapped {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    eng.repeatMode = (SMRepeatMode)((eng.repeatMode + 1) % 3);
    [self refreshPlayback];
}

- (void)optionsTapped:(UIButton *)sender {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    SMTrack *track = eng.currentTrack;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Classic iOS 5 Player" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"3D Cover Flow" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self showCoverFlow];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Equalizer & Bass Boost" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        SMEqualizerViewController *eq = [[SMEqualizerViewController alloc] init];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:eq];
        [self presentViewController:nav animated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Artwork Style (Square / Spinning Vinyl / Round)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self.artStyle = (SMClassicArtStyle)((self.artStyle + 1) % 4);
        [[NSUserDefaults standardUserDefaults] setInteger:self.artStyle forKey:kSMClassicArtStyleKey];
        [self applyArtStyle];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:(eng.blockInternalSpeaker ? @"Allow Internal Speakers" : @"Block Internal Speakers") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        eng.blockInternalSpeaker = !eng.blockInternalSpeaker;
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:(eng.caffeineEnabled ? @"Disable Caffeine Mode" : @"Enable Caffeine Mode") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        eng.caffeineEnabled = !eng.caffeineEnabled;
    }]];
    if (track) {
        [ac addAction:[UIAlertAction actionWithTitle:@"Track Actions (Share / Album / Rename / Delete)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [SMTrackActions presentActionSheetForTrack:track fromViewController:self sourceView:sender];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"Switch to Modern iOS 18 UI" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        eng.classicUIEnabled = NO;
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = sender;
        ac.popoverPresentationController.sourceRect = sender.bounds;
    }
    [self presentViewController:ac animated:YES completion:nil];
}

@end
