#import "ShortcutSettings.h"
#import <Carbon/Carbon.h>

// Physical ANSI positions, including the gaps for punctuation.
NSString *ShortcutTitle(UInt32 code, UInt32 modifiers) {
    NSString *keys = @"ASDFHGZXCV BQWERYT123465 97 80 OU IP LJ K    NM";
    if (code >= keys.length || [keys characterAtIndex:code] == ' ' ||
        !(modifiers & (cmdKey|controlKey|optionKey)) ||
        (modifiers & ~(cmdKey|controlKey|optionKey|shiftKey))) return nil;
    return [NSString stringWithFormat:@"%@%@%@%@%C", modifiers & controlKey ? @"⌃ " : @"",
        modifiers & optionKey ? @"⌥ " : @"", modifiers & shiftKey ? @"⇧ " : @"",
        modifiers & cmdKey ? @"⌘ " : @"", [keys characterAtIndex:code]];
}

@implementation ShortcutSettings {
    NSButton *_key;
    NSTextField *_hint;
    NSSwitch *_copy;
    NSString *_title;
    BOOL _available;
    id _monitor;
}
- (NSTextField *)label:(NSString *)text frame:(NSRect)rect size:(CGFloat)size {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont systemFontOfSize:size weight:size >= 14 ? NSFontWeightSemibold : NSFontWeightRegular];
    label.frame = rect;
    if (size < 13) label.textColor = NSColor.secondaryLabelColor;
    [self.window.contentView addSubview:label];
    return label;
}
- (instancetype)init {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,456,282)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    if (!(self = [super initWithWindow:window])) return nil;
    window.title = @"轻截设置";
    window.titlebarAppearsTransparent = YES;
    window.releasedWhenClosed = NO;
    [window center];
    [self label:@"截图偏好" frame:NSMakeRect(26,233,240,31) size:22];
    NSBox *box = [[NSBox alloc] initWithFrame:NSMakeRect(24,53,408,165)];
    box.boxType = NSBoxCustom;
    box.cornerRadius = 13;
    box.fillColor = NSColor.controlBackgroundColor;
    box.borderColor = NSColor.separatorColor;
    [window.contentView addSubview:box];
    [self label:@"全局截图快捷键" frame:NSMakeRect(44,172,168,22) size:14];
    _hint = [self label:@"" frame:NSMakeRect(44,141,376,21) size:12];
    _key = [NSButton buttonWithTitle:@"录入" target:self action:@selector(record:)];
    _key.frame = NSMakeRect(245,164,170,38);
    _key.controlSize = NSControlSizeLarge;
    _key.bezelColor = NSColor.systemTealColor;
    _key.accessibilityLabel = @"修改截图快捷键";
    [window.contentView addSubview:_key];
    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(44,127,368,1)];
    line.boxType = NSBoxSeparator;
    [window.contentView addSubview:line];
    [self label:@"双击选区复制" frame:NSMakeRect(44,87,240,22) size:14];
    [self label:@"复制图片后退出截图" frame:NSMakeRect(44,65,280,19) size:12];
    _copy = [[NSSwitch alloc] initWithFrame:NSMakeRect(369,78,44,26)];
    _copy.target = self;
    _copy.action = @selector(toggle:);
    _copy.accessibilityLabel = @"双击选区复制";
    [window.contentView addSubview:_copy];
    NSButton *reset = [NSButton buttonWithTitle:@"恢复默认快捷键" target:self action:@selector(reset:)];
    reset.bordered = NO;
    reset.contentTintColor = NSColor.controlAccentColor;
    reset.frame = NSMakeRect(19,13,119,28);
    [window.contentView addSubview:reset];
    [self label:@"自动保存" frame:NSMakeRect(378,16,64,19) size:12];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resigned:) name:NSWindowDidResignKeyNotification object:window];
    return self;
}
- (void)toggle:(id)sender {
    [NSUserDefaults.standardUserDefaults setBool:_copy.state == NSControlStateValueOff forKey:@"DisableDoubleClick"];
}
- (void)resigned:(NSNotification *)note { [self stopRecording]; }
- (BOOL)recording { return _monitor != nil; }
- (void)stopRecording {
    if (_monitor) { [NSEvent removeMonitor:_monitor]; _monitor = nil; }
    _key.title = _title ?: @"录入";
    _hint.textColor = _available ? NSColor.secondaryLabelColor : NSColor.systemOrangeColor;
    _hint.stringValue = _available ? @"点击右侧按键，录入新的组合键" : @"快捷键不可用，请换一个组合";
}
- (void)updated:(NSString *)title {
    _title = title;
    _available = YES;
    if (!self.recording) [self stopRecording];
}
- (void)present:(NSString *)title available:(BOOL)available {
    _title = title;
    _available = available;
    [self stopRecording];
    _copy.state = ![NSUserDefaults.standardUserDefaults boolForKey:@"DisableDoubleClick"];
    [NSApp activateIgnoringOtherApps:YES];
    [self showWindow:nil];
}
- (void)tryCode:(UInt32)code modifiers:(UInt32)mods {
    [self stopRecording];
    if (!self.apply(code,mods)) {
        _hint.textColor = NSColor.systemOrangeColor;
        _hint.stringValue = @"组合键被占用或不可用，原设置已保留";
    } else [self updated:ShortcutTitle(code,mods)];
}
- (void)reset:(id)sender { [self tryCode:kVK_ANSI_A modifiers:cmdKey|shiftKey]; }
- (void)record:(id)sender {
    if (_monitor) { [self stopRecording]; return; }
    _key.title = @"请按组合键…";
    _hint.textColor = NSColor.secondaryLabelColor;
    _hint.stringValue = @"⌘、⌥ 或 ⌃ 加字母或数字，可加 ⇧。Esc 取消";
    __weak ShortcutSettings *weak = self;
    _monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *e) {
        ShortcutSettings *panel = weak;
        if (!panel || e.window != panel.window) return e;
        if (e.keyCode == kVK_Escape) { [panel stopRecording]; return nil; }
        NSEventModifierFlags f = e.modifierFlags;
        UInt32 m = (f & NSEventModifierFlagCommand ? cmdKey : 0) | (f & NSEventModifierFlagControl ? controlKey : 0)
                 | (f & NSEventModifierFlagShift ? shiftKey : 0) | (f & NSEventModifierFlagOption ? optionKey : 0);
        if (ShortcutTitle(e.keyCode,m)) [panel tryCode:e.keyCode modifiers:m];
        else NSBeep();
        return nil;
    }];
}
@end
