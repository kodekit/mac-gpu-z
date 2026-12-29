// NVIDIA on-die temperature sensor decoding. Shared by the app, its tests and the kext.
//
// Reference: Linux nouveau, drivers/gpu/drm/nouveau/nvkm/subdev/therm/gp100.c
// (gp100_temp_get) and engine/device/base.c, which uses that reader for chipsets
// 0x130-0x138 (Pascal) and 0x162-0x168 (Turing). Ampere and later are left out on
// purpose: nouveau has no temperature reader for them, so support is not confirmed.
#ifndef NV_THERM_H
#define NV_THERM_H

#include <stdbool.h>
#include <stdint.h>

#define NV_REG_BOOT_0 0x000000u
#define NV_REG_THERM_TSENSOR 0x020460u
#define NV_BAR0_MIN_LENGTH (NV_REG_THERM_TSENSOR + 4u)

static inline uint32_t nv_chipset(uint32_t boot0) {
    return (boot0 & 0x1ff00000u) >> 20;
}

static inline bool nv_tsensor_supported(uint32_t chipset) {
    return (chipset >= 0x130 && chipset <= 0x138) || (chipset >= 0x162 && chipset <= 0x168);
}

// Returns true and writes thousandths of a degree Celsius when the sensor marks its value valid.
static inline bool nv_tsensor_decode(uint32_t raw, int32_t *millidegrees) {
    if (raw == 0xffffffffu || (raw & 0x20000000u) == 0) return false;
    *millidegrees = (int32_t)(((raw & 0x0001fff8u) * 1000u) >> 8);
    return true;
}

#endif
