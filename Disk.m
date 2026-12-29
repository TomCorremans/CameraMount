#import "Disk.h"

static NSData *readPart(ICCameraFile *file, uint64_t offset, NSUInteger size) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSData *result = nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        [file requestReadDataAtOffset:offset
                               length:size
                           completion:^(NSData *data, NSError *error) {
                               if (!error && data.length == size)
                                   result = data;
                               dispatch_semaphore_signal(done);
                           }];
    });
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC)))
        return nil;
    return result;
}
NSArray<Photo *> *cameraPhotos(NSArray<ICCameraFile *> *files) {
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *handles = [NSMutableSet set], *used = [NSMutableSet set];
    NSMutableDictionary *folders = [NSMutableDictionary dictionary];
    for (ICCameraFile *f in files) {
        if (f.fileSize <= 0 || f.fileSize > UINT32_MAX || !f.name.length)
            continue;
        if (f.ptpObjectHandle) {
            if ([handles containsObject:@(f.ptpObjectHandle)])
                continue;
            [handles addObject:@(f.ptpObjectHandle)];
        }
        Photo *p = [Photo new];
        p.name = f.name;
        p.size = f.fileSize;
        p.date = f.creationDate ?: f.modificationDate ?: NSDate.date;
        NSValue *key = [NSValue valueWithNonretainedObject:f.parentFolder];
        if (!folders[key]) {
            NSString *folder = f.parentFolder.name.uppercaseString;
            if (folder.length != 8 ||
                ![folder rangeOfString:@"^[0-9]{3}[A-Z0-9_]{5}$" options:NSRegularExpressionSearch].length)
                folder = @"100MEDIA";
            for (int i = 100; [used containsObject:folder]; i++)
                folder = [NSString stringWithFormat:@"%03dMEDIA", i];
            folders[key] = folder;
            [used addObject:folder];
        }
        p.folder = folders[key];
        p.read = ^NSData *(uint64_t offset, NSUInteger length) {
            return readPart(f, offset, length) ?: readPart(f, offset, length);
        };
        [out addObject:p];
    }
    return out;
}

static NSDictionary *runDiskTool(NSArray *arguments, NSString **problem) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/hdiutil"];
    task.arguments = arguments;
    NSMutableDictionary *env = NSProcessInfo.processInfo.environment.mutableCopy;
    env[@"NO_PROXY"] = env[@"no_proxy"] = @"127.0.0.1,localhost";
    task.environment = env;
    NSPipe *out = [NSPipe pipe], *err = [NSPipe pipe];
    task.standardOutput = out;
    task.standardError = err;
    NSError *error = nil;
    if (![task launchAndReturnError:&error]) {
        if (problem)
            *problem = error.localizedDescription;
        return nil;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC), dispatch_get_global_queue(0, 0), ^{
        if (task.running)
            [task terminate];
    });
    NSData *data = [out.fileHandleForReading readDataToEndOfFile];
    NSString *message = [[NSString alloc] initWithData:[err.fileHandleForReading readDataToEndOfFile]
                                              encoding:NSUTF8StringEncoding];
    [task waitUntilExit];
    if (task.terminationStatus) {
        if (problem)
            *problem =
                [[message stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                    componentsSeparatedByString:@"\n"]
                    .lastObject;
        return nil;
    }
    return data.length
               ? [NSPropertyListSerialization propertyListWithData:data options:0 format:nil error:nil]
               : @{};
}
@implementation Disk
- (BOOL)attach {
    NSString *problem = nil;
    NSDictionary *result = runDiskTool(
        @[
            @"attach", @"-plist", @"-readonly", @"-noverify", @"-noautofsck", @"-noautoopen", @"-mount",
            @"required", @"-imagekey", @"diskimage-class=CRawDiskImage", self.server.url
        ],
        &problem);
    for (NSDictionary *item in result[@"system-entities"]) {
        if (!self.node)
            self.node = item[@"dev-entry"];
        if (item[@"mount-point"])
            self.mountPoint = item[@"mount-point"];
    }
    if (!self.mountPoint || !self.node) {
        self.problem = problem ?: @"Could not mount the volume";
        return NO;
    }
    return YES;
}
- (BOOL)attached {
    // Match the exact per-session image URL, never a reused disk number or volume name.
    NSDictionary *info = runDiskTool(@[ @"info", @"-plist" ], NULL);
    if (!info)
        return YES;
    for (NSDictionary *image in info[@"images"]) {
        if (![image[@"image-path"] isEqual:self.server.url])
            continue;
        for (NSDictionary *item in image[@"system-entities"]) {
            if ([item[@"dev-entry"] isEqual:self.node])
                return YES;
        }
    }
    return NO;
}
- (BOOL)detach {
    if (!self.node)
        return YES;
    NSDictionary *info = runDiskTool(@[ @"info", @"-plist" ], NULL);
    if (!info)
        return NO;
    for (NSDictionary *image in info[@"images"]) {
        if (![image[@"image-path"] isEqual:self.server.url])
            continue;
        for (NSDictionary *item in image[@"system-entities"]) {
            if ([item[@"dev-entry"] isEqual:self.node]) {
                // Only disconnect our own read-only disk, never another camera or drive.
                if (runDiskTool(@[ @"detach", self.node, @"-quiet" ], NULL))
                    return YES;
                return ![self attached];
            }
        }
    }
    return YES;
}
@end
