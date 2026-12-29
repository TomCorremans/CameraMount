#import "Updates.h"

static NSString *const api = @"https://api.github.com/repos/TomCorremans/CameraMount/releases/latest";
static NSString *const releases = @"https://github.com/TomCorremans/CameraMount/releases";

// Only stable major.minor.patch tags. Never open a URL supplied in the response.
static BOOL validVersion(NSString *version) {
    if (![version isKindOfClass:NSString.class] || !version.length || version.length > 29)
        return NO;
    NSArray<NSString *> *parts = [version componentsSeparatedByString:@"."];
    if (parts.count != 3)
        return NO;
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
    for (NSString *part in parts)
        if (!part.length || part.length > 9 || (part.length > 1 && [part hasPrefix:@"0"]) ||
            [part rangeOfCharacterFromSet:invalid].location != NSNotFound)
            return NO;
    return YES;
}

@implementation CMRelease
+ (instancetype)parse:(NSData *)data {
    if (!data.length || data.length > 2 * 1024 * 1024)
        return nil;
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![json isKindOfClass:NSDictionary.class] || ![json[@"draft"] isEqual:@NO] ||
        ![json[@"prerelease"] isEqual:@NO])
        return nil;
    NSString *tag = json[@"tag_name"];
    if (![tag isKindOfClass:NSString.class])
        return nil;
    NSString *version = [tag hasPrefix:@"v"] ? [tag substringFromIndex:1] : tag;
    if (!validVersion(version))
        return nil;
    CMRelease *release = [CMRelease new];
    release->_version = [version copy];
    release->_notesURL = [NSURL URLWithString:[NSString stringWithFormat:@"%@/tag/%@", releases, tag]];
    if ([json[@"assets"] isKindOfClass:NSArray.class]) {
        for (NSDictionary *asset in json[@"assets"]) {
            if ([asset isKindOfClass:NSDictionary.class] && [asset[@"name"] isEqual:@"CameraMount.dmg"] &&
                [asset[@"state"] isEqual:@"uploaded"]) {
                release->_installerURL =
                    [NSURL URLWithString:[NSString stringWithFormat:@"%@/download/%@/CameraMount.dmg",
                                                                    releases, tag]];
                break;
            }
        }
    }
    return release;
}
- (BOOL)isNewerThan:(NSString *)installed {
    NSArray *parts = [installed componentsSeparatedByString:@"-beta."];
    NSString *base = parts.firstObject;
    if (!validVersion(base) || parts.count > 2)
        return NO;
    NSComparisonResult order = [self.version compare:base options:NSNumericSearch];
    return order == NSOrderedDescending || (order == NSOrderedSame && parts.count == 2);
}
@end

void CMCheckForUpdates(CMUpdateResult completion) {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.timeoutIntervalForRequest = 12;
    config.timeoutIntervalForResource = 20;
    config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    config.HTTPCookieStorage = nil;
    config.URLCredentialStorage = nil;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:api]];
    [request setValue:@"CameraMount-macOS" forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    NSURLSessionDataTask *task =
        [session dataTaskWithRequest:request
                   completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                       NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class]
                                              ? [(NSHTTPURLResponse *)response statusCode]
                                              : 0;
                       NSString *problem = nil;
                       CMRelease *release = nil;
                       if (error)
                           problem = error.localizedDescription;
                       else if (status == 403 || status == 429)
                           problem = @"GitHub is limiting requests. Please try again later.";
                       else if (status != 200)
                           problem = @"GitHub couldn’t provide the latest release. Please try again later.";
                       else if (!(release = [CMRelease parse:data]))
                           problem = @"The release information was incomplete or unexpected.";
                       dispatch_async(dispatch_get_main_queue(), ^{
                           completion(release, problem);
                       });
                   }];
    [task resume];
    [session finishTasksAndInvalidate];
}
