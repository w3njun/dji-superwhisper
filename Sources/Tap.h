#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <math.h>

// Seconds on the mach_absolute_time clock. Both usages can belong to one report.
typedef struct {
    const void *device;
    unsigned down;
    double start, latest, lastTap;
} Tap;

static inline void resetTap(Tap *tap, const void *device, double now) {
    *tap = (Tap){ .device = device, .latest = now };
}

typedef enum { NoPress, InvalidPress, SinglePress, DoublePress } Press;
static const double pairWindow = 0.4;

static inline Press readPress(Tap *tap, const void *device, uint32_t page, uint32_t usage,
                              long value, double stamp, double now, bool pairing, bool pending) {
    if (!device || device != tap->device || page != 0x0C ||
        (usage != 0xE9 && usage != 0xEA)) return NoPress;
    if (!isfinite(stamp) || !isfinite(now) || stamp <= 0 || stamp < tap->latest || stamp > now ||
        now - stamp > (pairing ? 0.12 : 0.5) || (value != 0 && value != 1)) {
        tap->down = 0;
        if (isfinite(now)) tap->latest = fmax(tap->latest, now);
        return InvalidPress;
    }
    tap->latest = stamp;
    unsigned bit = usage == 0xE9 ? 1 : 2;
    if (value) {
        if (!tap->down) tap->start = stamp;
        tap->down |= bit;
        return NoPress;
    }
    if (!(tap->down & bit)) return NoPress;
    tap->down &= ~bit;
    if (tap->down) return NoPress;
    // The receiver can emit down and up in the same clock tick. A complete
    // edge pair is one tap. Use the gap between taps to filter bounce.
    double duration = stamp - tap->start;
    if (duration >= 0.8) return InvalidPress;
    if (tap->lastTap && tap->start - tap->lastTap < 0.5) {
        if (!pending || tap->start - tap->lastTap < 0.08) return NoPress;
        if (duration > 0.3 || stamp - tap->lastTap > pairWindow)
            return InvalidPress;
        tap->lastTap = stamp;
        return DoublePress;
    }
    tap->lastTap = stamp;
    return SinglePress;
}

static inline bool acceptValue(Tap *tap, const void *device, uint32_t page, uint32_t usage,
                               long value, double stamp, double now) {
    return readPress(tap, device, page, usage, value, stamp, now, false, false) == SinglePress;
}
