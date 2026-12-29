// Read-only access to the Apple System Management Controller.
#ifndef SMC_H
#define SMC_H

#include <stdint.h>

typedef struct {
    uint32_t type;      // four-character code such as 'sp78'
    uint32_t size;
    uint8_t bytes[32];
} SMCValue;

// All three return 0 (kIOReturnSuccess) on success.
int smc_open(uint32_t *connection);
int smc_read(uint32_t connection, const char key[4], SMCValue *value);
void smc_close(uint32_t connection);

#endif
