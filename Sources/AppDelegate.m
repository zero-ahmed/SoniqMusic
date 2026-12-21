#import "AppDelegate.h"
#import "SMLibraryViewController.h"
#import "SMClassicLibraryViewController.h"
#import "SMAudioEngine.h"

@implementation AppDelegate

- (UIViewController *)buildRootViewController {
    if ([SMAudioEngine sharedEngine].classicUIEnabled) {
        return [[SMClassicTabBarController alloc] init];
    }
    SMLibraryViewController *libVC = [[SMLibraryViewController alloc] init];
    return [[UINavigationController alloc] initWithRootViewController:libVC];
}

- (void)handleUIModeChange {
    UIViewController *newRoot = [self buildRootViewController];
    [UIView transitionWithView:self.window
                      duration:0.28
                       options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{
        self.window.rootViewController = newRoot;
    } completion:nil];
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [self buildRootViewController];
    [self.window makeKeyAndVisible];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleUIModeChange)
                                                 name:SMAudioEngineDidChangeUIModeNotification
                                               object:nil];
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
                UIViewController *root = self.window.rootViewController;
                if ([root respondsToSelector:@selector(presentClassicNowPlaying)]) {
                    [root performSelector:@selector(presentClassicNowPlaying)];
                } else if ([root isKindOfClass:[UINavigationController class]]) {
                    UIViewController *top = ((UINavigationController *)root).topViewController;
                    if ([top respondsToSelector:@selector(presentNowPlaying)]) {
                        [top performSelector:@selector(presentNowPlaying)];
                    }
                }
            }
        }
        return YES;
    }

    [[SMAudioEngine sharedEngine] importFileURLs:@[url]];
    return YES;
}

@end
