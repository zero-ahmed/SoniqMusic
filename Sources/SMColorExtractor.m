#import "SMColorExtractor.h"
#import "SMCompat.h"

@implementation SMColorExtractor

+ (void)extractPaletteFromImage:(UIImage *)image
                   fallbackSeed:(NSString *)seed
                     completion:(void (^)(UIColor *primary, UIColor *secondary, UIColor *deep))completion {
    if (!completion) return;
    if (!image || !image.CGImage) {
        NSUInteger hash = seed.hash ?: 42;
        CGFloat hue = (CGFloat)(hash % 360) / 360.0;
        UIColor *p = [UIColor colorWithHue:hue saturation:0.74 brightness:0.86 alpha:1.0];
        UIColor *s = [UIColor colorWithHue:fmod(hue + 0.14, 1.0) saturation:0.68 brightness:0.65 alpha:1.0];
        UIColor *d = [UIColor colorWithHue:hue saturation:0.80 brightness:0.16 alpha:1.0];
        completion(p, s, d);
        return;
    }

    const int W = 24, H = 24;
    uint8_t pixels[W * H * 4];
    memset(pixels, 0, sizeof(pixels));
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(pixels, W, H, 8, W * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) {
        [self extractPaletteFromImage:nil fallbackSeed:seed completion:completion];
        return;
    }
    CGContextDrawImage(ctx, CGRectMake(0, 0, W, H), image.CGImage);
    CGContextRelease(ctx);

    // Bucket hues into 12 bins weighted by saturation & mid-brightness (Samsung Music style)
    double binWeight[12] = {0};
    double binR[12] = {0}, binG[12] = {0}, binB[12] = {0};
    double avgR = 0, avgG = 0, avgB = 0;
    int total = 0;

    for (int i = 0; i < W * H; i++) {
        double r = pixels[i * 4] / 255.0;
        double g = pixels[i * 4 + 1] / 255.0;
        double b = pixels[i * 4 + 2] / 255.0;
        double a = pixels[i * 4 + 3] / 255.0;
        if (a < 0.5) continue;

        avgR += r; avgG += g; avgB += b; total++;

        UIColor *col = [UIColor colorWithRed:r green:g blue:b alpha:1.0];
        CGFloat h = 0, s = 0, br = 0, al = 0;
        [col getHue:&h saturation:&s brightness:&br alpha:&al];
        if (br < 0.14 || br > 0.94 || s < 0.15) continue;

        int idx = ((int)(h * 12.0)) % 12;
        double w = (s * 1.6) * (1.0 - fabs(br - 0.58));
        binWeight[idx] += w;
        binR[idx] += r * w;
        binG[idx] += g * w;
        binB[idx] += b * w;
    }

    int top1 = 0, top2 = 1;
    for (int i = 1; i < 12; i++) {
        if (binWeight[i] > binWeight[top1]) {
            top2 = top1;
            top1 = i;
        } else if (binWeight[i] > binWeight[top2]) {
            top2 = i;
        }
    }

    UIColor *primary = nil;
    UIColor *secondary = nil;
    if (binWeight[top1] > 0.1) {
        primary = [UIColor colorWithRed:binR[top1] / binWeight[top1]
                                  green:binG[top1] / binWeight[top1]
                                   blue:binB[top1] / binWeight[top1]
                                  alpha:1.0];
    } else if (total > 0) {
        primary = [UIColor colorWithRed:avgR / total green:avgG / total blue:avgB / total alpha:1.0];
    } else {
        primary = SMColorSystemPink();
    }

    if (binWeight[top2] > 0.1 && top2 != top1) {
        secondary = [UIColor colorWithRed:binR[top2] / binWeight[top2]
                                    green:binG[top2] / binWeight[top2]
                                     blue:binB[top2] / binWeight[top2]
                                    alpha:1.0];
    } else {
        CGFloat h = 0, s = 0, br = 0, al = 0;
        [primary getHue:&h saturation:&s brightness:&br alpha:&al];
        secondary = [UIColor colorWithHue:fmod(h + 0.12, 1.0) saturation:fmin(1.0, s * 0.9) brightness:fmax(0.35, br * 0.72) alpha:1.0];
    }

    CGFloat h = 0, s = 0, br = 0, al = 0;
    [primary getHue:&h saturation:&s brightness:&br alpha:&al];
    UIColor *deep = [UIColor colorWithHue:h saturation:fmin(1.0, s * 0.95) brightness:0.13 alpha:1.0];
    completion(primary, secondary, deep);
}

@end
