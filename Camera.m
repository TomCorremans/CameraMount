#import "Camera.h"
#import "Model.h"
@implementation Camera
- (void)start {
    if (self.browser)
        return;
    self.browser = [ICDeviceBrowser new];
    self.browser.delegate = self;
    self.browser.browsedDeviceTypeMask =
        (ICDeviceTypeMask)(ICDeviceTypeMaskCamera | (NSUInteger)ICDeviceLocationTypeMaskLocal);
    [self.browser start];
}
- (void)stop {
    self.browser.delegate = nil;
    [self.browser stop];
    self.browser = nil;
    self.device.delegate = nil;
    [self.device requestCloseSession];
    self.device = nil;
}
- (void)deviceBrowser:(ICDeviceBrowser *)b didAddDevice:(ICDevice *)d moreComing:(BOOL)more {
    if (b != self.browser || ![self eligible:d])
        return;
    if (automaticModel(d.usbVendorID, d.usbProductID, NSUserDefaults.standardUserDefaults))
        [self openCamera:(ICCameraDevice *)d];
    else if (!self.device)
        self.status(@"Choose a camera in Auto-Mount");
}
- (BOOL)eligible:(ICDevice *)d {
    return [d isKindOfClass:ICCameraDevice.class] && [d.transportType isEqual:ICTransportTypeUSB] &&
           !((ICCameraDevice *)d).mountPoint.length;
}
- (NSArray<ICCameraDevice *> *)candidates {
    NSMutableArray *out = [NSMutableArray array];
    for (ICDevice *d in self.browser.devices)
        if ([self eligible:d])
            [out addObject:d];
    return out;
}
- (void)connect:(ICCameraDevice *)d {
    if (self.device || ![self.candidates containsObject:d])
        return;
    [self openCamera:d];
}
- (void)openCamera:(ICCameraDevice *)d {
    if (self.device)
        return;
    self.status(@"Connecting to camera…");
    self.device = (ICCameraDevice *)d;
    self.device.delegate = self;
    [d requestOpenSession];
}
- (void)deviceBrowser:(ICDeviceBrowser *)b didRemoveDevice:(ICDevice *)d moreGoing:(BOOL)more {
    [self didRemoveDevice:d];
}
- (void)didRemoveDevice:(ICDevice *)d {
    if (d != self.device)
        return;
    d.delegate = nil;
    self.device = nil;
    self.gone();
}
- (void)device:(ICDevice *)d didOpenSessionWithError:(NSError *)e {
    if (d == self.device)
        self.status(e ? e.localizedDescription : @"Reading camera catalog…");
}
- (void)device:(ICDevice *)d didCloseSessionWithError:(NSError *)e {
    [self didRemoveDevice:d];
}
- (void)collect:(NSArray *)items in:(NSMutableOrderedSet *)files {
    for (ICCameraItem *item in items) {
        if ([item isKindOfClass:ICCameraFolder.class])
            [self collect:((ICCameraFolder *)item).contents in:files];
        if ([item isKindOfClass:ICCameraFile.class] && ![files containsObject:item]) {
            [files addObject:item];
            [self collect:((ICCameraFile *)item).sidecarFiles in:files];
        }
    }
}
- (void)deviceDidBecomeReadyWithCompleteContentCatalog:(ICCameraDevice *)d {
    if (d != self.device)
        return;
    NSMutableOrderedSet *files = [NSMutableOrderedSet orderedSet];
    [self collect:d.contents in:files];
    [self collect:d.mediaFiles in:files];
    self.ready(files.array);
}
- (void)cameraDevice:(ICCameraDevice *)d didAddItems:(NSArray *)i {
}
- (void)cameraDevice:(ICCameraDevice *)d didRemoveItems:(NSArray *)i {
}
- (void)cameraDevice:(ICCameraDevice *)d didRenameItems:(NSArray *)i {
}
- (void)cameraDeviceDidChangeCapability:(ICCameraDevice *)d {
}
- (void)cameraDevice:(ICCameraDevice *)d didReceivePTPEvent:(NSData *)e {
}
- (void)cameraDeviceDidRemoveAccessRestriction:(ICDevice *)d {
}
- (void)cameraDeviceDidEnableAccessRestriction:(ICDevice *)d {
}
- (void)cameraDevice:(ICCameraDevice *)d
    didReceiveThumbnail:(CGImageRef)t
                forItem:(ICCameraItem *)i
                  error:(NSError *)e {
}
- (void)cameraDevice:(ICCameraDevice *)d
    didReceiveMetadata:(NSDictionary *)m
               forItem:(ICCameraItem *)i
                 error:(NSError *)e {
}
- (BOOL)cameraDevice:(ICCameraDevice *)d shouldGetThumbnailOfItem:(ICCameraItem *)i {
    return NO;
}
- (BOOL)cameraDevice:(ICCameraDevice *)d shouldGetMetadataOfItem:(ICCameraItem *)i {
    return NO;
}
@end
