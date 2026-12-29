#import "Model.h"
NSString *modelKey(int vendor, int product) {
    if (vendor <= 0 || vendor > 65535 || product < 0 || product > 65535)
        return nil;
    return [NSString stringWithFormat:@"AutoMount-%04x-%04x", vendor, product];
}
BOOL automaticModel(int vendor, int product, NSUserDefaults *settings) {
    NSString *key = modelKey(vendor, product);
    if (!key)
        return NO;
    if ([settings objectForKey:key])
        return [settings boolForKey:key];
    // The Leica M11-P is the original, hardware-tested model.
    return vendor == 6808 && product == 8324;
}
NSString *diskLabel(NSString *modelName) {
    // FAT32 permits eleven ASCII bytes. Avoid path separators and controls.
    NSMutableString *label = [NSMutableString string];
    NSString *upper = modelName.uppercaseString;
    BOOL space = NO;
    for (NSUInteger i = 0; i < upper.length && label.length < 11; i++) {
        unichar c = [upper characterAtIndex:i];
        if ((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_') {
            if (space && label.length && label.length < 10)
                [label appendString:@" "];
            [label appendFormat:@"%C", c];
            space = NO;
        } else
            space = YES;
    }
    return label.length ? label.copy : @"CAMERA";
}
