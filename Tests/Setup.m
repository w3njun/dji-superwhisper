#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#include <assert.h>
#include <stdio.h>

// Exercise the real match construction and iterator cleanup without querying USB.
static BOOL failed, invalid;
static int remaining, released;
static kern_return_t services(mach_port_t port, CFDictionaryRef match, io_iterator_t *iterator) {
    NSDictionary *query = CFBridgingRelease(match);
    assert([query[@(kIOProviderClassKey)] isEqual:@"IOUSBHostDevice"]);
    NSDictionary *ids = query[@(kIOPropertyMatchKey)];
    assert([ids[@"idVendor"] isEqual:@0x2ca3] && [ids[@"idProduct"] isEqual:@0x4011]);
    if (failed) return KERN_FAILURE;
    *iterator = 1;
    return KERN_SUCCESS;
}
static io_object_t nextDevice(io_iterator_t iterator) {
    assert(iterator == 1);
    if (!remaining) return IO_OBJECT_NULL;
    remaining--;
    return 2;
}
static kern_return_t releaseObject(io_object_t object) {
    assert(object == 1 || object == 2);
    released++;
    return KERN_SUCCESS;
}
#define IOServiceGetMatchingServices services
#define IOIteratorNext nextDevice
#define IOIteratorIsValid(iterator) (!invalid)
#define IOObjectRelease releaseObject
#import "../Sources/Setup.h"

static int passed;
static void expect(SetupState s, SetupStep step, SetupAction action, const char *name) {
    SetupPlan plan = setupPlan(s);
    assert(plan.step == step && plan.action == action);
    printf("ok %d - %s\n", ++passed, name);
}

static void inventory(int count, BOOL error, BOOL stale, SetupUSB expected) {
    remaining = count;
    failed = error;
    invalid = stale;
    released = 0;
    assert(setupUSBInventory() == expected);
    assert(released == (error ? 0 : count + 1));
    printf("ok %d - USB count %d, query error %d, invalid iterator %d\n", ++passed, count, error, stale);
}

int main(void) {
    @autoreleasepool {
        (void)checkInput; // Never read live preferences or audio devices.
        NSDictionary *inputs = @{@"rx": @"Wireless Mic Rx", @"mac": @"Built-in"};
        InputState pinned = inputState(inputs, nil, @NO, @"rx");
        assert(pinned == InputReceiver);
        SetupState s = {.usb = SetupUSBDetected, .access = setupAccess(kIOHIDAccessTypeDenied),
                        .activeDevice = YES, .installed = YES, .input = pinned};
        expect(s, SetupPermission, SetupOpenMonitoring, "pinned Mic Rx cannot bypass denied access");
        s.access = setupAccess(kIOHIDAccessTypeUnknown);
        assert(s.access == SetupAccessUnknown);
        expect(s, SetupPermission, SetupOpenMonitoring, "unknown permission alone never implies stale access");
        s.helpRequested = YES;
        expect(s, SetupPermissionHelp, SetupCheckAgain, "explicit recovery help");
        expect(s, SetupPermissionHelp, SetupCheckAgain, "retry with unchanged evidence stays in help");
        s.access = setupAccess(kIOHIDAccessTypeGranted);
        expect(s, SetupReady, SetupPractice, "permission recovery supersedes help");
        s.paused = YES;
        expect(s, SetupPaused, SetupResume, "paused overrides cached hardware");
        s.paused = NO;
        s.usb = SetupUSBMissing;
        expect(s, SetupConnect, SetupCheckAgain, "disconnected despite stale active device");
        s.usb = SetupUSBMultiple;
        expect(s, SetupDisconnectExtras, SetupCheckAgain, "ambiguous physical receiver");
        s.usb = SetupUSBUnknown;
        expect(s, SetupCheckUSB, SetupCheckAgain, "unknown inventory fails closed");
        s.usb = SetupUSBDetected;
        s.hidBlocked = YES;
        expect(s, SetupBusy, SetupCheckAgain, "blocked HID overrides stale active device");
        s.hidBlocked = NO;
        s.activeDevice = NO;
        expect(s, SetupWaiting, SetupCheckAgain, "USB and permission do not prove button access");
        s.activeDevice = YES;
        s.installed = NO;
        expect(s, SetupInstall, SetupCheckAgain, "missing Superwhisper cannot be opened");
        s.installed = YES;
        s.input = inputState(inputs, nil, @NO, @"mac");
        expect(s, SetupChooseInput, SetupOpenSuperwhisper, "wrong microphone");
        s.input = inputState(inputs, nil, @NO, @"offline");
        expect(s, SetupChooseInput, SetupOpenSuperwhisper, "offline pin");
        s.input = inputState(inputs, nil, nil, @"rx");
        expect(s, SetupChooseInput, SetupOpenSuperwhisper, "unknown audio policy");
        s.input = inputState(@{@"rx": @"Wireless Mic Rx", @"other": @"Wireless Mic Rx"}, nil, @NO, @"rx");
        expect(s, SetupChooseInput, SetupOpenSuperwhisper, "ambiguous audio inputs");
        s.input = pinned;
        expect(s, SetupReady, SetupPractice, "verified input restores practice");
        inventory(0, YES, NO, SetupUSBUnknown);
        inventory(0, NO, NO, SetupUSBMissing);
        inventory(1, NO, NO, SetupUSBDetected);
        inventory(3, NO, NO, SetupUSBMultiple);
        inventory(1, NO, YES, SetupUSBUnknown);
        printf("%d setup checks passed\n", passed);
    }
}
