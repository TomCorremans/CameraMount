#import "Volume.h"

enum { Sector = 512, Cluster = 32768, Reserved = 32, Chunk = 2 * 1024 * 1024 };
static uint64_t clusters(uint64_t bytes) {
    return (bytes + Cluster - 1) / Cluster;
}
static void put16(uint8_t *p, uint16_t x) {
    memcpy(p, &x, 2);
}
static void put32(uint8_t *p, uint32_t x) {
    memcpy(p, &x, 4);
}
@interface Photo ()
@property uint32_t cluster, span;
@property uint64_t start;
@property NSString *alias;
@property BOOL longName;
@end
@implementation Photo
@end
@interface Directory : Photo
@property NSMutableArray<Photo *> *children;
@property NSMutableSet *names;
@property(weak) Directory *parent;
@end
@implementation Directory
- (instancetype)init {
    if ((self = [super init])) {
        _children = [NSMutableArray array];
        _names = [NSMutableSet set];
        self.date = [NSDate date];
    }
    return self;
}
@end

// Keep the camera's spelling. Generate a unique 8.3 alias only where needed.
static BOOL addChild(Directory *dir, Photo *item) {
    NSString *name = item.name;
    if (!name.length || name.length > 255 || [name hasSuffix:@"."] || [name hasSuffix:@" "] ||
        [name rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\\/:*?\"<>|"]]
                .location != NSNotFound ||
        [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
        [dir.names containsObject:name.uppercaseString])
        return NO;
    NSString *ext = name.pathExtension, *stem = name.stringByDeletingPathExtension;
    NSCharacterSet *invalid =
        [NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_-"]
            .invertedSet;
    BOOL simple = stem.length && stem.length <= 8 && ext.length <= 3 &&
                  [[stem stringByAppendingString:ext] rangeOfCharacterFromSet:invalid].location == NSNotFound;
    if (!simple) {
        item.longName = YES;
        ext =
            [[ext.uppercaseString componentsSeparatedByCharactersInSet:invalid] componentsJoinedByString:@""];
        ext = [ext substringToIndex:MIN(ext.length, 3)];
        for (NSUInteger i = dir.children.count + 1;; i++) {
            stem = [NSString stringWithFormat:@"M~%06lu", i];
            NSString *key = ext.length ? [stem stringByAppendingPathExtension:ext] : stem;
            if (![dir.names containsObject:key]) {
                [dir.names addObject:key];
                break;
            }
        }
    }
    item.alias = [NSString stringWithFormat:@"%-8s%-3s", stem.UTF8String, ext.UTF8String];
    [dir.names addObject:name.uppercaseString];
    [dir.children addObject:item];
    return YES;
}
static void writeEntry(uint8_t *p, NSString *alias, uint8_t attr, uint32_t cluster, uint32_t size,
                       NSDate *date) {
    memcpy(p, alias.UTF8String, 11);
    p[11] = attr;
    NSCalendar *cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    NSDateComponents *dc = [cal components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay |
                                           NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond
                                  fromDate:date];
    uint16_t day = (MAX(0, MIN(127, dc.year - 1980)) << 9) | (dc.month << 5) | dc.day;
    uint16_t time = (dc.hour << 11) | (dc.minute << 5) | (dc.second / 2);
    p[13] = (dc.second % 2) * 100;
    put16(p + 14, time);
    put16(p + 16, day);
    put16(p + 18, day);
    put16(p + 20, cluster >> 16);
    put16(p + 22, time);
    put16(p + 24, day);
    put16(p + 26, cluster);
    put32(p + 28, size);
}
static uint8_t *writeLongName(uint8_t *p, Photo *item) {
    uint8_t checksum = 0;
    for (int i = 0; i < 11; i++)
        checksum = (checksum >> 1) + ((checksum & 1) << 7) + item.alias.UTF8String[i];
    int offsets[] = {1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30};
    NSUInteger len = item.name.length, n = (len + 12) / 13;
    for (NSUInteger i = n; i > 0; i--, p += 32) {
        p[0] = i | (i == n ? 0x40 : 0);
        p[11] = 0xf;
        p[13] = checksum;
        for (int j = 0; j < 13; j++) {
            NSUInteger k = (i - 1) * 13 + j;
            put16(p + offsets[j], k < len ? [item.name characterAtIndex:k] : (k == len ? 0 : 0xffff));
        }
    }
    return p;
}

@implementation Volume {
    NSData *_metadata;
    NSArray<Photo *> *_files;
    NSCache *_cache;
}
- (instancetype)initWithFiles:(NSArray<Photo *> *)files label:(NSString *)label {
    if (!(self = [super init]))
        return nil;
    if (!label.length || label.length > 11 ||
        [label rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:
                                                           @"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 _-"]
                                           .invertedSet]
                .location != NSNotFound)
        return nil;
    NSString *padded = [label stringByPaddingToLength:11 withString:@" " startingAtIndex:0];
    Directory *root = [Directory new], *dcim = nil;
    [root.names addObjectsFromArray:@[ @".METADATA_NEVER_INDEX", @"METADA~1" ]];
    NSMutableArray<Directory *> *dirs = [NSMutableArray arrayWithObject:root];
    NSMutableDictionary *folders = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSArray *, Directory *> *paths = [NSMutableDictionary dictionary];
    NSMutableArray<Photo *> *payload = [NSMutableArray array];
    for (Photo *photo in files) {
        if (photo.parents) {
            NSArray *parts = photo.directory ? [photo.parents arrayByAddingObject:photo.name] : photo.parents;
            if (parts.count > 64)
                return nil;
            Directory *parent = root;
            NSMutableArray *path = [NSMutableArray array];
            for (NSString *part in parts) {
                [path addObject:part];
                Directory *child = paths[path];
                if (!child) {
                    if (dirs.count >= 4096)
                        return nil;
                    child = [Directory new];
                    child.name = part;
                    child.parent = parent;
                    if (!addChild(parent, child))
                        return nil;
                    paths[path] = child;
                    [dirs addObject:child];
                }
                parent = child;
            }
            if (photo.directory) {
                if (photo.date)
                    parent.date = photo.date;
                continue;
            }
            if (photo.size > UINT32_MAX || (photo.size && !photo.read) || !addChild(parent, photo))
                return nil;
            if (photo.size)
                [payload addObject:photo];
            continue;
        }
        if (!dcim) {
            dcim = [Directory new];
            dcim.name = @"DCIM";
            dcim.parent = root;
            if (!addChild(root, dcim))
                return nil;
            [dirs addObject:dcim];
        }
        [payload addObject:photo];
        if (!photo.size || photo.size > UINT32_MAX || !photo.read)
            return nil;
        NSString *group = photo.folder.length ? photo.folder : @"100MEDIA";
        Directory *d = folders[group];
        if (!d || d.children.count >= 3000 || [d.names containsObject:photo.name.uppercaseString]) {
            d = [Directory new];
            d.name = group;
            d.parent = dcim;
            if (!addChild(dcim, d)) {
                int i = 100;
                do {
                    if (i > 999)
                        return nil;
                    d.name = [NSString stringWithFormat:@"%03dMEDIA", i++];
                } while (!addChild(dcim, d));
            }
            [dirs addObject:d];
            folders[group] = d;
        }
        if (!addChild(d, photo))
            return nil;
    }
    uint64_t next = 2;
    for (Directory *d in dirs) {
        NSUInteger entries = d == root ? 5 : 3;
        for (Photo *x in d.children)
            entries += 1 + (x.longName ? (x.name.length + 12) / 13 : 0);
        if (entries > 65535)
            return nil;
        d.cluster = (uint32_t)next;
        d.span = (uint32_t)clusters(entries * 32);
        next += d.span;
    }
    uint64_t directoryClusters = next - 2;
    // Keep probes of the first/last few MB away from real camera data.
    next += 128;
    for (Photo *f in payload) {
        f.cluster = (uint32_t)next;
        f.span = (uint32_t)clusters(f.size);
        next += f.span;
        if (next > 66000000)
            return nil;
    }
    uint32_t totalClusters = (uint32_t)MAX(65536, next + 128);
    uint32_t fatSectors = ((totalClusters + 2) * 4 + Sector - 1) / Sector;
    uint64_t dataStart = (Reserved + 2 * fatSectors) * (uint64_t)Sector;
    _length = dataStart + (uint64_t)totalClusters * Cluster;
    NSMutableData *meta = [NSMutableData dataWithLength:dataStart + directoryClusters * Cluster];
    uint8_t *b = meta.mutableBytes;
    memcpy(b,
           "\xeb\x58\x90"
           "MSWIN4.1",
           11);
    put16(b + 11, Sector);
    b[13] = Cluster / Sector;
    put16(b + 14, Reserved);
    b[16] = 2;
    b[21] = 0xf8;
    put16(b + 24, 63);
    put16(b + 26, 255);
    put32(b + 32, (uint32_t)(_length / Sector));
    put32(b + 36, fatSectors);
    put32(b + 44, 2);
    put16(b + 48, 1);
    put16(b + 50, 6);
    b[64] = 0x80;
    b[66] = 0x29;
    put32(b + 67, arc4random());
    memcpy(b + 71, padded.UTF8String, 11);
    memcpy(b + 82, "FAT32   ", 8);
    put16(b + 510, 0xaa55);
    uint8_t *info = b + Sector;
    put32(info, 0x41615252);
    put32(info + 484, 0x61417272);
    put32(info + 488, totalClusters - (uint32_t)(next - 2 - 128));
    put32(info + 492, (uint32_t)next);
    put32(info + 508, 0xaa550000);
    put16(b + 3 * Sector - 2, 0xaa55);
    memcpy(b + 6 * Sector, b, 3 * Sector);
    uint32_t *fat = (uint32_t *)(b + Reserved * Sector);
    fat[0] = 0x0ffffff8;
    fat[1] = 0x0fffffff;
    for (Photo *x in [dirs arrayByAddingObjectsFromArray:(NSArray *)payload]) {
        x.start = dataStart + ((uint64_t)x.cluster - 2) * Cluster;
        for (uint32_t j = 0; j < x.span; j++)
            fat[x.cluster + j] = (j + 1 == x.span) ? 0x0fffffff : x.cluster + j + 1;
    }
    memcpy(b + (Reserved + fatSectors) * Sector, fat, fatSectors * Sector);
    for (Directory *d in dirs) {
        uint8_t *p = b + d.start;
        if (d == root) {
            writeEntry(p, padded, 8, 0, 0, d.date);
            p += 32;
            Photo *marker = [Photo new];
            marker.alias = @"METADA~1   ";
            marker.name = @".metadata_never_index";
            p = writeLongName(p, marker);
            writeEntry(p, marker.alias, 2, 0, 0, d.date);
            p += 32;
        } else {
            writeEntry(p, @".          ", 16, d.cluster, 0, d.date);
            p += 32;
            writeEntry(p, @"..         ", 16, d.parent == root ? 0 : d.parent.cluster, 0, d.date);
            p += 32;
        }
        for (Photo *x in d.children) {
            if (x.longName)
                p = writeLongName(p, x);
            writeEntry(p, x.alias, [x isKindOfClass:Directory.class] ? 16 : 32, x.cluster, (uint32_t)x.size,
                       x.date ?: d.date);
            p += 32;
        }
    }
    _metadata = meta;
    _files = [payload copy];
    _count = 0;
    for (Photo *entry in files)
        if (!entry.directory)
            ++_count;
    _cache = [NSCache new];
    _cache.totalCostLimit = 96 * 1024 * 1024;
    return self;
}
// Called by the serialized range reader, never on the main queue.
- (NSData *)dataAt:(uint64_t)offset length:(NSUInteger)size {
    if (self.offline || offset > _length || size > _length - offset)
        return nil;
    NSMutableData *data = [NSMutableData dataWithLength:size];
    uint8_t *dst = data.mutableBytes;
    if (offset < _metadata.length)
        memcpy(dst, (const uint8_t *)_metadata.bytes + offset, MIN(size, _metadata.length - offset));
    NSUInteger lo = 0, hi = _files.count;
    while (lo < hi) {
        NSUInteger m = (lo + hi) / 2;
        Photo *x = _files[m];
        if (x.start + x.size <= offset)
            lo = m + 1;
        else
            hi = m;
    }
    for (NSUInteger i = lo; i < _files.count; i++) {
        Photo *f = _files[i];
        if (f.start >= offset + size)
            break;
        uint64_t pos = MAX(offset, f.start) - f.start, end = MIN(f.size, offset + size - f.start);
        while (pos < end) {
            if (self.offline)
                return nil;
            uint64_t base = pos / Chunk * Chunk;
            NSNumber *key = @(f.start + base);
            NSData *part = [_cache objectForKey:key];
            if (!part) {
                NSUInteger n = MIN(Chunk, f.size - base);
                part = f.read(base, n);
                if (part.length != n)
                    return nil;
                [_cache setObject:part forKey:key cost:n];
            }
            NSUInteger n = MIN(end - pos, part.length - (pos - base));
            memcpy(dst + (f.start + pos - offset), (const uint8_t *)part.bytes + (pos - base), n);
            pos += n;
        }
    }
    return data;
}
@end
