#import <Cocoa/Cocoa.h>

static NSColor *color(unsigned rgb) {
    return [NSColor colorWithSRGBRed:((rgb >> 16) & 255) / 255.0
                               green:((rgb >> 8) & 255) / 255.0
                                blue:(rgb & 255) / 255.0
                               alpha:1];
}

static void label(NSString *text, CGFloat y, CGFloat size, NSFontWeight weight, int ink) {
    NSDictionary *attrs = @{
        NSFontAttributeName : [NSFont systemFontOfSize:size weight:weight],
        NSForegroundColorAttributeName : color(ink)
    };
    NSSize bounds = [text sizeWithAttributes:attrs];
    NSCAssert(bounds.width < 592, @"Line is too long");
    [text drawAtPoint:NSMakePoint((640 - bounds.width) / 2, 396 - y - bounds.height / 2)
        withAttributes:attrs];
}

int main(int argc, char **argv) {
    @autoreleasepool {
        for (int scale = 1; scale <= 2; scale++) {
            NSBitmapImageRep *bitmap =
                [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                        pixelsWide:640 * scale
                                                        pixelsHigh:396 * scale
                                                     bitsPerSample:8
                                                   samplesPerPixel:4
                                                          hasAlpha:YES
                                                          isPlanar:NO
                                                    colorSpaceName:NSDeviceRGBColorSpace
                                                       bytesPerRow:0
                                                      bitsPerPixel:0];
            [NSGraphicsContext saveGraphicsState];
            NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
            NSAffineTransform *t = [NSAffineTransform transform];
            [t scaleBy:scale];
            [t concat];
            [color(0xf6f6f4) setFill];
            NSRectFill(NSMakeRect(0, 0, 640, 396));
            label(@"Install Camera Mount", 42, 26, NSFontWeightBold, 0x191c20);
            label(@"Drag the camera to Applications, then open it from there.", 77, 15, NSFontWeightRegular,
                  0x494e54);
            const CGFloat mid = 396 - 175;
            NSBezierPath *path = [NSBezierPath bezierPath];
            [path moveToPoint:NSMakePoint(288, mid)];
            [path lineToPoint:NSMakePoint(351, mid)];
            [path moveToPoint:NSMakePoint(335, mid + 16)];
            [path lineToPoint:NSMakePoint(351, mid)];
            [path lineToPoint:NSMakePoint(335, mid - 16)];
            [color(0xd63728) setStroke];
            path.lineWidth = 5;
            path.lineCapStyle = NSLineCapStyleRound;
            path.lineJoinStyle = NSLineJoinStyleRound;
            [path stroke];
            [color(0xe8ebec) setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(27, 22, 586, 90) xRadius:14 yRadius:14] fill];
            label(@"First launch", 307, 14, NSFontWeightSemibold, 0x202327);
            label(@"Apple hasn’t notarized this app. If macOS blocks it, review the warning", 332, 14,
                  NSFontWeightRegular, 0x363c42);
            label(@"in System Settings → Privacy & Security. Only open a copy you trust.", 352, 14,
                  NSFontWeightRegular, 0x363c42);
            [NSGraphicsContext restoreGraphicsState];
            NSString *file =
                [NSString stringWithFormat:@"%s/background%@.png", argv[1], scale == 1 ? @"" : @"@2x"];
            if (![[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file
                                                                                            atomically:YES])
                return 1;
        }
    }
    return 0;
}
