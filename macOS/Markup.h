#import <Cocoa/Cocoa.h>

typedef NS_ENUM(NSInteger, MarkTool) { SelectArea, Box, Oval, Arrow, Pen, TextLabel, Mosaic };

@interface Mark : NSObject
@property MarkTool tool;
@property NSPoint start, end;
@property(strong) NSColor *color;
@property(strong) NSBezierPath *stroke;
@property(copy) NSString *text;
- (void)drawWithMosaic:(NSImage *)mosaic inBounds:(NSRect)bounds;
@end

// All marks are in top-left-origin display points. The crop is in physical pixels.
NSImage *makeMosaic(CGImageRef screen, NSSize pointSize);
NSData *renderSelection(CGImageRef screen, NSRect pixels, NSRect bounds, NSArray<Mark *> *marks, NSImage *mosaic);
