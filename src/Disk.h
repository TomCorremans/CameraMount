#import "Camera.h"
#import "Server.h"
NSArray<Photo *> *cameraPhotos(NSArray<ICCameraFile *> *files);
@interface Disk : NSObject
@property Server *server;
@property NSString *node, *mountPoint, *problem;
- (BOOL)attach;
- (BOOL)detach;
- (BOOL)attached;
@end
