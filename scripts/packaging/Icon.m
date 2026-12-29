#import <Cocoa/Cocoa.h>
static NSColor *rgb(int c) {
    return [NSColor colorWithSRGBRed:((c >> 16) & 255) / 255.0
                               green:((c >> 8) & 255) / 255.0
                                blue:(c & 255) / 255.0
                               alpha:1];
}
static void plate(CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat r, int top, int bottom) {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, y, w, h) xRadius:r yRadius:r];
    NSGradient *grad = [[NSGradient alloc] initWithStartingColor:rgb(top) endingColor:rgb(bottom)];
    [grad drawInBezierPath:path angle:-90];
}
static void lens(CGFloat diameter, int a, int b) {
    plate(550 - diameter / 2, 478 - diameter / 2, diameter, diameter, diameter / 2, a, b);
}
int main(int argc, char **argv) {
    @autoreleasepool {
        for (int i = 16; i <= 512; i *= 2)
            for (int scale = 1; scale <= 2; scale++) {
                if (i == 64)
                    continue;
                int n = i * scale;
                NSBitmapImageRep *bitmap =
                    [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                            pixelsWide:n
                                                            pixelsHigh:n
                                                         bitsPerSample:8
                                                       samplesPerPixel:4
                                                              hasAlpha:YES
                                                              isPlanar:NO
                                                        colorSpaceName:NSDeviceRGBColorSpace
                                                           bytesPerRow:0
                                                          bitsPerPixel:0];
                [NSGraphicsContext saveGraphicsState];
                NSGraphicsContext.currentContext =
                    [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
                NSAffineTransform *t = [NSAffineTransform transform];
                [t scaleBy:n / 1024.0];
                [t concat];
                plate(90, 90, 844, 844, 187, 0xf3f4f4, 0xa2a8ad);
                plate(98, 98, 828, 828, 179, 0xe9ebed, 0xc3c8cb);
                plate(152, 259, 720, 438, 53, 0x535758, 0x868889);
                plate(225, 667, 113, 77, 18, 0x4c5051, 0x151617);
                plate(671, 661, 98, 68, 16, 0x646869, 0x161719);
                plate(152, 268, 720, 439, 50, 0x303335, 0x0b0c0d);
                plate(152, 586, 720, 120, 44, 0x626568, 0x34383b);
                plate(152, 574, 720, 56, 0, 0x404346, 0x34383b);
                plate(199, 608, 92, 62, 12, 0x0e1013, 0x1e2224);
                plate(330, 616, 51, 51, 26, 0xff4841, 0xcc0905);
                lens(385, 0x9a9da0, 0x2a2a2b);
                lens(372, 0x353639, 0x050608);
                lens(326, 0x07080b, 0x494e51);
                lens(307, 0x202426, 0x121314);
                lens(238, 0x777e81, 0x222526);
                lens(230, 0x060707, 0x08090a);
                lens(184, 0x283743, 0x10232e);
                lens(129, 0x0a0c12, 0x06090e);
                plate(493, 503, 45, 33, 16, 0x8eabbc, 0x415562);
                [NSGraphicsContext restoreGraphicsState];
                NSString *file = [NSString
                    stringWithFormat:@"%s/icon_%dx%d%@.png", argv[1], i, i, scale == 1 ? @"" : @"@2x"];
                if (![[bitmap representationUsingType:NSBitmapImageFileTypePNG
                                           properties:@{}] writeToFile:file atomically:YES])
                    return 1;
            }
    }
    return 0;
}
