#import "SelectionView.h"
#import "Markup.h"

typedef NS_OPTIONS(NSUInteger, Edges) {
    Left = 1, Right = 2, Top = 4, Bottom = 8
};
typedef NS_ENUM(NSUInteger, Gesture) { Idle, Pending, Drawing, Moving, Resizing, Marking };

static CGFloat clamp(CGFloat x, CGFloat low, CGFloat high) { return MAX(low, MIN(x, high)); }
static NSRect between(NSPoint a, NSPoint b) {
    return NSMakeRect(MIN(a.x,b.x), MIN(a.y,b.y), fabs(a.x-b.x), fabs(a.y-b.y));
}
static NSColor *green(void) { return [NSColor colorWithSRGBRed:0.05 green:0.83 blue:0.45 alpha:1]; }

@interface SelectionView () <NSTextFieldDelegate>
@end

@implementation SelectionView {
    NSSize _pixels;
    id _frozen;
    NSMutableArray<Mark *> *_marks, *_undone;
    Mark *_draft;
    NSImage *_mosaic;
    MarkTool _tool;
    NSArray<NSButton *> *_toolButtons;
    NSArray<NSColor *> *_colors;
    NSUInteger _colorIndex;
    NSButton *_colorButton, *_undo, *_redo;
    NSTextField *_textField;
    NSArray<NSValue *> *_windows;
    NSRect _selection, _hover, _initial;
    NSPoint _anchor;
    Edges _edges;
    Gesture _gesture;
    NSStackView *_toolbar;
    NSTrackingArea *_tracking;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (instancetype)initWithFrame:(NSRect)frame image:(CGImageRef)image windows:(NSArray<NSValue *> *)windows {
    if ((self = [super initWithFrame:frame])) {
        _pixels = NSMakeSize(CGImageGetWidth(image),CGImageGetHeight(image));
        _frozen = (__bridge id)image;
        _windows = [windows copy];
        _marks = [NSMutableArray array]; _undone = [NSMutableArray array];
        _colors = @[[NSColor colorWithSRGBRed:1 green:.23 blue:.18 alpha:1],
                    [NSColor colorWithSRGBRed:1 green:.81 blue:.15 alpha:1],
                    [NSColor colorWithSRGBRed:.18 green:.79 blue:.42 alpha:1],
                    [NSColor colorWithSRGBRed:.18 green:.58 blue:1 alpha:1], NSColor.whiteColor, NSColor.blackColor];
        NSArray *names = @[@"调整选区",@"矩形",@"椭圆",@"箭头",@"画笔",@"文字",@"马赛克"];
        NSArray *symbols = @[@"cursorarrow",@"rectangle",@"circle",@"arrow.up.right",@"pencil",@"textformat",@"checkerboard.rectangle"];
        NSMutableArray *buttons = [NSMutableArray array];
        for (NSInteger i=0; i<(NSInteger)names.count; i++) {
            NSButton *button = [self toolButton:names[i] symbol:symbols[i] action:@selector(chooseTool:)];
            button.tag = i;
            [buttons addObject:button];
        }
        _toolButtons = buttons.copy;
        _colorButton = [self toolButton:@"切换标注颜色" symbol:@"circle.inset.filled" action:@selector(nextColor:)];
        _undo = [self toolButton:@"撤销（⌘Z）" symbol:@"arrow.uturn.backward" action:@selector(undoMark:)];
        _redo = [self toolButton:@"重做（⇧⌘Z）" symbol:@"arrow.uturn.forward" action:@selector(redoMark:)];
        NSButton *cancel = [self toolButton:@"取消（Esc）" symbol:@"xmark" action:@selector(cancelOperation:)];
        NSButton *save = [self toolButton:@"保存到…（⌘S）" symbol:nil action:@selector(saveSelection:)];
        save.title = @"保存…";
        NSButton *copy = [self toolButton:@"复制（回车或 ⌘C）" symbol:nil action:@selector(copySelection:)];
        copy.title = @"✓ 复制"; copy.contentTintColor = green();
        NSButton *path = [self toolButton:@"复制临时图片路径（⌘⇧C）" symbol:@"link" action:@selector(copyPath:)];
        [buttons addObjectsFromArray:@[_colorButton,_undo,_redo,path,cancel,save,copy]];
        _toolbar = [NSStackView stackViewWithViews:buttons];
        _toolbar.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        _toolbar.spacing = 3;
        _toolbar.edgeInsets = NSEdgeInsetsMake(6,6,6,6);
        _toolbar.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        _toolbar.wantsLayer = YES;
        _toolbar.layer.backgroundColor = [NSColor colorWithWhite:0.12 alpha:0.98].CGColor;
        _toolbar.layer.cornerRadius = 7;
        _toolbar.hidden = YES;
        [self addSubview:_toolbar];
        [self syncTools];
    }
    return self;
}

- (NSButton *)toolButton:(NSString *)label symbol:(NSString *)symbol action:(SEL)action {
    NSButton *button = [NSButton buttonWithTitle:label target:self action:action];
    button.bordered = NO; button.refusesFirstResponder = YES;
    button.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    if (symbol) {
        NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:label];
        if (image) { button.image = image; button.imagePosition = NSImageOnly; }
        else button.title = [label substringToIndex:1];
    }
    [button.widthAnchor constraintEqualToConstant:symbol ? 28 : 51].active = YES;
    [button.heightAnchor constraintEqualToConstant:28].active = YES;
    button.toolTip = label; [button setAccessibilityLabel:label];
    button.contentTintColor = NSColor.whiteColor;
    button.wantsLayer = YES;
    button.layer.cornerRadius = 4;
    return button;
}
- (void)syncTools {
    for (NSButton *button in _toolButtons) {
        BOOL active = button.tag == _tool;
        button.layer.backgroundColor = active ? [NSColor colorWithWhite:1 alpha:.2].CGColor : nil;
        button.contentTintColor = active ? green() : NSColor.whiteColor;
        [button setAccessibilityValue:@(active)];
    }
    NSArray *names = @[@"红",@"黄",@"绿",@"蓝",@"白",@"黑"];
    _colorButton.contentTintColor = _colors[_colorIndex];
    _colorButton.toolTip = [NSString stringWithFormat:@"标注颜色：%@（点按切换）",names[_colorIndex]];
    _colorButton.layer.backgroundColor = [NSColor colorWithWhite:.48 alpha:.6].CGColor;
    _undo.enabled = _marks.count > 0; _redo.enabled = _undone.count > 0;
}
- (void)finishText:(BOOL)commit {
    if (!_textField) return;
    NSTextField *input = _textField;
    _textField = nil;
    _draft.text = input.stringValue;
    input.delegate = nil;
    [input removeFromSuperview];
    if (commit && _draft.text.length) { [_marks addObject:_draft]; [_undone removeAllObjects]; }
    _draft = nil;
    [self.window makeFirstResponder:self];
    [self syncTools];
    self.needsDisplay = YES;
}
- (void)chooseTool:(NSButton *)sender {
    [self finishText:YES]; _tool = (MarkTool)sender.tag;
    [self syncTools]; [self.window makeFirstResponder:self]; [self highlightUnderPointer];
}
- (void)nextColor:(id)sender {
    [self finishText:YES]; _colorIndex = (_colorIndex+1)%_colors.count; [self syncTools];
}
- (void)undoMark:(id)sender {
    [self finishText:YES];
    if (_marks.count) { [_undone addObject:_marks.lastObject]; [_marks removeLastObject]; }
    [self syncTools]; self.needsDisplay = YES;
}
- (void)redoMark:(id)sender {
    [self finishText:YES];
    if (_undone.count) { [_marks addObject:_undone.lastObject]; [_undone removeLastObject]; }
    [self syncTools]; self.needsDisplay = YES;
}
- (void)beginTextAt:(NSPoint)p {
    CGFloat width = MIN(240,NSWidth(_selection)), height = MIN(27,NSHeight(_selection));
    p.x = MIN(p.x,NSMaxX(_selection)-MIN(width,70));
    p.y = MIN(p.y,NSMaxY(_selection)-height);
    _draft.start = p;
    _textField = [[NSTextField alloc] initWithFrame:NSMakeRect(p.x,p.y,MIN(width,NSMaxX(_selection)-p.x),height)];
    _textField.delegate = self;
    _textField.placeholderString = @"输入文字";
    _textField.font = [NSFont boldSystemFontOfSize:18];
    _textField.textColor = _colors[_colorIndex]; _textField.usesSingleLineMode = YES;
    [self addSubview:_textField positioned:NSWindowBelow relativeTo:_toolbar];
    [self.window makeFirstResponder:_textField];
}
- (BOOL)control:(NSControl *)control textView:(NSTextView *)editor doCommandBySelector:(SEL)command {
    if (control != _textField || editor.hasMarkedText) return NO;
    if (command == @selector(insertNewline:)) { [self finishText:YES]; return YES; }
    if (command == @selector(cancelOperation:)) { [self finishText:NO]; return YES; }
    return NO;
}

- (void)updateTrackingAreas {
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingInVisibleRect | NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways
        owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
    [super updateTrackingAreas];
}
- (NSRect)windowAt:(NSPoint)p {
    for (NSValue *value in _windows) if (NSPointInRect(p, value.rectValue)) return value.rectValue;
    return NSZeroRect;
}
- (Edges)edgesAt:(NSPoint)p {
    NSRect r = _selection;
    if (NSIsEmptyRect(r) || !NSPointInRect(p, NSInsetRect(r,-5,-5))) return 0;
    Edges edge = 0;
    CGFloat x = p.x < NSMidX(r) ? NSMinX(r) : NSMaxX(r);
    CGFloat y = p.y < NSMidY(r) ? NSMinY(r) : NSMaxY(r);
    if (fabs(p.x-x) <= 5) edge |= p.x < NSMidX(r) ? Left : Right;
    if (fabs(p.y-y) <= 5) edge |= p.y < NSMidY(r) ? Top : Bottom;
    return edge;
}
- (NSPoint)localPoint:(NSEvent *)event {
    return [self convertPoint:event.locationInWindow fromView:nil];
}
- (void)updateHover:(NSPoint)p {
    NSRect next = NSIsEmptyRect(_selection) ? [self windowAt:p] : NSZeroRect;
    if (!NSEqualRects(next,_hover)) { _hover = next; self.needsDisplay = YES; }
    Edges edges = [self edgesAt:p];
    NSCursor *cursor = NSCursor.crosshairCursor;
    if (edges == Left || edges == Right) cursor = NSCursor.resizeLeftRightCursor;
    else if (edges == Top || edges == Bottom) cursor = NSCursor.resizeUpDownCursor;
    else if (_tool == SelectArea && !edges && NSPointInRect(p,_selection)) cursor = NSCursor.openHandCursor;
    if (!_toolbar.hidden && NSPointInRect(p,_toolbar.frame)) cursor = NSCursor.arrowCursor;
    [cursor set];
}
- (void)highlightUnderPointer {
    NSPoint p = [self.window convertPointFromScreen:NSEvent.mouseLocation];
    [self updateHover:[self convertPoint:p fromView:nil]];
}
- (void)mouseEntered:(NSEvent *)event { [self updateHover:[self localPoint:event]]; }
- (void)mouseMoved:(NSEvent *)event { if (_gesture == Idle) [self updateHover:[self localPoint:event]]; }
- (void)mouseExited:(NSEvent *)event { _hover = NSZeroRect; self.needsDisplay = YES; }

- (void)refresh {
    _toolbar.hidden = NSIsEmptyRect(_selection) || _gesture != Idle;
    if (!_toolbar.hidden) {
        CGFloat width = MIN(NSWidth(self.bounds), _toolbar.fittingSize.width), height = _toolbar.fittingSize.height, gap = 7;
        CGFloat x = clamp(NSMaxX(_selection)-width, 0, NSWidth(self.bounds)-width);
        CGFloat y = NSMaxY(_selection)+gap;
        if (y+height > NSHeight(self.bounds))
            y = NSMinY(_selection) >= height+gap ? NSMinY(_selection)-height-gap : NSMaxY(_selection)-height-gap;
        _toolbar.frame = NSMakeRect(x,clamp(y,0,NSHeight(self.bounds)-height),width,height);
    }
    self.needsDisplay = YES;
}
- (void)clearSelection {
    [self finishText:NO];
    [_marks removeAllObjects]; [_undone removeAllObjects]; _draft = nil; _tool = SelectArea; [self syncTools];
    _selection = _hover = NSZeroRect;
    _gesture = Idle;
    [self refresh];
}
- (NSRect)pixelRect:(NSRect)r {
    CGFloat sx = _pixels.width/NSWidth(self.bounds), sy = _pixels.height/NSHeight(self.bounds);
    return NSIntersectionRect(NSIntegralRect(NSMakeRect(r.origin.x*sx,r.origin.y*sy,r.size.width*sx,r.size.height*sy)),
                              (NSRect){NSZeroPoint,_pixels});
}
- (void)drawLabel:(NSString *)text at:(NSPoint)point {
    NSDictionary *style = @{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium],
                            NSForegroundColorAttributeName:NSColor.whiteColor};
    NSSize s = [text sizeWithAttributes:style];
    NSRect badge = NSMakeRect(clamp(point.x,0,NSWidth(self.bounds)-s.width-16),
                              clamp(point.y,0,NSHeight(self.bounds)-s.height-8),s.width+16,s.height+8);
    [[NSColor colorWithWhite:0.08 alpha:0.93] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:badge xRadius:4 yRadius:4] fill];
    [text drawAtPoint:NSMakePoint(badge.origin.x+8,badge.origin.y+4) withAttributes:style];
}
- (void)drawRect:(NSRect)dirtyRect {
    NSRect r = NSIsEmptyRect(_selection) ? _hover : _selection;
    NSBezierPath *shade = [NSBezierPath bezierPathWithRect:self.bounds];
    shade.windingRule = NSWindingRuleEvenOdd;
    if (!NSIsEmptyRect(r)) [shade appendBezierPathWithRect:r];
    [[NSColor colorWithWhite:0 alpha:0.47] setFill];
    [shade fill];
    if (!NSIsEmptyRect(_selection)) {
        [NSGraphicsContext saveGraphicsState];
        NSRectClip(_selection);
        for (Mark *mark in _marks) [mark drawWithMosaic:_mosaic inBounds:self.bounds];
        if (_draft && !_textField) [_draft drawWithMosaic:_mosaic inBounds:self.bounds];
        [NSGraphicsContext restoreGraphicsState];
    }
    if (!NSIsEmptyRect(r)) {
        [green() setStroke];
        NSBezierPath *border = [NSBezierPath bezierPathWithRect:NSInsetRect(r,0.5,0.5)];
        border.lineWidth = 1.5;
        [border stroke];
        if (!NSIsEmptyRect(_selection) && _gesture == Idle) {
            CGFloat xs[] = {NSMinX(r),NSMidX(r),NSMaxX(r)}, ys[] = {NSMinY(r),NSMidY(r),NSMaxY(r)};
            for (int i=0;i<3;i++) for (int j=0;j<3;j++) if (i!=1 || j!=1) {
                NSBezierPath *handle = [NSBezierPath bezierPathWithRect:NSMakeRect(xs[i]-3,ys[j]-3,6,6)];
                [NSColor.whiteColor setFill]; [handle fill]; [green() setStroke]; [handle stroke];
            }
        }
        NSRect px = [self pixelRect:r];
        [self drawLabel:[NSString stringWithFormat:@"%.0f × %.0f",NSWidth(px),NSHeight(px)]
                     at:NSMakePoint(NSMinX(r),NSMinY(r)>=30 ? NSMinY(r)-29 : NSMinY(r)+6)];
    }
    if (NSIsEmptyRect(_selection) && _gesture == Idle)
        [self drawLabel:@"单击选窗口　·　拖动选区域　·　Esc 取消" at:NSMakePoint(18,NSHeight(self.bounds)-45)];
}
- (void)mouseDown:(NSEvent *)event {
    [self finishText:YES];
    [self.window makeKeyWindow];
    [self.window makeFirstResponder:self];
    if (self.beganSelection) self.beganSelection(self);
    _anchor = [self localPoint:event]; _initial = _selection;
    if (_tool != SelectArea && !NSIsEmptyRect(_selection)) {
        if (!NSPointInRect(_anchor,_selection)) return;
        _draft = [Mark new]; _draft.tool = _tool; _draft.color = _colors[_colorIndex];
        _draft.start = _draft.end = _anchor;
        if (_tool == TextLabel) { [self beginTextAt:_anchor]; return; }
        if (_tool == Mosaic && !_mosaic) _mosaic = makeMosaic((__bridge CGImageRef)_frozen,self.bounds.size);
        if (_tool == Pen) { _draft.stroke = [NSBezierPath bezierPath]; [_draft.stroke moveToPoint:_anchor]; }
        _gesture = Marking;
        [self refresh]; return;
    }
    _edges = [self edgesAt:_anchor];
    if (event.clickCount == 2 && ![NSUserDefaults.standardUserDefaults boolForKey:@"DisableDoubleClick"] && NSPointInRect(_anchor,_selection)) { [self copySelection:nil]; return; }
    if (_edges) _gesture = Resizing;
    else if (NSPointInRect(_anchor,_selection)) { _gesture = Moving; [NSCursor.closedHandCursor set]; }
    else { _gesture = Pending; _selection = NSZeroRect; _hover = [self windowAt:_anchor]; }
    [self refresh];
}
- (void)mouseDragged:(NSEvent *)event {
    NSPoint p = [self localPoint:event];
    p.x = clamp(p.x,0,NSWidth(self.bounds)); p.y = clamp(p.y,0,NSHeight(self.bounds));
    if (_gesture == Marking) {
        p.x = clamp(p.x,NSMinX(_selection),NSMaxX(_selection));
        p.y = clamp(p.y,NSMinY(_selection),NSMaxY(_selection));
        _draft.end = p;
        if (_tool == Pen && !NSEqualPoints(p,_draft.stroke.currentPoint)) [_draft.stroke lineToPoint:p];
        self.needsDisplay = YES; return;
    }
    CGFloat dx = p.x-_anchor.x, dy = p.y-_anchor.y;
    if (_gesture == Pending && hypot(dx,dy) >= 3) { _gesture = Drawing; _hover = NSZeroRect; }
    if (_gesture == Drawing) _selection = between(_anchor,p);
    if (_gesture == Moving)
        _selection.origin = NSMakePoint(clamp(_initial.origin.x+dx,0,NSWidth(self.bounds)-NSWidth(_initial)),
                                        clamp(_initial.origin.y+dy,0,NSHeight(self.bounds)-NSHeight(_initial)));
    if (_gesture == Resizing) {
        NSPoint a = _initial.origin, b = NSMakePoint(NSMaxX(_initial),NSMaxY(_initial));
        if (_edges & Left) a.x = clamp(a.x+dx,0,b.x-1);
        if (_edges & Right) b.x = clamp(b.x+dx,a.x+1,NSWidth(self.bounds));
        if (_edges & Top) a.y = clamp(a.y+dy,0,b.y-1);
        if (_edges & Bottom) b.y = clamp(b.y+dy,a.y+1,NSHeight(self.bounds));
        _selection = between(a,b);
    }
    [self refresh];
}
- (void)mouseUp:(NSEvent *)event {
    if (_gesture == Marking) {
        [self mouseDragged:event];
        if (_tool == Pen || !NSEqualPoints(_draft.start,_draft.end)) {
            [_marks addObject:_draft]; [_undone removeAllObjects];
        }
        _draft = nil; [self syncTools];
    }
    if (_gesture == Pending) _selection = _hover;
    _gesture = Idle; _hover = NSZeroRect;
    [self refresh]; [self updateHover:[self localPoint:event]];
}
- (void)exportSelection:(CaptureAction)action {
    [self finishText:YES];
    if (!NSIsEmptyRect(_selection) && self.finish) {
        NSData *png = renderSelection((__bridge CGImageRef)_frozen,[self pixelRect:_selection],self.bounds,_marks,_mosaic);
        self.finish(action,png);
    }
}
- (void)copySelection:(id)sender { [self exportSelection:CopyCapture]; }
- (void)copyPath:(id)sender { [self exportSelection:PathCapture]; }
- (void)saveSelection:(id)sender { [self exportSelection:SaveCapture]; }
- (void)cancelOperation:(id)sender { if (self.finish) self.finish(CancelCapture,nil); }
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    NSEventModifierFlags mods = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagShift |
                                                        NSEventModifierFlagOption | NSEventModifierFlagControl);
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if (mods == NSEventModifierFlagCommand && [key isEqual:@"s"]) { [self saveSelection:nil]; return YES; }
    if (!_textField) {
        if (mods == (NSEventModifierFlagCommand|NSEventModifierFlagShift) && [key isEqual:@"c"]) {
            [self copyPath:nil]; return YES;
        }
        if (mods == NSEventModifierFlagCommand && [key isEqual:@"c"]) { [self copySelection:nil]; return YES; }
        if (mods == NSEventModifierFlagCommand && [key isEqual:@"z"]) { [self undoMark:nil]; return YES; }
        if (mods == (NSEventModifierFlagCommand|NSEventModifierFlagShift) && [key isEqual:@"z"]) { [self redoMark:nil]; return YES; }
    }
    return [super performKeyEquivalent:event];
}
- (void)rightMouseDown:(NSEvent *)event { [self cancelOperation:nil]; }
- (void)keyDown:(NSEvent *)event {
    switch (event.keyCode) {
        case 53: [self cancelOperation:nil]; return;
        case 36: case 76: [self copySelection:nil]; return;
        default: [super keyDown:event];
    }
}
@end
