#import <UIKit/UIKit.h>

@interface SMVideoImportViewController : UIViewController

- (instancetype)initWithVideoURL:(NSURL *)videoURL
                  suggestedTitle:(NSString *)title
             deleteVideoOnDealloc:(BOOL)deleteOnDealloc
             stopSecurityOnDealloc:(BOOL)stopSecurity;

@end
