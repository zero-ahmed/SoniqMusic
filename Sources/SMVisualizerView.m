#import "SMVisualizerView.h"
#import "SMCompat.h"
#import "SMAudioShim.h"
#import <Accelerate/Accelerate.h>

#define kSMBarCount 36

@interface SMVisualizerView () {
    FFTSetup _fftSetup;
    float _window[SM_FFT_SIZE];
    float _samples[SM_FFT_SIZE];
    float _windowed[SM_FFT_SIZE];
    float _real[SM_FFT_SIZE / 2];
    float _imag[SM_FFT_SIZE / 2];
    float _magnitudes[SM_FFT_SIZE / 2];
    float _smoothed[kSMBarCount];
    double _bgPhase;
}
@property (nonatomic, strong) CAGradientLayer *bgGradient;
@property (nonatomic, strong) CAGradientLayer *bassGlowLayer;
@property (nonatomic, strong) CAGradientLayer *secondaryGlowLayer;
@property (nonatomic, strong) NSMutableArray<CAShapeLayer *> *barLayers;
@property (nonatomic, strong) NSMutableArray<CAShapeLayer *> *ringLayers;
@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic, strong) UIColor *primaryCol;
@property (nonatomic, strong) UIColor *secondaryCol;
@property (nonatomic, strong) UIColor *deepCol;
@end

static void sm_roundedRectPointAndNormal(CGPoint center, CGSize size, CGFloat cornerR, CGFloat tFrac, CGPoint *outPt, CGPoint *outNorm) {
    CGFloat hw = size.width * 0.5;
    CGFloat hh = size.height * 0.5;
    CGFloat r = fmin(cornerR, fmin(hw, hh));
    CGFloat sw = fmax(0.0, size.width - 2.0 * r);
    CGFloat sh = fmax(0.0, size.height - 2.0 * r);
    CGFloat arcLen = M_PI_2 * r;
    CGFloat total = 2.0 * sw + 2.0 * sh + 4.0 * arcLen;
    CGFloat d = fmod(fmax(0.0, tFrac), 1.0) * total;

    // Start at top-center moving clockwise
    CGFloat halfTop = sw * 0.5;
    if (d < halfTop) {
        *outPt = CGPointMake(center.x + d, center.y - hh);
        *outNorm = CGPointMake(0, -1);
        return;
    }
    d -= halfTop;
    if (d < arcLen) {
        CGFloat a = -M_PI_2 + (d / r);
        *outPt = CGPointMake(center.x + hw - r + cos(a) * r, center.y - hh + r + sin(a) * r);
        *outNorm = CGPointMake(cos(a), sin(a));
        return;
    }
    d -= arcLen;
    if (d < sh) {
        *outPt = CGPointMake(center.x + hw, center.y - hh + r + d);
        *outNorm = CGPointMake(1, 0);
        return;
    }
    d -= sh;
    if (d < arcLen) {
        CGFloat a = 0.0 + (d / r);
        *outPt = CGPointMake(center.x + hw - r + cos(a) * r, center.y + hh - r + sin(a) * r);
        *outNorm = CGPointMake(cos(a), sin(a));
        return;
    }
    d -= arcLen;
    if (d < sw) {
        *outPt = CGPointMake(center.x + hw - r - d, center.y + hh);
        *outNorm = CGPointMake(0, 1);
        return;
    }
    d -= sw;
    if (d < arcLen) {
        CGFloat a = M_PI_2 + (d / r);
        *outPt = CGPointMake(center.x - hw + r + cos(a) * r, center.y + hh - r + sin(a) * r);
        *outNorm = CGPointMake(cos(a), sin(a));
        return;
    }
    d -= arcLen;
    if (d < sh) {
        *outPt = CGPointMake(center.x - hw, center.y + hh - r - d);
        *outNorm = CGPointMake(-1, 0);
        return;
    }
    d -= sh;
    if (d < arcLen) {
        CGFloat a = M_PI + (d / r);
        *outPt = CGPointMake(center.x - hw + r + cos(a) * r, center.y - hh + r + sin(a) * r);
        *outNorm = CGPointMake(cos(a), sin(a));
        return;
    }
    d -= arcLen;
    *outPt = CGPointMake(center.x - hw + r + d, center.y - hh);
    *outNorm = CGPointMake(0, -1);
}


@implementation SMVisualizerView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = YES;
        self.userInteractionEnabled = NO;

        _primaryCol = [UIColor systemPinkColor];
        _secondaryCol = SMColorSystemIndigo();
        _deepCol = [UIColor colorWithRed:0.07 green:0.05 blue:0.12 alpha:1.0];

        _bgGradient = [CAGradientLayer layer];
        _bgGradient.startPoint = CGPointMake(0.15, 0.0);
        _bgGradient.endPoint = CGPointMake(0.85, 1.0);
        _bgGradient.locations = @[@0.0, @0.5, @1.0];
        [self.layer addSublayer:_bgGradient];

        _bassGlowLayer = [CAGradientLayer layer];
        _bassGlowLayer.type = kCAGradientLayerRadial;
        _bassGlowLayer.startPoint = CGPointMake(0.5, 0.35);
        _bassGlowLayer.endPoint = CGPointMake(1.1, 0.95);
        _bassGlowLayer.opacity = 0.55f;
        [self.layer addSublayer:_bassGlowLayer];

        _secondaryGlowLayer = [CAGradientLayer layer];
        _secondaryGlowLayer.type = kCAGradientLayerRadial;
        _secondaryGlowLayer.startPoint = CGPointMake(0.3, 0.75);
        _secondaryGlowLayer.endPoint = CGPointMake(1.0, 1.35);
        _secondaryGlowLayer.opacity = 0.45f;
        [self.layer addSublayer:_secondaryGlowLayer];

        _barLayers = [NSMutableArray arrayWithCapacity:kSMBarCount];
        for (NSInteger i = 0; i < kSMBarCount; i++) {
            CAShapeLayer *bar = [CAShapeLayer layer];
            bar.lineCap = kCALineCapRound;
            bar.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.42].CGColor;
            bar.fillColor = [UIColor clearColor].CGColor;
            [self.layer addSublayer:bar];
            [_barLayers addObject:bar];
        }

        _ringLayers = [NSMutableArray arrayWithCapacity:3];
        for (int i = 0; i < 3; i++) {
            CAShapeLayer *ring = [CAShapeLayer layer];
            ring.fillColor = [UIColor clearColor].CGColor;
            ring.lineWidth = 2.5 - i * 0.5;
            ring.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
            [self.layer addSublayer:ring];
            [_ringLayers addObject:ring];
        }

        _fftSetup = vDSP_create_fftsetup((vDSP_Length)log2(SM_FFT_SIZE), FFT_RADIX2);
        vDSP_hann_window(_window, SM_FFT_SIZE, vDSP_HANN_NORM);

        [self updateWithPrimaryColor:_primaryCol secondaryColor:_secondaryCol deepColor:_deepCol animated:NO];
    }
    return self;
}

- (void)dealloc {
    [_displayLink invalidate];
    if (_fftSetup) vDSP_destroy_fftsetup(_fftSetup);
}

- (void)setActive:(BOOL)active {
    _active = active;
    if (active) {
        if (!_displayLink) {
            _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
            _displayLink.preferredFramesPerSecond = 60;
            [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        }
    } else {
        [_displayLink invalidate];
        _displayLink = nil;
    }
}

- (void)setPosition:(SMVisualizerPosition)position {
    _position = position;
    [self renderFrameWithBass:0.0f];
}

- (void)setStyle:(SMVisualizerStyle)style {
    _style = style;
    [self renderFrameWithBass:0.0f];
}

- (void)updateWithPrimaryColor:(UIColor *)primary secondaryColor:(UIColor *)secondary deepColor:(UIColor *)deep animated:(BOOL)animated {
    _primaryCol = primary ?: [UIColor systemPinkColor];
    _secondaryCol = secondary ?: SMColorSystemIndigo();
    _deepCol = deep ?: [UIColor colorWithWhite:0.08 alpha:1.0];

    NSArray *colors = @[
        (__bridge id)[_primaryCol colorWithAlphaComponent:0.90].CGColor,
        (__bridge id)[_secondaryCol colorWithAlphaComponent:0.84].CGColor,
        (__bridge id)_deepCol.CGColor
    ];
    NSArray *glow1 = @[
        (__bridge id)[_primaryCol colorWithAlphaComponent:0.80].CGColor,
        (__bridge id)[_secondaryCol colorWithAlphaComponent:0.20].CGColor,
        (__bridge id)[UIColor clearColor].CGColor
    ];
    NSArray *glow2 = @[
        (__bridge id)[_secondaryCol colorWithAlphaComponent:0.70].CGColor,
        (__bridge id)[_primaryCol colorWithAlphaComponent:0.18].CGColor,
        (__bridge id)[UIColor clearColor].CGColor
    ];

    if (animated) {
        CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"colors"];
        anim.duration = 0.65;
        anim.fromValue = self.bgGradient.colors;
        anim.toValue = colors;
        [self.bgGradient addAnimation:anim forKey:@"colorsTransition"];
    }
    self.bgGradient.colors = colors;
    self.bassGlowLayer.colors = glow1;
    self.secondaryGlowLayer.colors = glow2;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.bgGradient.frame = self.bounds;
    self.bassGlowLayer.frame = self.bounds;
    self.secondaryGlowLayer.frame = self.bounds;
    [self renderFrameWithBass:0.0f];
}

- (void)renderFrameWithBass:(float)bassEnergy {
    CGFloat W = self.bounds.size.width;
    CGFloat H = self.bounds.size.height;
    if (W <= 0 || H <= 0) return;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    // 1. Samsung Music Moving Ambient Background Colors
    double p = _bgPhase;
    self.bgGradient.startPoint = CGPointMake(0.5 + 0.42 * cos(p), 0.15 + 0.18 * sin(p * 0.7));
    self.bgGradient.endPoint = CGPointMake(0.5 - 0.42 * cos(p), 0.85 - 0.18 * sin(p * 0.7));
    self.bgGradient.locations = @[@0.0, @(0.42 + 0.12 * sin(p * 0.5) + bassEnergy * 0.10), @1.0];

    self.bassGlowLayer.startPoint = CGPointMake(0.5 + 0.28 * cos(p * 0.9), 0.36 + 0.16 * sin(p * 1.1));
    self.bassGlowLayer.endPoint = CGPointMake(self.bassGlowLayer.startPoint.x + 0.65, self.bassGlowLayer.startPoint.y + 0.65);
    self.bassGlowLayer.opacity = 0.42f + bassEnergy * 0.52f;

    self.secondaryGlowLayer.startPoint = CGPointMake(0.5 - 0.28 * sin(p * 0.8), 0.72 - 0.18 * cos(p * 0.6));
    self.secondaryGlowLayer.endPoint = CGPointMake(self.secondaryGlowLayer.startPoint.x + 0.65, self.secondaryGlowLayer.startPoint.y + 0.65);
    self.secondaryGlowLayer.opacity = 0.32f + bassEnergy * 0.45f;

    BOOL hidden = (self.position == SMVisualizerPositionHidden);
    BOOL useBars = (!hidden && self.style == SMVisualizerStyleBars);
    BOOL useRings = (!hidden && self.style == SMVisualizerStyleGlowRings);

    for (CAShapeLayer *b in self.barLayers) b.hidden = !useBars;
    for (CAShapeLayer *r in self.ringLayers) r.hidden = !useRings;

    if (!hidden) {
        BOOL around = (self.position == SMVisualizerPositionAroundArtwork && self.artworkRadius > 10.0);
        CGPoint center = around ? self.artworkCenter : CGPointMake(W / 2.0, H - 22.0);
        CGFloat baseR = around ? (self.artworkRadius + 8.0) : 0.0;

        if (useBars) {
            if (around) {
                CGFloat maxLen = 28.0;
                for (NSInteger i = 0; i < kSMBarCount; i++) {
                    CGFloat level = _smoothed[i];
                    CGFloat len = 3.0 + level * maxLen;
                    CGPoint p0, p1;
                    if (self.artworkIsRoundedCard && self.artworkCardSize.width > 10.0) {
                        CGPoint basePt, norm;
                        CGSize padded = CGSizeMake(self.artworkCardSize.width + 12.0, self.artworkCardSize.height + 12.0);
                        sm_roundedRectPointAndNormal(center, padded, self.artworkCornerRadius + 6.0, (CGFloat)i / (CGFloat)kSMBarCount, &basePt, &norm);
                        p0 = basePt;
                        p1 = CGPointMake(basePt.x + norm.x * len, basePt.y + norm.y * len);
                    } else {
                        CGFloat angle = -M_PI_2 + (2.0 * M_PI * i) / kSMBarCount;
                        CGFloat r0 = baseR;
                        CGFloat r1 = baseR + len;
                        p0 = CGPointMake(center.x + cos(angle) * r0, center.y + sin(angle) * r0);
                        p1 = CGPointMake(center.x + cos(angle) * r1, center.y + sin(angle) * r1);
                    }

                    UIBezierPath *bp = [UIBezierPath bezierPath];
                    [bp moveToPoint:p0];
                    [bp addLineToPoint:p1];

                    CAShapeLayer *bar = self.barLayers[i];
                    bar.lineWidth = 3.8;
                    bar.path = bp.CGPath;
                    bar.opacity = (float)(0.35 + level * 0.60);
                }
            } else {
                CGFloat barAreaW = W - 40.0;
                CGFloat spacing = 4.0;
                CGFloat barW = fmax(2.5, (barAreaW - spacing * (kSMBarCount - 1)) / kSMBarCount);
                CGFloat maxBarH = fmin(68.0, H * 0.10);
                CGFloat baseY = H - 18.0;

                for (NSInteger i = 0; i < kSMBarCount; i++) {
                    CGFloat level = _smoothed[i];
                    CGFloat bh = 3.5 + level * maxBarH;
                    CGFloat bx = 20.0 + i * (barW + spacing) + barW * 0.5;

                    UIBezierPath *bp = [UIBezierPath bezierPath];
                    [bp moveToPoint:CGPointMake(bx, baseY)];
                    [bp addLineToPoint:CGPointMake(bx, baseY - bh)];

                    CAShapeLayer *bar = self.barLayers[i];
                    bar.lineWidth = barW;
                    bar.path = bp.CGPath;
                    bar.opacity = (float)(0.30 + level * 0.65);
                }
            }
        } else if (useRings) {
            CGPoint ringCenter = around ? self.artworkCenter : CGPointMake(W / 2.0, H - 8.0);
            CGFloat ringBase = around ? (self.artworkRadius + 8.0) : 28.0;
            for (int i = 0; i < 3; i++) {
                float energy = _smoothed[i * 4] * 0.6f + bassEnergy * 0.5f;
                UIBezierPath *rp = nil;
                if (around && self.artworkIsRoundedCard && self.artworkCardSize.width > 10.0) {
                    CGFloat pad = 10.0 + i * 14.0 + energy * (14.0 + i * 6.0);
                    CGRect rRect = CGRectMake(ringCenter.x - (self.artworkCardSize.width * 0.5 + pad),
                                              ringCenter.y - (self.artworkCardSize.height * 0.5 + pad),
                                              self.artworkCardSize.width + pad * 2.0,
                                              self.artworkCardSize.height + pad * 2.0);
                    rp = [UIBezierPath bezierPathWithRoundedRect:rRect cornerRadius:self.artworkCornerRadius + pad * 0.6];
                } else {
                    CGFloat r = ringBase + i * 16.0 + energy * (18.0 + i * 8.0);
                    rp = [UIBezierPath bezierPathWithArcCenter:ringCenter radius:r startAngle:(around ? 0 : M_PI) endAngle:(around ? M_PI * 2 : 0) clockwise:YES];
                }
                CAShapeLayer *ring = self.ringLayers[i];
                ring.path = rp.CGPath;
                ring.opacity = fmax(0.15f, 0.72f - i * 0.18f + energy * 0.25f);
            }
        }
    }

    [CATransaction commit];
}

- (void)tick {
    sm_audio_copy_fft_samples(_samples, SM_FFT_SIZE);

    if (sm_audio_is_playing() && _fftSetup) {
        vDSP_vmul(_samples, 1, _window, 1, _windowed, 1, SM_FFT_SIZE);
        DSPSplitComplex split = { _real, _imag };
        vDSP_ctoz((DSPComplex *)_windowed, 2, &split, 1, SM_FFT_SIZE / 2);
        vDSP_fft_zrip(_fftSetup, &split, 1, (vDSP_Length)log2(SM_FFT_SIZE), FFT_FORWARD);
        vDSP_zvmags(&split, 1, _magnitudes, 1, SM_FFT_SIZE / 2);

        float bassSum = 0.0f;
        for (NSInteger b = 0; b < kSMBarCount; b++) {
            NSInteger startBin = (NSInteger)(powf(220.0f, (float)b / kSMBarCount));
            NSInteger endBin = (NSInteger)(powf(220.0f, (float)(b + 1) / kSMBarCount));
            if (endBin <= startBin) endBin = startBin + 1;
            if (endBin >= SM_FFT_SIZE / 2) endBin = SM_FFT_SIZE / 2 - 1;

            float avg = 0.0f;
            for (NSInteger k = startBin; k < endBin; k++) {
                avg += sqrtf(_magnitudes[k]);
            }
            avg /= (float)(endBin - startBin);

            float norm = fminf(1.0f, log1pf(avg * 0.14f) / 3.2f);
            float coeff = (norm > _smoothed[b]) ? 0.44f : 0.16f;
            _smoothed[b] += (norm - _smoothed[b]) * coeff;

            if (b < 5) bassSum += _smoothed[b];
        }
        float bass = fminf(1.0f, bassSum / 3.5f);
        _bgPhase += 0.018 + bass * 0.028;
        [self renderFrameWithBass:bass];
    } else {
        for (NSInteger b = 0; b < kSMBarCount; b++) {
            _smoothed[b] *= 0.85f;
        }
        _bgPhase += 0.005;
        [self renderFrameWithBass:0.0f];
    }
}

@end
