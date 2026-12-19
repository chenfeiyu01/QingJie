#import <Cocoa/Cocoa.h>

typedef NS_ENUM(NSInteger, CaptureAction) { CancelCapture, CopyCapture, SaveCapture, PathCapture };

@interface SelectionView : NSView
// Window rectangles use local, top-left-origin points in front-to-back order.
- (instancetype)initWithFrame:(NSRect)frame image:(CGImageRef)image windows:(NSArray<NSValue *> *)windows;
@property(copy) void (^finish)(CaptureAction action, NSData *png);
@property(copy) void (^beganSelection)(SelectionView *view);
- (void)clearSelection;
- (void)highlightUnderPointer;
@end
