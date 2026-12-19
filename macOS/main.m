#import "ShortcutSettings.h"
#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <CoreGraphics/CoreGraphics.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "FrozenScreen.h"
#import "CLIPath.h"
#import "SelectionView.h"

static const OSType HotKeySignature = 'QCap';
static const UInt32 HotKeyID = 1;

@interface SelectionPanel : NSPanel
@end
@implementation SelectionPanel
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface CaptureApp : NSObject <NSApplicationDelegate>
@property(strong) NSStatusItem *statusItem;
@property(strong) NSMutableArray<SelectionPanel *> *panels;
@property(strong) NSRunningApplication *previousApp;
@property(assign) BOOL selecting;
@property BOOL claudeTarget;
@property(assign) BOOL showingDialog;
@property(assign) NSUInteger generation;
@property(assign) EventHotKeyRef hotKey;
@property(assign) EventHandlerRef handler;
@property(strong) NSMenuItem *captureItem;
@property(strong) NSMenuItem *shortcutStatus;
@property(strong) ShortcutSettings *settings;
@property UInt32 code, mods;
@property(strong) NSTimer *retryTimer;
- (void)startCapture;
@end

static OSStatus handleShortcut(EventHandlerCallRef next, EventRef event, void *context) {
    EventHotKeyID key = {0};
    OSStatus result = GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID,
                                        NULL, sizeof(key), NULL, &key);
    if (result != noErr || key.signature != HotKeySignature || key.id != HotKeyID)
        return eventNotHandledErr;
    [(__bridge CaptureApp *)context startCapture];
    return noErr;
}

@implementation CaptureApp

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSStatusBarButton *button = self.statusItem.button;
    NSImage *icon = [NSImage imageWithSystemSymbolName:@"viewfinder" accessibilityDescription:@"轻截"];
    icon.template = YES;
    button.image = icon;
    [button setAccessibilityLabel:@"轻截"];

    EventTypeSpec type = {kEventClassKeyboard, kEventHotKeyPressed};
    EventHandlerRef handler = NULL;
    if (InstallApplicationEventHandler(handleShortcut, 1, &type, (__bridge void *)self, &handler) == noErr)
        self.handler = handler;

    NSMenu *menu = [[NSMenu alloc] init];
    self.captureItem = [menu addItemWithTitle:@"截取区域" action:@selector(captureFromMenu:) keyEquivalent:@""];
    self.captureItem.target = self;
    self.shortcutStatus = [menu addItemWithTitle:@"快捷键暂不可用，可点上方截图" action:nil keyEquivalent:@""];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"设置…" action:@selector(preferences:) keyEquivalent:@","].target = self;
    [menu addItemWithTitle:@"退出轻截" action:@selector(terminate:) keyEquivalent:@""].target = NSApp;
    self.statusItem.menu = menu;
    button.toolTip = @"轻截 · 点按截图";
    NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"Shortcut"];
    self.code = [saved[@"code"] unsignedIntValue];
    self.mods = [saved[@"mods"] unsignedIntValue];
    if (!ShortcutTitle(self.code,self.mods)) { self.code = kVK_ANSI_A; self.mods = cmdKey|shiftKey; }
    [self reserveShortcut];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{ cleanCLIImages(); });
}

- (void)preferences:(id)sender {
    if (self.selecting) return;
    if (!self.settings) {
        self.settings = [ShortcutSettings new];
        __weak CaptureApp *weak = self;
        self.settings.apply = ^BOOL(UInt32 code, UInt32 mods) {
            return [weak bind:code modifiers:mods] == noErr;
        };
    }
    [self.settings present:ShortcutTitle(self.code,self.mods) available:self.hotKey != NULL];
}

- (OSStatus)bind:(UInt32)code modifiers:(UInt32)mods {
    if (!self.handler || !ShortcutTitle(code,mods)) return paramErr;
    if (self.hotKey && code == self.code && mods == self.mods) return noErr;
    EventHotKeyID identifier = {HotKeySignature, HotKeyID};
    EventHotKeyRef hotKey = NULL;
    OSStatus status = RegisterEventHotKey(code, mods, identifier, GetApplicationEventTarget(),
                                          kEventHotKeyExclusive, &hotKey);
    if (status != noErr) return status;
    if (self.hotKey) UnregisterEventHotKey(self.hotKey);
    self.hotKey = hotKey;
    self.code = code;
    self.mods = mods;
    [NSUserDefaults.standardUserDefaults setObject:@{@"code":@(code),@"mods":@(mods)} forKey:@"Shortcut"];
    [self.retryTimer invalidate];
    self.retryTimer = nil;
    self.shortcutStatus.hidden = YES;
    NSString *title = ShortcutTitle(code,mods);
    self.captureItem.title = [@"截取区域　" stringByAppendingString:title];
    self.statusItem.button.toolTip = [@"轻截 · " stringByAppendingString:title];
    [self.settings updated:title];
    return noErr;
}

- (void)reserveShortcut {
    if ([self bind:self.code modifiers:self.mods] == eventHotKeyExistsErr && !self.retryTimer) {
        self.shortcutStatus.title = [ShortcutTitle(self.code,self.mods) stringByAppendingString:@" 已被占用，释放后将自动启用"];
        self.statusItem.button.toolTip = self.shortcutStatus.title;
        self.retryTimer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) {
            [self reserveShortcut];
        }];
        self.retryTimer.tolerance = 0.4;
    }
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    [self startCapture];
    return NO;
}

- (void)captureFromMenu:(id)sender {
    // Allow the menu to disappear before capturing the screen.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [self startCapture];
    });
}

- (void)showError:(NSString *)detail offerSettings:(BOOL)offerSettings {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"无法完成截图";
    alert.informativeText = detail;
    [alert addButtonWithTitle:offerSettings ? @"打开系统设置" : @"好"];
    if (offerSettings) [alert addButtonWithTitle:@"取消"];
    [NSApp activateIgnoringOtherApps:YES];
    if ([alert runModal] == NSAlertFirstButtonReturn && offerSettings) {
        NSURL *settings = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"];
        [NSWorkspace.sharedWorkspace openURL:settings];
    }
}

- (void)endSelection {
    self.generation++;
    self.selecting = NO;
    for (SelectionPanel *panel in self.panels) [panel orderOut:nil];
    self.panels = nil;
    if (NSApp.isActive && self.previousApp && !self.previousApp.terminated)
        [self.previousApp activateWithOptions:0];
    self.previousApp = nil;
}

- (void)applicationDidChangeScreenParameters:(NSNotification *)notification {
    if (self.selecting) [self endSelection];
}

- (void)applicationDidResignActive:(NSNotification *)notification {
    if (self.panels.count && !self.showingDialog) [self endSelection];
}

- (void)finishCapture:(CaptureAction)action png:(NSData *)png {
    if (self.showingDialog) return;
    if (action == CancelCapture) { [self endSelection]; return; }
    NSError *fileError = nil;
    if ((action == CopyCapture || action == PathCapture) && png) {
        NSPasteboardItem *item = [[NSPasteboardItem alloc] init];
        BOOL pathOnly = action == PathCapture;
        if (pathOnly || self.claudeTarget) {
            NSString *path = writeCLIImage(png,&fileError);
            if (path) [item setString:path forType:NSPasteboardTypeString];
        }
        if (!pathOnly) [item setData:png forType:NSPasteboardTypePNG];
        NSPasteboard *board = NSPasteboard.generalPasteboard;
        if (item.types.count && !fileError) {
            [board clearContents];
            if ([board writeObjects:@[item]]) { [self endSelection]; return; }
        }
    }
    self.showingDialog = YES;
    NSUInteger generation = self.generation;
    NSWindow *key = NSApp.keyWindow;
    for (SelectionPanel *panel in self.panels) [panel orderOut:nil];
    BOOL saved = NO;
    if (fileError) {
        self.claudeTarget = NO;
        [self showError:[NSString stringWithFormat:@"临时图片写入失败（%@）。可再次点复制来复制图片。", fileError.localizedDescription] offerSettings:NO];
    } else if (action == SaveCapture && png) {
        NSSavePanel *dialog = [NSSavePanel savePanel];
        dialog.allowedContentTypes = @[UTTypePNG];
        dialog.canCreateDirectories = YES;
        dialog.title = @"保存截图";
        NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
        NSURL *folder = [prefs URLForKey:@"SaveDirectory"];
        BOOL isDirectory = NO;
        if (!folder || ![NSFileManager.defaultManager fileExistsAtPath:folder.path isDirectory:&isDirectory] || !isDirectory)
            folder = [NSFileManager.defaultManager URLsForDirectory:NSDownloadsDirectory inDomains:NSUserDomainMask].firstObject;
        dialog.directoryURL = folder;
        NSDateFormatter *date = [NSDateFormatter new];
        date.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        date.dateFormat = @"yyyy-MM-dd HH.mm.ss";
        dialog.nameFieldStringValue = [NSString stringWithFormat:@"截图 %@.png",[date stringFromDate:NSDate.date]];
        if ([dialog runModal] == NSModalResponseOK) {
            NSError *error = nil;
            saved = [png writeToURL:dialog.URL options:NSDataWritingAtomic error:&error];
            if (saved) [prefs setURL:dialog.URL.URLByDeletingLastPathComponent forKey:@"SaveDirectory"];
            else [self showError:error.localizedDescription offerSettings:NO];
        }
    } else {
        [self showError:png ? @"剪贴板写入失败，可重试或选择保存。" : @"无法生成图片，请缩小选区后重试。" offerSettings:NO];
    }
    self.showingDialog = NO;
    if (generation != self.generation) return;
    if (saved) { [self endSelection]; return; }
    [NSApp activateIgnoringOtherApps:YES];
    for (SelectionPanel *panel in self.panels) [panel orderFrontRegardless];
    [(key ?: self.panels.firstObject) makeKeyAndOrderFront:nil];
}

- (void)presentScreens:(NSArray<NSScreen *> *)screens images:(NSDictionary *)images {
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly |
                                                                    kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    self.panels = [NSMutableArray array];
    SelectionPanel *active = nil;
    for (NSScreen *screen in screens) {
        NSNumber *number = screen.deviceDescription[@"NSScreenNumber"];
        id frozen = images[number];
        CGImageRef image = (__bridge CGImageRef)frozen;
        NSRect bounds = (NSRect){NSZeroPoint,screen.frame.size};
        CGRect display = CGDisplayBounds(number.unsignedIntValue);
        NSMutableArray *targets = [NSMutableArray array];
        for (NSDictionary *window in windows) {
            if ([window[(id)kCGWindowLayer] integerValue] != 0 || [window[(id)kCGWindowAlpha] doubleValue] <= 0) continue;
            CGRect rect;
            if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds], &rect)) continue;
            rect = CGRectIntersection(bounds,CGRectOffset(rect,-display.origin.x,-display.origin.y));
            if (rect.size.width >= 8 && rect.size.height >= 8) [targets addObject:[NSValue valueWithRect:rect]];
        }
        SelectionPanel *panel = [[SelectionPanel alloc] initWithContentRect:screen.frame styleMask:NSWindowStyleMaskBorderless
                                                                  backing:NSBackingStoreBuffered defer:NO];
        panel.releasedWhenClosed = NO;
        panel.hidesOnDeactivate = NO;
        panel.level = CGShieldingWindowLevel()+1;
        panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary |
                                   NSWindowCollectionBehaviorStationary;
        panel.animationBehavior = NSWindowAnimationBehaviorNone;
        panel.acceptsMouseMovedEvents = YES;
        panel.hasShadow = NO;
        [panel setFrame:screen.frame display:NO];
        NSView *root = [[NSView alloc] initWithFrame:bounds];
        panel.contentView = root;
        NSImageView *background = [[NSImageView alloc] initWithFrame:bounds];
        background.image = [[NSImage alloc] initWithCGImage:image size:bounds.size];
        background.imageScaling = NSImageScaleAxesIndependently;
        [root addSubview:background];
        SelectionView *view = [[SelectionView alloc] initWithFrame:bounds
                    image:image windows:targets];
        [root addSubview:view];
        __weak CaptureApp *owner = self;
        view.finish = ^(CaptureAction action, NSData *png) {
            [owner finishCapture:action png:png];
        };
        view.beganSelection = ^(SelectionView *chosen) {
            for (SelectionPanel *other in owner.panels) {
                if (other != chosen.window) [(SelectionView *)other.contentView.subviews.lastObject clearSelection];
            }
        };
        [panel makeFirstResponder:view];
        [self.panels addObject:panel];
        if (NSPointInRect(NSEvent.mouseLocation,screen.frame)) active = panel;
    }
    [NSApp activateIgnoringOtherApps:YES];
    for (SelectionPanel *panel in self.panels) [panel orderFrontRegardless];
    active = active ?: self.panels.firstObject;
    [active makeKeyAndOrderFront:nil];
    [(SelectionView *)active.contentView.subviews.lastObject highlightUnderPointer];
}

- (void)startCapture {
    if (self.selecting) return;
    if (self.settings.recording) { [self.settings stopRecording]; return; }
    [self.settings.window orderOut:nil];
    self.selecting = YES;
    NSUInteger generation = ++self.generation;
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    if (front.processIdentifier != NSProcessInfo.processInfo.processIdentifier) self.previousApp = front;
    self.claudeTarget = frontIsClaude(front);
    NSArray *screens = NSScreen.screens;
    freezeScreens(screens, ^(NSDictionary *images, NSError *error) {
        if (generation != self.generation) return;
        if (!images.count) {
            [self endSelection];
            BOOL permission = !CGPreflightScreenCaptureAccess();
            [self showError:permission ? @"请在“隐私与安全性 → 屏幕与系统录音”中允许「轻截」，按系统提示重新打开后再试。"
                                      : (error.localizedDescription ?: @"请重新截图。") offerSettings:permission];
            return;
        }
        [self presentScreens:screens images:images];
    });
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [self.retryTimer invalidate];
    if (self.selecting) [self endSelection];
    if (self.hotKey) UnregisterEventHotKey(self.hotKey);
    if (self.handler) RemoveEventHandler(self.handler);
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        CaptureApp *delegate = [[CaptureApp alloc] init];
        app.delegate = delegate;
        [app run];
        (void)delegate.statusItem;
    }
    return 0;
}
