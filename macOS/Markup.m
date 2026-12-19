#import "Markup.h"

@implementation Mark
- (void)drawWithMosaic:(NSImage *)mosaic inBounds:(NSRect)bounds {
    NSRect rect = NSMakeRect(MIN(_start.x,_end.x), MIN(_start.y,_end.y), fabs(_end.x-_start.x), fabs(_end.y-_start.y));
    NSBezierPath *path = nil;
    switch (_tool) {
        case Box: path = [NSBezierPath bezierPathWithRect:rect]; break;
        case Oval: path = [NSBezierPath bezierPathWithOvalInRect:rect]; break;
        case Arrow: {
            CGFloat dx = _end.x-_start.x, dy = _end.y-_start.y;
            CGFloat length = hypot(dx,dy);
            if (length < 1) return;
            NSPoint unit = NSMakePoint(dx/length,dy/length);
            CGFloat head = MIN(14,length*0.45);
            NSPoint neck = NSMakePoint(_end.x-head*unit.x,_end.y-head*unit.y);
            path = [NSBezierPath bezierPath];
            [path moveToPoint:_start]; [path lineToPoint:neck];
            NSBezierPath *tip = [NSBezierPath bezierPath];
            [tip moveToPoint:_end];
            [tip lineToPoint:NSMakePoint(neck.x-head*.45*unit.y,neck.y+head*.45*unit.x)];
            [tip lineToPoint:NSMakePoint(neck.x+head*.45*unit.y,neck.y-head*.45*unit.x)];
            [tip closePath]; [_color setFill]; [tip fill];
            break;
        }
        case Pen:
            path = _stroke;
            if (path.elementCount < 2) {
                [_color setFill];
                [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(_start.x-1.5,_start.y-1.5,3,3)] fill];
            }
            break;
        case TextLabel:
            [_text drawAtPoint:_start withAttributes:@{NSFontAttributeName:[NSFont boldSystemFontOfSize:18],
                                                       NSForegroundColorAttributeName:_color}];
            return;
        case Mosaic:
            [NSGraphicsContext saveGraphicsState];
            NSRectClip(rect);
            if (mosaic) {
                NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationNone;
                [mosaic drawInRect:bounds fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1
                    respectFlipped:YES hints:@{NSImageHintInterpolation:@(NSImageInterpolationNone)}];
            } else { [NSColor.darkGrayColor setFill]; NSRectFill(rect); }
            [NSGraphicsContext restoreGraphicsState];
            return;
        case SelectArea: return;
    }
    [_color setStroke];
    path.lineWidth = 3;
    path.lineCapStyle = NSLineCapStyleRound;
    path.lineJoinStyle = NSLineJoinStyleRound;
    [path stroke];
}
@end

static CGContextRef bitmapContext(size_t width, size_t height) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL,width,height,8,0,space,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    return ctx;
}

NSImage *makeMosaic(CGImageRef screen, NSSize pointSize) {
    size_t width = MAX(1,ceil(pointSize.width/12)), height = MAX(1,ceil(pointSize.height/12));
    CGContextRef ctx = bitmapContext(width,height);
    if (!ctx) return nil;
    CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
    CGContextDrawImage(ctx,CGRectMake(0,0,width,height),screen);
    CGImageRef small = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!small) return nil;
    NSImage *image = [[NSImage alloc] initWithCGImage:small size:NSMakeSize(width,height)];
    CGImageRelease(small);
    return image;
}

NSData *renderSelection(CGImageRef screen, NSRect pixels, NSRect bounds, NSArray<Mark *> *marks, NSImage *mosaic) {
    CGImageRef crop = CGImageCreateWithImageInRect(screen,pixels);
    if (!crop) return nil;
    if (marks.count) {
        CGContextRef ctx = bitmapContext(CGImageGetWidth(crop),CGImageGetHeight(crop));
        if (!ctx) { CGImageRelease(crop); return nil; }
        CGContextDrawImage(ctx,(CGRect){CGPointZero,pixels.size},crop);
        CGImageRelease(crop);
        CGContextTranslateCTM(ctx,-NSMinX(pixels),NSMaxY(pixels));
        CGContextScaleCTM(ctx,CGImageGetWidth(screen)/NSWidth(bounds),-(CGFloat)CGImageGetHeight(screen)/NSHeight(bounds));
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:YES]];
        for (Mark *mark in marks) [mark drawWithMosaic:mosaic inBounds:bounds];
        [NSGraphicsContext restoreGraphicsState];
        crop = CGBitmapContextCreateImage(ctx);
        CGContextRelease(ctx);
        if (!crop) return nil;
    }
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithCGImage:crop];
    CGImageRelease(crop);
    return [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}
