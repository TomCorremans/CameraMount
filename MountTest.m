#import "Disk.h"
#include <sys/mount.h>

// Explicit opt-in integration test. Only synthetic data is served.
int main(void) {
    @autoreleasepool {
        Photo *p = [Photo new];
        p.name = @"Example file.bin";
        p.size = 5258531;
        p.folder = @"100MEDIA";
        p.read = ^NSData *(uint64_t off, NSUInteger count) {
            NSMutableData *data = [NSMutableData dataWithLength:count];
            uint8_t *bytes = data.mutableBytes;
            for (NSUInteger i = 0; i < count; i++)
                bytes[i] = (off + i) % 251;
            return data;
        };
        Disk *d = [Disk new];
        d.server = [[Server alloc] initWithVolume:[[Volume alloc] initWithFiles:@[ p ] label:@"CAMTEST"]];
        BOOL ok = NO;
        @try {
            if (d.server && [d attach]) {
                NSString *path =
                    [d.mountPoint stringByAppendingPathComponent:@"DCIM/100MEDIA/Example file.bin"];
                struct statfs st;
                BOOL readOnly =
                    statfs(d.mountPoint.fileSystemRepresentation, &st) == 0 && (st.f_flags & MNT_RDONLY);
                NSData *read = [NSData dataWithContentsOfFile:path];
                ok = readOnly && [read isEqual:p.read(0, p.size)];
            }
        } @finally {
            BOOL ejected = [d detach];
            [d.server stop];
            if (!ejected)
                NSLog(@"Eject the test disk at %@", d.mountPoint);
            ok = ok && ejected;
        }
        if (!ok) {
            NSLog(@"Mount test failed: %@", d.problem ?: @"Check disk permissions");
            return 1;
        }
        puts("Read-only mount, exact file contents and ejection passed");
    }
}
