#import "Server.h"
#include <arpa/inet.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <unistd.h>

static BOOL sendAll(int fd, const void *bytes, NSUInteger len) {
    const char *p = bytes;
    while (len) {
        ssize_t n = send(fd, p, len, 0);
        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0)
            return NO;
        p += n;
        len -= n;
    }
    return YES;
}
static BOOL reply(int fd, NSString *header) {
    const char *s = header.UTF8String;
    return sendAll(fd, s, strlen(s));
}
static BOOL number(NSString *s, uint64_t *out) {
    if (!s.length || s.length > 15 ||
        [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"]
                                       .invertedSet]
                .location != NSNotFound)
        return NO;
    *out = s.longLongValue;
    return YES;
}
@implementation Server {
    dispatch_source_t _listener;
    dispatch_queue_t _reader;
    NSString *_path, *_date;
    NSMutableSet<NSNumber *> *_clients;
}
- (instancetype)initWithVolume:(Volume *)volume {
    if (!(self = [super init]) || !volume)
        return nil;
    _volume = volume;
    _clients = [NSMutableSet set];
    _reader = dispatch_queue_create("CameraMount.reader", DISPATCH_QUEUE_SERIAL);
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0)
        return nil;
    fcntl(fd, F_SETFD, FD_CLOEXEC);
    fcntl(fd, F_SETFL, O_NONBLOCK);
    struct sockaddr_in addr = {
        .sin_len = sizeof(addr), .sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    socklen_t len = sizeof(addr);
    if (bind(fd, (struct sockaddr *)&addr, len) != 0 ||
        getsockname(fd, (struct sockaddr *)&addr, &len) != 0 || listen(fd, 8) != 0) {
        close(fd);
        return nil;
    }
    _path = [NSString stringWithFormat:@"/%@.img", NSUUID.UUID.UUIDString];
    _url = [NSString stringWithFormat:@"http://127.0.0.1:%d%@", ntohs(addr.sin_port), _path];
    NSDateFormatter *fmt = [NSDateFormatter new];
    fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    fmt.dateFormat = @"EEE, dd MMM yyyy HH:mm:ss 'GMT'";
    _date = [fmt stringFromDate:NSDate.date];
    __weak Server *weakSelf = self;
    _listener = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, fd, 0,
                                       dispatch_queue_create("CameraMount.accept", DISPATCH_QUEUE_SERIAL));
    dispatch_source_set_cancel_handler(_listener, ^{
        close(fd);
    });
    dispatch_source_set_event_handler(_listener, ^{
        [weakSelf acceptOne:fd];
    });
    dispatch_resume(_listener);
    return self;
}
- (void)acceptOne:(int)fd {
    int client = accept(fd, NULL, NULL);
    if (client < 0)
        return;
    fcntl(client, F_SETFL, 0);
    fcntl(client, F_SETFD, FD_CLOEXEC);
    int yes = 1;
    setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));
    struct timeval t = {.tv_sec = 45};
    setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &t, sizeof(t));
    setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &t, sizeof(t));
    @synchronized(_clients) {
        if (_clients.count >= 12 || self.volume.offline) {
            close(client);
            return;
        }
        [_clients addObject:@(client)];
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [self serve:client];
        @synchronized(self->_clients) {
            [self->_clients removeObject:@(client)];
            close(client);
        }
    });
}
- (void)stop {
    self.volume.offline = YES;
    if (_listener)
        dispatch_source_cancel(_listener);
    @synchronized(_clients) {
        for (NSNumber *fd in _clients)
            shutdown(fd.intValue, SHUT_RDWR);
    }
}
- (void)dealloc {
    if (_listener)
        dispatch_source_cancel(_listener);
}
- (void)serve:(int)fd {
    char buf[16385];
    size_t used = 0;
    while (!self.volume.offline)
        @autoreleasepool {
            char *end = NULL;
            while (used < sizeof(buf) - 1) {
                buf[used] = 0;
                end = strstr(buf, "\r\n\r\n");
                if (end)
                    break;
                ssize_t n = recv(fd, buf + used, sizeof(buf) - 1 - used, 0);
                if (n <= 0)
                    return;
                used += n;
            }
            if (!end)
                return;
            size_t headerLength = end - buf + 4;
            NSString *header = [[NSString alloc] initWithBytes:buf
                                                        length:headerLength
                                                      encoding:NSISOLatin1StringEncoding];
            memmove(buf, buf + headerLength, used - headerLength);
            used -= headerLength;
            NSArray<NSString *> *lines = [header componentsSeparatedByString:@"\r\n"];
            NSArray<NSString *> *request = [lines.firstObject componentsSeparatedByString:@" "];
            BOOL head = [request.firstObject isEqual:@"HEAD"];
            if (request.count != 3 || ![request[1] isEqual:_path] ||
                !(head || [request.firstObject isEqual:@"GET"])) {
                reply(fd, @"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                return;
            }
            NSString *range = nil;
            BOOL closeAfter = NO;
            for (NSString *line in lines) {
                NSString *l = line.lowercaseString;
                if ([l hasPrefix:@"range:"])
                    range = [[l substringFromIndex:6]
                        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                if ([l hasPrefix:@"connection:"] && [l containsString:@"close"])
                    closeAfter = YES;
            }
            uint64_t length = _volume.length, a = 0, b = length - 1;
            if (range) {
                BOOL valid = [range hasPrefix:@"bytes="];
                NSArray<NSString *> *parts =
                    valid ? [[range substringFromIndex:6] componentsSeparatedByString:@"-"] : nil;
                valid = parts.count == 2;
                if (valid && parts[0].length) {
                    valid = number(parts[0], &a) && (!parts[1].length || number(parts[1], &b));
                    b = MIN(b, length - 1);
                } else if (valid) {
                    uint64_t suffix = 0;
                    valid = number(parts[1], &suffix);
                    a = length - MIN(length, suffix);
                }
                if (!valid || a > b) {
                    reply(fd,
                          [NSString
                              stringWithFormat:@"HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes "
                                               @"*/%llu\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                                               length]);
                    return;
                }
            }
            NSString *status =
                range ? [NSString
                            stringWithFormat:@"206 Partial Content\r\nContent-Range: bytes %llu-%llu/%llu", a,
                                             b, length]
                      : @"200 OK";
            if (!reply(fd, [NSString stringWithFormat:@"HTTP/1.1 %@\r\nContent-Length: %llu\r\nContent-Type: "
                                                      @"application/octet-stream\r\nAccept-Ranges: "
                                                      @"bytes\r\nLast-Modified: %@\r\nConnection: %@\r\n\r\n",
                                                      status, b - a + 1, _date,
                                                      closeAfter ? @"close" : @"keep-alive"]))
                return;
            while (!head && a <= b)
                @autoreleasepool {
                    NSUInteger n = MIN(b - a + 1, 1024 * 1024);
                    __block NSData *data = nil;
                    dispatch_sync(_reader, ^{
                        data = [self.volume dataAt:a length:n];
                    });
                    if (data.length != n || !sendAll(fd, data.bytes, n))
                        return;
                    a += n;
                }
            if (closeAfter)
                return;
        }
}
@end
