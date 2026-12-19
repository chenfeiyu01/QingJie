#import "CLIPath.h"
#import <sys/stat.h>

BOOL isClaudeWindow(NSString *bundle, NSString *title) {
    if (![bundle isEqualToString:@"dev.warp.Warp-Stable"] || !title.length) return NO;
    return [title rangeOfString:@"(?i)(^|[ |—·\\-])claude( code)?($|[ |—·:\\-])"
                       options:NSRegularExpressionSearch].location != NSNotFound;
}

BOOL frontIsClaude(NSRunningApplication *app) {
    if (![app.bundleIdentifier isEqualToString:@"dev.warp.Warp-Stable"]) return NO;
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly,kCGNullWindowID));
    for (NSDictionary *w in windows) {
        if ([w[(id)kCGWindowOwnerPID] intValue] == app.processIdentifier && [w[(id)kCGWindowLayer] intValue] == 0)
            return isClaudeWindow(app.bundleIdentifier,w[(id)kCGWindowName]);
    }
    return NO;
}

static NSString *directory(void) {
    NSString *root = [NSUserDefaults.standardUserDefaults stringForKey:@"CLIImageRoot"];
    return [(root ?: NSTemporaryDirectory()) stringByAppendingPathComponent:@".qingjie-images"];
}

static BOOL privateFolder(NSString *folder) {
    struct stat info;
    return lstat(folder.fileSystemRepresentation,&info)==0 && S_ISDIR(info.st_mode) &&
           info.st_uid == getuid() && !(info.st_mode & 0077);
}

void cleanCLIImages(void) {
    NSString *folder = directory();
    if (!privateFolder(folder)) return;
    NSFileManager *manager = NSFileManager.defaultManager;
    for (NSString *name in [manager contentsOfDirectoryAtPath:folder error:nil]) {
        if (![name hasPrefix:@"qj-"] || ![name hasSuffix:@".png"] || name.length != 43) continue;
        if (![[NSUUID alloc] initWithUUIDString:[name substringWithRange:NSMakeRange(3,36)]]) continue;
        NSString *file = [folder stringByAppendingPathComponent:name];
        struct stat info;
        if (lstat(file.fileSystemRepresentation,&info)==0 && S_ISREG(info.st_mode) &&
            info.st_uid==getuid() && difftime(time(NULL),info.st_mtime)>86400)
            unlink(file.fileSystemRepresentation);
    }
}

NSString *writeCLIImage(NSData *data, NSError **error) {
    NSString *folder = directory();
    if (mkdir(folder.fileSystemRepresentation,0700) != 0 && errno != EEXIST) {
        *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil]; return nil;
    }
    if (!privateFolder(folder)) {
        *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:EACCES userInfo:nil]; return nil;
    }
    cleanCLIImages();
    NSString *name = [NSString stringWithFormat:@"qj-%@.png",NSUUID.UUID.UUIDString];
    NSString *path = [folder stringByAppendingPathComponent:name];
    if (![data writeToFile:path options:NSDataWritingWithoutOverwriting error:error]) return nil;
    return path;
}
