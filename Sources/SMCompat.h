#ifndef SM_COMPAT_H
#define SM_COMPAT_H

#import <UIKit/UIKit.h>

static inline UIColor *SMColorLabel(void) {
    if (@available(iOS 13.0, *)) return [UIColor labelColor];
    return [UIColor blackColor];
}

static inline UIColor *SMColorSecondaryLabel(void) {
    if (@available(iOS 13.0, *)) return [UIColor secondaryLabelColor];
    return [UIColor colorWithWhite:0.42 alpha:1.0];
}

static inline UIColor *SMColorSystemBackground(void) {
    if (@available(iOS 13.0, *)) return [UIColor systemBackgroundColor];
    return [UIColor whiteColor];
}

static inline UIColor *SMColorSystemGroupedBackground(void) {
    if (@available(iOS 13.0, *)) return [UIColor systemGroupedBackgroundColor];
    return [UIColor colorWithRed:0.949 green:0.949 blue:0.969 alpha:1.0];
}

static inline UIColor *SMColorSecondarySystemGroupedBackground(void) {
    if (@available(iOS 13.0, *)) return [UIColor secondarySystemGroupedBackgroundColor];
    return [UIColor whiteColor];
}

static inline UIColor *SMColorSecondarySystemFill(void) {
    if (@available(iOS 13.0, *)) return [UIColor secondarySystemFillColor];
    return [UIColor colorWithWhite:0.47 alpha:0.16];
}

static inline UIColor *SMColorTertiarySystemFill(void) {
    if (@available(iOS 13.0, *)) return [UIColor tertiarySystemFillColor];
    return [UIColor colorWithWhite:0.47 alpha:0.12];
}

static inline UIColor *SMColorSeparator(void) {
    if (@available(iOS 13.0, *)) return [UIColor separatorColor];
    return [UIColor colorWithWhite:0.24 alpha:0.28];
}

static inline UIColor *SMColorSystemPink(void) {
    if (@available(iOS 13.0, *)) return [UIColor systemPinkColor];
    return [UIColor colorWithRed:1.0 green:0.176 blue:0.333 alpha:1.0];
}

static inline UIColor *SMColorSystemYellow(void) {
    if (@available(iOS 13.0, *)) return [UIColor systemYellowColor];
    return [UIColor colorWithRed:1.0 green:0.8 blue:0.0 alpha:1.0];
}

static inline UIColor *SMColorSystemRed(void) {
    if (@available(iOS 13.0, *)) return [UIColor systemRedColor];
    return [UIColor colorWithRed:1.0 green:0.231 blue:0.188 alpha:1.0];
}

static inline UIColor *SMColorSystemIndigo(void) {
    if (@available(iOS 13.0, *)) return [UIColor systemIndigoColor];
    return [UIColor colorWithRed:0.345 green:0.337 blue:0.839 alpha:1.0];
}

static NSString *const SMUTIImage  = @"public.image";
static NSString *const SMUTIAudio  = @"public.audio";
static NSString *const SMUTIFolder = @"public.folder";
static NSString *const SMUTIMovie  = @"public.movie";
static NSString *const SMUTIVideo  = @"public.video";

static inline UIBlurEffect *SMChromeBlurEffect(void) {
    if (@available(iOS 13.0, *)) {
        return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial];
    }
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleExtraLight];
}

static inline UIActivityIndicatorViewStyle SMSpinnerStyleLarge(void) {
    if (@available(iOS 13.0, *)) {
        return UIActivityIndicatorViewStyleLarge;
    }
    return UIActivityIndicatorViewStyleGray;
}

static inline CGFloat SMSafeAreaBottom(UIView *view) {
    if (@available(iOS 11.0, *)) {
        return view.safeAreaInsets.bottom;
    }
    return 0.0;
}

static inline void SMSetButtonSymbolOrText(UIButton *btn, NSString *symbol, CGFloat pt, UIFontWeight weight, NSString *fallbackText) {
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:pt weight:(UIImageSymbolWeight)weight];
        [btn setImage:[UIImage systemImageNamed:symbol withConfiguration:cfg] forState:UIControlStateNormal];
        [btn setTitle:nil forState:UIControlStateNormal];
    } else {
        [btn setImage:nil forState:UIControlStateNormal];
        [btn setTitle:fallbackText forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:MAX(12.0, pt) weight:weight];
    }
}

static inline void SMSetPillButtonContent(UIButton *btn, NSString *title, NSString *symbol, NSString *fallbackPrefix) {
    if (@available(iOS 13.0, *)) {
        [btn setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
        [btn setTitle:[NSString stringWithFormat:@" %@", title] forState:UIControlStateNormal];
    } else {
        [btn setImage:nil forState:UIControlStateNormal];
        NSString *p = fallbackPrefix.length ? [fallbackPrefix stringByAppendingString:@" "] : @"";
        [btn setTitle:[NSString stringWithFormat:@"%@%@", p, title] forState:UIControlStateNormal];
    }
}

static inline void SMSetArtworkPlaceholder(UIImageView *iv, UIColor *tint, CGFloat pt) {
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:pt weight:UIImageSymbolWeightMedium];
        iv.image = [UIImage systemImageNamed:@"music.note" withConfiguration:cfg];
        iv.tintColor = tint;
    } else {
        CGSize sz = CGSizeMake(64, 64);
        UIGraphicsBeginImageContextWithOptions(sz, NO, 0);
        NSDictionary *attrs = @{
            NSFontAttributeName: [UIFont systemFontOfSize:34 weight:UIFontWeightBold],
            NSForegroundColorAttributeName: tint ?: [UIColor whiteColor]
        };
        CGSize ts = [@"♪" sizeWithAttributes:attrs];
        [@"♪" drawAtPoint:CGPointMake((sz.width - ts.width) / 2.0, (sz.height - ts.height) / 2.0) withAttributes:attrs];
        UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        iv.image = img;
    }
}

#endif
