# MacGPU-Z

A small native utility that shows what macOS knows about the AMD or NVIDIA graphics card in an Intel Mac: identity, PCIe link, driver, Metal support, load, temperature, clocks, power and fan speed.

- macOS 26 Tahoe, Intel (x86_64). Swift and SwiftUI, with no third-party dependencies, background services or network access. **Lookup** opens a web page in your browser, and only when you press it.
- Every value shows where it came from. Values read from this Mac use the normal text colour, published specifications for that exact model are blue, and a dash means the value is not available.

| Graphics Card (sample data) | Sensors (sample data) |
|---|---|
| ![Graphics Card tab showing a sample RTX A2000](docs/images/sample-nvidia-graphics.jpg) | ![Sensors tab showing a sample Radeon](docs/images/sample-amd-sensors.jpg) |

## Test status of v0.1.0

- Checked on a GitHub runner with macOS 26.7.3 (25G342) on Intel: unit tests, app launch, all four tabs, dark mode, reports, and live PCI, Metal and driver reads from the runner's virtual GPU.
- **Not yet checked on a real AMD or NVIDIA card.** GitHub's Macs have none. Parsing for those cards is tested against sample data only.

## What to expect from your card

| Card | Details | Load, clocks, temperature, power, fan |
|---|---|---|
| AMD with a macOS driver (for example Radeon RX 5000 and RX 6000 cards that macOS supports, and Apple's Radeon Pro) | Yes | Whatever the driver publishes |
| NVIDIA Pascal or Turing without a driver | Yes | Temperature only, with the optional extension |
| NVIDIA Ampere or newer without a driver | Yes | None yet |

macOS 26 includes no NVIDIA driver. Without one, an NVIDIA card has no Metal, OpenCL or video acceleration, and nothing on the system measures its load. If a third-party driver publishes the standard statistics, MacGPU-Z reads them.

## Build

```sh
swift test
./scripts/build_app.sh        # dist/MacGPU-Z.app
```

The app is ad-hoc signed. If you download a build instead of making it, macOS will ask you to allow it in System Settings > Privacy & Security.

From a terminal, `MacGPU-Z.app/Contents/MacOS/MacGPU-Z --report txt` (or `csv`, `json`) prints a report. Add `--sample amd` or `--sample nvidia` to try the app with made-up, clearly labelled data.

## Optional NVIDIA temperature extension

**This kernel extension has never been run on a real card.** It compiles and links, and its decoding is unit-tested. A fault in a kernel extension can crash the Mac, so install it only on a machine you can recover.

`./scripts/build_kext.sh` builds `dist/MacGPUZProbe.kext`. The script does not install it. Loading an unsigned extension requires lowering the Mac's startup security; read [Apple's guide](https://support.apple.com/guide/security/sec8e454101b) first. The app does not need it for anything except NVIDIA temperature.

## Code

| Path | Purpose |
|---|---|
| `Sources/GPUCore` | Detection, sensors, reference data and reports. No interface code. |
| `Sources/MacGPUZ` | The SwiftUI app |
| `Sources/CHardware` | SMC access and the NVIDIA register decoder |
| `Kext` | The optional extension |

To add a sensor provider, implement `SensorSource` and add it to `SensorSources.all`. To add a card's published figures, add one line to `ReferenceDatabase.boards`. [docs/DATA_SOURCES.md](docs/DATA_SOURCES.md) lists where each value comes from.

Each version has its own branch, such as `v0.1.0`.
