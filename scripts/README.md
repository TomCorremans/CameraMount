# Build and package Camera Mount

Run these commands from the repository root on macOS.

| Command | Result |
| --- | --- |
| `./scripts/build.sh` | Creates `Camera Mount.app` for Intel and Apple silicon and checks its local signature. |
| `./scripts/test.sh` | Runs the [offline tests](../tests/). |
| `./scripts/test.sh --mount` | Also mounts and ejects a temporary test disk. |
| `./scripts/package.sh` | Builds the app, verifies the installer and writes the DMG and SHA-256 checksum under `build/`. |

To check the finished installer against the generated checksum, run `(cd build && shasum -a 256 -c CameraMount.dmg.sha256)`. A matching image prints `CameraMount.dmg: OK`.

For packaging, install [the release tools](../.github/CONTRIBUTING.md#package-a-macos-release) first. The [packaging folder](packaging/) contains the app icon generator, installer artwork and Finder layout.

## USB libraries

[mtp.sh](mtp.sh) checks SHA-256 digests before building universal libmtp and libusb libraries. The first run needs internet access. Later runs use the archives under `build/mtp`. The app includes the libraries, licenses, build script and original source archives. Use `./scripts/test.sh --mtp` to test the adapter without attaching a disk.
