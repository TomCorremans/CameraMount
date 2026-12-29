#import "MTP.h"
#import <libmtp.h>
#import <libusb.h>
#include <unistd.h>

// libmtp maintains process-wide state. Serialize open, enumeration, reads and release.
static dispatch_queue_t transport(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("CameraMount.MTP", DISPATCH_QUEUE_SERIAL);
        LIBMTP_Init();
    });
    return queue;
}

static NSString *text(const char *s) {
    return s ? [NSString stringWithUTF8String:s] : nil;
}

// Unknown phones can advertise MTP on an imaging interface. Never claim an
// interface during discovery, or send protocol commands to unrelated USB devices.
static BOOL advertisesMTP(libusb_device *device) {
    struct libusb_config_descriptor *config = NULL;
    if (libusb_get_active_config_descriptor(device, &config))
        return NO;
    BOOL found = NO;
    for (int i = 0; i < config->bNumInterfaces && !found; ++i) {
        const struct libusb_interface *interface = &config->interface[i];
        if (!interface->num_altsetting)
            continue;
        const struct libusb_interface_descriptor *d = interface->altsetting;
        if (d->bInterfaceClass != LIBUSB_CLASS_IMAGE || !d->iInterface)
            continue;
        libusb_device_handle *handle = NULL;
        if (libusb_open(device, &handle))
            continue;
        unsigned char buf[256] = {0};
        int n = libusb_get_string_descriptor_ascii(handle, d->iInterface, buf, sizeof(buf)-1);
        found = n > 0 && [text((char *)buf).uppercaseString containsString:@"MTP"];
        libusb_close(handle);
    }
    libusb_free_config_descriptor(config);
    return found;
}

static NSString *uniqueName(const char *raw, NSMutableSet *names, uint32_t identifier) {
    NSString *name = text(raw);
    if (!name.length)
        name = [NSString stringWithFormat:@"Item %u", identifier];
    NSMutableCharacterSet *invalid = NSCharacterSet.controlCharacterSet.mutableCopy;
    [invalid addCharactersInString:@"\\/:*?\"<>|"];
    name = [[name componentsSeparatedByCharactersInSet:invalid] componentsJoinedByString:@"_"];
    if ([name hasSuffix:@"."] || [name hasSuffix:@" "])
        name = [name stringByAppendingString:@"_"];
    if (name.length > 230)
        name = [name substringToIndex:NSMaxRange([name rangeOfComposedCharacterSequenceAtIndex:220])];
    if (name.length > 230)
        name = [NSString stringWithFormat:@"Item %u", identifier];
    NSString *candidate = name;
    for (int n = 2; [names containsObject:candidate.uppercaseString]; ++n) {
        candidate = [NSString stringWithFormat:@"%@ (%d)", name.stringByDeletingPathExtension, n];
        if (name.pathExtension.length)
            candidate = [candidate stringByAppendingPathExtension:name.pathExtension];
    }
    [names addObject:candidate.uppercaseString];
    return candidate;
}

@interface MTPDevice ()
@property(atomic) BOOL closed;
@end
@implementation MTPDevice {
    LIBMTP_raw_device_t _raw;
    LIBMTP_mtpdevice_t *_session;
    FILE *_temporary;
    uint32_t _cachedID;
    NSUInteger _skipped;
    NSMutableSet *_seen;
    BOOL _partial;
}

+ (void)scan:(void (^)(NSArray<MTPDevice *> *))completion {
    static libusb_context *usb;
    static NSDictionary *interfaces;
    static dispatch_queue_t discovery;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        transport();
        discovery = dispatch_queue_create("CameraMount.USB", DISPATCH_QUEUE_SERIAL);
    });
    dispatch_async(discovery, ^{
        NSMutableDictionary *current = [NSMutableDictionary dictionary];
        NSMutableArray *devices = [NSMutableArray array];
        LIBMTP_device_entry_t *table = NULL;
        int count = 0;
        LIBMTP_Get_Supported_Devices_List(&table, &count);
        libusb_device **list = NULL;
        ssize_t size = (!usb && libusb_init_context(&usb, NULL, 0)) ? -1 : libusb_get_device_list(usb, &list);
        for (ssize_t i = 0; i < size; i++) {
            struct libusb_device_descriptor desc;
            if (libusb_get_device_descriptor(list[i], &desc) || desc.bDeviceClass == LIBUSB_CLASS_HUB ||
                (desc.idVendor == 6808 && desc.idProduct == 8324) || !desc.idVendor)
                continue;
            LIBMTP_device_entry_t entry = {.vendor_id = desc.idVendor, .product_id = desc.idProduct};
            BOOL known = NO;
            for (int j = 0; j < count; ++j) {
                if (table[j].vendor_id == desc.idVendor && table[j].product_id == desc.idProduct) {
                    entry = table[j];
                    known = YES;
                    break;
                }
            }
            NSNumber *sessionID = @(libusb_get_session_data(list[i]));
            if (!known) {
                // Check the interface string only once for this USB connection.
                NSNumber *mtp = interfaces[sessionID] ?: @(advertisesMTP(list[i]));
                current[sessionID] = mtp;
                if (!mtp.boolValue)
                    continue;
            }
            MTPDevice *device = [MTPDevice new];
            device->_raw = (LIBMTP_raw_device_t){entry, libusb_get_bus_number(list[i]),
                                                libusb_get_device_address(list[i])};
            device->_key = [NSString stringWithFormat:@"MTP-%04x-%04x", desc.idVendor, desc.idProduct];
            device->_connection = [NSString stringWithFormat:@"%@-%@-%u-%u", device.key, sessionID,
                                   device->_raw.bus_location, device->_raw.devnum];
            device->_name = text(entry.product) ?: [NSString stringWithFormat:@"USB %04X:%04X",
                                                     desc.idVendor, desc.idProduct];
            [devices addObject:device];
        }
        if (size >= 0)
            interfaces = current;
        if (list)
            libusb_free_device_list(list, 1);
        dispatch_async(dispatch_get_main_queue(), ^{ completion(size < 0 ? nil : devices); });
    });
}

- (MTPDevice *)newSession {
    MTPDevice *session = [MTPDevice new];
    session->_raw = _raw;
    session->_key = _key;
    session->_name = _name;
    session->_connection = _connection;
    return session;
}

- (NSData *)read:(uint32_t)handle size:(uint64_t)size offset:(uint64_t)offset length:(NSUInteger)length {
    if (self.closed || !_session || offset > size || length > size-offset)
        return nil;
    NSMutableData *result = [NSMutableData dataWithLength:length];
    if (!_partial) {
        // Older players only support GetObject. Keep one unlinked temporary file.
        if (!_temporary || _cachedID != handle) {
            if (_temporary)
                fclose(_temporary);
            _temporary = tmpfile();
            if (!_temporary || LIBMTP_Get_File_To_File_Descriptor(_session, handle, fileno(_temporary),
                                                                 NULL, NULL) ||
                lseek(fileno(_temporary), 0, SEEK_END) != (off_t)size) {
                if (_temporary)
                    fclose(_temporary);
                _temporary = NULL;
                return nil;
            }
            _cachedID = handle;
        }
        return pread(fileno(_temporary), result.mutableBytes, length, offset) == (ssize_t)length ? result : nil;
    }
    NSUInteger done = 0;
    while (done < length && !self.closed) {
        unsigned char *part = NULL;
        unsigned int n = 0;
        int error = LIBMTP_GetPartialObject(_session, handle, offset + done, (uint32_t)(length-done), &part, &n);
        if (error || !part || !n || n > length-done) {
            free(part);
            LIBMTP_Clear_Errorstack(_session);
            return nil;
        }
        memcpy((uint8_t *)result.mutableBytes + done, part, n);
        free(part);
        done += n;
    }
    return done == length ? result : nil;
}

- (BOOL)list:(uint32_t)store parent:(uint32_t)parent path:(NSArray *)path into:(NSMutableArray *)items {
    if (self.closed || path.count > 64)
        return NO;
    uint32_t *ids = NULL;
    int count = LIBMTP_Get_Children(_session, store, parent, &ids);
    BOOL ok = count >= 0;
    NSMutableSet *names = [NSMutableSet set];
    if (!path.count)
        [names addObjectsFromArray:@[@".METADATA_NEVER_INDEX", @"METADA~1"]];
    for (int i = 0; ok && i < count && !self.closed; ++i) {
        @autoreleasepool {
            uint32_t handle = ids[i];
            if ([_seen containsObject:@(handle)] || !handle || handle == UINT32_MAX) {
                ++_skipped;
                continue;
            }
            [_seen addObject:@(handle)];
            if (_seen.count > 250000) {
                ok = NO;
                break;
            }
            LIBMTP_file_t *file = LIBMTP_Get_Filemetadata(_session, handle);
            if (!file || (file->filetype != LIBMTP_FILETYPE_FOLDER && file->filesize > UINT32_MAX)) {
                if (file)
                    LIBMTP_destroy_file_t(file);
                LIBMTP_Clear_Errorstack(_session);
                ++_skipped;
                continue;
            }
            Photo *item = [Photo new];
            item.parents = path;
            item.name = uniqueName(file->filename, names, handle);
            item.directory = file->filetype == LIBMTP_FILETYPE_FOLDER;
            item.date = [NSDate dateWithTimeIntervalSince1970:file->modificationdate];
            uint64_t size = item.directory ? 0 : file->filesize;
            LIBMTP_destroy_file_t(file);
            [items addObject:item];
            if (item.directory) {
                ok = [self list:store parent:handle path:[path arrayByAddingObject:item.name] into:items];
            } else {
                item.size = size;
                item.read = ^NSData *(uint64_t offset, NSUInteger length) {
                    __block NSData *data;
                    dispatch_sync(transport(), ^{
                        data = [self read:handle size:size offset:offset length:length];
                    });
                    return data;
                };
            }
        }
    }
    free(ids);
    return ok && !self.closed;
}

- (void)open:(void (^)(NSArray<Photo *> *, NSUInteger, NSString *))completion {
    dispatch_async(transport(), ^{
        if (self.closed)
            return;
        self->_session = LIBMTP_Open_Raw_Device_Uncached(&self->_raw);
        LIBMTP_mtpdevice_t *session = self->_session;
        NSMutableArray *items = [NSMutableArray array];
        BOOL ok = session && session->storage;
        self->_seen = [NSMutableSet set];
        self->_partial = ok && LIBMTP_Check_Capability(session, LIBMTP_DEVICECAP_GetPartialObject);
        NSMutableSet *names = [NSMutableSet setWithObjects:@".METADATA_NEVER_INDEX", @"METADA~1", nil];
        NSUInteger stores = 0;
        for (LIBMTP_devicestorage_t *s = ok ? session->storage : NULL; ok && s; s = s->next) {
            if (++stores > 128) {
                ok = NO;
                break;
            }
            NSArray *path = @[];
            if (session->storage->next) {
                Photo *folder = [Photo new];
                folder.name = uniqueName(s->StorageDescription, names, s->id);
                folder.directory = YES;
                folder.parents = @[];
                [items addObject:folder];
                path = @[folder.name];
            }
            ok = [self list:s->id parent:LIBMTP_FILES_AND_FOLDERS_ROOT path:path into:items];
        }
        self->_seen = nil;
        NSString *problem = !session ? @"Close other USB transfer apps and scan again" :
            !ok || !items.count ? @"Unlock the device, choose File Transfer and scan again" : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self.closed)
                completion(items, self->_skipped, problem);
        });
    });
}

- (void)close {
    self.closed = YES;
    dispatch_async(transport(), ^{
        if (self->_temporary)
            fclose(self->_temporary);
        self->_temporary = NULL;
        if (self->_session)
            LIBMTP_Release_Device(self->_session);
        self->_session = NULL;
    });
}
@end
