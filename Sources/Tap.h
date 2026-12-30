#pragma once
#include <stdbool.h>
#include <stdint.h>

// Seconds on the mach_absolute_time clock. Both usages can belong to one report.
typedef struct {
    const void *device;
    unsigned down;
    double start, latest, lastTap;
} Tap;

static inline void resetTap(Tap *tap, const void *device, double now) {
    *tap = (Tap){ .device = device, .latest = now };
}

static inline bool acceptValue(Tap *tap, const void *device, uint32_t page, uint32_t usage,
                               long value, double stamp, double now) {
    if (!device || device != tap->device || page != 0x0C ||
        (usage != 0xE9 && usage != 0xEA)) return false;
    if (stamp <= 0 || stamp < tap->latest || stamp > now || now - stamp > 0.5 ||
        (value != 0 && value != 1)) {
        tap->down = 0;
        tap->latest = now;
        return false;
    }
    tap->latest = stamp;
    unsigned bit = usage == 0xE9 ? 1 : 2;
    if (value) {
        if (!tap->down) tap->start = stamp;
        tap->down |= bit;
        return false;
    }
    if (!(tap->down & bit)) return false;
    tap->down &= ~bit;
    if (tap->down || stamp - tap->start >= 0.8 ||
        (tap->lastTap && tap->start - tap->lastTap < 0.5)) return false;
    tap->lastTap = stamp;
    return true;
}
