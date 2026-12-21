#import "SMNowPlayingViewController.h"
#import "SMAudioEngine.h"
#import "SMVisualizerView.h"
#import "SMEqualizerViewController.h"
#import "SMTrackActions.h"
#import "SMCompat.h"
#import "SMCoverFlowView.h"
#import "SMMetallicVolumeSlider.h"
#import <AVKit/AVKit.h>

static UIColor *SMBrushedMetalPatternColor(CGFloat baseWhite) {
    CGSize sz = CGSizeMake(96, 64);
    UIGraphicsBeginImageContextWithOptions(sz, YES, 1.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:baseWhite alpha:1.0].CGColor);
    CGContextFillRect(ctx, CGRectMake(0, 0, sz.width, sz.height));
    for (int y = 0; y < (int)sz.height; y++) {
        CGFloat jitter = ((y * 37) % 11 - 5) * 0.008;
        CGFloat alpha = 0.04 + fabs(jitter);
        CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:(jitter > 0 ? 1.0 : 0.0) alpha:alpha].CGColor);
        CGContextFillRect(ctx, CGRectMake(0, y, sz.width, 1));
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img ? [UIColor colorWithPatternImage:img] : [UIColor colorWithWhite:baseWhite alpha:1.0];
}

typedef NS_ENUM(NSInteger, SMArtworkStyle) {
    SMArtworkStyleRound = 0,
    SMArtworkStyleSpinningVinyl = 1,
    SMArtworkStyleRoundedCard = 2,
    SMArtworkStyleNone = 3
};

static NSString *const kSMArtworkStyleKey = @"SoniqMusicArtworkStyle";
static NSString *const kSMVizPosKey = @"SoniqMusicVizPos";
static NSString *const kSMVizStyleKey = @"SoniqMusicVizStyle";

@interface SMNowPlayingViewController ()
@property (nonatomic, strong) SMVisualizerView *visualizerView;
@property (nonatomic, strong) UIView *classicHeaderBar;
@property (nonatomic, strong) CAGradientLayer *classicHeaderGrad;
@property (nonatomic, strong) UILabel *classicCounterLabel;
@property (nonatomic, strong) UIView *classicTransportBar;
@property (nonatomic, strong) CAGradientLayer *classicTransportGrad;
@property (nonatomic, strong) UIView *classicTransportHighlight;
@property (nonatomic, strong) UIImageView *reflectionImageView;
@property (nonatomic, strong) SMMetallicVolumeSlider *metallicVolumeSlider;
@property (nonatomic, strong) SMCoverFlowView *coverFlowView;
@property (nonatomic, strong) UIButton *coverFlowBtn;

@property (nonatomic, strong) UIButton *dismissBtn;
@property (nonatomic, strong) UILabel *formatPill;
@property (nonatomic, strong) UIButton *uiModeBtn;
@property (nonatomic, strong) UIButton *speakerBlockBtn;
@property (nonatomic, strong) UIButton *artworkStyleBtn;
@property (nonatomic, strong) UIButton *caffeineBtn;
@property (nonatomic, strong) UIButton *vizModeBtn;
@property (nonatomic, strong) UIButton *eqBtn;
@property (nonatomic, strong) UIView *routePickerHost;
@property (nonatomic, strong) UILabel *routeLabel;

@property (nonatomic, assign) CGFloat baseArtSize;
@property (nonatomic, assign) CGFloat baseArtY;

@property (nonatomic, strong) UIView *artworkShadowView;
@property (nonatomic, strong) UIImageView *artworkImageView;
@property (nonatomic, strong) UIView *vinylHoleView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UILabel *playsLabel;
@property (nonatomic, strong) UIButton *favBtn;
@property (nonatomic, strong) UIButton *moreBtn;

@property (nonatomic, strong) UISlider *scrubber;
@property (nonatomic, strong) UILabel *elapsedLabel;
@property (nonatomic, strong) UILabel *remainingLabel;
@property (nonatomic, assign) BOOL isScrubbing;

@property (nonatomic, strong) UIButton *shuffleBtn;
@property (nonatomic, strong) UIButton *prevBtn;
@property (nonatomic, strong) UIButton *playPauseBtn;
@property (nonatomic, strong) UIButton *nextBtn;
@property (nonatomic, strong) UIButton *repeatBtn;
@property (nonatomic, strong) NSTimer *uiTimer;

@property (nonatomic, assign) SMArtworkStyle artworkStyle;
@end

@implementation SMNowPlayingViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    _artworkStyle = (SMArtworkStyle)[ud integerForKey:kSMArtworkStyleKey];

    _visualizerView = [[SMVisualizerView alloc] initWithFrame:self.view.bounds];
    _visualizerView.position = (SMVisualizerPosition)[ud integerForKey:kSMVizPosKey];
    _visualizerView.style = (SMVisualizerStyle)[ud integerForKey:kSMVizStyleKey];
    _visualizerView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_visualizerView];

    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    CGFloat safeTop = 20.0;
    if (@available(iOS 11.0, *)) {
        safeTop = self.view.safeAreaInsets.top;
    }
    CGFloat topY = MAX(20.0, safeTop) + 8.0;

    // Classic iPhone 4 / iOS 5 glossy brushed-metal header bar (hidden in Modern UI)
    _classicHeaderBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, topY + 46.0)];
    _classicHeaderBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _classicHeaderBar.backgroundColor = SMBrushedMetalPatternColor(0.20);
    _classicHeaderGrad = [CAGradientLayer layer];
    _classicHeaderGrad.colors = @[
        (id)[UIColor colorWithWhite:0.42 alpha:0.65].CGColor,
        (id)[UIColor colorWithWhite:0.18 alpha:0.55].CGColor,
        (id)[UIColor colorWithWhite:0.04 alpha:0.82].CGColor
    ];
    _classicHeaderGrad.locations = @[@0.0, @0.49, @0.50];
    _classicHeaderGrad.frame = _classicHeaderBar.bounds;
    [_classicHeaderBar.layer addSublayer:_classicHeaderGrad];
    UIView *hdrLine = [[UIView alloc] initWithFrame:CGRectMake(0, _classicHeaderBar.bounds.size.height - 1.0, W, 1.0)];
    hdrLine.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.85];
    hdrLine.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    [_classicHeaderBar addSubview:hdrLine];
    _classicHeaderBar.hidden = YES;
    [self.view addSubview:_classicHeaderBar];

    _classicCounterLabel = [[UILabel alloc] initWithFrame:CGRectMake(56, topY + 8, W - 112, 20)];
    _classicCounterLabel.textAlignment = NSTextAlignmentCenter;
    _classicCounterLabel.font = [UIFont boldSystemFontOfSize:12];
    _classicCounterLabel.textColor = [UIColor colorWithWhite:0.88 alpha:1.0];
    [_classicHeaderBar addSubview:_classicCounterLabel];

    // Fullscreen dismiss button
    _dismissBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _dismissBtn.frame = CGRectMake(12, topY, 38, 36);
    _dismissBtn.tintColor = [UIColor whiteColor];
    SMSetButtonSymbolOrText(_dismissBtn, @"chevron.down", 20, UIFontWeightBold, @"⌄");
    [_dismissBtn addTarget:self action:@selector(dismissTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_dismissBtn];

    _formatPill = [[UILabel alloc] initWithFrame:CGRectMake(54, topY + 6, 62, 24)];
    _formatPill.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
    _formatPill.textAlignment = NSTextAlignmentCenter;
    _formatPill.textColor = [UIColor whiteColor];
    _formatPill.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.16];
    _formatPill.layer.cornerRadius = 12;
    _formatPill.layer.masksToBounds = YES;
    [self.view addSubview:_formatPill];

    // Top-right toolbar
    _eqBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _eqBtn.frame = CGRectMake(W - 46, topY, 34, 36);
    _eqBtn.tintColor = [UIColor whiteColor];
    SMSetButtonSymbolOrText(_eqBtn, @"slider.vertical.3", 17, UIFontWeightSemibold, @"EQ");
    [_eqBtn addTarget:self action:@selector(openEQ) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_eqBtn];

    _vizModeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _vizModeBtn.frame = CGRectMake(W - 82, topY, 34, 36);
    _vizModeBtn.tintColor = [UIColor whiteColor];
    SMSetButtonSymbolOrText(_vizModeBtn, @"waveform", 17, UIFontWeightSemibold, @"≈");
    if (@available(iOS 14.0, *)) {
        _vizModeBtn.showsMenuAsPrimaryAction = YES;
        _vizModeBtn.menu = [self buildVisualizerMenu];
    } else {
        [_vizModeBtn addTarget:self action:@selector(vizMenuFallbackTapped:) forControlEvents:UIControlEventTouchUpInside];
    }
    [self.view addSubview:_vizModeBtn];

    _artworkStyleBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _artworkStyleBtn.frame = CGRectMake(W - 118, topY, 34, 36);
    _artworkStyleBtn.tintColor = [UIColor whiteColor];
    SMSetButtonSymbolOrText(_artworkStyleBtn, @"circle.inset.filled", 17, UIFontWeightSemibold, @"◉");
    if (@available(iOS 14.0, *)) {
        _artworkStyleBtn.showsMenuAsPrimaryAction = YES;
        _artworkStyleBtn.menu = [self buildArtworkMenu];
    } else {
        [_artworkStyleBtn addTarget:self action:@selector(artworkMenuFallbackTapped:) forControlEvents:UIControlEventTouchUpInside];
    }
    [self.view addSubview:_artworkStyleBtn];

    _caffeineBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _caffeineBtn.frame = CGRectMake(W - 154, topY, 34, 36);
    SMSetButtonSymbolOrText(_caffeineBtn, @"cup.and.saucer.fill", 16, UIFontWeightSemibold, @"☕");
    [_caffeineBtn addTarget:self action:@selector(toggleCaffeine) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_caffeineBtn];

    _speakerBlockBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _speakerBlockBtn.frame = CGRectMake(W - 190, topY, 34, 36);
    SMSetButtonSymbolOrText(_speakerBlockBtn, @"speaker.slash.fill", 16, UIFontWeightSemibold, @"🔇");
    [_speakerBlockBtn addTarget:self action:@selector(toggleSpeakerBlock) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_speakerBlockBtn];

    _uiModeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _uiModeBtn.frame = CGRectMake(W - 226, topY, 34, 36);
    _uiModeBtn.tintColor = [UIColor whiteColor];
    SMSetButtonSymbolOrText(_uiModeBtn, @"iphone.homebutton", 16, UIFontWeightSemibold, @"4");
    [_uiModeBtn addTarget:self action:@selector(toggleClassicUI) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_uiModeBtn];

    // Album artwork
    CGFloat artSize = fmin(W - 84.0, H * 0.37);
    CGFloat artY = topY + 58.0;
    _baseArtSize = artSize;
    _baseArtY = artY;
    _artworkShadowView = [[UIView alloc] initWithFrame:CGRectMake((W - artSize) / 2.0, artY, artSize, artSize)];
    _artworkShadowView.layer.shadowColor = [UIColor blackColor].CGColor;
    _artworkShadowView.layer.shadowOpacity = 0.48f;
    _artworkShadowView.layer.shadowRadius = 24.0;
    _artworkShadowView.layer.shadowOffset = CGSizeMake(0, 14);
    [self.view addSubview:_artworkShadowView];

    _artworkImageView = [[UIImageView alloc] initWithFrame:_artworkShadowView.bounds];
    _artworkImageView.layer.masksToBounds = YES;
    _artworkImageView.contentMode = UIViewContentModeScaleAspectFill;
    _artworkImageView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    [_artworkShadowView addSubview:_artworkImageView];

    _vinylHoleView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 34, 34)];
    _vinylHoleView.center = CGPointMake(artSize / 2.0, artSize / 2.0);
    _vinylHoleView.layer.cornerRadius = 17.0;
    _vinylHoleView.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
    _vinylHoleView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.45].CGColor;
    _vinylHoleView.layer.borderWidth = 2.0;
    [_artworkShadowView addSubview:_vinylHoleView];

    // Classic iPhone 4 glossy reflection under album art
    _reflectionImageView = [[UIImageView alloc] initWithFrame:CGRectMake((W - artSize) / 2.0, artY + artSize + 2, artSize, 42)];
    _reflectionImageView.contentMode = UIViewContentModeScaleAspectFill;
    _reflectionImageView.clipsToBounds = YES;
    _reflectionImageView.transform = CGAffineTransformMakeScale(1.0, -1.0);
    _reflectionImageView.alpha = 0.22;
    _reflectionImageView.hidden = YES;
    [self.view addSubview:_reflectionImageView];

    _visualizerView.artworkCenter = _artworkShadowView.center;
    _visualizerView.artworkRadius = artSize / 2.0;

    // Song info
    CGFloat infoY = artY + artSize + 36.0;
    _titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, infoY, W - 122, 28)];
    _titleLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    _titleLabel.textColor = [UIColor whiteColor];
    [self.view addSubview:_titleLabel];

    _artistLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, infoY + 30, W - 122, 22)];
    _artistLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    _artistLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.75];
    [self.view addSubview:_artistLabel];

    _playsLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, infoY + 53, W - 122, 16)];
    _playsLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    _playsLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    [self.view addSubview:_playsLabel];

    _favBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _favBtn.frame = CGRectMake(W - 96, infoY + 10, 34, 34);
    _favBtn.tintColor = [UIColor colorWithWhite:1.0 alpha:0.65];
    SMSetButtonSymbolOrText(_favBtn, @"heart", 19, UIFontWeightSemibold, @"♡");
    [_favBtn addTarget:self action:@selector(favoriteTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_favBtn];

    _moreBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _moreBtn.frame = CGRectMake(W - 56, infoY + 10, 34, 34);
    _moreBtn.tintColor = [UIColor whiteColor];
    SMSetButtonSymbolOrText(_moreBtn, @"ellipsis.circle.fill", 20, UIFontWeightSemibold, @"•••");
    if (@available(iOS 14.0, *)) {
        _moreBtn.showsMenuAsPrimaryAction = YES;
    } else {
        [_moreBtn addTarget:self action:@selector(moreFallbackTapped:) forControlEvents:UIControlEventTouchUpInside];
    }
    [self.view addSubview:_moreBtn];

    // Scrubber
    CGFloat scrubY = infoY + 78.0;
    _scrubber = [[UISlider alloc] initWithFrame:CGRectMake(24, scrubY, W - 48, 28)];
    _scrubber.minimumTrackTintColor = [UIColor whiteColor];
    _scrubber.maximumTrackTintColor = [UIColor colorWithWhite:1.0 alpha:0.28];
    [_scrubber addTarget:self action:@selector(scrubBegin) forControlEvents:UIControlEventTouchDown];
    [_scrubber addTarget:self action:@selector(scrubChanged) forControlEvents:UIControlEventValueChanged];
    [_scrubber addTarget:self action:@selector(scrubEnd) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    UITapGestureRecognizer *scrubTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(scrubberTapped:)];
    [_scrubber addGestureRecognizer:scrubTap];
    [self.view addSubview:_scrubber];

    _elapsedLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, scrubY + 26, 70, 16)];
    _elapsedLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    _elapsedLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.7];
    [self.view addSubview:_elapsedLabel];

    _remainingLabel = [[UILabel alloc] initWithFrame:CGRectMake(W - 94, scrubY + 26, 70, 16)];
    _remainingLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    _remainingLabel.textAlignment = NSTextAlignmentRight;
    _remainingLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.7];
    [self.view addSubview:_remainingLabel];

    // Classic iOS 5 brushed-metal glossy transport dock background (hidden in Modern UI)
    CGFloat ctrlY = scrubY + 58.0;
    _classicTransportBar = [[UIView alloc] initWithFrame:CGRectMake(0, ctrlY - 12, W, H - (ctrlY - 12))];
    _classicTransportBar.backgroundColor = SMBrushedMetalPatternColor(0.16);
    _classicTransportGrad = [CAGradientLayer layer];
    _classicTransportGrad.colors = @[
        (id)[UIColor colorWithWhite:0.32 alpha:0.62].CGColor,
        (id)[UIColor colorWithWhite:0.10 alpha:0.78].CGColor,
        (id)[UIColor colorWithWhite:0.02 alpha:0.92].CGColor
    ];
    _classicTransportGrad.locations = @[@0.0, @0.35, @1.0];
    _classicTransportGrad.frame = _classicTransportBar.bounds;
    [_classicTransportBar.layer addSublayer:_classicTransportGrad];
    _classicTransportHighlight = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 1.0)];
    _classicTransportHighlight.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.28];
    _classicTransportHighlight.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_classicTransportBar addSubview:_classicTransportHighlight];
    _classicTransportBar.hidden = YES;
    [self.view addSubview:_classicTransportBar];

    _playPauseBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _playPauseBtn.frame = CGRectMake((W - 64) / 2.0, ctrlY, 64, 64);
    _playPauseBtn.tintColor = [UIColor whiteColor];
    [_playPauseBtn addTarget:self action:@selector(playPauseTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_playPauseBtn];

    _prevBtn = [self makeSymbolButton:@"backward.fill" size:28 frame:CGRectMake(W / 2.0 - 110, ctrlY + 10, 48, 44) action:@selector(prevTapped)];
    _nextBtn = [self makeSymbolButton:@"forward.fill" size:28 frame:CGRectMake(W / 2.0 + 62, ctrlY + 10, 48, 44) action:@selector(nextTapped)];
    _shuffleBtn = [self makeSymbolButton:@"shuffle" size:18 frame:CGRectMake(24, ctrlY + 14, 40, 36) action:@selector(shuffleTapped)];
    _repeatBtn = [self makeSymbolButton:@"repeat" size:18 frame:CGRectMake(W - 64, ctrlY + 14, 40, 36) action:@selector(repeatTapped)];

    // Live audio route switcher (AVRoutePickerView on iOS 11+)
    CGFloat routeY = ctrlY + 74.0;
    _routePickerHost = [[UIView alloc] initWithFrame:CGRectMake((W - 180) / 2.0, routeY, 180, 36)];
    _routePickerHost.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    _routePickerHost.layer.cornerRadius = 18.0;
    _routePickerHost.layer.masksToBounds = YES;
    [self.view addSubview:_routePickerHost];

    _routeLabel = [[UILabel alloc] initWithFrame:CGRectMake(34, 0, 136, 36)];
    _routeLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    _routeLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.92];
    _routeLabel.textAlignment = NSTextAlignmentCenter;
    [_routePickerHost addSubview:_routeLabel];

    if (@available(iOS 11.0, *)) {
        AVRoutePickerView *rpv = [[AVRoutePickerView alloc] initWithFrame:CGRectMake(6, 2, 32, 32)];
        rpv.tintColor = [UIColor whiteColor];
        rpv.activeTintColor = SMColorSystemPink();
        [_routePickerHost addSubview:rpv];

        // Make tapping anywhere on the pill open the route picker seamlessly
        AVRoutePickerView *overlayRpv = [[AVRoutePickerView alloc] initWithFrame:_routePickerHost.bounds];
        overlayRpv.alpha = 0.02;
        [_routePickerHost addSubview:overlayRpv];
    }

    // Tilt-reactive brushed-metal volume slider (Classic iOS 5 UI mode)
    _metallicVolumeSlider = [[SMMetallicVolumeSlider alloc] initWithFrame:CGRectMake(28, ctrlY + 118, W - 56, 30)];
    _metallicVolumeSlider.hidden = YES;
    [self.view addSubview:_metallicVolumeSlider];

    // Manual Cover Flow button (Classic iOS 5 UI mode)
    _coverFlowBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _coverFlowBtn.frame = CGRectMake(54, topY + 6, 34, 24);
    _coverFlowBtn.tintColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    SMSetButtonSymbolOrText(_coverFlowBtn, @"rectangle.stack.fill", 15, UIFontWeightSemibold, @"3D");
    [_coverFlowBtn addTarget:self action:@selector(showCoverFlow) forControlEvents:UIControlEventTouchUpInside];
    _coverFlowBtn.hidden = YES;
    [self.view addSubview:_coverFlowBtn];

    // 3D Cover Flow overlay (triggered automatically on landscape rotation in Classic iOS 5 UI)
    _coverFlowView = [[SMCoverFlowView alloc] initWithFrame:self.view.bounds];
    _coverFlowView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _coverFlowView.hidden = YES;
    __weak typeof(self) cfWeak = self;
    _coverFlowView.onDismiss = ^{
        [cfWeak hideCoverFlow];
    };
    [self.view addSubview:_coverFlowView];

    // Swipe down anywhere to dismiss fullscreen player
    UISwipeGestureRecognizer *swipeDown = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(dismissTapped)];
    swipeDown.direction = UISwipeGestureRecognizerDirectionDown;
    [self.view addGestureRecognizer:swipeDown];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshTrackAnimated) name:SMAudioEngineDidChangeTrackNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshPlaybackState) name:SMAudioEngineDidChangePlaybackStateNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshTrackMetadata) name:SMAudioEngineDidUpdateLibraryNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleSpeakerBlocked) name:SMAudioEngineDidBlockSpeakerNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyUIMode) name:SMAudioEngineDidChangeUIModeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateVinylSpinAnimation) name:UIApplicationDidBecomeActiveNotification object:nil];

    [self applyUIMode];
    [self applyArtworkStyle];
    [self refreshTrack:NO];
    [self refreshPlaybackState];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.visualizerView.active = ![SMAudioEngine sharedEngine].classicUIEnabled;
    if (!self.uiTimer) {
        self.uiTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(updateTimeLabels) userInfo:nil repeats:YES];
    }
    [self updateRouteLabel];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // Critical fix: start spinning disc after the layer is actually mounted in the window hierarchy
    [self updateVinylSpinAnimation];
    if ([SMAudioEngine sharedEngine].classicUIEnabled) {
        [self.metallicVolumeSlider startMotionUpdates];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.visualizerView.active = NO;
    [self.metallicVolumeSlider stopMotionUpdates];
    [self.uiTimer invalidate];
    self.uiTimer = nil;
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    BOOL toLandscape = (size.width > size.height);
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
        if ([SMAudioEngine sharedEngine].classicUIEnabled) {
            if (toLandscape) {
                [self showCoverFlow];
            } else {
                [self hideCoverFlow];
            }
        }
    } completion:nil];
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return [SMAudioEngine sharedEngine].classicUIEnabled
        ? (UIInterfaceOrientationMaskPortrait | UIInterfaceOrientationMaskLandscape)
        : UIInterfaceOrientationMaskPortrait;
}

- (void)showCoverFlow {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    self.coverFlowView.frame = self.view.bounds;
    [self.coverFlowView reloadTracks:eng.library selectedIndex:MAX(0, eng.currentIndex)];
    self.coverFlowView.hidden = NO;
    [self.view bringSubviewToFront:self.coverFlowView];
}

- (void)hideCoverFlow {
    self.coverFlowView.hidden = YES;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)dismissTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)toggleClassicUI {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    eng.classicUIEnabled = !eng.classicUIEnabled;
}

- (void)toggleSpeakerBlock {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    eng.blockInternalSpeaker = !eng.blockInternalSpeaker;
    [self refreshPlaybackState];
}

- (void)handleSpeakerBlocked {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Internal Speaker Blocked"
                                                                message:@"Playback was paused to avoid playing out loud. Connect headphones/Bluetooth or turn off Speaker Block."
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Allow Speaker" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [SMAudioEngine sharedEngine].blockInternalSpeaker = NO;
        [[SMAudioEngine sharedEngine] play];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    if (self.presentedViewController == nil) {
        [self presentViewController:ac animated:YES completion:nil];
    }
}

- (void)applyUIMode {
    BOOL classic = [SMAudioEngine sharedEngine].classicUIEnabled;
    self.classicHeaderBar.hidden = !classic;
    self.classicTransportBar.hidden = !classic;
    self.metallicVolumeSlider.hidden = !classic;
    self.coverFlowBtn.hidden = !classic;
    self.formatPill.hidden = classic;
    if (classic) {
        [self.metallicVolumeSlider startMotionUpdates];
        self.titleLabel.shadowColor = [UIColor blackColor];
        self.titleLabel.shadowOffset = CGSizeMake(0, -1);
        self.artistLabel.shadowColor = [UIColor blackColor];
        self.artistLabel.shadowOffset = CGSizeMake(0, -1);
    } else {
        [self.metallicVolumeSlider stopMotionUpdates];
        [self hideCoverFlow];
        self.titleLabel.shadowColor = nil;
        self.artistLabel.shadowColor = nil;
    }
    self.reflectionImageView.hidden = (!classic || self.artworkStyle == SMArtworkStyleNone || self.artworkStyle == SMArtworkStyleSpinningVinyl);
    self.visualizerView.hidden = classic;
    self.visualizerView.active = !classic;
    self.view.backgroundColor = classic ? [UIColor colorWithWhite:0.06 alpha:1.0] : [UIColor blackColor];
    self.uiModeBtn.tintColor = classic ? [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:1.0] : [UIColor colorWithWhite:1.0 alpha:0.65];

    if (classic) {
        self.titleLabel.textAlignment = NSTextAlignmentCenter;
        self.artistLabel.textAlignment = NSTextAlignmentCenter;
        self.playsLabel.textAlignment = NSTextAlignmentCenter;
        self.scrubber.minimumTrackTintColor = [UIColor colorWithRed:0.25 green:0.62 blue:1.0 alpha:1.0];
        self.scrubber.maximumTrackTintColor = [UIColor colorWithWhite:0.35 alpha:0.9];
        self.artworkImageView.layer.borderWidth = 1.0;
        self.artworkImageView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    } else {
        self.titleLabel.textAlignment = NSTextAlignmentLeft;
        self.artistLabel.textAlignment = NSTextAlignmentLeft;
        self.playsLabel.textAlignment = NSTextAlignmentLeft;
        self.scrubber.minimumTrackTintColor = [UIColor whiteColor];
        self.scrubber.maximumTrackTintColor = [UIColor colorWithWhite:1.0 alpha:0.28];
        self.artworkImageView.layer.borderWidth = 0.0;
    }
    [self updateClassicCounter];
}

- (void)updateClassicCounter {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    if (eng.library.count > 0 && eng.currentIndex >= 0) {
        self.classicCounterLabel.text = [NSString stringWithFormat:@"%ld of %ld", (long)(eng.currentIndex + 1), (long)eng.library.count];
    } else {
        self.classicCounterLabel.text = @"";
    }
}

- (void)updateRouteLabel {
    self.routeLabel.text = [[SMAudioEngine sharedEngine] currentOutputRouteName];
}

- (UIMenu *)buildVisualizerMenu API_AVAILABLE(ios(14.0)) {
    __weak typeof(self) weakSelf = self;
    NSArray *posTitles = @[@"Bottom", @"Around Picture", @"Hidden"];
    NSMutableArray *posActions = [NSMutableArray array];
    for (NSInteger i = 0; i < 3; i++) {
        UIAction *a = [UIAction actionWithTitle:posTitles[i] image:nil identifier:nil handler:^(__kindof UIAction *action) {
            weakSelf.visualizerView.position = (SMVisualizerPosition)i;
            [[NSUserDefaults standardUserDefaults] setInteger:i forKey:kSMVizPosKey];
            weakSelf.vizModeBtn.menu = [weakSelf buildVisualizerMenu];
        }];
        a.state = (self.visualizerView.position == i) ? UIMenuElementStateOn : UIMenuElementStateOff;
        [posActions addObject:a];
    }

    NSArray *styleTitles = @[@"Bars", @"Glow Rings"];
    NSMutableArray *styleActions = [NSMutableArray array];
    for (NSInteger i = 0; i < 2; i++) {
        UIAction *a = [UIAction actionWithTitle:styleTitles[i] image:nil identifier:nil handler:^(__kindof UIAction *action) {
            weakSelf.visualizerView.style = (SMVisualizerStyle)i;
            [[NSUserDefaults standardUserDefaults] setInteger:i forKey:kSMVizStyleKey];
            weakSelf.vizModeBtn.menu = [weakSelf buildVisualizerMenu];
        }];
        a.state = (self.visualizerView.style == i) ? UIMenuElementStateOn : UIMenuElementStateOff;
        [styleActions addObject:a];
    }

    UIMenu *posMenu = [UIMenu menuWithTitle:@"Position" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:posActions];
    UIMenu *styleMenu = [UIMenu menuWithTitle:@"Equalizer Style" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:styleActions];
    return [UIMenu menuWithTitle:@"Background Equalizer" children:@[posMenu, styleMenu]];
}

- (UIMenu *)buildArtworkMenu API_AVAILABLE(ios(14.0)) {
    __weak typeof(self) weakSelf = self;
    NSArray *titles = @[@"Round", @"Spinning Vinyl", @"Rounded Card", @"No Picture"];
    NSMutableArray *actions = [NSMutableArray array];
    for (NSInteger i = 0; i < 4; i++) {
        UIAction *a = [UIAction actionWithTitle:titles[i] image:nil identifier:nil handler:^(__kindof UIAction *action) {
            weakSelf.artworkStyle = (SMArtworkStyle)i;
            [[NSUserDefaults standardUserDefaults] setInteger:i forKey:kSMArtworkStyleKey];
            [weakSelf applyArtworkStyle];
            weakSelf.artworkStyleBtn.menu = [weakSelf buildArtworkMenu];
        }];
        a.state = (self.artworkStyle == i) ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:a];
    }
    return [UIMenu menuWithTitle:@"Album Artwork" children:actions];
}

- (void)applyArtworkStyle {
    CGFloat W = self.view.bounds.size.width;
    BOOL isCard = (self.artworkStyle == SMArtworkStyleRoundedCard);
    CGFloat targetSize = isCard ? (self.baseArtSize * 0.80) : self.baseArtSize;
    CGPoint center = CGPointMake(W / 2.0, self.baseArtY + self.baseArtSize * 0.5);

    self.artworkShadowView.bounds = CGRectMake(0, 0, targetSize, targetSize);
    self.artworkShadowView.center = center;
    self.artworkImageView.frame = self.artworkShadowView.bounds;
    self.vinylHoleView.center = CGPointMake(targetSize / 2.0, targetSize / 2.0);

    self.artworkShadowView.hidden = (self.artworkStyle == SMArtworkStyleNone);
    self.vinylHoleView.hidden = (self.artworkStyle != SMArtworkStyleSpinningVinyl);

    if (self.artworkStyle == SMArtworkStyleRound || self.artworkStyle == SMArtworkStyleSpinningVinyl) {
        self.artworkImageView.layer.cornerRadius = targetSize / 2.0;
    } else if (isCard) {
        self.artworkImageView.layer.cornerRadius = 16.0;
    }

    self.visualizerView.artworkCenter = center;
    self.visualizerView.artworkRadius = targetSize / 2.0;
    self.visualizerView.artworkIsRoundedCard = isCard;
    self.visualizerView.artworkCardSize = CGSizeMake(targetSize, targetSize);
    self.visualizerView.artworkCornerRadius = 16.0;

    BOOL classic = [SMAudioEngine sharedEngine].classicUIEnabled;
    self.reflectionImageView.hidden = (!classic || self.artworkStyle == SMArtworkStyleNone || self.artworkStyle == SMArtworkStyleSpinningVinyl);
    self.reflectionImageView.frame = CGRectMake((W - targetSize) / 2.0, self.baseArtY + self.baseArtSize * 0.5 + targetSize * 0.5 + 2, targetSize, 38);

    [self updateVinylSpinAnimation];
}

- (void)updateVinylSpinAnimation {
    CALayer *layer = self.artworkImageView.layer;
    BOOL shouldSpin = (self.artworkStyle == SMArtworkStyleSpinningVinyl && [SMAudioEngine sharedEngine].isPlaying);
    if (!shouldSpin) {
        [layer removeAnimationForKey:@"vinylSpin"];
        return;
    }
    if ([layer animationForKey:@"vinylSpin"] != nil) return;

    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = @0;
    spin.toValue = @(M_PI * 2.0);
    spin.duration = 14.0;
    spin.repeatCount = HUGE_VALF;
    spin.removedOnCompletion = NO;
    [layer addAnimation:spin forKey:@"vinylSpin"];
}

- (void)toggleCaffeine {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    eng.caffeineEnabled = !eng.caffeineEnabled;
    self.caffeineBtn.tintColor = eng.caffeineEnabled ? SMColorSystemYellow() : [UIColor colorWithWhite:1.0 alpha:0.65];
    [self updateTrackActionButtons];
}

- (UIButton *)makeSymbolButton:(NSString *)symbol size:(CGFloat)pt frame:(CGRect)frame action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    b.tintColor = [UIColor whiteColor];
    NSString *fallback = @"•";
    if ([symbol isEqualToString:@"backward.fill"]) fallback = @"⏮";
    else if ([symbol isEqualToString:@"forward.fill"]) fallback = @"⏭";
    else if ([symbol isEqualToString:@"shuffle"]) fallback = @"⇄";
    else if ([symbol isEqualToString:@"repeat"]) fallback = @"↻";
    SMSetButtonSymbolOrText(b, symbol, pt, UIFontWeightSemibold, fallback);
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
    return b;
}

- (void)vizMenuFallbackTapped:(UIButton *)sender {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Background Equalizer" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *posTitles = @[@"Position: Bottom", @"Position: Around Picture", @"Position: Hidden"];
    for (NSInteger i = 0; i < 3; i++) {
        [ac addAction:[UIAlertAction actionWithTitle:posTitles[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            self.visualizerView.position = (SMVisualizerPosition)i;
            [[NSUserDefaults standardUserDefaults] setInteger:i forKey:kSMVizPosKey];
        }]];
    }
    NSArray *styleTitles = @[@"Style: Bars", @"Style: Glow Rings"];
    for (NSInteger i = 0; i < 2; i++) {
        [ac addAction:[UIAlertAction actionWithTitle:styleTitles[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            self.visualizerView.style = (SMVisualizerStyle)i;
            [[NSUserDefaults standardUserDefaults] setInteger:i forKey:kSMVizStyleKey];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = sender;
        ac.popoverPresentationController.sourceRect = sender.bounds;
    }
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)artworkMenuFallbackTapped:(UIButton *)sender {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Album Artwork" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *titles = @[@"Round", @"Spinning Vinyl", @"Rounded Card", @"No Picture"];
    for (NSInteger i = 0; i < 4; i++) {
        [ac addAction:[UIAlertAction actionWithTitle:titles[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            self.artworkStyle = (SMArtworkStyle)i;
            [[NSUserDefaults standardUserDefaults] setInteger:i forKey:kSMArtworkStyleKey];
            [self applyArtworkStyle];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = sender;
        ac.popoverPresentationController.sourceRect = sender.bounds;
    }
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)moreFallbackTapped:(UIButton *)sender {
    SMTrack *track = [SMAudioEngine sharedEngine].currentTrack;
    if (!track) return;
    [SMTrackActions presentActionSheetForTrack:track fromViewController:self sourceView:sender];
}

- (void)refreshTrackAnimated { [self refreshTrack:YES]; }

- (void)refreshTrackMetadata {
    SMTrack *track = [SMAudioEngine sharedEngine].currentTrack;
    if (!track) return;
    self.titleLabel.text = track.title;
    self.artistLabel.text = track.artist;
    self.playsLabel.text = (track.listenCount == 1) ? @"1 play" : [NSString stringWithFormat:@"%ld plays", (long)track.listenCount];
    [self updateClassicCounter];
}

- (void)refreshTrack:(BOOL)animated {
    SMTrack *track = [SMAudioEngine sharedEngine].currentTrack;
    if (!track) return;

    self.titleLabel.text = track.title;
    self.artistLabel.text = track.artist;
    self.playsLabel.text = (track.listenCount == 1) ? @"1 play" : [NSString stringWithFormat:@"%ld plays", (long)track.listenCount];
    self.formatPill.text = track.formatBadge;

    if (track.artwork) {
        self.artworkImageView.image = track.artwork;
        self.reflectionImageView.image = track.artwork;
    } else {
        SMSetArtworkPlaceholder(self.artworkImageView, [UIColor colorWithWhite:1.0 alpha:0.6], 56);
        self.reflectionImageView.image = nil;
    }

    [self.visualizerView updateWithPrimaryColor:track.primaryColor
                                 secondaryColor:track.secondaryColor
                                      deepColor:track.deepColor
                                       animated:animated];
    [self updateTrackActionButtons];
    [self updateClassicCounter];
    [self updateTimeLabels];
}

- (void)updateTrackActionButtons {
    SMTrack *track = [SMAudioEngine sharedEngine].currentTrack;
    if (!track) return;
    SMSetButtonSymbolOrText(self.favBtn, track.isFavorite ? @"heart.fill" : @"heart", 19, UIFontWeightSemibold, track.isFavorite ? @"♥" : @"♡");
    self.favBtn.tintColor = track.isFavorite ? SMColorSystemPink() : [UIColor colorWithWhite:1.0 alpha:0.65];
    if (@available(iOS 14.0, *)) {
        self.moreBtn.menu = [SMTrackActions actionMenuForTrack:track fromViewController:self sourceView:self.moreBtn];
    }
}

- (void)favoriteTapped {
    SMTrack *track = [SMAudioEngine sharedEngine].currentTrack;
    if (!track) return;
    [[SMAudioEngine sharedEngine] toggleFavoriteForTrack:track];
}

- (void)refreshPlaybackState {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    SMSetButtonSymbolOrText(self.playPauseBtn, eng.isPlaying ? @"pause.fill" : @"play.fill", 40, UIFontWeightBold, eng.isPlaying ? @"❚❚" : @"▶");
    self.shuffleBtn.tintColor = eng.shuffleEnabled ? SMColorSystemPink() : [UIColor colorWithWhite:1.0 alpha:0.6];
    NSString *repSym = (eng.repeatMode == SMRepeatModeOne) ? @"repeat.1" : @"repeat";
    NSString *repFallback = (eng.repeatMode == SMRepeatModeOne) ? @"↻1" : @"↻";
    SMSetButtonSymbolOrText(self.repeatBtn, repSym, 18, UIFontWeightSemibold, repFallback);
    self.repeatBtn.tintColor = (eng.repeatMode != SMRepeatModeOff) ? SMColorSystemPink() : [UIColor colorWithWhite:1.0 alpha:0.6];

    self.caffeineBtn.tintColor = eng.caffeineEnabled ? SMColorSystemYellow() : [UIColor colorWithWhite:1.0 alpha:0.65];
    self.speakerBlockBtn.tintColor = eng.blockInternalSpeaker ? [UIColor colorWithRed:1.0 green:0.35 blue:0.30 alpha:1.0] : [UIColor colorWithWhite:1.0 alpha:0.65];
    [self updateTrackActionButtons];

    CGFloat targetScale = eng.isPlaying ? 1.0 : 0.88;
    [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.72 initialSpringVelocity:0.3 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.artworkShadowView.transform = CGAffineTransformMakeScale(targetScale, targetScale);
    } completion:nil];
    [self updateVinylSpinAnimation];
}

- (NSString *)formatTime:(NSTimeInterval)t {
    if (t < 0 || isnan(t)) t = 0;
    int total = (int)round(t);
    return [NSString stringWithFormat:@"%d:%02d", total / 60, total % 60];
}

- (void)updateTimeLabels {
    if (self.isScrubbing) return;
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    NSTimeInterval cur = [eng currentTime];
    NSTimeInterval dur = [eng duration];
    self.scrubber.maximumValue = (float)(dur > 0 ? dur : 1.0);
    self.scrubber.value = (float)cur;
    self.elapsedLabel.text = [self formatTime:cur];
    self.remainingLabel.text = [NSString stringWithFormat:@"-%@", [self formatTime:MAX(0, dur - cur)]];
    [self updateRouteLabel];
}

- (void)scrubBegin { self.isScrubbing = YES; }
- (void)scrubChanged { self.elapsedLabel.text = [self formatTime:self.scrubber.value]; }
- (void)scrubEnd {
    self.isScrubbing = NO;
    [[SMAudioEngine sharedEngine] seekToTime:self.scrubber.value];
}

- (void)scrubberTapped:(UITapGestureRecognizer *)tap {
    if (tap.state != UIGestureRecognizerStateEnded) return;
    if (self.scrubber.isTracking || self.isScrubbing) return;
    CGFloat maxVal = self.scrubber.maximumValue;
    CGFloat minVal = self.scrubber.minimumValue;
    if (maxVal <= minVal) return;

    CGPoint pt = [tap locationInView:self.scrubber];
    CGRect trackRect = [self.scrubber trackRectForBounds:self.scrubber.bounds];
    if (trackRect.size.width <= 0) return;
    CGFloat frac = fmax(0.0, fmin(1.0, (pt.x - trackRect.origin.x) / trackRect.size.width));
    float newVal = minVal + (float)frac * (maxVal - minVal);
    [self.scrubber setValue:newVal animated:YES];
    self.elapsedLabel.text = [self formatTime:newVal];
    self.remainingLabel.text = [NSString stringWithFormat:@"-%@", [self formatTime:MAX(0, maxVal - newVal)]];
    [[SMAudioEngine sharedEngine] seekToTime:newVal];
}

- (void)playPauseTapped { [[SMAudioEngine sharedEngine] togglePlayPause]; }
- (void)nextTapped { [[SMAudioEngine sharedEngine] nextTrack]; }
- (void)prevTapped { [[SMAudioEngine sharedEngine] previousTrack]; }

- (void)shuffleTapped {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    eng.shuffleEnabled = !eng.shuffleEnabled;
    [self refreshPlaybackState];
}

- (void)repeatTapped {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    eng.repeatMode = (SMRepeatMode)((eng.repeatMode + 1) % 3);
    [self refreshPlaybackState];
}

- (void)openEQ {
    SMEqualizerViewController *eq = [[SMEqualizerViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:eq];
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = nav.sheetPresentationController;
        sheet.detents = @[[UISheetPresentationControllerDetent largeDetent]];
        sheet.prefersGrabberVisible = YES;
    }
    [self presentViewController:nav animated:YES completion:nil];
}

@end
