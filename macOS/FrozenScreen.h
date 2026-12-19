#import <Cocoa/Cocoa.h>

// Returns display ID → CGImage on the main queue, after all displays are frozen.
void freezeScreens(NSArray<NSScreen *> *screens, void (^completion)(NSDictionary *images, NSError *error));
