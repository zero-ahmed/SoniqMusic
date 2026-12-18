#import "SMEqualizerViewController.h"
#import "SMAudioEngine.h"
#import "SMAudioShim.h"

@interface SMEqualizerViewController ()
@property (nonatomic, strong) UISwitch *eqSwitch;
@property (nonatomic, strong) UISegmentedControl *presetControl;
@property (nonatomic, strong) NSMutableArray<UISlider *> *bandSliders;
@property (nonatomic, strong) NSMutableArray<UILabel *> *bandValueLabels;
@property (nonatomic, strong) UISlider *bassSlider;
@property (nonatomic, strong) UILabel *bassLabel;
@end

@implementation SMEqualizerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Equalizer";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                           target:self
                                                                                           action:@selector(closeTapped)];

    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    CGFloat W = self.view.bounds.size.width;

    // Master EQ toggle row
    UIView *toggleCard = [[UIView alloc] initWithFrame:CGRectMake(16, 76, W - 32, 52)];
    toggleCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    toggleCard.layer.cornerRadius = 14;
    toggleCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:toggleCard];

    UILabel *toggleTitle = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, 200, 52)];
    toggleTitle.text = @"10-Band Parametric EQ";
    toggleTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [toggleCard addSubview:toggleTitle];

    _eqSwitch = [[UISwitch alloc] init];
    _eqSwitch.on = eng.eqEnabled;
    _eqSwitch.center = CGPointMake(W - 32 - 38, 26);
    _eqSwitch.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [_eqSwitch addTarget:self action:@selector(eqSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    [toggleCard addSubview:_eqSwitch];

    // Presets
    UIScrollView *presetScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(16, 142, W - 32, 36)];
    presetScroll.showsHorizontalScrollIndicator = NO;
    presetScroll.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:presetScroll];

    _presetControl = [[UISegmentedControl alloc] initWithItems:[SMAudioEngine presetNames]];
    _presetControl.selectedSegmentIndex = eng.currentPreset;
    _presetControl.frame = CGRectMake(0, 0, 520, 34);
    [_presetControl addTarget:self action:@selector(presetChanged:) forControlEvents:UIControlEventValueChanged];
    [presetScroll addSubview:_presetControl];
    presetScroll.contentSize = CGSizeMake(520, 36);

    // 10-band vertical sliders card
    UIView *bandsCard = [[UIView alloc] initWithFrame:CGRectMake(16, 192, W - 32, 260)];
    bandsCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    bandsCard.layer.cornerRadius = 16;
    bandsCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:bandsCard];

    _bandSliders = [NSMutableArray array];
    _bandValueLabels = [NSMutableArray array];
    NSArray *labels = [SMAudioEngine bandLabels];
    CGFloat colW = (W - 32 - 16) / (CGFloat)SM_EQ_BANDS;

    for (int i = 0; i < SM_EQ_BANDS; i++) {
        CGFloat cx = 8 + colW * (i + 0.5);

        UILabel *valLbl = [[UILabel alloc] initWithFrame:CGRectMake(cx - 18, 12, 36, 16)];
        valLbl.font = [UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightMedium];
        valLbl.textAlignment = NSTextAlignmentCenter;
        valLbl.textColor = [UIColor secondaryLabelColor];
        float g = [eng gainForBand:i];
        valLbl.text = [NSString stringWithFormat:@"%+.0f", g];
        [bandsCard addSubview:valLbl];
        [_bandValueLabels addObject:valLbl];

        UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0, 0, 170, 30)];
        slider.minimumValue = -12.0f;
        slider.maximumValue = 12.0f;
        slider.value = g;
        slider.tag = i;
        slider.tintColor = [UIColor systemPinkColor];
        slider.transform = CGAffineTransformMakeRotation(-M_PI_2);
        slider.center = CGPointMake(cx, 126);
        [slider addTarget:self action:@selector(bandSliderChanged:) forControlEvents:UIControlEventValueChanged];
        [bandsCard addSubview:slider];
        [_bandSliders addObject:slider];

        UILabel *freqLbl = [[UILabel alloc] initWithFrame:CGRectMake(cx - 18, 226, 36, 18)];
        freqLbl.font = [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold];
        freqLbl.textAlignment = NSTextAlignmentCenter;
        freqLbl.textColor = [UIColor labelColor];
        freqLbl.text = labels[i];
        [bandsCard addSubview:freqLbl];
    }

    // Bass Boost card
    UIView *bassCard = [[UIView alloc] initWithFrame:CGRectMake(16, 466, W - 32, 86)];
    bassCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    bassCard.layer.cornerRadius = 16;
    bassCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:bassCard];

    _bassLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 12, W - 64, 20)];
    _bassLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    _bassLabel.text = [NSString stringWithFormat:@"Bass Boost: %.0f%%", eng.bassBoost * 100.0f];
    [bassCard addSubview:_bassLabel];

    _bassSlider = [[UISlider alloc] initWithFrame:CGRectMake(16, 42, W - 64, 30)];
    _bassSlider.minimumValue = 0.0f;
    _bassSlider.maximumValue = 1.0f;
    _bassSlider.value = eng.bassBoost;
    _bassSlider.tintColor = [UIColor systemPinkColor];
    _bassSlider.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_bassSlider addTarget:self action:@selector(bassChanged:) forControlEvents:UIControlEventValueChanged];
    [bassCard addSubview:_bassSlider];

    // Smart 150% Volume Booster + Caffeine Mode
    UIView *boostCard = [[UIView alloc] initWithFrame:CGRectMake(16, 564, W - 32, 166)];
    boostCard.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    boostCard.layer.cornerRadius = 16;
    boostCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:boostCard];

    UILabel *boostTitle = [[UILabel alloc] initWithFrame:CGRectMake(16, 12, W - 110, 22)];
    boostTitle.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    boostTitle.text = @"Smart 150% Volume Booster";
    [boostCard addSubview:boostTitle];

    UISwitch *boostSwitch = [[UISwitch alloc] init];
    boostSwitch.on = eng.volumeBoosterEnabled;
    boostSwitch.center = CGPointMake(W - 32 - 38, 26);
    boostSwitch.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [boostSwitch addTarget:self action:@selector(boosterChanged:) forControlEvents:UIControlEventValueChanged];
    [boostCard addSubview:boostSwitch];

    UILabel *boostNote = [[UILabel alloc] initWithFrame:CGRectMake(16, 40, W - 64, 58)];
    boostNote.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
    boostNote.textColor = [UIColor secondaryLabelColor];
    boostNote.numberOfLines = 0;
    boostNote.text = @"Smartly lifts quiet songs up to 150% with soft-limiting. Note: This does not increase the hardware max volume of your speakers—it brings quieter songs up to your speakers\x27 max volume.";
    [boostCard addSubview:boostNote];

    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(16, 108, W - 64, 0.5)];
    sep.backgroundColor = [UIColor separatorColor];
    [boostCard addSubview:sep];

    UILabel *cafTitle = [[UILabel alloc] initWithFrame:CGRectMake(16, 114, W - 110, 44)];
    cafTitle.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    cafTitle.text = @"Caffeine Mode (Keep Awake)";
    [boostCard addSubview:cafTitle];

    UISwitch *cafSwitch = [[UISwitch alloc] init];
    cafSwitch.on = eng.caffeineEnabled;
    cafSwitch.center = CGPointMake(W - 32 - 38, 136);
    cafSwitch.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [cafSwitch addTarget:self action:@selector(caffeineChanged:) forControlEvents:UIControlEventValueChanged];
    [boostCard addSubview:cafSwitch];
}

- (void)eqSwitchChanged:(UISwitch *)sender {
    [SMAudioEngine sharedEngine].eqEnabled = sender.isOn;
}

- (void)presetChanged:(UISegmentedControl *)sender {
    SMAudioEngine *eng = [SMAudioEngine sharedEngine];
    [eng applyPreset:(SMEQPreset)sender.selectedSegmentIndex];
    for (int i = 0; i < SM_EQ_BANDS; i++) {
        float g = [eng gainForBand:i];
        self.bandSliders[i].value = g;
        self.bandValueLabels[i].text = [NSString stringWithFormat:@"%+.0f", g];
    }
}

- (void)bandSliderChanged:(UISlider *)sender {
    NSInteger band = sender.tag;
    [[SMAudioEngine sharedEngine] setGain:sender.value forBand:band];
    self.bandValueLabels[band].text = [NSString stringWithFormat:@"%+.0f", sender.value];
    self.presetControl.selectedSegmentIndex = SMEQPresetCustom;
}

- (void)bassChanged:(UISlider *)sender {
    [SMAudioEngine sharedEngine].bassBoost = sender.value;
    self.bassLabel.text = [NSString stringWithFormat:@"Bass Boost: %.0f%%", sender.value * 100.0f];
}

- (void)boosterChanged:(UISwitch *)sender {
    [SMAudioEngine sharedEngine].volumeBoosterEnabled = sender.isOn;
}

- (void)caffeineChanged:(UISwitch *)sender {
    [SMAudioEngine sharedEngine].caffeineEnabled = sender.isOn;
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
