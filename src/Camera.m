#import "Camera.h"
#import "Model.h"
@implementation Camera {
    // All camera delegate callbacks and delayed work are confined to the main queue.
    NSUInteger _generation, _revision, _retries;
    BOOL _complete, _delivered;
}
- (void)resetCatalog {
    ++_generation;
    ++_revision;
    _complete = _delivered = NO;
}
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
    [self resetCatalog];
    _retries = 0;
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
    [self resetCatalog];
    NSUInteger generation = _generation;
    // Allow macOS and any other photo clients to finish attaching first.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (generation == self->_generation && d == self.device)
            [d requestOpenSession];
    });
}
- (void)deviceBrowser:(ICDeviceBrowser *)b didRemoveDevice:(ICDevice *)d moreGoing:(BOOL)more {
    [self didRemoveDevice:d];
}
- (void)didRemoveDevice:(ICDevice *)d {
    if (d != self.device)
        return;
    [self resetCatalog];
    _retries = 0;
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
- (NSArray<ICCameraFile *> *)currentFiles {
    NSMutableOrderedSet *files = [NSMutableOrderedSet orderedSet];
    [self collect:self.device.contents in:files];
    [self collect:self.device.mediaFiles in:files];
    return files.array;
}
- (void)refreshSession {
    // A fresh browser requests enumeration even when the previous session
    // already reported 100 percent completion with zero files.
    NSUInteger attempt = _retries + 1;
    [self stop];
    _retries = attempt;
    NSUInteger generation = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (generation == self->_generation)
            [self start];
    });
}
- (void)checkCatalog {
    if (!_complete || _delivered || !self.device)
        return;
    NSArray *files = [self currentFiles];
    if (files.count) {
        _delivered = YES;
        _retries = 0;
        self.ready(files);
        return;
    }
    // A completion callback can precede both stores' file batches. Listen
    // for late additions and recheck before discarding the current session.
    if (_retries >= 3) {
        self.status(@"No files found · Scan for Devices to retry");
        return;
    }
    self.status(@"Waiting for camera files…");
    NSUInteger revision = ++_revision;
    int64_t delay = (2LL << _retries) * NSEC_PER_SEC;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay), dispatch_get_main_queue(), ^{
        if (revision != self->_revision || self->_delivered || !self.device)
            return;
        if (self.currentFiles.count)
            [self checkCatalog];
        else
            [self refreshSession];
    });
}
- (void)scheduleCatalogCheck:(ICCameraDevice *)d {
    if (d != self.device || !_complete || _delivered)
        return;
    NSUInteger revision = ++_revision;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 750 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (revision == self->_revision)
            [self checkCatalog];
    });
}
- (void)deviceDidBecomeReadyWithCompleteContentCatalog:(ICCameraDevice *)d {
    if (d != self.device)
        return;
    _complete = YES;
    [self scheduleCatalogCheck:d];
}
- (void)cameraDevice:(ICCameraDevice *)d didAddItems:(NSArray *)i {
    [self scheduleCatalogCheck:d];
}
- (void)cameraDevice:(ICCameraDevice *)d didRemoveItems:(NSArray *)i {
    [self scheduleCatalogCheck:d];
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
