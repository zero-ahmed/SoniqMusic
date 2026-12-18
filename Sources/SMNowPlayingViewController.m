#import "SMNowPlayingViewController.h"
#import "SMAudioEngine.h"
#import "SMVisualizerView.h"
#import "SMEqualizerViewController.h"
#import "SMTrackActions.h"
#import "SMCompat.h"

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
@property (nonatomic, strong) UIView *grabberPill;
@property (nonatomic, strong) UILabel *formatPill;
@property (nonatomic, strong) UIButton *artworkStyleBtn;
@property (nonatomic, strong) UIButton *caffeineBtn;
@property (nonatomic, strong) UIButton *vizModeBtn;
@property (nonatomic, strong) UIButton *eqBtn;
@property (nonatomic, assign) CGFloat baseArtSize;
@property (nonatomic, assign) CGFloat baseArtY;

@property (nonatomic, strong) UIView *artworkShadowView;
@property (nonatomic, strong) UIImageView *artworkImageView;
@property (nonatomic, strong) UIView *vinylHoleView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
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

    _grabberPill = [[UIView alloc] initWithFrame:CGRectMake((W - 40) / 2.0, 12, 40, 5)];
    _grabberPill.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.35];
    _grabberPill.layer.cornerRadius = 2.5;
    [self.view addSubview:_grabberPill];

    _formatPill = [[UILabel alloc] initWithFrame:CGRectMake(20, 26, 68, 24)];
    _formatPill.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
    _formatPill.textAlignment = NSTextAlignmentCenter;
    _formatPill.textColor = [UIColor whiteColor];
    _formatPill.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.16];
    _formatPill.layer.cornerRadius = 12;
    _formatPill.layer.masksToBounds = YES;
    [self.view addSubview:_formatPill];

    _eqBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _eqBtn.frame = CGRectMake(W - 56, 22, 36, 36);
    _eqBtn.tintColor = [UIColor whiteColor];
    SMSetButtonSymbolOrText(_eqBtn, @"slider.vertical.3", 18, UIFontWeightSemibold, @"EQ");
    [_eqBtn addTarget:self action:@selector(openEQ) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_eqBtn];

    _vizModeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _vizModeBtn.frame = CGRectMake(W - 98, 22, 36, 36);
    _vizModeBtn.tintColor = [UIColor whiteColor];
    SMSetButtonSymbolOrText(_vizModeBtn, @"waveform", 18, UIFontWeightSemibold, @"≈");
    if (@available(iOS 14.0, *)) {
        _vizModeBtn.showsMenuAsPrimaryAction = YES;
        _vizModeBtn.menu = [self buildVisualizerMenu];
    } else {
        [_vizModeBtn addTarget:self action:@selector(vizMenuFallbackTapped:) forControlEvents:UIControlEventTouchUpInside];
    }
    [self.view addSubview:_vizModeBtn];

    _artworkStyleBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _artworkStyleBtn.frame = CGRectMake(W - 140, 22, 36, 36);
    _artworkStyleBtn.tintColor = [UIColor whiteColor];
    SMSetButtonSymbolOrText(_artworkStyleBtn, @"circle.inset.filled", 18, UIFontWeightSemibold, @"◉");
    if (@available(iOS 14.0, *)) {
        _artworkStyleBtn.showsMenuAsPrimaryAction = YES;
        _artworkStyleBtn.menu = [self buildArtworkMenu];
    } else {
        [_artworkStyleBtn addTarget:self action:@selector(artworkMenuFallbackTapped:) forControlEvents:UIControlEventTouchUpInside];
    }
    [self.view addSubview:_artworkStyleBtn];

    _caffeineBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _caffeineBtn.frame = CGRectMake(W - 182, 22, 36, 36);
    SMSetButtonSymbolOrText(_caffeineBtn, @"cup.and.saucer.fill", 17, UIFontWeightSemibold, @"☕");
    [_caffeineBtn addTarget:self action:@selector(toggleCaffeine) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_caffeineBtn];

    CGFloat artSize = fmin(W - 104.0, H * 0.36);
    CGFloat artY = 76.0;
    _baseArtSize = artSize;
    _baseArtY = artY;
    _artworkShadowView = [[UIView alloc] initWithFrame:CGRectMake((W - artSize) / 2.0, artY, artSize, artSize)];
    _artworkShadowView.layer.shadowColor = [UIColor blackColor].CGColor;
    _artworkShadowView.layer.shadowOpacity = 0.45f;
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

    _visualizerView.artworkCenter = _artworkShadowView.center;
    _visualizerView.artworkRadius = artSize / 2.0;

    CGFloat infoY = artY + artSize + 36.0;
    _titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, infoY, W - 122, 28)];
    _titleLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    _titleLabel.textColor = [UIColor whiteColor];
    [self.view addSubview:_titleLabel];

    _artistLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, infoY + 30, W - 122, 22)];
    _artistLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    _artistLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.75];
    [self.view addSubview:_artistLabel];

    _favBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _favBtn.frame = CGRectMake(W - 96, infoY + 8, 34, 34);
    _favBtn.tintColor = [UIColor colorWithWhite:1.0 alpha:0.65];
    SMSetButtonSymbolOrText(_favBtn, @"heart", 19, UIFontWeightSemibold, @"♡");
    [_favBtn addTarget:self action:@selector(favoriteTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_favBtn];

    _moreBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _moreBtn.frame = CGRectMake(W - 56, infoY + 8, 34, 34);
    _moreBtn.tintColor = [UIColor whiteColor];
    SMSetButtonSymbolOrText(_moreBtn, @"ellipsis.circle.fill", 20, UIFontWeightSemibold, @"•••");
    if (@available(iOS 14.0, *)) {
        _moreBtn.showsMenuAsPrimaryAction = YES;
    } else {
        [_moreBtn addTarget:self action:@selector(moreFallbackTapped:) forControlEvents:UIControlEventTouchUpInside];
    }
    [self.view addSubview:_moreBtn];

    CGFloat scrubY = infoY + 70.0;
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

    CGFloat ctrlY = scrubY + 62.0;
    _playPauseBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _playPauseBtn.frame = CGRectMake((W - 64) / 2.0, ctrlY, 64, 64);
    _playPauseBtn.tintColor = [UIColor whiteColor];
    [_playPauseBtn addTarget:self action:@selector(playPauseTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_playPauseBtn];

    _prevBtn = [self makeSymbolButton:@"backward.fill" size:28 frame:CGRectMake(W / 2.0 - 110, ctrlY + 10, 48, 44) action:@selector(prevTapped)];
    _nextBtn = [self makeSymbolButton:@"forward.fill" size:28 frame:CGRectMake(W / 2.0 + 62, ctrlY + 10, 48, 44) action:@selector(nextTapped)];
    _shuffleBtn = [self makeSymbolButton:@"shuffle" size:18 frame:CGRectMake(24, ctrlY + 14, 40, 36) action:@selector(shuffleTapped)];
    _repeatBtn = [self makeSymbolButton:@"repeat" size:18 frame:CGRectMake(W - 64, ctrlY + 14, 40, 36) action:@selector(repeatTapped)];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshTrackAnimated) name:SMAudioEngineDidChangeTrackNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshPlaybackState) name:SMAudioEngineDidChangePlaybackStateNotification object:nil];

    [self applyArtworkStyle];
    [self refreshTrack:NO];
    [self refreshPlaybackState];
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

    [self.artworkImageView.layer removeAnimationForKey:@"vinylSpin"];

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

    if (self.artworkStyle == SMArtworkStyleSpinningVinyl && [SMAudioEngine sharedEngine].isPlaying) {
        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.fromValue = @0;
        spin.toValue = @(M_PI * 2.0);
        spin.duration = 14.0;
        spin.repeatCount = HUGE_VALF;
        [self.artworkImageView.layer addAnimation:spin forKey:@"vinylSpin"];
    }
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

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.visualizerView.active = YES;
    if (!self.uiTimer) {
        self.uiTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(updateTimeLabels) userInfo:nil repeats:YES];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.visualizerView.active = NO;
    [self.uiTimer invalidate];
    self.uiTimer = nil;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)refreshTrackAnimated { [self refreshTrack:YES]; }

- (void)refreshTrack:(BOOL)animated {
    SMTrack *track = [SMAudioEngine sharedEngine].currentTrack;
    if (!track) return;

    self.titleLabel.text = track.title;
    self.artistLabel.text = track.artist;
    self.formatPill.text = track.formatBadge;

    if (track.artwork) {
        self.artworkImageView.image = track.artwork;
    } else {
        SMSetArtworkPlaceholder(self.artworkImageView, [UIColor colorWithWhite:1.0 alpha:0.6], 56);
    }

    [self.visualizerView updateWithPrimaryColor:track.primaryColor
                                 secondaryColor:track.secondaryColor
                                      deepColor:track.deepColor
                                       animated:animated];
    [self updateTrackActionButtons];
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
    [self updateTrackActionButtons];

    CGFloat targetScale = eng.isPlaying ? 1.0 : 0.88;
    [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.72 initialSpringVelocity:0.3 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.artworkShadowView.transform = CGAffineTransformMakeScale(targetScale, targetScale);
    } completion:nil];
    [self applyArtworkStyle];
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
