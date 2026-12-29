# How a USB camera becomes a Finder volume

1. [Camera.m](Camera.m) discovers cameras through ImageCaptureCore. [Model.m](Model.m) checks whether the user enabled automatic mounting for that USB model.
2. When the file list arrives, [Disk.m](Disk.m) assigns each file a folder, a name and a function that reads bytes from the camera. An empty catalog triggers a retry before mounting.
3. [Volume.m](Volume.m) builds the FAT32 directory and allocation tables in memory. A read inside a photo maps to an offset in the original camera file.
4. [Server.m](Server.m) serves byte ranges over a temporary loopback URL. [Disk.m](Disk.m) asks macOS to mount that image read-only and checks its identity before ejecting it.

## Ejecting and reconnecting

[Main.m](Main.m) keeps the disk mounted if macOS reports that it’s still in use. After a successful eject, reconnecting or choosing **Scan for Camera** starts a fresh scan. This lets users leave the USB cable attached without immediately remounting the disk.

## Updates

[Updates.m](Updates.m) handles manual release checks independently of camera access.

## MTP storage

[MTP.m](MTP.m) detects supported USB models and imaging interfaces that identify themselves as MTP. Only enabled models start a libmtp session. The adapter passes folder components and file readers to [Volume.m](Volume.m). A separate queue serializes device access. Ejection closes the session and any temporary file used for players without partial reads.
