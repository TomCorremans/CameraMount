#import "Camera.h"
#include <assert.h>

// Simulate Image Capture's zero-file completion and a late burst from two stores.
@interface StubDevice : NSObject
@property(weak) id delegate;
- (void)requestCloseSession;
@end
@implementation StubDevice
- (void)requestCloseSession {
}
@end
@interface StubCamera : Camera
@property NSArray *snapshot;
@property NSUInteger starts, deliveries;
@end
@implementation StubCamera
- (NSArray *)currentFiles {
    return self.snapshot;
}
- (void)start {
    self.starts++;
}
@end
static StubCamera *makeCamera(void) {
    StubCamera *camera = [StubCamera new];
    camera.device = (id)[StubDevice new];
    __weak StubCamera *weakCamera = camera;
    camera.ready = ^(NSArray *files) {
        assert(files.count == 2);
        weakCamera.deliveries++;
    };
    camera.status = ^(NSString *s) {
        (void)s;
    };
    camera.gone = ^{
    };
    [camera deviceDidBecomeReadyWithCompleteContentCatalog:camera.device];
    return camera;
}
static void after(int ms, dispatch_block_t action) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ms * NSEC_PER_MSEC), dispatch_get_main_queue(), action);
}
int main(void) {
    @autoreleasepool {
        StubCamera *late = makeCamera(), *retry = makeCamera(), *removed = makeCamera();
        after(1150, ^{
            assert(!late.deliveries && !retry.deliveries && !removed.deliveries);
            [removed didRemoveDevice:removed.device];
            late.snapshot = @[ @1 ];
            [late cameraDevice:late.device didAddItems:late.snapshot];
        });
        after(1350, ^{
            late.snapshot = @[ @1, @2 ];
            [late cameraDevice:late.device didAddItems:late.snapshot];
        });
        after(2500, ^{
            assert(late.deliveries == 1);
            [late deviceDidBecomeReadyWithCompleteContentCatalog:late.device];
        });
        after(3800, ^{
            assert(late.deliveries == 1 && !late.starts);
            assert(!removed.deliveries && !removed.starts);
            assert(!retry.deliveries && retry.starts == 1);
            retry.device = (id)[StubDevice new];
            retry.snapshot = @[ @1, @2 ];
            [retry deviceDidBecomeReadyWithCompleteContentCatalog:retry.device];
        });
        after(5100, ^{
            assert(retry.deliveries == 1 && retry.starts == 1);
            puts("Late file batches, empty-session retry, disconnect and single delivery passed");
            exit(0);
        });
        dispatch_main();
    }
}
