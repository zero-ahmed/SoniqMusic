#import <Foundation/Foundation.h>

static NSString *const kSoniqBundleID = @"com.zeroahmed.soniqmusic";
static NSString *const kSoniqStatePath = @"/var/mobile/Media/.soniqmusic_widget/state.json";

static BOOL sm_isSoniqCurrentlyPlaying(void) {
    NSData *data = [NSData dataWithContentsOfFile:kSoniqStatePath];
    if (!data) return NO;
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![json isKindOfClass:[NSDictionary class]]) return NO;
    return [json[@"isPlaying"] boolValue];
}

static BOOL sm_isAppSwitcherKillReason(long long reason, NSString *desc) {
    // FrontBoard FBProcessKillReasonUserExit == 1 on iOS 13–16
    if (reason == 1) return YES;
    if (desc.length > 0) {
        NSString *low = desc.lowercaseString;
        if ([low containsString:@"switcher"] ||
            [low containsString:@"swipe"] ||
            [low containsString:@"user"] ||
            [low containsString:@"quit"]) {
            return YES;
        }
    }
    return NO;
}

@interface FBProcess : NSObject
@property (nonatomic, readonly, copy) NSString *bundleIdentifier;
@end

@interface FBApplicationProcess : FBProcess
@end

%hook FBApplicationProcess

- (void)killForReason:(long long)reason andReport:(BOOL)report withDescription:(NSString *)desc completion:(void (^)(void))completion {
    NSString *bid = self.bundleIdentifier;
    if ([bid isEqualToString:kSoniqBundleID] &&
        sm_isAppSwitcherKillReason(reason, desc) &&
        sm_isSoniqCurrentlyPlaying()) {
        // Keep Soniq Music alive in the background while allowing the switcher card to dismiss
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion();
            });
        }
        return;
    }
    %orig;
}

%end
