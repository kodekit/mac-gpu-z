# Data sources

Checked on 2026-12-29 against macOS 26.7.3 (25G342).

## Read from the Mac

| Value | Source | Limits |
|---|---|---|
| Vendor, device, subsystem, revision, class | `IOPCIDevice` properties in the I/O Registry | None |
| PCIe link | `IOPCIExpressLinkCapabilities` and `IOPCIExpressLinkStatus` on the same service | macOS records the status when it detects the card. It is not live. |
| Slot link of newer Radeon cards | The same properties on the outermost AMD bridge above the GPU | Navi cards contain a PCIe switch (1002:1478 and 1479), so the GPU function describes only the on-card link. |
| Memory size | `VRAM,totalMB` | Published by the graphics driver |
| AMD firmware version and image | `ATY,Rom#`, `ATY,bin_image` | Published by the AMD driver |
| Driver | `CFBundleIdentifier` of the `IOAccelerator` above the card, then `KextManagerCopyLoadedKextInfo` | None |
| Metal families, ray tracing API | `MTLDevice` | macOS does not say whether ray tracing uses dedicated hardware |
| OpenCL | The OpenCL framework, matched by device name | Deprecated by Apple, still present in macOS 26 |
| Video decoding | `VTIsHardwareDecodeSupported` | Answers for the whole Mac, not for one GPU |

## Sensors

1. **Graphics driver.** AMD drivers publish a `PerformanceStatistics` dictionary with `Temperature(C)`, `Fan Speed(RPM)`, `Fan Speed(%)`, `Total Power(W)`, `Core Clock(MHz)`, `Memory Clock(MHz)`, `Device Utilization %` and VRAM byte counts. The key names come from a [published dump of `AMDRadeonX6000`](https://forums.macrumors.com/threads/request-share-your-ioreg-ioaccelerator-results-please.2293664) on a Mac Pro. That dump also shows zeros for a sleeping card, which the app treats as unavailable. No kernel extension is needed.
2. **SMC.** `TGDD`, `TG0D`, `TG0P` and `PG0R` fill gaps on Macs with one discrete card. The message layout follows Chromium's [`smc_internal_types_mac.h`](https://chromium.googlesource.com/chromium/src/+/9e001703a2/components/power_metrics/smc_internal_types_mac.h).
3. **MacGPUZProbe.** The optional extension reads NVIDIA register `0x020460`. Linux nouveau reads it the same way for Pascal and Turing ([original patch](https://lists.freedesktop.org/archives/nouveau/2017-August/028744.html)). Nouveau has no equivalent for Ampere or newer, so the extension refuses those chips instead of guessing.

Hotspot temperature, voltage, memory controller load and performance state are listed as unavailable because no macOS driver is known to publish them.

An extension for AMD was considered and left out. The AMD driver already reports temperature, and reading registers behind a running driver adds risk for no gain. If a driverless AMD card ever matters, `CG_MULT_THERMAL_STATUS` (THM base `0x16600`, offset `0x5f`, bits 9-17) is documented in Linux amdgpu for Vega and Navi 10.

## Published specifications

Shaders, ROPs, die size, release date and default clocks cannot be read on macOS. They come from `ReferenceDatabase.swift`, matched by exact model name. If a PCI ID covers several models and no driver supplies the name, those fields stay blank.

- Device names: [pci.ids](https://pci-ids.ucw.cz/), converted by `scripts/generate_device_names.py`
- AMD: Wikipedia, [RX Vega](https://en.wikipedia.org/wiki/Radeon_RX_Vega_series), [RX 5000](https://en.wikipedia.org/wiki/Radeon_RX_5000_series), [RX 6000](https://en.wikipedia.org/wiki/Radeon_RX_6000_series) and [Radeon Pro](https://en.wikipedia.org/wiki/Radeon_Pro)
- NVIDIA: Wikipedia, [RTX 20](https://en.wikipedia.org/wiki/GeForce_RTX_20_series) and [RTX 30](https://en.wikipedia.org/wiki/GeForce_RTX_30_series); [RTX A2000](https://hmc-tech.com/gpu/nvidia-rtx-a2000)
