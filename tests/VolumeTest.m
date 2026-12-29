#import "Volume.h"
#import "Model.h"
#include <assert.h>

static Photo *sample(NSString *name, uint64_t size, int seed) {
    Photo *p = [Photo new];
    p.name = name;
    p.folder = @"100LEICA";
    p.size = size;
    p.read = ^NSData *(uint64_t offset, NSUInteger length) {
        NSMutableData *data = [NSMutableData dataWithLength:length];
        uint8_t *bytes = data.mutableBytes;
        for (NSUInteger i = 0; i < length; i++)
            bytes[i] = (offset + i + seed) % 251;
        return data;
    };
    return p;
}
static uint32_t le32(const uint8_t *p) {
    uint32_t x;
    memcpy(&x, p, 4);
    return x;
}
int main(void) {
    @autoreleasepool {
        NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
        assert(automaticModel(6808, 8324, settings));
        assert(!automaticModel(1234, 100, settings));
        assert(!automaticModel(0, 0, settings));
        [settings setBool:YES forKey:modelKey(1234, 100)];
        assert(automaticModel(1234, 100, settings) && !automaticModel(1234, 101, settings));
        [settings removeObjectForKey:modelKey(1234, 100)];
        assert([diskLabel(@"Leica M11-P") isEqual:@"LEICA M11-P"]);
        assert([diskLabel(@" /🙂 ") isEqual:@"CAMERA"]);
        assert([diskLabel(@"Canon EOS R50") isEqual:@"CANON EOS R"]);
        assert(![[Volume alloc] initWithFiles:@[] label:@"A/B"]);
        NSArray *photos = @[
            sample(@"L1010001.DNG", 3000000001, 1), sample(@"L1010002.DNG", 2000000020, 2),
            sample(@"Mixed case original.dng", 7000001, 3)
        ];
        Volume *vol = [[Volume alloc] initWithFiles:photos label:@"TEST"];
        assert(vol.count == 3 && vol.length > 5000000000ULL);
        NSData *boot = [vol dataAt:0 length:512];
        const uint8_t *b = boot.bytes;
        assert(b[510] == 0x55 && b[511] == 0xaa && (uint64_t)le32(b + 32) * 512 == vol.length);
        assert(!memcmp(b + 71, "TEST       FAT32   ", 19));
        uint64_t dataStart = 512ULL * (32 + 2 * le32(b + 36));
        NSData *directory = [vol dataAt:dataStart + 2 * 32768 length:32768];
        const uint8_t *dir = directory.bytes;
        int n = 0;
        for (int i = 64; i < 32768 && dir[i]; i += 32) {
            if (dir[i + 11] == 15)
                continue;
            Photo *p = photos[n++];
            assert(le32(dir + i + 28) == p.size);
            uint64_t cluster = (le32(dir + i + 20) & 65535) * 65536ULL + (le32(dir + i + 26) & 65535);
            uint64_t start = dataStart + (cluster - 2) * 32768;
            for (NSNumber *k in @[ @0, @(2097152 - 123), @(p.size - 12345) ]) {
                uint64_t pos = k.unsignedLongLongValue;
                assert([[vol dataAt:start + pos length:12345] isEqual:p.read(pos, 12345)]);
            }
            assert([[vol dataAt:start + p.size length:1] isEqual:[NSData dataWithBytes:"\0" length:1]]);
        }
        assert(n == 3);
        assert(![vol dataAt:vol.length length:1]);
        vol.offline = YES;
        assert(![vol dataAt:0 length:512]);
        assert(![[Volume alloc] initWithFiles:@[ sample(@"../invalid.jpg", 1, 5) ] label:@"TEST"]);
        assert(![[Volume alloc] initWithFiles:@[ sample(@"BIG.DNG", 1ULL << 32, 5) ] label:@"TEST"]);
        puts("Volume tests passed");
    }
}
