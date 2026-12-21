#import "SMMetallicVolumeSlider.h"
#import <CoreMotion/CoreMotion.h>
#import <MediaPlayer/MediaPlayer.h>
#import <AVFoundation/AVFoundation.h>

@interface SMMetallicKnobView : UIView
@property (nonatomic, assign) CGFloat sheenAngle; // radians, driven by gyroscope/gravity tilt
@end

@implementation SMMetallicKnobView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.55f;
        self.layer.shadowRadius = 4.0;
        self.layer.shadowOffset = CGSizeMake(0, 2);
    }
    return self;
}

- (void)setSheenAngle:(CGFloat)sheenAngle {
    if (fabs(_sheenAngle - sheenAngle) < 0.015) return;
    _sheenAngle = sheenAngle;
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect circle = CGRectInset(rect, 1.5, 1.5);
    CGPoint center = CGPointMake(CGRectGetMidX(circle), CGRectGetMidY(circle));
    CGFloat radius = circle.size.width / 2.0;

    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, circle);
    CGContextClip(ctx);

    // Base brushed-aluminum radial sheen shifting with device tilt angle
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat colors[] = {
        0.97, 0.98, 0.99, 1.0,
        0.58, 0.60, 0.64, 1.0,
        0.94, 0.95, 0.97, 1.0,
        0.48, 0.50, 0.54, 1.0,
        0.96, 0.97, 0.98, 1.0
    };
    CGFloat locs[] = {0.0, 0.25, 0.50, 0.78, 1.0};
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, colors, locs, 5);
    CGColorSpaceRelease(cs);

    CGFloat dx = cos(self.sheenAngle) * radius * 1.15;
    CGFloat dy = sin(self.sheenAngle) * radius * 1.15;
    CGContextDrawLinearGradient(ctx, grad,
                                CGPointMake(center.x - dx, center.y - dy),
                                CGPointMake(center.x + dx, center.y + dy),
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(grad);

    // Subtle concentric brushed-metal rings
    CGContextSetLineWidth(ctx, 0.5);
    for (CGFloat r = 2.5; r < radius; r += 2.0) {
        CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.10].CGColor);
        CGContextAddEllipseInRect(ctx, CGRectMake(center.x - r, center.y - r, r * 2, r * 2));
        CGContextStrokePath(ctx);
    }

    // Specular edge bevel
    CGContextSetLineWidth(ctx, 1.2);
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:0.25 alpha:0.75].CGColor);
    CGContextAddEllipseInRect(ctx, circle);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
}

@end

@interface SMMetallicVolumeSlider ()
@property (nonatomic, strong) UIView *trackBg;
@property (nonatomic, strong) CAGradientLayer *trackFillGrad;
@property (nonatomic, strong) UIView *trackFill;
@property (nonatomic, strong) SMMetallicKnobView *knobView;
@property (nonatomic, strong) MPVolumeView *hiddenVolumeView;
@property (nonatomic, weak) UISlider *systemSlider;
@property (nonatomic, strong) CMMotionManager *motionManager;
@property (nonatomic, assign) float value;
@end

@implementation SMMetallicVolumeSlider

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.clipsToBounds = NO;

        // Hidden MPVolumeView to control real hardware system volume
        _hiddenVolumeView = [[MPVolumeView alloc] initWithFrame:CGRectMake(-2000, -2000, 100, 20)];
        _hiddenVolumeView.alpha = 0.01;
        [self addSubview:_hiddenVolumeView];
        for (UIView *sub in _hiddenVolumeView.subviews) {
            if ([sub isKindOfClass:[UISlider class]]) {
                _systemSlider = (UISlider *)sub;
                break;
            }
        }

        _trackBg = [[UIView alloc] init];
        _trackBg.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
        _trackBg.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.24].CGColor;
        _trackBg.layer.borderWidth = 0.8;
        _trackBg.layer.masksToBounds = YES;
        [self addSubview:_trackBg];

        _trackFill = [[UIView alloc] init];
        _trackFill.layer.masksToBounds = YES;
        _trackFillGrad = [CAGradientLayer layer];
        _trackFillGrad.colors = @[
            (id)[UIColor colorWithRed:0.35 green:0.72 blue:1.0 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.12 green:0.46 blue:0.92 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.08 green:0.32 blue:0.74 alpha:1.0].CGColor
        ];
        _trackFillGrad.locations = @[@0.0, @0.49, @1.0];
        [_trackFill.layer addSublayer:_trackFillGrad];
        [_trackBg addSubview:_trackFill];

        _knobView = [[SMMetallicKnobView alloc] initWithFrame:CGRectMake(0, 0, 26, 26)];
        _knobView.sheenAngle = 0.65;
        [self addSubview:_knobView];

        _value = [AVAudioSession sharedInstance].outputVolume;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(systemVolumeDidChange:)
                                                     name:@"AVSystemController_SystemVolumeDidChangeNotification"
                                                   object:nil];

        _motionManager = [[CMMotionManager alloc] init];
        _motionManager.deviceMotionUpdateInterval = 1.0 / 30.0;
    }
    return self;
}

- (void)dealloc {
    [self stopMotionUpdates];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)startMotionUpdates {
    if (self.motionManager.isDeviceMotionActive) return;
    if (!self.motionManager.isDeviceMotionAvailable) return;
    __weak typeof(self) weakSelf = self;
    [self.motionManager startDeviceMotionUpdatesToQueue:[NSOperationQueue mainQueue]
                                            withHandler:^(CMDeviceMotion *motion, NSError *error) {
        if (!motion || !weakSelf) return;
        // Shift metallic sheen angle naturally as the user tilts the iPhone
        double angle = atan2(motion.gravity.y, motion.gravity.x) + motion.attitude.roll * 1.4;
        weakSelf.knobView.sheenAngle = (CGFloat)angle;
    }];
}

- (void)stopMotionUpdates {
    if (self.motionManager.isDeviceMotionActive) {
        [self.motionManager stopDeviceMotionUpdates];
    }
}

- (void)systemVolumeDidChange:(NSNotification *)note {
    NSNumber *v = note.userInfo[@"AVSystemController_AudioVolumeNotificationParameter"];
    if (v) {
        self.value = fmaxf(0.0f, fminf(1.0f, v.floatValue));
        [self setNeedsLayout];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width;
    CGFloat H = self.bounds.size.height;
    CGFloat trackH = 10.0;
    CGFloat knobSize = 26.0;

    self.trackBg.frame = CGRectMake(knobSize / 2.0, (H - trackH) / 2.0, W - knobSize, trackH);
    self.trackBg.layer.cornerRadius = trackH / 2.0;

    CGFloat fillW = self.trackBg.bounds.size.width * self.value;
    self.trackFill.frame = CGRectMake(0, 0, fillW, trackH);
    self.trackFillGrad.frame = self.trackFill.bounds;

    CGFloat knobX = knobSize / 2.0 + fillW;
    self.knobView.frame = CGRectMake(knobX - knobSize / 2.0, (H - knobSize) / 2.0, knobSize, knobSize);
}

- (void)updateValueFromTouch:(UITouch *)touch {
    CGFloat W = self.bounds.size.width;
    CGFloat usable = W - 26.0;
    if (usable <= 0) return;
    CGFloat x = [touch locationInView:self].x - 13.0;
    float v = fmaxf(0.0f, fminf(1.0f, (float)(x / usable)));
    self.value = v;
    if (self.systemSlider) {
        [self.systemSlider setValue:v animated:NO];
    }
    [self setNeedsLayout];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self updateValueFromTouch:[touches anyObject]];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self updateValueFromTouch:[touches anyObject]];
}

@end
