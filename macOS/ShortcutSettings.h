#import <Cocoa/Cocoa.h>

NSString *ShortcutTitle(UInt32 code, UInt32 modifiers);
@interface ShortcutSettings : NSWindowController
@property(copy) BOOL (^apply)(UInt32 code, UInt32 modifiers);
@property(readonly) BOOL recording;
- (void)present:(NSString *)title available:(BOOL)available;
- (void)stopRecording;
- (void)updated:(NSString *)title;
@end
