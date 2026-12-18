#import "SMVideoImportViewController.h"
#import "SMAudioEngine.h"
#import "SMTrack.h"
#import "SMCompat.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#pragma mark - Dual-Thumb Range Slider (SMRangeSlider)

@interface SMRangeSlider : UIControl
@property (nonatomic, assign) double minimumValue;
@property (nonatomic, assign) double maximumValue;
@property (nonatomic, assign) double lowerValue;
@property (nonatomic, assign) double upperValue;
@property (nonatomic, assign) double playheadValue;
@property (nonatomic, assign) BOOL showPlayhead;
@property (nonatomic, assign, readonly) NSInteger activeHandle; // 0 none, 1 lower, 2 upper
@end

@interface SMRangeSlider ()
@property (nonatomic, assign) NSInteger activeHandle;
@property (nonatomic, strong) UIView *trackBg;
@property (nonatomic, strong) UIView *trackActive;
@property (nonatomic, strong) UIView *playheadLine;
@property (nonatomic, strong) UIView *lowerThumb;
@property (nonatomic, strong) UIView *upperThumb;
@end

@implementation SMRangeSlider

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _minimumValue = 0.0;
        _maximumValue = 1.0;
        _lowerValue = 0.0;
        _upperValue = 1.0;

        _trackBg = [[UIView alloc] init];
        _trackBg.backgroundColor = SMColorTertiarySystemFill();
        _trackBg.layer.cornerRadius = 3.0;
        _trackBg.userInteractionEnabled = NO;
        [self addSubview:_trackBg];

        _trackActive = [[UIView alloc] init];
        _trackActive.backgroundColor = SMColorSystemPink();
        _trackActive.layer.cornerRadius = 3.0;
        _trackActive.userInteractionEnabled = NO;
        [self addSubview:_trackActive];

        _playheadLine = [[UIView alloc] init];
        _playheadLine.backgroundColor = SMColorLabel();
        _playheadLine.layer.cornerRadius = 1.5;
        _playheadLine.hidden = YES;
        _playheadLine.userInteractionEnabled = NO;
        [self addSubview:_playheadLine];

        _lowerThumb = [self makeThumbView];
        _upperThumb = [self makeThumbView];
        [self addSubview:_lowerThumb];
        [self addSubview:_upperThumb];
    }
    return self;
}

- (UIView *)makeThumbView {
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 22, 34)];
    v.backgroundColor = [UIColor whiteColor];
    v.layer.cornerRadius = 8.0;
    v.layer.borderWidth = 2.0;
    v.layer.borderColor = SMColorSystemPink().CGColor;
    v.layer.shadowColor = [UIColor blackColor].CGColor;
    v.layer.shadowOpacity = 0.22f;
    v.layer.shadowRadius = 4.0;
    v.layer.shadowOffset = CGSizeMake(0, 2);
    v.userInteractionEnabled = NO;

    UIView *grip = [[UIView alloc] initWithFrame:CGRectMake(9.5, 9, 3, 16)];
    grip.backgroundColor = SMColorSystemPink();
    grip.layer.cornerRadius = 1.5;
    [v addSubview:grip];
    return v;
}

- (CGFloat)xForValue:(double)val {
    CGFloat pad = 14.0;
    CGFloat usable = MAX(1.0, self.bounds.size.width - pad * 2.0);
    double span = MAX(0.001, self.maximumValue - self.minimumValue);
    double frac = fmax(0.0, fmin(1.0, (val - self.minimumValue) / span));
    return pad + (CGFloat)frac * usable;
}

- (double)valueForX:(CGFloat)x {
    CGFloat pad = 14.0;
    CGFloat usable = MAX(1.0, self.bounds.size.width - pad * 2.0);
    double frac = fmax(0.0, fmin(1.0, (x - pad) / usable));
    return self.minimumValue + frac * (self.maximumValue - self.minimumValue);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width;
    CGFloat H = self.bounds.size.height;
    CGFloat cy = H / 2.0;
    CGFloat pad = 14.0;

    _trackBg.frame = CGRectMake(pad, cy - 3.0, MAX(0, W - pad * 2.0), 6.0);
    CGFloat lx = [self xForValue:self.lowerValue];
    CGFloat ux = [self xForValue:self.upperValue];
    _trackActive.frame = CGRectMake(lx, cy - 4.0, MAX(0, ux - lx), 8.0);
    _lowerThumb.center = CGPointMake(lx, cy);
    _upperThumb.center = CGPointMake(ux, cy);

    _playheadLine.hidden = !self.showPlayhead;
    if (self.showPlayhead) {
        CGFloat px = [self xForValue:self.playheadValue];
        _playheadLine.frame = CGRectMake(px - 1.5, cy - 15.0, 3.0, 30.0);
    }
}

- (void)setLowerValue:(double)lowerValue {
    double minGap = fmin(0.5, (self.maximumValue - self.minimumValue) * 0.25);
    _lowerValue = fmax(self.minimumValue, fmin(lowerValue, self.upperValue - minGap));
    [self setNeedsLayout];
}

- (void)setUpperValue:(double)upperValue {
    double minGap = fmin(0.5, (self.maximumValue - self.minimumValue) * 0.25);
    _upperValue = fmin(self.maximumValue, fmax(upperValue, self.lowerValue + minGap));
    [self setNeedsLayout];
}

- (void)setPlayheadValue:(double)playheadValue {
    _playheadValue = fmax(self.minimumValue, fmin(self.maximumValue, playheadValue));
    [self setNeedsLayout];
}

- (void)setShowPlayhead:(BOOL)showPlayhead {
    _showPlayhead = showPlayhead;
    [self setNeedsLayout];
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    CGPoint pt = [touch locationInView:self];
    CGFloat lx = [self xForValue:self.lowerValue];
    CGFloat ux = [self xForValue:self.upperValue];
    CGFloat distL = fabs(pt.x - lx);
    CGFloat distU = fabs(pt.x - ux);

    if (distL <= 34.0 || distU <= 34.0) {
        if (fabs(distL - distU) < 4.0) {
            self.activeHandle = (pt.x < lx) ? 1 : 2;
        } else {
            self.activeHandle = (distL < distU) ? 1 : 2;
        }
        return YES;
    }
    return NO;
}

- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (self.activeHandle == 0) return NO;
    CGPoint pt = [touch locationInView:self];
    double v = [self valueForX:pt.x];
    if (self.activeHandle == 1) {
        self.lowerValue = v;
    } else if (self.activeHandle == 2) {
        self.upperValue = v;
    }
    [self sendActionsForControlEvents:UIControlEventValueChanged];
    return YES;
}

- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    self.activeHandle = 0;
    [self sendActionsForControlEvents:UIControlEventTouchUpInside];
}

- (void)cancelTrackingWithEvent:(UIEvent *)event {
    self.activeHandle = 0;
    [self sendActionsForControlEvents:UIControlEventTouchCancel];
}

@end

#pragma mark - SMVideoImportViewController

@interface SMVideoImportViewController () <UITextFieldDelegate, PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) NSURL *videoURL;
@property (nonatomic, copy) NSString *suggestedTitle;
@property (nonatomic, assign) BOOL deleteOnDealloc;
@property (nonatomic, assign) BOOL stopSecurityOnDealloc;

@property (nonatomic, strong) AVURLAsset *asset;
@property (nonatomic, assign) double totalDuration;
@property (nonatomic, strong) AVPlayer *previewPlayer;
@property (nonatomic, strong) id timeObserver;
@property (nonatomic, assign) BOOL isPreviewPlaying;

@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIImageView *coverImageView;
@property (nonatomic, strong) UILabel *coverSourceLabel;
@property (nonatomic, strong) UIButton *clearCoverBtn;
@property (nonatomic, strong) UIImage *selectedCover;

@property (nonatomic, strong) UIButton *previewPlayBtn;
@property (nonatomic, strong) UILabel *trimmedDurationLabel;
@property (nonatomic, strong) SMRangeSlider *rangeSlider;
@property (nonatomic, strong) UILabel *startTimeLabel;
@property (nonatomic, strong) UILabel *currentTimeLabel;
@property (nonatomic, strong) UILabel *endTimeLabel;

@property (nonatomic, strong) UITextField *titleField;
@property (nonatomic, strong) UITextField *artistField;

@property (nonatomic, strong) UIView *loadingOverlay;
@property (nonatomic, strong) UILabel *loadingLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, assign) BOOL isExporting;
@property (nonatomic, assign) BOOL isReady;
@end

@implementation SMVideoImportViewController

- (instancetype)initWithVideoURL:(NSURL *)videoURL
                  suggestedTitle:(NSString *)title
             deleteVideoOnDealloc:(BOOL)deleteOnDealloc
             stopSecurityOnDealloc:(BOOL)stopSecurity {
    if ((self = [super init])) {
        _videoURL = videoURL;
        _suggestedTitle = title ?: [[videoURL lastPathComponent] stringByDeletingPathExtension];
        _deleteOnDealloc = deleteOnDealloc;
        _stopSecurityOnDealloc = stopSecurity;
    }
    return self;
}

- (void)dealloc {
    [self stopPreviewPlayback];
    if (_stopSecurityOnDealloc && _videoURL) {
        [_videoURL stopAccessingSecurityScopedResource];
    }
    if (_deleteOnDealloc && _videoURL) {
        [[NSFileManager defaultManager] removeItemAtURL:_videoURL error:nil];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Extract Audio";
    self.view.backgroundColor = SMColorSystemGroupedBackground();

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                           target:self
                                                                                           action:@selector(cancelTapped)];
    UIBarButtonItem *saveBtn = [[UIBarButtonItem alloc] initWithTitle:@"Save"
                                                                style:UIBarButtonItemStyleDone
                                                               target:self
                                                               action:@selector(saveTapped)];
    saveBtn.tintColor = SMColorSystemPink();
    saveBtn.enabled = NO;
    self.navigationItem.rightBarButtonItem = saveBtn;

    [self setupUI];
    [self showLoadingWithText:@"Loading Video..."];
    [self loadAssetAsync];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopPreviewPlayback];
}

- (void)loadAssetAsync {
    self.asset = [AVURLAsset URLAssetWithURL:self.videoURL options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @YES}];
    NSArray *keys = @[@"playable", @"duration", @"tracks"];
    __weak typeof(self) weakSelf = self;
    [self.asset loadValuesAsynchronouslyForKeys:keys completionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s) return;

            double dur = CMTimeGetSeconds(s.asset.duration);
            if (isnan(dur) || dur <= 0.1) dur = 1.0;
            s.totalDuration = dur;

            s.rangeSlider.minimumValue = 0.0;
            s.rangeSlider.maximumValue = dur;
            s.rangeSlider.lowerValue = 0.0;
            s.rangeSlider.upperValue = dur;
            s.rangeSlider.playheadValue = 0.0;

            [s setupPreviewPlayer];
            [s updateTrimLabels];
            [s hideLoading];

            s.isReady = YES;
            s.navigationItem.rightBarButtonItem.enabled = YES;
        });
    }];
}

- (void)setupUI {
    CGFloat W = self.view.bounds.size.width;

    _scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:_scrollView];

    UITapGestureRecognizer *dismissTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    dismissTap.cancelsTouchesInView = NO;
    [_scrollView addGestureRecognizer:dismissTap];

    CGFloat y = 18.0;

    // Cover Preview Card
    CGFloat artSize = 152.0;
    UIView *coverShadow = [[UIView alloc] initWithFrame:CGRectMake((W - artSize) / 2.0, y, artSize, artSize)];
    coverShadow.layer.shadowColor = [UIColor blackColor].CGColor;
    coverShadow.layer.shadowOpacity = 0.22f;
    coverShadow.layer.shadowRadius = 12.0;
    coverShadow.layer.shadowOffset = CGSizeMake(0, 6);
    [_scrollView addSubview:coverShadow];

    _coverImageView = [[UIImageView alloc] initWithFrame:coverShadow.bounds];
    _coverImageView.layer.cornerRadius = 16.0;
    _coverImageView.layer.masksToBounds = YES;
    _coverImageView.contentMode = UIViewContentModeScaleAspectFit;
    _coverImageView.tintColor = SMColorSystemPink();
    _coverImageView.backgroundColor = SMColorSecondarySystemGroupedBackground();
    SMSetArtworkPlaceholder(_coverImageView, SMColorSystemPink(), 48);
    [coverShadow addSubview:_coverImageView];
    y += artSize + 10.0;

    _coverSourceLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, y, W - 48, 18)];
    _coverSourceLabel.textAlignment = NSTextAlignmentCenter;
    _coverSourceLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _coverSourceLabel.textColor = SMColorSecondaryLabel();
    _coverSourceLabel.text = @"No Cover Selected (Can set later too)";
    [_scrollView addSubview:_coverSourceLabel];
    y += 26.0;

    // Photo-only Cover Buttons: Pick Cover Photo | Clear
    CGFloat picBtnW = W - 120.0;
    UIButton *picBtn = [self makePillButton:@"Pick Cover Photo" symbol:@"photo.on.rectangle" frame:CGRectMake(16, y, picBtnW, 40) action:nil];
    if (@available(iOS 14.0, *)) {
        UIAction *fromPhotos = [UIAction actionWithTitle:@"From Photos"
                                                   image:[UIImage systemImageNamed:@"photo.fill"]
                                              identifier:nil
                                                 handler:^(__kindof UIAction *a) {
            [self pickCoverFromPhotos];
        }];
        UIAction *fromFiles = [UIAction actionWithTitle:@"From Files"
                                                  image:[UIImage systemImageNamed:@"folder.fill"]
                                             identifier:nil
                                                handler:^(__kindof UIAction *a) {
            [self pickCoverFromFiles];
        }];
        picBtn.showsMenuAsPrimaryAction = YES;
        picBtn.menu = [UIMenu menuWithTitle:@"Cover Photo" children:@[fromPhotos, fromFiles]];
    } else {
        [picBtn addTarget:self action:@selector(pickCoverFallbackTapped:) forControlEvents:UIControlEventTouchUpInside];
    }
    [_scrollView addSubview:picBtn];

    _clearCoverBtn = [self makePillButton:@"Clear" symbol:@"xmark.circle" frame:CGRectMake(26 + picBtnW, y, 78, 40) action:@selector(clearCoverTapped)];
    _clearCoverBtn.tintColor = SMColorSecondaryLabel();
    _clearCoverBtn.enabled = NO;
    _clearCoverBtn.alpha = 0.5;
    [_scrollView addSubview:_clearCoverBtn];
    y += 56.0;

    // Trim & Preview Card
    UIView *trimCard = [[UIView alloc] initWithFrame:CGRectMake(16, y, W - 32, 168)];
    trimCard.backgroundColor = SMColorSecondarySystemGroupedBackground();
    trimCard.layer.cornerRadius = 16.0;
    [_scrollView addSubview:trimCard];

    CGFloat cw = trimCard.bounds.size.width;
    _previewPlayBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _previewPlayBtn.frame = CGRectMake(14, 14, 38, 38);
    _previewPlayBtn.tintColor = SMColorSystemPink();
    SMSetButtonSymbolOrText(_previewPlayBtn, @"play.circle.fill", 28, UIFontWeightMedium, @"▶");
    [_previewPlayBtn addTarget:self action:@selector(togglePreviewTapped) forControlEvents:UIControlEventTouchUpInside];
    [trimCard addSubview:_previewPlayBtn];

    UILabel *trimTitle = [[UILabel alloc] initWithFrame:CGRectMake(60, 14, 160, 20)];
    trimTitle.text = @"Trim Audio";
    trimTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [trimCard addSubview:trimTitle];

    UILabel *trimHint = [[UILabel alloc] initWithFrame:CGRectMake(60, 34, 175, 16)];
    trimHint.text = @"Drag handles or nudge";
    trimHint.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    trimHint.textColor = SMColorSecondaryLabel();
    [trimCard addSubview:trimHint];

    _trimmedDurationLabel = [[UILabel alloc] initWithFrame:CGRectMake(cw - 134, 18, 120, 26)];
    _trimmedDurationLabel.textAlignment = NSTextAlignmentRight;
    _trimmedDurationLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightBold];
    _trimmedDurationLabel.textColor = SMColorSystemPink();
    [trimCard addSubview:_trimmedDurationLabel];

    _rangeSlider = [[SMRangeSlider alloc] initWithFrame:CGRectMake(8, 60, cw - 16, 46)];
    _rangeSlider.showPlayhead = YES;
    [_rangeSlider addTarget:self action:@selector(rangeChanged) forControlEvents:UIControlEventValueChanged];
    [trimCard addSubview:_rangeSlider];

    _startTimeLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 108, 92, 18)];
    _startTimeLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    _startTimeLabel.textColor = SMColorLabel();
    [trimCard addSubview:_startTimeLabel];

    _currentTimeLabel = [[UILabel alloc] initWithFrame:CGRectMake((cw - 92) / 2.0, 108, 92, 18)];
    _currentTimeLabel.textAlignment = NSTextAlignmentCenter;
    _currentTimeLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    _currentTimeLabel.textColor = SMColorSecondaryLabel();
    [trimCard addSubview:_currentTimeLabel];

    _endTimeLabel = [[UILabel alloc] initWithFrame:CGRectMake(cw - 106, 108, 92, 18)];
    _endTimeLabel.textAlignment = NSTextAlignmentRight;
    _endTimeLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    _endTimeLabel.textColor = SMColorLabel();
    [trimCard addSubview:_endTimeLabel];

    UIButton *sMinus = [self makeNudgeButton:@"-1s" frame:CGRectMake(14, 130, 46, 26) action:@selector(nudgeStartMinus)];
    UIButton *sPlus  = [self makeNudgeButton:@"+1s" frame:CGRectMake(64, 130, 46, 26) action:@selector(nudgeStartPlus)];
    UIButton *eMinus = [self makeNudgeButton:@"-1s" frame:CGRectMake(cw - 110, 130, 46, 26) action:@selector(nudgeEndMinus)];
    UIButton *ePlus  = [self makeNudgeButton:@"+1s" frame:CGRectMake(cw - 60, 130, 46, 26) action:@selector(nudgeEndPlus)];
    [trimCard addSubview:sMinus];
    [trimCard addSubview:sPlus];
    [trimCard addSubview:eMinus];
    [trimCard addSubview:ePlus];

    y += 184.0;

    // Metadata Card (Title & Artist)
    UIView *metaCard = [[UIView alloc] initWithFrame:CGRectMake(16, y, W - 32, 98)];
    metaCard.backgroundColor = SMColorSecondarySystemGroupedBackground();
    metaCard.layer.cornerRadius = 16.0;
    [_scrollView addSubview:metaCard];

    UILabel *tLbl = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, 64, 49)];
    tLbl.text = @"Title";
    tLbl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    tLbl.textColor = SMColorSecondaryLabel();
    [metaCard addSubview:tLbl];

    _titleField = [[UITextField alloc] initWithFrame:CGRectMake(84, 0, cw - 98, 49)];
    _titleField.text = self.suggestedTitle;
    _titleField.placeholder = @"Song Title";
    _titleField.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    _titleField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _titleField.returnKeyType = UIReturnKeyNext;
    _titleField.delegate = self;
    [metaCard addSubview:_titleField];

    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(16, 49, cw - 16, 0.5)];
    sep.backgroundColor = SMColorSeparator();
    [metaCard addSubview:sep];

    UILabel *aLbl = [[UILabel alloc] initWithFrame:CGRectMake(16, 49, 64, 49)];
    aLbl.text = @"Artist";
    aLbl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    aLbl.textColor = SMColorSecondaryLabel();
    [metaCard addSubview:aLbl];

    _artistField = [[UITextField alloc] initWithFrame:CGRectMake(84, 49, cw - 98, 49)];
    _artistField.text = @"Extracted Audio";
    _artistField.placeholder = @"Artist Name";
    _artistField.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    _artistField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _artistField.returnKeyType = UIReturnKeyDone;
    _artistField.delegate = self;
    [metaCard addSubview:_artistField];

    y += 120.0;
    _scrollView.contentSize = CGSizeMake(W, y + 40.0);

    // Loading Overlay for Asset Load / Export
    _loadingOverlay = [[UIView alloc] initWithFrame:self.view.bounds];
    _loadingOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _loadingOverlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    _loadingOverlay.hidden = YES;

    UIView *hud = [[UIView alloc] initWithFrame:CGRectMake((W - 190) / 2.0, 220, 190, 114)];
    hud.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    hud.backgroundColor = SMColorSecondarySystemGroupedBackground();
    hud.layer.cornerRadius = 16.0;
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:SMSpinnerStyleLarge()];
    _spinner.center = CGPointMake(95, 42);
    [hud addSubview:_spinner];

    _loadingLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 74, 166, 24)];
    _loadingLabel.textAlignment = NSTextAlignmentCenter;
    _loadingLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    _loadingLabel.text = @"Loading Video...";
    [hud addSubview:_loadingLabel];
    [_loadingOverlay addSubview:hud];
    [self.view addSubview:_loadingOverlay];
}

- (void)showLoadingWithText:(NSString *)text {
    self.loadingLabel.text = text;
    self.loadingOverlay.hidden = NO;
    [self.spinner startAnimating];
}

- (void)hideLoading {
    [self.spinner stopAnimating];
    self.loadingOverlay.hidden = YES;
}

- (UIButton *)makePillButton:(NSString *)title symbol:(NSString *)sym frame:(CGRect)frame action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    b.backgroundColor = SMColorSecondarySystemGroupedBackground();
    b.tintColor = SMColorSystemPink();
    b.layer.cornerRadius = 12.0;
    b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    SMSetPillButtonContent(b, title, sym, [sym isEqualToString:@"xmark.circle"] ? @"×" : @"▣");
    if (sel) {
        [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    }
    return b;
}

- (UIButton *)makeNudgeButton:(NSString *)title frame:(CGRect)frame action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    b.backgroundColor = SMColorTertiarySystemFill();
    b.tintColor = SMColorLabel();
    b.layer.cornerRadius = 8.0;
    b.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    [b setTitle:title forState:UIControlStateNormal];
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

#pragma mark - Preview Audio

- (void)setupPreviewPlayer {
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:self.asset];
    self.previewPlayer = [AVPlayer playerWithPlayerItem:item];

    __weak typeof(self) weakSelf = self;
    self.timeObserver = [self.previewPlayer addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(0.08, 600)
                                                                       queue:dispatch_get_main_queue()
                                                                  usingBlock:^(CMTime time) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s.isPreviewPlaying) return;
        double sec = CMTimeGetSeconds(time);
        if (isnan(sec)) return;
        s.rangeSlider.playheadValue = sec;
        s.currentTimeLabel.text = [s formatShortTime:sec];
        if (sec >= s.rangeSlider.upperValue - 0.05) {
            [s pausePreview];
            [s seekPreviewTo:s.rangeSlider.lowerValue];
        }
    }];
}

- (void)stopPreviewPlayback {
    if (self.previewPlayer) {
        [self.previewPlayer pause];
        if (self.timeObserver) {
            [self.previewPlayer removeTimeObserver:self.timeObserver];
            self.timeObserver = nil;
        }
        self.previewPlayer = nil;
    }
    self.isPreviewPlaying = NO;
}

- (void)togglePreviewTapped {
    if (!self.isReady) return;
    if (self.isPreviewPlaying) {
        [self pausePreview];
    } else {
        if ([SMAudioEngine sharedEngine].isPlaying) {
            [[SMAudioEngine sharedEngine] pause];
        }
        double cur = CMTimeGetSeconds(self.previewPlayer.currentTime);
        if (isnan(cur) || cur < self.rangeSlider.lowerValue || cur >= self.rangeSlider.upperValue - 0.1) {
            [self seekPreviewTo:self.rangeSlider.lowerValue];
        }
        [self.previewPlayer play];
        self.isPreviewPlaying = YES;
        SMSetButtonSymbolOrText(self.previewPlayBtn, @"pause.circle.fill", 28, UIFontWeightMedium, @"❚❚");
    }
}

- (void)pausePreview {
    [self.previewPlayer pause];
    self.isPreviewPlaying = NO;
    SMSetButtonSymbolOrText(self.previewPlayBtn, @"play.circle.fill", 28, UIFontWeightMedium, @"▶");
}

- (void)seekPreviewTo:(double)sec {
    CMTime t = CMTimeMakeWithSeconds(sec, 600);
    [self.previewPlayer seekToTime:t toleranceBefore:CMTimeMake(1, 30) toleranceAfter:CMTimeMake(1, 30)];
    self.rangeSlider.playheadValue = sec;
    self.currentTimeLabel.text = [self formatShortTime:sec];
}

#pragma mark - Trimming Controls

- (void)rangeChanged {
    if (self.rangeSlider.activeHandle == 1) {
        [self seekPreviewTo:self.rangeSlider.lowerValue];
    } else if (self.rangeSlider.activeHandle == 2) {
        [self seekPreviewTo:self.rangeSlider.upperValue];
    }
    [self updateTrimLabels];
}

- (void)nudgeStartMinus {
    self.rangeSlider.lowerValue -= 1.0;
    [self seekPreviewTo:self.rangeSlider.lowerValue];
    [self updateTrimLabels];
}

- (void)nudgeStartPlus {
    self.rangeSlider.lowerValue += 1.0;
    [self seekPreviewTo:self.rangeSlider.lowerValue];
    [self updateTrimLabels];
}

- (void)nudgeEndMinus {
    self.rangeSlider.upperValue -= 1.0;
    [self updateTrimLabels];
}

- (void)nudgeEndPlus {
    self.rangeSlider.upperValue += 1.0;
    [self updateTrimLabels];
}

- (void)updateTrimLabels {
    double s = self.rangeSlider.lowerValue;
    double e = self.rangeSlider.upperValue;
    double span = MAX(0.0, e - s);
    self.startTimeLabel.text = [NSString stringWithFormat:@"Start %@", [self formatShortTime:s]];
    self.endTimeLabel.text = [NSString stringWithFormat:@"End %@", [self formatShortTime:e]];
    self.trimmedDurationLabel.text = [NSString stringWithFormat:@"Trim: %@", [self formatShortTime:span]];
    if (!self.isPreviewPlaying) {
        self.currentTimeLabel.text = [self formatShortTime:self.rangeSlider.playheadValue];
    }
}

- (NSString *)formatShortTime:(double)sec {
    if (sec < 0 || isnan(sec)) sec = 0;
    int total = (int)floor(sec);
    int tenths = (int)floor((sec - total) * 10.0);
    return [NSString stringWithFormat:@"%d:%02d.%d", total / 60, total % 60, tenths];
}

#pragma mark - Cover Picking (Photo Only)

- (void)applySelectedCover:(UIImage *)img sourceText:(NSString *)source {
    self.selectedCover = img;
    if (img) {
        self.coverImageView.contentMode = UIViewContentModeScaleAspectFill;
        self.coverImageView.image = img;
        self.coverSourceLabel.text = source;
        self.clearCoverBtn.enabled = YES;
        self.clearCoverBtn.alpha = 1.0;
        self.clearCoverBtn.tintColor = SMColorSystemRed();
    } else {
        self.coverImageView.contentMode = UIViewContentModeScaleAspectFit;
        SMSetArtworkPlaceholder(self.coverImageView, SMColorSystemPink(), 48);
        self.coverSourceLabel.text = @"No Cover Selected (Can set later too)";
        self.clearCoverBtn.enabled = NO;
        self.clearCoverBtn.alpha = 0.5;
        self.clearCoverBtn.tintColor = SMColorSecondaryLabel();
    }
}

- (void)clearCoverTapped {
    [self applySelectedCover:nil sourceText:nil];
}

- (void)pickCoverFallbackTapped:(UIButton *)sender {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Cover Photo" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"From Photos" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self pickCoverFromPhotos];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"From Files" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self pickCoverFromFiles];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = sender;
        ac.popoverPresentationController.sourceRect = sender.bounds;
    }
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)pickCoverFromPhotos {
    if (@available(iOS 14.0, *)) {
        PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
        cfg.filter = [PHPickerFilter imagesFilter];
        cfg.selectionLimit = 1;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:cfg];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    } else {
        UIImagePickerController *picker = [[UIImagePickerController alloc] init];
        picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
        picker.mediaTypes = @[SMUTIImage];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)pickCoverFromFiles {
    if (@available(iOS 14.0, *)) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
        picker.delegate = self;
        picker.allowsMultipleSelection = NO;
        [self presentViewController:picker animated:YES completion:nil];
    } else {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[SMUTIImage] inMode:UIDocumentPickerModeImport];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<NSString *,id> *)info {
    [picker dismissViewControllerAnimated:YES completion:nil];
    UIImage *img = info[UIImagePickerControllerOriginalImage];
    if (img) {
        [self applySelectedCover:[self scaledCoverImage:img] sourceText:@"Selected Photo Cover"];
    }
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14.0)) {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *res = results.firstObject;
    if (!res) return;
    if ([res.itemProvider canLoadObjectOfClass:[UIImage class]]) {
        [res.itemProvider loadObjectOfClass:[UIImage class] completionHandler:^(__kindof id<NSItemProviderReading> object, NSError *error) {
            UIImage *img = (UIImage *)object;
            if (img) {
                UIImage *scaled = [self scaledCoverImage:img];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self applySelectedCover:scaled sourceText:@"Selected Photo Cover"];
                });
            }
        }];
    }
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    NSData *data = [NSData dataWithContentsOfURL:url];
    UIImage *img = data ? [UIImage imageWithData:data] : nil;
    if (img) {
        [self applySelectedCover:[self scaledCoverImage:img] sourceText:@"Selected File Cover"];
    }
}

- (UIImage *)scaledCoverImage:(UIImage *)img {
    if (!img) return nil;
    CGFloat maxDim = 1000.0;
    CGSize sz = img.size;
    if (sz.width <= maxDim && sz.height <= maxDim) return img;
    CGFloat scale = maxDim / fmax(sz.width, sz.height);
    CGSize target = CGSizeMake(round(sz.width * scale), round(sz.height * scale));
    UIGraphicsBeginImageContextWithOptions(target, NO, 1.0);
    [img drawInRect:CGRectMake(0, 0, target.width, target.height)];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out ?: img;
}

#pragma mark - Text Fields & Save

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    if (textField == self.titleField) {
        [self.artistField becomeFirstResponder];
    } else {
        [textField resignFirstResponder];
    }
    return YES;
}

- (void)dismissKeyboard {
    [self.view endEditing:YES];
}

- (void)cancelTapped {
    [self stopPreviewPlayback];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)saveTapped {
    if (!self.isReady || self.isExporting) return;
    [self dismissKeyboard];
    [self pausePreview];

    NSArray *audioTracks = [self.asset tracksWithMediaType:AVMediaTypeAudio];
    if (audioTracks.count == 0) {
        [self showErrorAlert:@"This video does not contain an audio track."];
        return;
    }

    self.isExporting = YES;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    [self showLoadingWithText:@"Extracting Audio..."];

    NSString *rawTitle = [self.titleField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!rawTitle.length) rawTitle = self.suggestedTitle.length ? self.suggestedTitle : @"Extracted Audio";

    NSString *rawArtist = [self.artistField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!rawArtist.length) rawArtist = @"Offline Library";

    NSURL *destURL = [self uniqueDestinationURLForTitle:rawTitle];
    NSURL *tempOutURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                                                [NSString stringWithFormat:@"sm_export_%@.m4a", [NSUUID UUID].UUIDString]]];
    [[NSFileManager defaultManager] removeItemAtURL:tempOutURL error:nil];

    AVAssetExportSession *exporter = [AVAssetExportSession exportSessionWithAsset:self.asset presetName:AVAssetExportPresetAppleM4A];
    if (!exporter) {
        [self finishExportWithError:@"Could not initialize audio exporter for this video."];
        return;
    }

    exporter.outputURL = tempOutURL;
    exporter.outputFileType = AVFileTypeAppleM4A;
    exporter.shouldOptimizeForNetworkUse = YES;

    double startSec = fmax(0.0, self.rangeSlider.lowerValue);
    double durSec = fmax(0.5, self.rangeSlider.upperValue - startSec);
    exporter.timeRange = CMTimeRangeMake(CMTimeMakeWithSeconds(startSec, 600), CMTimeMakeWithSeconds(durSec, 600));

    NSMutableArray<AVMetadataItem *> *meta = [NSMutableArray array];
    AVMutableMetadataItem *titleItem = [AVMutableMetadataItem metadataItem];
    titleItem.keySpace = AVMetadataKeySpaceCommon;
    titleItem.key = AVMetadataCommonKeyTitle;
    titleItem.value = rawTitle;
    [meta addObject:titleItem];

    AVMutableMetadataItem *artistItem = [AVMutableMetadataItem metadataItem];
    artistItem.keySpace = AVMetadataKeySpaceCommon;
    artistItem.key = AVMetadataCommonKeyArtist;
    artistItem.value = rawArtist;
    [meta addObject:artistItem];

    NSData *coverJPEG = nil;
    if (self.selectedCover) {
        coverJPEG = UIImageJPEGRepresentation([self scaledCoverImage:self.selectedCover], 0.88);
        if (coverJPEG) {
            AVMutableMetadataItem *artItem = [AVMutableMetadataItem metadataItem];
            artItem.keySpace = AVMetadataKeySpaceCommon;
            artItem.key = AVMetadataCommonKeyArtwork;
            artItem.dataType = (__bridge NSString *)kCMMetadataBaseDataType_JPEG;
            artItem.value = coverJPEG;
            [meta addObject:artItem];
        }
    }
    exporter.metadata = meta;

    [exporter exportAsynchronouslyWithCompletionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (exporter.status == AVAssetExportSessionStatusCompleted) {
                NSError *moveErr = nil;
                [[NSFileManager defaultManager] moveItemAtURL:tempOutURL toURL:destURL error:&moveErr];
                if (moveErr) {
                    [[NSFileManager defaultManager] removeItemAtURL:tempOutURL error:nil];
                    [self finishExportWithError:moveErr.localizedDescription];
                    return;
                }
                if (coverJPEG) {
                    NSURL *sidecar = [SMTrack sidecarCoverURLForAudioURL:destURL];
                    if (sidecar) [coverJPEG writeToURL:sidecar atomically:YES];
                }
                [[SMAudioEngine sharedEngine] scanOfflineLibrary];
                self.isExporting = NO;
                [self hideLoading];
                [self stopPreviewPlayback];
                [self dismissViewControllerAnimated:YES completion:nil];
            } else {
                [[NSFileManager defaultManager] removeItemAtURL:tempOutURL error:nil];
                [self finishExportWithError:exporter.error.localizedDescription ?: @"Audio extraction failed."];
            }
        });
    }];
}

- (void)finishExportWithError:(NSString *)msg {
    self.isExporting = NO;
    self.navigationItem.rightBarButtonItem.enabled = YES;
    [self hideLoading];
    [self showErrorAlert:msg];
}

- (void)showErrorAlert:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Extract Audio"
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (NSURL *)uniqueDestinationURLForTitle:(NSString *)title {
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"/:*?\"<>|\\"];
    NSString *clean = [[title componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@"_"];
    if (!clean.length) clean = @"Extracted Audio";

    NSURL *docs = [[NSFileManager defaultManager] URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSFileManager *fm = [NSFileManager defaultManager];

    NSURL *candidate = [docs URLByAppendingPathComponent:[clean stringByAppendingString:@".m4a"]];
    NSInteger suffix = 2;
    while ([fm fileExistsAtPath:candidate.path]) {
        candidate = [docs URLByAppendingPathComponent:[NSString stringWithFormat:@"%@ (%ld).m4a", clean, (long)suffix]];
        suffix++;
    }
    return candidate;
}

@end
