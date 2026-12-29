#import <Foundation/Foundation.h>

@interface CMRelease : NSObject
@property(readonly) NSString *version;
@property(readonly) NSURL *notesURL;
@property(readonly) NSURL *installerURL;
+ (instancetype)parse:(NSData *)data;
- (BOOL)isNewerThan:(NSString *)installed;
@end

typedef void (^CMUpdateResult)(CMRelease *release, NSString *problem);
void CMCheckForUpdates(CMUpdateResult completion);
