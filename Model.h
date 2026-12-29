#import <Foundation/Foundation.h>

// Only USB model IDs are stored. No serial numbers or per-device identifiers.
NSString *modelKey(int vendor, int product);
BOOL automaticModel(int vendor, int product, NSUserDefaults *settings);
NSString *diskLabel(NSString *modelName);
