# Camera Mount

Mount a USB camera as a read-only disk in macOS. Browse the DCIM folder in Finder or choose it as the source in a photo importer. Camera Mount reads the bytes an app requests, so you can start browsing without copying an entire card.

Camera Mount is a menu bar app. It never writes to the camera, launches an importer or starts an import. Your photo software decides whether to open its import window.

**[Try the MTP beta](https://github.com/TomCorremans/CameraMount/releases/tag/v2.0.0-beta.1)** to browse files on compatible Android phones and portable music players. The stable 1.2.2 download supports cameras only.

## Install on macOS

**[Download Camera Mount for Mac (.dmg)](https://github.com/TomCorremans/CameraMount/releases/latest/download/CameraMount.dmg)** · macOS 14 or later · Apple silicon and Intel · [All releases](https://github.com/TomCorremans/CameraMount/releases)

1. Open **CameraMount.dmg** and drag **Camera Mount** to **Applications**.
2. Eject **Install Camera Mount**.
3. Open **Camera Mount** from Applications. Look for the camera icon in the menu bar.

> [!NOTE]
> **First launch** — Camera Mount isn’t signed with an Apple Developer ID or notarized by Apple. If macOS says it can’t verify the developer, go to **System Settings → Privacy & Security** and select **Open Anyway** for Camera Mount. [Apple’s guide to macOS alerts](https://support.apple.com/en-us/102445)

## Compatibility

| Device | Support |
| --- | --- |
| Leica M11-P in PTP mode | Enabled by default. Tested with an M11-P and Capture One in the original M11 Mount release. |
| Other USB cameras listed by macOS Image Capture | Experimental. Choose the model from the Auto-Mount menu. The camera must expose a file list and support reading file ranges. |
| Android file transfer, music players and other general MTP storage | Experimental in the [2.0 beta](#browse-an-mtp-device-in-the-beta). Select the MTP entry under Auto-Mount. |
| Card readers and USB mass storage | Ignored. Finder already mounts these. |

Camera Mount supports one device at a time. In camera mode the disk presents a snapshot of files that [ImageCaptureCore](https://developer.apple.com/documentation/imagecapturecore) makes available, grouped under DCIM. It does not expose a device's full filesystem. An MTP label in System Information alone does not establish compatibility.

## Browse an MTP device in the beta

1. Install the [2.0 beta](https://github.com/TomCorremans/CameraMount/releases/tag/v2.0.0-beta.1) using the steps above. Close other USB transfer apps.
2. Connect with a data cable. Unlock Android and choose **File Transfer** in the USB notification. On a player, select **MTP** if there’s a choice.
3. Click the camera icon and choose **Auto-Mount → MTP · your model**. This enables future connections for the same USB model. Leave the device unlocked while its folders load.
4. Choose **Show in Finder** and copy files to your Mac. Finish transfers and choose **Eject Device** before unplugging. Choose **Scan for Devices** to refresh.

You’ll see the folders the device shares. With multiple storage areas, each gets a top-level folder. Camera Mount can’t add, change or delete files on the device. Some players require a whole file to be downloaded before a preview can open. Camera Mount keeps one such temporary file at a time and closes it on eject.

The beta has passed simulated transfers and macOS mount tests. Physical phone and player compatibility is still unverified. If your device is missing, check its USB mode and [report the model and results](.github/CONTRIBUTING.md#mtp-device-reports).

## Use Camera Mount

1. Connect the powered-on camera by USB. Choose PTP or photo transfer mode if available. Allow removable volume access if macOS asks.
2. The **Leica M11-P** mounts automatically by default. For other models, click the camera icon and open **Auto-Mount**. Select your camera if it’s unchecked. A checkmark means automatic mounting is already on.
3. Choose **Show in Finder** or select the disk in your importer. If the camera saves redundant copies, check the separate DCIM folders before importing.
4. Finish copying and choose **Eject Camera** or eject in Finder before disconnecting. To refresh after taking more pictures, eject and use **Scan for Camera** (**Scan for Devices** in the beta).

Camera Mount remembers your choice by USB vendor and product ID. Devices without usable IDs offer a one-time mount. Unchecking a model disables future automatic mounts and leaves the current disk mounted.

To start at login, select **Open at Login**. To uninstall, disable that setting, quit and move the app to Trash.

## Check for updates

Click the camera icon in the menu bar and choose **Check for Updates…** to compare your version with the latest stable release on GitHub. If a newer installer is available, choose **Download Update** to open the DMG link in your browser. **Release Notes** opens the version’s GitHub page.

Updates are manual. Finish any transfers, eject the camera disk and quit Camera Mount before dragging the new app into Applications. If you’re using the original M11 Mount or an earlier version without **Check for Updates…**, quit it before opening the [latest version](https://github.com/TomCorremans/CameraMount/releases/latest).

## Limits and troubleshooting

- **The disk appears empty after reconnecting.** Wake the camera and check whether Image Capture lists the photos. If it does, finish any transfers, eject the disk and rescan from the menu bar. If the problem recurs, [report what happened on both connections](.github/CONTRIBUTING.md#camera-compatibility-report).
- Image Capture sometimes signals completion before files arrive. Camera Mount waits for late batches and retries an empty catalog up to three times.
- A filled camera icon means the volume is mounted. If no model is listed, check Apple's Image Capture app, the cable, permissions and USB mode. Quit other software that needs exclusive camera access and rescan.
- Keep the camera awake during reads. An interrupted read can leave an incomplete copy on the destination. Verify imported files before clearing a card.
- FAT32 limits each file to less than 4 GiB. Larger files are skipped. Camera mode also skips empty and unnamed files. MTP preserves empty files and folders and adjusts incompatible or duplicate names. The menu reports skipped entries. Unsupported filenames or very large catalogs can prevent mounting. The MTP beta supports up to 250,000 object handles, 4,095 folders and 64 folder levels. The capacity shown is for the virtual disk.
- Folder names can be remapped to avoid collisions. If both internal and card storage expose the same files, both copies can appear.
- After an unexpected app exit, a stale image may need to be ejected in Finder.

## How it works

The camera adapter obtains a media catalog from ImageCaptureCore. The volume builder generates FAT32 metadata in memory, with file clusters mapped to camera reads. Apple's disk image tool reads the virtual image over a random per-mount HTTP URL bound to IPv4 loopback. A memory cache reduces repeated USB reads. Finder, importers and macOS may also cache data or request previews.

Camera mounting works offline. There is no telemetry. Only choosing **Check for Updates…** sends a release request to GitHub. GitHub receives normal connection information such as your IP address. The request does not include your app version, device identifiers, filenames or photos.

Other processes on your Mac can read the mounted image if they know its temporary URL. Remove that URL from any disk image diagnostics you share.

## Build from source

Use macOS 14 or newer with the Apple command line developer tools. To install the tools, run `xcode-select --install`. From the project folder run the following commands.

```sh
./scripts/test.sh
./scripts/build.sh
open "Camera Mount.app"
```

The first build downloads and verifies the libmtp and libusb source archives. The build produces an ad hoc signed app for Apple silicon and Intel Macs. No third-party drivers or package manager are required.

## Development

- [How the camera appears in Finder](src/)
- [Build the app and package the installer](scripts/)
- [Run tests without a camera](tests/)
- [Report camera compatibility](.github/CONTRIBUTING.md#camera-compatibility-report)

## License

Camera Mount is [MIT licensed](LICENSE). The beta bundles [libmtp](https://github.com/libmtp/libmtp) and [libusb](https://github.com/libusb/libusb) as separate shared libraries under the GNU LGPL. Their license texts and source archives are included in the app’s `Contents/Resources` folder.

Independent project, unaffiliated with camera manufacturers and photo software vendors.
