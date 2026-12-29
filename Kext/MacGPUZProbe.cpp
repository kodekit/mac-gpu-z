// Read-only temperature probe for NVIDIA cards that macOS has no driver for.
//
// Safety rules this file keeps:
//  - It never writes to the card or to PCI configuration space, and never opens the device.
//  - It touches two registers only, and the sensor only on chips nouveau reads the same way.
//  - It has no user client, so user space cannot pass it anything.
//  - It checks that the card is present, decoding memory and in D0 before each read.
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOService.h>
#include <IOKit/pci/IOPCIDevice.h>
#include <libkern/OSByteOrder.h>

#include "nv_therm.h"

class MacGPUZProbe : public IOService {
    OSDeclareDefaultStructors(MacGPUZProbe)

public:
    bool init(OSDictionary *properties = nullptr) override;
    void free() override;
    bool start(IOService *provider) override;
    void stop(IOService *provider) override;
    bool serializeProperties(OSSerialize *serializer) const override;

private:
    IOLock *lock;
    IOPCIDevice *device;
    IOMemoryMap *registers;

    bool isAwake() const;
    uint32_t read32(uint32_t offset) const;
    void refresh();
};

OSDefineMetaClassAndStructors(MacGPUZProbe, IOService)

bool MacGPUZProbe::init(OSDictionary *properties) {
    if (!IOService::init(properties)) return false;
    device = nullptr;
    registers = nullptr;
    lock = IOLockAlloc();
    return lock != nullptr;
}

void MacGPUZProbe::free() {
    OSSafeReleaseNULL(registers);
    if (lock) {
        IOLockFree(lock);
        lock = nullptr;
    }
    IOService::free();
}

bool MacGPUZProbe::start(IOService *provider) {
    if (!IOService::start(provider)) return false;

    IOPCIDevice *pci = OSDynamicCast(IOPCIDevice, provider);
    IOMemoryMap *map = pci ? pci->mapDeviceMemoryWithRegister(kIOPCIConfigBaseAddress0) : nullptr;
    if (!map || map->getLength() < NV_BAR0_MIN_LENGTH) {
        OSSafeReleaseNULL(map);
        IOService::stop(provider);
        return false;
    }

    IOLockLock(lock);
    device = pci;
    registers = map;
    if (isAwake()) {
        const uint32_t chipset = nv_chipset(read32(NV_REG_BOOT_0));
        setProperty("Chipset", chipset, 32);
        setProperty("SensorSupported", nv_tsensor_supported(chipset));
        if (!nv_tsensor_supported(chipset)) OSSafeReleaseNULL(registers);
    } else {
        // Without a chip ID there is no safe way to choose a register.
        setProperty("SensorSupported", false);
        OSSafeReleaseNULL(registers);
    }
    IOLockUnlock(lock);

    registerService();
    return true;
}

void MacGPUZProbe::stop(IOService *provider) {
    IOLockLock(lock);
    OSSafeReleaseNULL(registers);
    device = nullptr;
    IOLockUnlock(lock);
    IOService::stop(provider);
}

bool MacGPUZProbe::isAwake() const {
    if (device->extendedConfigRead16(kIOPCIConfigVendorID) != 0x10de) return false;
    if (!(device->extendedConfigRead16(kIOPCIConfigCommand) & kIOPCICommandMemorySpace)) return false;
    IOByteCount capability = 0;
    if (!device->extendedFindPCICapability(kIOPCIPowerManagementCapability, &capability)) return false;
    return (device->extendedConfigRead16(capability + 4) & 0x3) == 0;
}

uint32_t MacGPUZProbe::read32(uint32_t offset) const {
    return OSReadLittleInt32(reinterpret_cast<volatile void *>(registers->getVirtualAddress()), offset);
}

void MacGPUZProbe::refresh() {
    IOLockLock(lock);
    if (registers && device && isAwake()) {
        setProperty("TSensorRaw", read32(NV_REG_THERM_TSENSOR), 32);
    } else {
        removeProperty("TSensorRaw");
    }
    IOLockUnlock(lock);
}

// Called when user space asks for this service's properties, which is how the app takes a reading.
bool MacGPUZProbe::serializeProperties(OSSerialize *serializer) const {
    const_cast<MacGPUZProbe *>(this)->refresh();
    return IOService::serializeProperties(serializer);
}

// Entry points that Xcode would otherwise generate.
#include <mach/mach_types.h>
extern "C" {
extern kern_return_t _start(kmod_info_t *, void *);
extern kern_return_t _stop(kmod_info_t *, void *);
KMOD_EXPLICIT_DECL(com.kodekit.MacGPUZProbe, KEXT_VERSION, _start, _stop)
__private_extern__ kmod_start_func_t *_realmain = nullptr;
__private_extern__ kmod_stop_func_t *_antimain = nullptr;
__private_extern__ int _kext_apple_cc = __APPLE_CC__;
}
