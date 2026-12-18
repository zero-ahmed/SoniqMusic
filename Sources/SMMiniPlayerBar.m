#import "SMMiniPlayerBar.h"
#import "SMAudioEngine.h"

@interface SMMiniPlayerBar ()
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIImageView *artworkView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UIButton *prevBtn;
@property (nonatomic, strong) UIButton *playPauseBtn;
@property (nonatomic, strong) UIButton *nextBtn;
@property (nonatomic, strong) UIView *progressTrack;
@property (nonatomic, strong) UIView *progressFill;
@property (nonatomic, strong) NSTimer *progressTimer;
@end

@implementation SMMiniPlayerBar

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.layer.cornerRadius = 14.0;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.16f;
        self.layer.shadowRadius = 12.0;
        self.layer.shadowOffset = CGSizeMake(0, 4);

        _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
        _blurView.layer.cornerRadius = 14.0;
        _blurView.layer.masksToBounds = YES;
        [self addSubview:_blurView];

        _artworkView = [[UIImageView alloc] init];
        _artworkView.layer.cornerRadius = 8.0;
        _artworkView.layer.masksToBounds = YES;
        _artworkView.contentMode = UIViewContentModeScaleAspectFill;
        _artworkView.backgroundColor = [UIColor secondarySystemFillColor];
        [_blurView.contentView addSubview:_artworkView];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        _titleLabel.textColor = [UIColor labelColor];
        [_blurView.contentView addSubview:_titleLabel];

        _artistLabel = [[UILabel alloc] init];
        _artistLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
        _artistLabel.textColor = [UIColor secondaryLabelColor];
        [_blurView.contentView addSubview:_artistLabel];

        _prevBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        _prevBtn.tintColor = [UIColor labelColor];
        if (@available(iOS 13.0, *)) {
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIFontWeightSemibold];
            [_prevBtn setImage:[UIImage systemImageNamed:@"backward.fill" withConfiguration:cfg] forState:UIControlStateNormal];
        }
        [_prevBtn addTarget:self action:@selector(prevTapped) forControlEvents:UIControlEventTouchUpInside];
        [_blurView.contentView addSubview:_prevBtn];

        _playPauseBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        _playPauseBtn.tintColor = [UIColor labelColor];
        [_playPauseBtn addTarget:self action:@selector(playPauseTapped) forControlEvents:UIControlEventTouchUpInside];
        [_blurView.contentView addSubview:_playPauseBtn];

        _nextBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        _nextBtn.tintColor = [UIColor labelColor];
        if (@available(iOS 13.0, *)) {
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIFontWeightSemibold];
            [_nextBtn setImage:[UIImage systemImageNamed:@"forward.fill" withConfiguration:cfg] forState:UIControlStateNormal];
        }
        [_nextBtn addTarget:self action:@selector(nextTapped) forControlEvents:UIControlEventTouchUpInside];
        [_blurView.contentView addSubview:_nextBtn];

        _progressTrack = [[UIView alloc] init];
        _progressTrack.backgroundColor = [UIColor separatorColor];
        [_blurView.contentView addSubview:_progressTrack];

        _progressFill = [[UIView alloc] init];
        _progressFill.backgroundColor = [UIColor systemPinkColor];
        [_progressTrack addSubview:_progressFill];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(barTapped)];
        [_blurView.contentView addGestureRecognizer:tap];

        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh) name:SMAudioEngineDidChangeTrackNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh) name:SMAudioEngineDidChangePlaybackStateNotification object:nil];

        _progressTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(updateProgress) userInfo:nil repeats:YES];
        [self refresh];
    }
    return self;
}

- (void)dealloc {
    [_progressTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width;
    CGFloat H = self.bounds.size.height;
    _blurView.frame = self.bounds;
    _artworkView.frame = CGRectMake(10, (H - 42) / 2.0, 42, 42);
    _nextBtn.frame = CGRectMake(W - 40, (H - 36) / 2.0, 32, 36);
    _playPauseBtn.frame = CGRectMake(W - 76, (H - 36) / 2.0, 34, 36);
    _prevBtn.frame = CGRectMake(W - 112, (H - 36) / 2.0, 32, 36);
    CGFloat textX = 62;
    CGFloat textW = MAX(0, W - 112 - textX - 6);
    _titleLabel.frame = CGRectMake(textX, 12, textW, 18);
    _artistLabel.frame = CGRectMake(textX, 31, textW, 15);
    _progressTrack.frame = CGRectMake(0, H - 2.5, W, 2.5);
    [self updateProgress];
}

- (void)refresh {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    SMTrack *track = eng.currentTrack;
    self.hidden = (track == nil);
    if (!track) return;

    self.titleLabel.text = track.title;
    self.artistLabel.text = [NSString stringWithFormat:@"%@ • %@", track.artist, track.formatBadge];
    if (track.artwork) {
        self.artworkView.image = track.artwork;
    } else if (@available(iOS 13.0, *)) {
        self.artworkView.image = [UIImage systemImageNamed:@"music.note"];
        self.artworkView.tintColor = track.primaryColor ?: [UIColor systemPinkColor];
    }
    self.progressFill.backgroundColor = track.primaryColor ?: [UIColor systemPinkColor];

    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIFontWeightBold];
        NSString *sym = eng.isPlaying ? @"pause.fill" : @"play.fill";
        [self.playPauseBtn setImage:[UIImage systemImageNamed:sym withConfiguration:cfg] forState:UIControlStateNormal];
    }
    [self updateProgress];
}

- (void)updateProgress {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    NSTimeInterval dur = [eng duration];
    CGFloat frac = (dur > 0) ? fmax(0.0, fmin(1.0, [eng currentTime] / dur)) : 0.0;
    self.progressFill.frame = CGRectMake(0, 0, self.progressTrack.bounds.size.width * frac, self.progressTrack.bounds.size.height);
}

- (void)prevTapped {
    [[SMAudioEngine sharedEngine] previousTrack];
}

- (void)playPauseTapped {
    [[SMAudioEngine sharedEngine] togglePlayPause];
}

- (void)nextTapped {
    [[SMAudioEngine sharedEngine] nextTrack];
}

- (void)barTapped {
    if (self.onTap) self.onTap();
}

@end
