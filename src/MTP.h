#import "Volume.h"

@interface MTPDevice : NSObject
@property(readonly) NSString *name, *key, *connection;
+ (void)scan:(void (^)(NSArray<MTPDevice *> *))completion;
- (MTPDevice *)newSession;
- (void)open:(void (^)(NSArray<Photo *> *, NSUInteger, NSString *))completion;
- (void)close;
@end
