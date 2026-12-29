# MacGPU-Z v0.1.0: handover for testing

Written 29 December 2026. This file stands alone. The first half is for the person testing. The second half gives a Claude assistant, or any developer, what it needs to continue.

## What it is

MacGPU-Z is a small native Mac app that shows graphics card details in the way GPU-Z does on Windows: card identity, PCIe link, driver, Metal support, load, temperature, clocks, power and fan speed. It is for **Intel Macs running macOS 26 Tahoe** with an AMD or NVIDIA card. It does not run on earlier macOS versions.

Code: https://github.com/kodekit/mac-gpu-z, branch `v0.1.0`.

## Where it stands

**Tested** on a GitHub test Mac (Intel, macOS 26.7.3): the app opens, all four tabs work, dark mode works, reports are created, and 17 automated tests pass.

**Not tested: any real AMD or NVIDIA card.** That test Mac has only a virtual graphics device. All AMD and NVIDIA screenshots so far use made-up sample data. Your test is the first on real hardware, so wrong or missing values are useful results.

## Get the app

1. Sign in to GitHub. Any free account works. The repository is public, but GitHub requires a sign-in to download builds.
2. Open https://github.com/kodekit/mac-gpu-z/actions/runs/52499098577 and scroll to **Artifacts**.
3. Download **MacGPU-Z**, not MacGPUZProbe. The download is available until 29 March 2027.
4. Unzip it, then unzip the `MacGPU-Z.zip` inside, and open `MacGPU-Z.app`.
5. The app is not notarized by Apple, so macOS will probably block it the first time. Go to **System Settings > Privacy & Security** and choose **Open Anyway**, but only if you trust the person who sent you this.

No GitHub account? Ask the sender for `MacGPU-Z.zip`. To build it yourself with Xcode 26:

```sh
git clone -b v0.1.0 https://github.com/kodekit/mac-gpu-z.git
cd mac-gpu-z
./scripts/build_app.sh     # creates dist/MacGPU-Z.app
```

The app needs no administrator password and installs nothing.

## Test it

On the **Graphics Card** tab, normal text was read from your Mac, blue text is the published specification for your model, and a dash means not available. Point at a value to see its source.

**Any card**

- Is the name right? Do the device ID and memory size match your card?
- If you have two cards, does a menu at the bottom left switch between them?
- Does anything crash, freeze or look cut off?

**AMD card**

1. Open **Sensors** and leave the Mac idle for two minutes. Load, temperature, clocks, power and fan should appear if Apple's driver reports them.
2. Run something demanding, such as a game or a 3D benchmark, for two minutes. Load, clocks, power and temperature should rise, then fall when you stop.
3. If you have another monitoring app, compare the numbers. Check the memory clock in particular, because drivers may count it differently from the published figure.
4. A fan reading of 0 RPM is normal on cards that stop their fans when idle.

**NVIDIA card**

- macOS 26 has no NVIDIA driver. Expect the name, device ID, PCIe link and blue specifications, with "No macOS driver for this card" and every sensor unavailable. That is the correct result, not a fault.
- Tell us if any sensor does show a value, or if you use a third-party NVIDIA driver.

**Do not install MacGPUZProbe as part of this test.** It is an optional kernel extension for NVIDIA temperature. It has never been loaded on any Mac, and a fault in it could crash yours.

## Send back

1. The report: **Validation** tab, press **Refresh** while the card is busy, choose **JSON**, then **Export…**. It lists your Mac model, processor, macOS version, card and readings. It has no serial numbers, name or email.
2. For AMD, the sensor history: **Sensors** tab, **Export CSV…**, after the idle and busy test.
3. Screenshots of the Graphics Card and Sensors tabs.
4. The card's exact model and maker, and whether the Mac is made by Apple or is a custom build.
5. Anything wrong, with the value you expected and how you know.

If an AMD card shows no sensors, also run this in Terminal and send the output. It shows what the driver publishes:

```sh
ioreg -r -c IOAccelerator -d 1 -w 0
```

---

## For Claude or a developer

The repository's `README.md` and `docs/DATA_SOURCES.md` have the detail and references. Key facts:

**Code**

- Swift and SwiftUI, x86_64, minimum macOS 26, no third-party dependencies. Built with `scripts/build_app.sh`; tests run with `swift test`.
- `Sources/GPUCore` has detection, sensors, specifications and reports. `Sources/MacGPUZ` is the interface. `Sources/CHardware` has SMC access and the NVIDIA register decoder. `Kext` is the optional extension.
- To add a sensor provider, implement `SensorSource` and add it to `SensorSources.all`. To add a card's specifications, add a line to `ReferenceDatabase.boards`.
- `MacGPU-Z.app/Contents/MacOS/MacGPU-Z --report txt|csv|json` prints a report. `--sample amd|nvidia|dual` uses labelled sample data.

**Data sources**

- Cards are found as `IOPCIDevice` display-class entries in the I/O Registry, then matched to `IOAccelerator`, Metal and OpenCL.
- AMD sensors come from the driver's `PerformanceStatistics` dictionary, with keys such as `Temperature(C)`, `Total Power(W)` and `Core Clock(MHz)`. These names came from a published dump of an older macOS version and are unconfirmed on macOS 26. No kernel extension is needed.
- The driver publishes zeros for a sleeping card. Zero temperature, clock or power is treated as unavailable.
- SMC keys `TGDD`, `TG0D`, `TG0P` and `PG0R` fill gaps, but only on Macs with one AMD or NVIDIA card.
- Newer Radeon cards contain a PCIe switch, so the slot link is read from the outermost AMD bridge. macOS records link speed at detection; it is not live.
- Hotspot, voltage, memory controller load and performance state are always unavailable. No macOS driver is known to publish them.
- Some AMD device IDs cover several models. Without a driver to give the exact name, specifications stay blank on purpose.

**NVIDIA**

- The extension only reads temperature register `0x020460`, on Pascal and Turing, as Linux nouveau does. No confirmed register was found for Ampere (RTX 30 series, RTX A2000) or newer, so it refuses those chips.
- It compiles, and every kernel symbol it needs exists in macOS 26.7.3. That does not show it is safe to run.
- The desktop RTX A2000 is `10DE:2531`. `10DE:25B6` is the A2/A16.
- A third-party NVIDIA Metal driver exists, but its developer claims support for macOS 15 only. If a driver publishes the standard statistics, the app should read them.

**Rules to keep**

- Never show a guessed value. Mark each value's source, or show it as unavailable.
- Do not claim hardware ray tracing, CUDA or native Vulkan on macOS.
- Each version gets its own branch, such as `v0.1.1`. GitHub Actions builds, tests and takes screenshots on every push, on an Intel macOS 26 runner with no real graphics card.

**When results arrive**

1. Compare the report with `ioreg` output, and fix wrong key names or units in `Sources/GPUCore/Sensors.swift`.
2. Turn the real values into a test case in `Tests/GPUCoreTests`.
3. Update the test status in `README.md`, then release the fixes as v0.1.1.
