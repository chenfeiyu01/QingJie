#import "FrozenScreen.h"
#import <ScreenCaptureKit/ScreenCaptureKit.h>

static NSError *captureError(NSString *message) {
    return [NSError errorWithDomain:@"QingJie" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}

void freezeScreens(NSArray<NSScreen *> *screens, void (^completion)(NSDictionary *, NSError *)) {
    NSMutableDictionary *images = [NSMutableDictionary dictionary];
    if (@available(macOS 14.0, *)) {
        [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:YES
            completionHandler:^(SCShareableContent *content, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!content) { completion(nil,error); return; }
                dispatch_group_t group = dispatch_group_create();
                __block NSError *failure = nil;
                for (NSScreen *screen in screens) {
                    NSNumber *number = screen.deviceDescription[@"NSScreenNumber"];
                    for (SCDisplay *display in content.displays) {
                        if (display.displayID != number.unsignedIntValue) continue;
                        SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display excludingWindows:@[]];
                        SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
                        config.width = lround(NSWidth(screen.frame)*screen.backingScaleFactor);
                        config.height = lround(NSHeight(screen.frame)*screen.backingScaleFactor);
                        config.showsCursor = NO;
                        dispatch_group_enter(group);
                        [SCScreenshotManager captureImageWithFilter:filter configuration:config
                            completionHandler:^(CGImageRef image, NSError *err) {
                            id retainedImage = (__bridge id)image;
                            dispatch_async(dispatch_get_main_queue(), ^{
                                if (retainedImage) images[number] = retainedImage;
                                else if (err) failure = err;
                                dispatch_group_leave(group);
                            });
                        }];
                        break;
                    }
                }
                dispatch_group_notify(group, dispatch_get_main_queue(), ^{
                    if (images.count != screens.count || !images.count)
                        completion(nil,failure ?: captureError(@"显示器状态已改变，请重新截图。"));
                    else completion(images,nil);
                });
            });
        }];
    } else {
        if (!CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess()) {
            completion(nil,captureError(@"需要屏幕录制权限。")); return;
        }
        for (NSScreen *screen in screens) {
            NSNumber *number = screen.deviceDescription[@"NSScreenNumber"];
            CGImageRef image = CGDisplayCreateImage(number.unsignedIntValue);
            if (!image) { completion(nil,captureError(@"无法读取显示器画面。")); return; }
            images[number] = CFBridgingRelease(image);
        }
        completion(images,nil);
    }
}
