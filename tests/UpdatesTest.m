#import "Updates.h"
#include <assert.h>

static CMRelease *sample(NSString *tag, BOOL draft, BOOL prerelease, NSArray *assets) {
    NSDictionary *response =
        @{@"tag_name" : tag,
          @"draft" : @(draft),
          @"prerelease" : @(prerelease),
          @"assets" : assets};
    return [CMRelease parse:[NSJSONSerialization dataWithJSONObject:response options:0 error:nil]];
}

int main(void) {
    @autoreleasepool {
        CMRelease *r = sample(@"v1.10.0", NO, NO, @[ @{
                                  @"name" : @"CameraMount.dmg",
                                  @"state" : @"uploaded",
                                  @"browser_download_url" : @"https://example.com/other"
                              } ]);
        assert([r isNewerThan:@"1.9.9"]);
        assert(![r isNewerThan:@"1.10.0"]);
        assert(![r isNewerThan:@"2.0.0"]);
        assert(![r isNewerThan:@"2.0.0-beta.1"]);
        assert([sample(@"v2.0.0", NO, NO, @[]) isNewerThan:@"2.0.0-beta.1"]);
        assert([r.installerURL.absoluteString
            isEqual:
                @"https://github.com/TomCorremans/CameraMount/releases/download/v1.10.0/CameraMount.dmg"]);
        assert([r.notesURL.absoluteString
            isEqual:@"https://github.com/TomCorremans/CameraMount/releases/tag/v1.10.0"]);
        assert(!sample(@"v2.0.0", YES, NO, @[]));
        assert(!sample(@"v2.0.0", NO, YES, @[]));
        assert(!sample(@"v2.0.0-beta.1", NO, NO, @[]));
        assert(!sample(@"v2.0.0/other", NO, NO, @[]));
        assert(![CMRelease parse:[@"invalid" dataUsingEncoding:NSUTF8StringEncoding]]);
        assert(![CMRelease parse:[@"[]" dataUsingEncoding:NSUTF8StringEncoding]]);
        CMRelease *missing = sample(@"1.2.1", NO, NO, @[]);
        assert([missing isNewerThan:@"1.2.0"] && missing.notesURL && !missing.installerURL);
        puts("Stable release, version order, malformed metadata and installer URL checks passed");
    }
}
