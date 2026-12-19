#import <Cocoa/Cocoa.h>
BOOL isClaudeWindow(NSString *bundle, NSString *title);
BOOL frontIsClaude(NSRunningApplication *app);
NSString *writeCLIImage(NSData *data, NSError **error);
void cleanCLIImages(void);
