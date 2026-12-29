#import <Cocoa/Cocoa.h>
#import <ImageCaptureCore/ImageCaptureCore.h>
@interface Camera : NSObject <ICDeviceBrowserDelegate, ICCameraDeviceDelegate>
@property ICDeviceBrowser *browser;
@property ICCameraDevice *device;
@property(copy) void (^status)(NSString *);
@property(copy) void (^ready)(NSArray<ICCameraFile *> *);
@property(copy) void (^gone)(void);
- (NSArray<ICCameraDevice *> *)candidates;
- (void)connect:(ICCameraDevice *)device;
- (void)start;
- (void)stop;
@end
