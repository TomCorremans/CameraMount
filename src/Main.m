#import "Disk.h"
#import "Model.h"
#import "MTP.h"
#import "Updates.h"
#import <ServiceManagement/ServiceManagement.h>
#include <sys/mount.h>

static dispatch_queue_t background(void) {
    return dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
}
static BOOL mounted(Disk *disk) {
    struct statfs *entries = NULL;
    int count = getmntinfo_r_np(&entries, MNT_NOWAIT);
    BOOL found = count <= 0;
    for (int i = 0; i < count && !found; i++)
        found = strcmp(entries[i].f_mntfromname, disk.node.fileSystemRepresentation) == 0 &&
                strcmp(entries[i].f_mntonname, disk.mountPoint.fileSystemRepresentation) == 0;
    free(entries);
    return found;
}

@interface MountApp : NSObject <NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate>
@property NSAlert *updateAlert;
@property CMRelease *latestRelease;
@property NSButton *downloadButton;
@property NSStatusItem *item;
@property NSMenuItem *stateLine, *detailLine, *eject, *retry, *login, *reveal;
@property Camera *camera;
@property MTPDevice *mtp;
@property NSArray<MTPDevice *> *players;
@property BOOL scanningUSB, rescanUSB;
@property NSMenu *models;
@property NSUInteger skipped;
@property Disk *disk;
@property NSArray<Photo *> *pending;
@property BOOL busy, quitting, disconnected;
@end

@implementation MountApp
- (NSMenuItem *)add:(NSString *)title action:(SEL)action {
    NSMenuItem *i = [self.item.menu addItemWithTitle:title action:action keyEquivalent:@""];
    i.target = self;
    i.enabled = action != NULL;
    return i;
}
- (void)show:(NSString *)status detail:(NSString *)detail {
    self.stateLine.title = status;
    self.detailLine.title = detail ?: @"";
    self.detailLine.hidden = !detail.length;
    self.item.button.toolTip = [@"Camera Mount · " stringByAppendingString:status];
    NSString *symbol = self.disk ? @"camera.fill" : @"camera";
    self.item.button.image = [NSImage imageWithSystemSymbolName:symbol
                                       accessibilityDescription:@"Camera Mount"];
    self.item.button.image.template = YES;
    self.eject.enabled = self.disk && !self.busy;
    self.reveal.enabled = self.eject.enabled && !self.disconnected;
    self.retry.enabled = !self.disk && !self.busy;
}
- (void)toggleModel:(NSMenuItem *)item {
    ICCameraDevice *device = item.representedObject;
    if (![self.camera.candidates containsObject:device])
        return;
    NSString *key = modelKey(device.usbVendorID, device.usbProductID);
    BOOL enable = item.state != NSControlStateValueOn;
    if (key)
        [NSUserDefaults.standardUserDefaults setBool:enable forKey:key];
    if (enable && !self.busy && !self.disk)
        [self.camera connect:device];
}
- (void)releaseMTP {
    if (!self.mtp)
        return;
    [self.mtp close];
    self.mtp = nil;
    if (!self.quitting)
        [self.camera start];
}
- (void)connectMTP:(MTPDevice *)device {
    if (self.busy || self.disk || self.mtp || self.camera.device || self.quitting)
        return;
    [self.camera stop];
    self.mtp = [device newSession];
    self.disconnected = NO;
    [self show:@"Reading MTP folders…" detail:@"Keep the device unlocked"];
    MTPDevice *session = self.mtp;
    [session open:^(NSArray<Photo *> *files, NSUInteger skipped, NSString *problem) {
        if (self.mtp != session)
            return;
        if (problem) {
            [self releaseMTP];
            [self show:@"Couldn’t open MTP storage" detail:problem];
            return;
        }
        self.skipped = skipped;
        self.pending = files;
        [self mountPending];
    }];
}
- (void)toggleMTP:(NSMenuItem *)item {
    MTPDevice *device = item.representedObject;
    BOOL enable = item.state != NSControlStateValueOn;
    [NSUserDefaults.standardUserDefaults setBool:enable forKey:device.key];
    if (enable) {
        for (MTPDevice *current in self.players) {
            if ([current.connection isEqual:device.connection]) {
                [self connectMTP:current];
                break;
            }
        }
    }
}
- (void)pollUSB:(BOOL)rescan {
    self.rescanUSB |= rescan;
    if (self.scanningUSB || self.quitting)
        return;
    self.scanningUSB = YES;
    [MTPDevice scan:^(NSArray<MTPDevice *> *devices) {
        self.scanningUSB = NO;
        if (!devices || self.quitting)
            return;
        BOOL requested = self.rescanUSB;
        self.rescanUSB = NO;
        NSArray *old = [self.players valueForKey:@"connection"];
        self.players = devices;
        if (self.mtp) {
            if (![[devices valueForKey:@"connection"] containsObject:self.mtp.connection]) {
                self.pending = nil;
                self.disconnected = YES;
                self.disk.server.volume.offline = YES;
                if (self.disk)
                    [self ejectDisk:nil];
                else if (!self.busy) {
                    [self releaseMTP];
                    [self waiting];
                }
            }
            return;
        }
        if (self.busy || self.disk || self.camera.device)
            return;
        for (MTPDevice *device in devices) {
            if (!requested && [old containsObject:device.connection])
                continue;
            if ([NSUserDefaults.standardUserDefaults boolForKey:device.key]) {
                [self connectMTP:device];
                return;
            }
            [self show:@"MTP device detected" detail:@"Select it in Auto-Mount"];
        }
        if (!devices.count && old.count)
            [self waiting];
    }];
}
- (void)menuWillOpen:(NSMenu *)menu {
    [self.models removeAllItems];
    for (ICCameraDevice *d in self.camera.candidates) {
        NSString *key = modelKey(d.usbVendorID, d.usbProductID);
        NSString *name = d.name.length ? d.name : @"USB camera";
        NSString *title = key ? name : [name stringByAppendingString:@" (mount once)"];
        NSMenuItem *item = [self.models addItemWithTitle:title
                                                  action:@selector(toggleModel:)
                                           keyEquivalent:@""];
        item.target = self;
        item.representedObject = d;
        item.state = automaticModel(d.usbVendorID, d.usbProductID, NSUserDefaults.standardUserDefaults)
                         ? NSControlStateValueOn
                         : NSControlStateValueOff;
        item.enabled = key != nil || (!self.busy && !self.disk);
    }
    for (MTPDevice *device in self.players) {
        NSString *title = [@"MTP · " stringByAppendingString:device.name];
        NSMenuItem *item = [self.models addItemWithTitle:title action:@selector(toggleMTP:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = device;
        item.state = [NSUserDefaults.standardUserDefaults boolForKey:device.key] ?
            NSControlStateValueOn : NSControlStateValueOff;
    }
    if (!self.models.numberOfItems)
        [self.models addItemWithTitle:@"No cameras or MTP devices detected" action:NULL keyEquivalent:@""].enabled = NO;

    SMAppServiceStatus status = SMAppService.mainAppService.status;
    self.login.state = status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    self.login.title =
        status == SMAppServiceStatusRequiresApproval ? @"Approve in Login Items…" : @"Open at Login";
}
- (void)toggleLogin:(id)sender {
    SMAppService *service = SMAppService.mainAppService;
    if (service.status == SMAppServiceStatusRequiresApproval) {
        [SMAppService openSystemSettingsLoginItems];
        return;
    }
    NSError *error = nil;
    if (service.status == SMAppServiceStatusEnabled)
        [service unregisterAndReturnError:&error];
    else
        [service registerAndReturnError:&error];
    if (error) {
        [NSApp activate];
        [[NSAlert alertWithError:error] runModal];
    } else if (service.status == SMAppServiceStatusRequiresApproval)
        [SMAppService openSystemSettingsLoginItems];
}
- (void)openUpdateLink:(NSButton *)button {
    NSURL *url =
        button == self.downloadButton ? self.latestRelease.installerURL : self.latestRelease.notesURL;
    if (!url)
        url = [NSURL URLWithString:@"https://github.com/TomCorremans/CameraMount/releases"];
    [NSWorkspace.sharedWorkspace openURL:url];
    [self.updateAlert.window close];
}
- (void)dismissUpdate:(id)sender {
    [self.updateAlert.window close];
}
- (void)windowWillClose:(NSNotification *)notification {
    if (notification.object == self.updateAlert.window) {
        self.updateAlert = nil;
        self.latestRelease = nil;
        self.downloadButton = nil;
    }
}
- (void)checkUpdates:(NSMenuItem *)sender {
    if (self.updateAlert) {
        [NSApp activate];
        [self.updateAlert.window makeKeyAndOrderFront:nil];
        return;
    }
    if (!sender.enabled)
        return;
    NSString *title = sender.title;
    sender.enabled = NO;
    sender.title = @"Checking for Updates…";
    CMCheckForUpdates(^(CMRelease *release, NSString *problem) {
        sender.enabled = YES;
        sender.title = title;
        if (self.quitting)
            return;
        NSString *current = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
        NSAlert *alert = [NSAlert new];
        self.updateAlert = alert;
        self.latestRelease = release;
        alert.icon = NSApp.applicationIconImage;
        if (problem) {
            alert.messageText = @"Couldn’t check for updates";
            alert.informativeText =
                [NSString stringWithFormat:@"Camera Mount %@ is installed.\n\n%@", current, problem];
        } else if ([release isNewerThan:current]) {
            alert.messageText = [NSString stringWithFormat:@"Camera Mount %@ is available", release.version];
            alert.informativeText =
                [NSString stringWithFormat:@"You’re running %@. Finish any transfers, eject the disk and "
                                           @"quit Camera Mount before replacing the app in Applications.",
                                           current];
            if (release.installerURL)
                self.downloadButton = [alert addButtonWithTitle:@"Download Update"];
        } else {
            alert.messageText = @"You’re up to date";
            alert.informativeText = [NSString stringWithFormat:@"Camera Mount %@ is installed.", current];
        }
        NSButton *close = [alert addButtonWithTitle:self.downloadButton ? @"Later" : @"OK"];
        [alert addButtonWithTitle:problem ? @"View Releases" : @"Release Notes"];
        // Keep the main run loop available for USB reads while this window is visible.
        // Presenting the window directly skips AppKit’s usual modal layout pass.
        [alert layout];
        NSWindow *window = alert.window;
        window.delegate = self;
        for (NSButton *button in alert.buttons) {
            button.target = self;
            button.action = button == close ? @selector(dismissUpdate:) : @selector(openUpdateLink:);
        }
        if (self.downloadButton)
            close.keyEquivalent = @"\e";
        [NSApp activate];
        [window center];
        [window makeKeyAndOrderFront:nil];
    });
}
- (void)showGuide:(id)sender {
    NSAlert *guide = [NSAlert new];
    guide.messageText = @"Camera Mount lives in your menu bar";
    guide.informativeText =
        @"Connect a powered-on USB camera in PTP mode. Allow removable volume access if asked.\n\n"
        @"The Leica M11-P mounts automatically. For Android, unlock the phone and select File Transfer. "
        @"In Auto-Mount, choose the MTP entry for your device. For other cameras, select your model.\n\n"
        @"A filled icon means your read-only disk is ready. Choose Show in Finder to see your files. Eject "
        @"before unplugging.";
    guide.icon = NSApp.applicationIconImage;
    [guide addButtonWithTitle:@"Got It"];
    [NSApp activate];
    [guide runModal];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    self.item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Camera Mount"];
    menu.autoenablesItems = NO;
    menu.delegate = self;
    self.item.menu = menu;
    NSMenuItem *name = [self add:@"Camera Mount" action:NULL];
    name.attributedTitle =
        [[NSAttributedString alloc] initWithString:@"Camera Mount"
                                        attributes:@{NSFontAttributeName : [NSFont boldSystemFontOfSize:14]}];
    self.stateLine = [self add:@"Waiting for a USB device" action:NULL];
    self.detailLine = [self add:@"" action:NULL];
    [menu addItem:NSMenuItem.separatorItem];
    self.reveal = [self add:@"Show in Finder" action:@selector(revealDisk:)];
    self.eject = [self add:@"Eject Camera" action:@selector(ejectDisk:)];
    self.retry = [self add:@"Scan for Devices" action:@selector(scan:)];
    [menu addItem:NSMenuItem.separatorItem];
    self.models = [[NSMenu alloc] initWithTitle:@"Auto-Mount"];
    self.models.autoenablesItems = NO;
    NSMenuItem *models = [self add:@"Auto-Mount" action:NULL];
    models.submenu = self.models;
    models.enabled = YES;
    self.login = [self add:@"Open at Login" action:@selector(toggleLogin:)];
    [menu addItem:NSMenuItem.separatorItem];
    [self add:@"Check for Updates…" action:@selector(checkUpdates:)];
    [self add:@"Getting Started…" action:@selector(showGuide:)];
    [self add:@"Quit Camera Mount" action:@selector(quit:)].keyEquivalent = @"q";
    self.camera = [Camera new];
    __weak MountApp *weakSelf = self;
    self.camera.status = ^(NSString *s) {
        MountApp *app = weakSelf;
        if (!app.busy && !app.disk)
            [app show:s detail:nil];
    };
    self.camera.ready = ^(NSArray<ICCameraFile *> *files) {
        MountApp *app = weakSelf;
        if (app.quitting || (app.disk && !app.disconnected))
            return;
        app.pending = cameraPhotos(files);
        app.skipped = files.count - app.pending.count;
        [app mountPending];
    };
    self.camera.gone = ^{
        MountApp *app = weakSelf;
        app.pending = nil;
        app.disconnected = YES;
        if (app.disk) {
            app.disk.server.volume.offline = YES;
            [app ejectDisk:nil];
        } else if (!app.busy)
            [app waiting];
    };
    [self waiting];
    NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
    if (![settings boolForKey:@"DidShowGuide"]) {
        [self showGuide:nil];
        [settings setBool:YES forKey:@"DidShowGuide"];
    }
    [self.camera start];
    [self pollUSB:YES];
    [NSTimer
        scheduledTimerWithTimeInterval:3
                               repeats:YES
                                 block:^(NSTimer *timer) {
                                     MountApp *app = weakSelf;
                                     [app pollUSB:NO];
                                     if (app.disk && !app.busy && (!mounted(app.disk) || app.disconnected))
                                         [app ejectDisk:nil];
                                 }]
        .tolerance = 0.6;
}
- (void)waiting {
    [self show:@"Waiting for a USB device" detail:@"Use PTP for cameras or MTP for file transfer"];
}
- (void)scan:(id)sender {
    if (self.busy || self.disk)
        return;
    [self releaseMTP];
    [self.camera stop];
    [self waiting];
    [self.camera start];
    [self pollUSB:YES];
}
- (void)mountPending {
    if (self.busy || self.disk || !self.pending || self.quitting)
        return;
    NSArray *files = self.pending;
    self.pending = nil;
    if (!files.count) {
        [self show:@"No readable camera files" detail:@"Check access, file sizes and USB mode"];
        [self.camera.device requestCloseSession];
        return;
    }
    NSUInteger skipped = self.skipped;
    NSString *label = diskLabel(self.mtp.name ?: self.camera.device.name);
    self.busy = YES;
    self.disconnected = NO;
    self.eject.title = self.mtp ? @"Eject Device" : @"Eject Camera";
    [self show:@"Mounting disk…" detail:nil];
    dispatch_async(background(), ^{
        Disk *d = [Disk new];
        Volume *volume = [[Volume alloc] initWithFiles:files label:label];
        d.server = [[Server alloc] initWithVolume:volume];
        BOOL ok = d.server && [d attach];
        if (!ok) {
            [d detach];
            [d.server stop];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            if (ok) {
                self.disk = d;
                if (self.disconnected || self.quitting) {
                    [self ejectDisk:nil];
                    return;
                }
                NSString *summary = [NSString stringWithFormat:@"%lu files · Read-only", volume.count];
                if (skipped)
                    summary = [summary stringByAppendingFormat:@" · %lu skipped", skipped];
                [self show:[label stringByAppendingString:@" is mounted"] detail:summary];
            } else {
                [self releaseMTP];
                if (self.quitting) {
                    [self finishQuit:YES];
                    return;
                }
                if (self.disconnected)
                    [self waiting];
                else
                    [self show:@"Mount failed"
                        detail:d.problem
                                   ?: (volume ? @"Local disk service unavailable"
                                              : @"Unsupported folder, file or volume size")];
                [self mountPending];
            }
        });
    });
}
- (void)revealDisk:(id)sender {
    if (self.disk.mountPoint)
        [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:self.disk.mountPoint isDirectory:YES]];
}
- (void)ejectDisk:(id)sender {
    if (self.busy || !self.disk)
        return;
    self.busy = YES;
    Disk *d = self.disk;
    [self show:@"Ejecting disk…" detail:nil];
    dispatch_async(background(), ^{
        BOOL ok = [d detach];
        if (ok)
            [d.server stop];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            if (!ok) {
                [self show:@"Volume still in use" detail:@"Finish copying, then eject again"];
                if (self.quitting)
                    [self finishQuit:NO];
                return;
            }
            self.disk = nil;
            [self releaseMTP];
            if (self.quitting) {
                [self finishQuit:YES];
                return;
            }
            if (!self.disconnected) {
                [self.camera.device requestCloseSession];
                [self show:@"Disk ejected" detail:@"Reconnect or scan to mount again"];
            } else
                [self waiting];
            [self mountPending];
        });
    });
}
- (void)quit:(id)sender {
    [NSApp terminate:nil];
}
- (void)finishQuit:(BOOL)ok {
    self.quitting = NO;
    if (ok)
        [self.camera stop];
    [NSApp replyToApplicationShouldTerminate:ok];
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    if (!self.disk && !self.busy) {
        [self.mtp close];
        [self.camera stop];
        return NSTerminateNow;
    }
    self.quitting = YES;
    [self ejectDisk:nil];
    return NSTerminateLater;
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        if ([NSRunningApplication
                runningApplicationsWithBundleIdentifier:NSBundle.mainBundle.bundleIdentifier]
                .count > 1)
            return 0;
        MountApp *delegate = [MountApp new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
