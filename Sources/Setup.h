#pragma once
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/hidsystem/IOHIDLib.h>
#import "Input.h"

typedef NS_ENUM(NSInteger, SetupUSB) {
    SetupUSBUnknown, SetupUSBMissing, SetupUSBDetected, SetupUSBMultiple
};

// Count physical receivers, not HID interfaces. This never opens a device.
static inline SetupUSB setupUSBInventory(void) {
    CFMutableDictionaryRef match = IOServiceMatching("IOUSBHostDevice");
    if (!match) return SetupUSBUnknown;
    NSDictionary *ids = @{@"idVendor": @0x2ca3, @"idProduct": @0x4011};
    CFDictionarySetValue(match, CFSTR(kIOPropertyMatchKey), (__bridge CFDictionaryRef)ids);
    io_iterator_t iterator = IO_OBJECT_NULL;
    // IOServiceGetMatchingServices consumes match, including on failure.
    if (IOServiceGetMatchingServices(kIOMainPortDefault, match, &iterator) != KERN_SUCCESS || !iterator)
        return SetupUSBUnknown;
    SetupUSB result = SetupUSBMissing;
    io_service_t device;
    while ((device = IOIteratorNext(iterator))) {
        IOObjectRelease(device);
        result = result == SetupUSBMissing ? SetupUSBDetected : SetupUSBMultiple;
    }
    if (!IOIteratorIsValid(iterator)) result = SetupUSBUnknown;
    IOObjectRelease(iterator);
    return result;
}

// IOHID's zero value means granted. Keep uninitialized snapshots unverified.
typedef NS_ENUM(NSInteger, SetupAccess) {
    SetupAccessUnknown, SetupAccessDenied, SetupAccessGranted
};

static inline SetupAccess setupAccess(IOHIDAccessType value) {
    if (value == kIOHIDAccessTypeGranted) return SetupAccessGranted;
    if (value == kIOHIDAccessTypeDenied) return SetupAccessDenied;
    return SetupAccessUnknown;
}

typedef struct {
    SetupUSB usb;
    SetupAccess access;
    BOOL activeDevice, hidBlocked, paused, installed, helpRequested;
    InputState input;
} SetupState;

typedef NS_ENUM(NSInteger, SetupStep) {
    SetupPaused, SetupConnect, SetupDisconnectExtras, SetupPermission, SetupPermissionHelp,
    SetupCheckUSB, SetupBusy, SetupWaiting, SetupInstall, SetupChooseInput, SetupReady
};

typedef NS_ENUM(NSInteger, SetupAction) {
    SetupCheckAgain, SetupResume, SetupOpenMonitoring, SetupOpenSuperwhisper, SetupPractice
};

typedef struct {
    SetupStep step;
    SetupAction action;
} SetupPlan;

// Recompute from observations on every refresh. Help is an explicit user choice,
// never a diagnosis based on how long access has been denied or unknown.
static inline SetupPlan setupPlan(SetupState s) {
    if (s.paused) return (SetupPlan){SetupPaused, SetupResume};
    if (s.usb == SetupUSBMissing) return (SetupPlan){SetupConnect, SetupCheckAgain};
    if (s.usb == SetupUSBMultiple) return (SetupPlan){SetupDisconnectExtras, SetupCheckAgain};
    if (s.access != SetupAccessGranted) {
        if (s.helpRequested) return (SetupPlan){SetupPermissionHelp, SetupCheckAgain};
        return (SetupPlan){SetupPermission, SetupOpenMonitoring};
    }
    if (s.usb != SetupUSBDetected) return (SetupPlan){SetupCheckUSB, SetupCheckAgain};
    if (s.hidBlocked) return (SetupPlan){SetupBusy, SetupCheckAgain};
    if (!s.activeDevice) return (SetupPlan){SetupWaiting, SetupCheckAgain};
    if (!s.installed) return (SetupPlan){SetupInstall, SetupCheckAgain};
    if (s.input != InputReceiver) return (SetupPlan){SetupChooseInput, SetupOpenSuperwhisper};
    return (SetupPlan){SetupReady, SetupPractice};
}
