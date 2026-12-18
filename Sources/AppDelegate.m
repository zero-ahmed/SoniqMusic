#import "AppDelegate.h"
#import "SMLibraryViewController.h"
#import "SMAudioEngine.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];

    SMLibraryViewController *libVC = [[SMLibraryViewController alloc] init];
    UINavigationController *libNav = [[UINavigationController alloc] initWithRootViewController:libVC];

    self.window.rootViewController = libNav;
    [self.window makeKeyAndVisible];
    return YES;
}

- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey,id> *)options {
    if (!url) return YES;
    if ([url.scheme.lowercaseString isEqualToString:@"soniqmusic"]) {
        NSString *host = url.host.lowercaseString ?: @"";
        NSString *path = url.path.lowercaseString ?: @"";
        SMAudioEngine *eng = [SMAudioEngine sharedEngine];
        if ([host isEqualToString:@"control"]) {
            if ([path isEqualToString:@"/playpause"]) {
                [eng togglePlayPause];
            } else if ([path isEqualToString:@"/next"]) {
                [eng nextTrack];
            } else if ([path isEqualToString:@"/prev"]) {
                [eng previousTrack];
            }
        } else if ([host isEqualToString:@"play"]) {
            NSURLComponents *comp = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
            for (NSURLQueryItem *q in comp.queryItems) {
                if ([q.name isEqualToString:@"path"] && q.value.length) {
                    [eng playTrackWithPath:q.value];
                    break;
                }
            }
        } else if ([host isEqualToString:@"open"]) {
            if (eng.currentTrack) {
                UINavigationController *nav = (UINavigationController *)self.window.rootViewController;
                UIViewController *top = [nav isKindOfClass:[UINavigationController class]] ? nav.topViewController : self.window.rootViewController;
                if ([top respondsToSelector:@selector(presentNowPlaying)]) {
                    [top performSelector:@selector(presentNowPlaying)];
                }
            }
        }
        return YES;
    }

    [[SMAudioEngine sharedEngine] importFileURLs:@[url]];
    return YES;
}

@end
