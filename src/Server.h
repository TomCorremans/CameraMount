#import "Volume.h"
// Serves only this mount's private, random URL, over IPv4 loopback.
@interface Server : NSObject
@property(readonly) NSString *url;
@property(readonly) Volume *volume;
- (instancetype)initWithVolume:(Volume *)volume;
- (void)stop;
@end
