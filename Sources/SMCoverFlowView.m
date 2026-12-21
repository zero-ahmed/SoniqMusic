#import "SMCoverFlowView.h"
#import "SMAudioEngine.h"
#import "SMCompat.h"
#import <QuartzCore/QuartzCore.h>

@interface SMCoverFlowItemView : UIView
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UIImageView *reflectionView;
@property (nonatomic, strong) CAGradientLayer *reflectionMask;
@property (nonatomic, assign) NSInteger trackIndex;
@end

@implementation SMCoverFlowItemView

- (instancetype)initWithSize:(CGFloat)size {
    self = [super initWithFrame:CGRectMake(0, 0, size, size * 1.55)];
    if (self) {
        self.layer.doubleSided = NO;

        _coverView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, size, size)];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.backgroundColor = [UIColor colorWithWhite:0.14 alpha:1.0];
        _coverView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
        _coverView.layer.borderWidth = 1.0;
        [self addSubview:_coverView];

        _reflectionView = [[UIImageView alloc] initWithFrame:CGRectMake(0, size + 2, size, size * 0.52)];
        _reflectionView.contentMode = UIViewContentModeScaleAspectFill;
        _reflectionView.clipsToBounds = YES;
        _reflectionView.transform = CGAffineTransformMakeScale(1.0, -1.0);
        _reflectionView.alpha = 0.34;
        [self addSubview:_reflectionView];

        _reflectionMask = [CAGradientLayer layer];
        _reflectionMask.frame = _reflectionView.bounds;
        _reflectionMask.colors = @[
            (id)[UIColor colorWithWhite:0.0 alpha:0.0].CGColor,
            (id)[UIColor colorWithWhite:0.0 alpha:0.95].CGColor
        ];
        _reflectionMask.startPoint = CGPointMake(0.5, 0.0);
        _reflectionMask.endPoint = CGPointMake(0.5, 1.0);
        _reflectionView.layer.mask = _reflectionMask;
    }
    return self;
}

@end

@interface SMCoverFlowView ()
@property (nonatomic, strong) UIView *stageView;
@property (nonatomic, strong) NSMutableArray<SMCoverFlowItemView *> *itemViews;
@property (nonatomic, strong) NSArray<SMTrack *> *tracks;
@property (nonatomic, assign) CGFloat scrollIndex;
@property (nonatomic, assign) CGFloat dragStartIndex;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UIButton *playPauseBtn;
@property (nonatomic, strong) UIButton *prevBtn;
@property (nonatomic, strong) UIButton *nextBtn;
@property (nonatomic, strong) UIButton *closeBtn;
@property (nonatomic, strong) CAGradientLayer *bgGrad;
@property (nonatomic, strong) CADisplayLink *snapLink;
@property (nonatomic, assign) CGFloat targetIndex;
@end

@implementation SMCoverFlowView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.clipsToBounds = YES;

        // Deep iOS 5 glossy obsidian floor background
        _bgGrad = [CAGradientLayer layer];
        _bgGrad.colors = @[
            (id)[UIColor colorWithWhite:0.03 alpha:1.0].CGColor,
            (id)[UIColor colorWithWhite:0.07 alpha:1.0].CGColor,
            (id)[UIColor colorWithWhite:0.13 alpha:1.0].CGColor,
            (id)[UIColor colorWithWhite:0.02 alpha:1.0].CGColor
        ];
        _bgGrad.locations = @[@0.0, @0.54, @0.60, @1.0];
        _bgGrad.frame = self.bounds;
        [self.layer addSublayer:_bgGrad];

        _stageView = [[UIView alloc] initWithFrame:self.bounds];
        _stageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        CATransform3D persp = CATransform3DIdentity;
        persp.m34 = -1.0 / 900.0;
        _stageView.layer.sublayerTransform = persp;
        [self addSubview:_stageView];

        _itemViews = [NSMutableArray array];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _titleLabel.textColor = [UIColor whiteColor];
        _titleLabel.font = [UIFont boldSystemFontOfSize:17];
        _titleLabel.shadowColor = [UIColor blackColor];
        _titleLabel.shadowOffset = CGSizeMake(0, -1);
        [self addSubview:_titleLabel];

        _artistLabel = [[UILabel alloc] init];
        _artistLabel.textAlignment = NSTextAlignmentCenter;
        _artistLabel.textColor = [UIColor colorWithWhite:0.78 alpha:1.0];
        _artistLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        [self addSubview:_artistLabel];

        _prevBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        _prevBtn.tintColor = [UIColor whiteColor];
        SMSetButtonSymbolOrText(_prevBtn, @"backward.fill", 22, UIFontWeightBold, @"⏮");
        [_prevBtn addTarget:self action:@selector(prevTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_prevBtn];

        _playPauseBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        _playPauseBtn.tintColor = [UIColor whiteColor];
        [_playPauseBtn addTarget:self action:@selector(playPauseTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_playPauseBtn];

        _nextBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        _nextBtn.tintColor = [UIColor whiteColor];
        SMSetButtonSymbolOrText(_nextBtn, @"forward.fill", 22, UIFontWeightBold, @"⏭");
        [_nextBtn addTarget:self action:@selector(nextTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_nextBtn];

        _closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        _closeBtn.tintColor = [UIColor colorWithWhite:0.9 alpha:1.0];
        SMSetButtonSymbolOrText(_closeBtn, @"xmark.circle.fill", 22, UIFontWeightSemibold, @"✕");
        [_closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_closeBtn];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        [self addGestureRecognizer:pan];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
        [self addGestureRecognizer:tap];
    }
    return self;
}

- (void)dealloc {
    [_snapLink invalidate];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width;
    CGFloat H = self.bounds.size.height;
    _bgGrad.frame = self.bounds;

    _closeBtn.frame = CGRectMake(W - 52, 16, 36, 36);
    _titleLabel.frame = CGRectMake(32, H - 72, W - 64, 22);
    _artistLabel.frame = CGRectMake(32, H - 49, W - 64, 18);

    CGFloat btnY = H - 30;
    _playPauseBtn.frame = CGRectMake((W - 44) / 2.0, btnY - 12, 44, 34);
    _prevBtn.frame = CGRectMake(W / 2.0 - 94, btnY - 12, 40, 34);
    _nextBtn.frame = CGRectMake(W / 2.0 + 54, btnY - 12, 40, 34);

    [self layoutCovers];
}

- (void)reloadTracks:(NSArray<SMTrack *> *)tracks selectedIndex:(NSInteger)index {
    for (UIView *v in self.itemViews) {
        [v removeFromSuperview];
    }
    [self.itemViews removeAllObjects];
    self.tracks = tracks ?: @[];

    CGFloat coverSize = fmin(self.bounds.size.height * 0.56, 220.0);
    if (coverSize < 120.0) coverSize = 180.0;

    for (NSInteger i = 0; i < (NSInteger)self.tracks.count; i++) {
        SMTrack *t = self.tracks[i];
        SMCoverFlowItemView *item = [[SMCoverFlowItemView alloc] initWithSize:coverSize];
        item.trackIndex = i;
        if (t.artwork) {
            item.coverView.image = t.artwork;
            item.reflectionView.image = t.artwork;
        } else {
            SMSetArtworkPlaceholder(item.coverView, t.primaryColor ?: [UIColor colorWithWhite:0.7 alpha:1.0], 48);
            item.reflectionView.image = nil;
        }
        [self.stageView addSubview:item];
        [self.itemViews addObject:item];
    }

    self.scrollIndex = (self.tracks.count > 0) ? fmax(0.0, fmin((CGFloat)(self.tracks.count - 1), (CGFloat)index)) : 0.0;
    [self layoutCovers];
    [self updateCenterLabels];
    [self updatePlaybackState];
}

- (void)layoutCovers {
    if (!self.itemViews.count) return;
    CGFloat W = self.bounds.size.width;
    CGFloat H = self.bounds.size.height;
    CGFloat centerX = W / 2.0;
    CGFloat centerY = H * 0.44;
    CGFloat coverSize = self.itemViews.firstObject.bounds.size.width;
    CGFloat sideSpacing = coverSize * 0.34;
    CGFloat sideOffset = coverSize * 0.72;
    CGFloat maxAngle = 1.08; // ~62 degrees classic iOS 5 Cover Flow tilt

    for (SMCoverFlowItemView *item in self.itemViews) {
        CGFloat d = (CGFloat)item.trackIndex - self.scrollIndex;
        CGFloat absD = fabs(d);

        // Hide very distant items for smooth 60fps
        item.hidden = (absD > 8.0);
        if (item.hidden) continue;

        CGFloat clamped = fmax(-1.0, fmin(1.0, d));
        CGFloat x = centerX + clamped * sideOffset;
        if (absD > 1.0) {
            x += (d > 0 ? 1.0 : -1.0) * (absD - 1.0) * sideSpacing;
        }
        CGFloat z = -fmin(absD, 1.0) * 165.0 - fmax(0.0, absD - 1.0) * 12.0;
        CGFloat angle = -clamped * maxAngle;

        CATransform3D t = CATransform3DIdentity;
        t = CATransform3DTranslate(t, x - centerX, 0, z);
        t = CATransform3DRotate(t, angle, 0.0, 1.0, 0.0);

        item.center = CGPointMake(centerX, centerY + coverSize * 0.12);
        item.layer.transform = t;
        item.layer.zPosition = -absD * 10.0;
        item.alpha = fmax(0.35, 1.0 - fmax(0.0, absD - 4.0) * 0.16);
    }
}

- (void)updateCenterLabels {
    if (!self.tracks.count) {
        self.titleLabel.text = @"No Songs";
        self.artistLabel.text = @"";
        return;
    }
    NSInteger idx = (NSInteger)llround(fmax(0.0, fmin((CGFloat)(self.tracks.count - 1), self.scrollIndex)));
    SMTrack *t = self.tracks[idx];
    self.titleLabel.text = t.title ?: @"Unknown";
    self.artistLabel.text = t.artist ?: @"Offline";
}

- (void)updatePlaybackState {
    BOOL playing = [SMAudioEngine sharedEngine].isPlaying;
    SMSetButtonSymbolOrText(self.playPauseBtn, playing ? @"pause.fill" : @"play.fill", 26, UIFontWeightBold, playing ? @"❚❚" : @"▶");
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    if (!self.tracks.count) return;
    if (pan.state == UIGestureRecognizerStateBegan) {
        [self stopSnap];
        self.dragStartIndex = self.scrollIndex;
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        CGFloat dx = [pan translationInView:self].x;
        self.scrollIndex = fmax(-0.35, fmin((CGFloat)self.tracks.count - 0.65, self.dragStartIndex - dx / 135.0));
        [self layoutCovers];
        [self updateCenterLabels];
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        CGFloat vx = [pan velocityInView:self].x;
        CGFloat projected = self.scrollIndex - vx / 950.0;
        self.targetIndex = fmax(0.0, fmin((CGFloat)(self.tracks.count - 1), round(projected)));
        [self startSnap];
    }
}

- (void)handleTap:(UITapGestureRecognizer *)tap {
    if (!self.tracks.count) return;
    CGPoint pt = [tap locationInView:self];
    CGFloat W = self.bounds.size.width;
    if (pt.x > W * 0.30 && pt.x < W * 0.70) {
        NSInteger idx = (NSInteger)llround(fmax(0.0, fmin((CGFloat)(self.tracks.count - 1), self.scrollIndex)));
        SMAudioEngine *eng = [SMAudioEngine sharedEngine];
        if (eng.currentIndex == idx) {
            [eng togglePlayPause];
        } else {
            [eng playTrackAtIndex:idx];
        }
        [self updatePlaybackState];
    } else if (pt.x <= W * 0.30) {
        self.targetIndex = fmax(0.0, round(self.scrollIndex) - 1.0);
        [self startSnap];
    } else {
        self.targetIndex = fmin((CGFloat)(self.tracks.count - 1), round(self.scrollIndex) + 1.0);
        [self startSnap];
    }
}

- (void)startSnap {
    [self stopSnap];
    self.snapLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(snapTick)];
    [self.snapLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)stopSnap {
    [self.snapLink invalidate];
    self.snapLink = nil;
}

- (void)snapTick {
    CGFloat diff = self.targetIndex - self.scrollIndex;
    if (fabs(diff) < 0.005) {
        self.scrollIndex = self.targetIndex;
        [self stopSnap];
    } else {
        self.scrollIndex += diff * 0.22;
    }
    [self layoutCovers];
    [self updateCenterLabels];
}

- (void)playPauseTapped {
    NSInteger idx = (NSInteger)llround(fmax(0.0, fmin((CGFloat)(self.tracks.count - 1), self.scrollIndex)));
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    if (eng.currentIndex != idx && self.tracks.count > 0) {
        [eng playTrackAtIndex:idx];
    } else {
        [eng togglePlayPause];
    }
    [self updatePlaybackState];
}

- (void)prevTapped {
    [[SMAudioEngine sharedEngine] previousTrack];
    self.targetIndex = fmax(0.0, (CGFloat)[SMAudioEngine sharedEngine].currentIndex);
    [self startSnap];
}

- (void)nextTapped {
    [[SMAudioEngine sharedEngine] nextTrack];
    self.targetIndex = fmax(0.0, (CGFloat)[SMAudioEngine sharedEngine].currentIndex);
    [self startSnap];
}

- (void)closeTapped {
    if (self.onDismiss) self.onDismiss();
}

@end
