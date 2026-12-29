# Camera Mount

Mount a USB camera as a read-only disk in macOS. Browse the DCIM folder in Finder or choose it as the source in a photo importer. Camera Mount reads the bytes an app requests, so you can start browsing without copying an entire card.

Camera Mount is a menu bar app. It never writes to the camera, launches an importer or starts an import. Your photo software decides whether to open its import window.

## Install on macOS

**[Download Camera Mount for Mac (.dmg)](https://github.com/TomCorremans/CameraMount/releases/latest/download/CameraMount.dmg)** · macOS 14 or later · Apple silicon and Intel · [All releases](https://github.com/TomCorremans/CameraMount/releases)

> [!WARNING]
> This community build is ad hoc signed. It has no Apple Developer ID signature or Apple notarization. macOS may block it on first launch. Only proceed if you trust the source.

1. Open **CameraMount.dmg** and drag **Camera Mount** to **Applications**.
2. Eject **Install Camera Mount**. If the older M11 Mount is running, eject its camera disk and quit M11 Mount.
3. Open **Camera Mount** from Applications. Look for the camera icon in the menu bar.

If macOS says it cannot verify the developer, review [Apple’s guidance](https://support.apple.com/en-us/102445). After trying to open the app, you can choose **System Settings → Privacy & Security → Open Anyway** for Camera Mount if you trust this download. Stop if macOS reports malware or a damaged app. You can also [build from source](#build-from-source).

## Compatibility

| Device | Support |
| --- | --- |
| Leica M11-P in PTP mode | Enabled by default. The original M11 Mount build was tested with physical hardware and Capture One. |
| Other USB cameras listed by macOS Image Capture | Experimental. Choose the model from the Auto-Mount menu. The camera must expose a file list and support reading file ranges. |
| Android file transfer, music players and other general MTP storage | Unsupported. The app has no general MTP filesystem backend. |
| Card readers and USB mass storage | Ignored. Finder already mounts these. |

The public build supports one camera at a time. The disk presents a snapshot of files that [ImageCaptureCore](https://developer.apple.com/documentation/imagecapturecore) makes available, grouped under DCIM. It does not expose a device's full filesystem. An MTP label in System Information alone does not establish compatibility.

## Use Camera Mount

1. Connect the powered-on camera by USB. Choose PTP or photo transfer mode if available. Allow removable volume access if macOS asks.
2. Click the camera icon in the menu bar. Under **Auto-Mount**, select a connected model to enable it. This mounts it immediately when no other camera is active and remembers its USB vendor and product IDs for future connections. Devices without usable IDs offer a one-time mount.
3. Choose **Show in Finder** or select the disk in your importer. If the camera saves redundant copies, check the separate DCIM folders before importing.
4. Finish copying and choose **Eject Camera** or eject in Finder before disconnecting. To refresh after taking more pictures, eject and use **Scan for Camera**.

Unchecking a model disables future automatic mounts. It leaves an active disk available until ejection. To start at login, move the app to Applications and select **Open at Login**. To uninstall, disable that setting, quit and move the app to Trash.

## Check for updates

Click the camera icon in the menu bar and choose **Check for Updates…** to compare your version with the latest stable release on GitHub. If a newer installer is available, choose **Download Update** to open the DMG link in your browser. **Release Notes** opens the version’s GitHub page.

Updates are manual. Finish any transfers, eject the camera disk and quit Camera Mount before dragging the new app into Applications. Versions older than 1.2.0 need [one manual download](https://github.com/TomCorremans/CameraMount/releases/latest/download/CameraMount.dmg) to get the update checker.

## Limits and troubleshooting

- Image Capture sometimes signals completion before files arrive. Camera Mount waits for late batches and retries an empty catalog up to three times. If access remains empty, check the camera and use **Scan for Camera**.
- A filled camera icon means the volume is mounted. If no model is listed, check Apple's Image Capture app, the cable, permissions and USB mode. Quit other software that needs exclusive camera access and rescan.
- Keep the camera awake during reads. An interrupted read can leave an incomplete copy on the destination. Verify imported files before clearing a card.
- FAT32 limits each file to less than 4 GiB. Oversized, empty and unnamed entries are skipped. The menu reports skipped entries. Unsupported filenames or very large catalogs can prevent mounting. Reported capacity represents a virtual disk.
- Folder names can be remapped to avoid collisions. If both internal and card storage expose the same files, both copies can appear.
- After an unexpected app exit, a stale image may need to be ejected in Finder.

## How it works

The camera adapter obtains a media catalog from ImageCaptureCore. The volume builder generates FAT32 metadata in memory, with file clusters mapped to camera reads. Apple's disk image tool reads the virtual image over a random per-mount HTTP URL bound to IPv4 loopback. A memory cache reduces repeated USB reads. Finder, importers and macOS may also cache data or request previews.

Camera mounting works offline. There is no telemetry. Only choosing **Check for Updates…** sends a release request to GitHub. GitHub receives normal connection information such as your IP address. The request does not include your app version, device identifiers, filenames or photos.

The random URL is accessible to local processes that know it. Treat it as private, especially on a shared Mac. Avoid posting disk image diagnostics, which may contain the URL. The virtual volume has the same local visibility considerations as other mounted disks.

## Build from source

Use macOS 14 or newer with the Apple command line developer tools. To install the tools, run `xcode-select --install`. From the project folder run the following commands.

```sh
./scripts/test.sh
./scripts/build.sh
open "Camera Mount.app"
```

The build produces a locally signed app for Apple silicon and Intel Macs. No third-party drivers or package manager are required. If you have the original M11 Mount running, eject the camera and quit that app before trying Camera Mount.

## Development

Run `./scripts/test.sh` for generated-data tests covering model preferences, disk labels, large offsets, name validation, file boundaries, delayed catalog updates, automatic rescan, disconnection and update checks. Run `./scripts/test.sh --mount` on a Mac to also attach a temporary CAMTEST volume, check read-only status, compare a generated file and eject it. No camera is required. See [Contributing](.github/CONTRIBUTING.md) to report hardware results.

## License

[MIT](LICENSE). Independent project, unaffiliated with camera manufacturers and photo software vendors.
