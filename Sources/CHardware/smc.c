#include "smc.h"

#ifdef __APPLE__
#include <IOKit/IOKitLib.h>
#include <string.h>

// Layout of the AppleSMC user client message (selector 2). It is undocumented but stable; the
// same layout is published in Chromium's components/power_metrics/smc_internal_types_mac.h.
typedef struct {
    uint32_t key;
    struct { uint8_t major, minor, build, reserved; uint16_t release; } version;
    struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } pLimit;
    struct { uint32_t size, type; uint8_t attributes; } info;
    uint8_t result, status, command;
    uint32_t index;
    uint8_t bytes[32];
} SMCMessage;
_Static_assert(sizeof(SMCMessage) == 80, "AppleSMC expects an 80-byte message");

enum { kSelector = 2, kReadBytes = 5, kReadInfo = 9 };

static kern_return_t send(io_connect_t c, SMCMessage *in, SMCMessage *out) {
    size_t size = sizeof(*out);
    memset(out, 0, sizeof(*out));
    kern_return_t kr = IOConnectCallStructMethod(c, kSelector, in, sizeof(*in), out, &size);
    if (kr != kIOReturnSuccess) return kr;
    return out->result == 0 ? kIOReturnSuccess : kIOReturnNotFound;
}

int smc_open(uint32_t *connection) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) return kIOReturnNoDevice;
    io_connect_t c = 0;
    kern_return_t kr = IOServiceOpen(service, mach_task_self(), 0, &c);
    IOObjectRelease(service);
    *connection = c;
    return kr;
}

int smc_read(uint32_t connection, const char key[4], SMCValue *value) {
    SMCMessage in = {0}, out;
    in.key = (uint32_t)(uint8_t)key[0] << 24 | (uint32_t)(uint8_t)key[1] << 16
           | (uint32_t)(uint8_t)key[2] << 8 | (uint8_t)key[3];
    in.command = kReadInfo;
    kern_return_t kr = send(connection, &in, &out);
    if (kr != kIOReturnSuccess) return kr;
    if (out.info.size == 0 || out.info.size > sizeof(value->bytes)) return kIOReturnUnsupported;

    value->type = out.info.type;
    value->size = out.info.size;
    in.info.size = out.info.size;
    in.command = kReadBytes;
    kr = send(connection, &in, &out);
    if (kr == kIOReturnSuccess) memcpy(value->bytes, out.bytes, sizeof(value->bytes));
    return kr;
}

void smc_close(uint32_t connection) { IOServiceClose(connection); }
#endif
