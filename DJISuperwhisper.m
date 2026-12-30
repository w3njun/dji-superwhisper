#import <Cocoa/Cocoa.h>
#import <IOKit/hid/IOHIDLib.h>
#import <IOKit/hidsystem/IOHIDLib.h>
#import <mach/mach_time.h>
#import "Sources/Tap.h"

static NSString *const superwhisperID = @"com.superduper.superwhisper";

static double seconds(uint64_t ticks) {
    static mach_timebase_info_data_t scale;
    if (!scale.denom) mach_timebase_info(&scale);
    return (double)ticks * scale.numer / scale.denom / NSEC_PER_SEC;
}

@interface AppDelegate : NSObject <NSApplicationDelegate> {
    Tap tap;
}
@property (strong) NSStatusItem *statusItem;
@property (strong) NSMenuItem *statusLine, *detailLine, *permissionItem, *pauseItem, *testItem, *settingsItem;
@property (assign) IOHIDManagerRef hidManager;
@property (nonatomic, assign) IOHIDDeviceRef activeDevice;
@property BOOL paused, testing, inFlight, failed;
@property (copy) NSString *message;
- (void)refreshUI;
- (void)handleDevice:(IOHIDDeviceRef)device page:(uint32_t)page usage:(uint32_t)usage
               value:(long)value stamp:(double)stamp now:(double)now;
- (void)stopHID;
@end

// All HID callbacks run on the main run loop. Forget partial presses across sessions.
static void matched(void *ctx, IOReturn result, void *sender, IOHIDDeviceRef device) {
    AppDelegate *app = (__bridge AppDelegate *)ctx;
    if (!app.hidManager || app.paused || (sender != app.hidManager && sender != device)) return;
    if (result != kIOReturnSuccess) [app stopHID];
    else if (!app.activeDevice) app.activeDevice = device;
    [app refreshUI];
}

static void removed(void *ctx, IOReturn result, void *sender, IOHIDDeviceRef device) {
    AppDelegate *app = (__bridge AppDelegate *)ctx;
    if (device == app.activeDevice) {
        app.activeDevice = NULL;
        [app refreshUI];
    }
}

static void input(void *ctx, IOReturn result, void *sender, IOHIDValueRef value) {
    AppDelegate *app = (__bridge AppDelegate *)ctx;
    if (app.paused || !app.activeDevice) return;
    if (result != kIOReturnSuccess || !value) {
        [app stopHID];
        [app refreshUI];
        return;
    }
    IOHIDElementRef element = IOHIDValueGetElement(value);
    [app handleDevice:IOHIDElementGetDevice(element) page:IOHIDElementGetUsagePage(element)
                usage:IOHIDElementGetUsage(element) value:IOHIDValueGetIntegerValue(value)
                stamp:seconds(IOHIDValueGetTimeStamp(value)) now:seconds(mach_absolute_time())];
}

@implementation AppDelegate

- (void)setActiveDevice:(IOHIDDeviceRef)device {
    if (_activeDevice != device && !self.inFlight && !self.failed) self.message = nil;
    _activeDevice = device;
    resetTap(&tap, device, seconds(mach_absolute_time()));
}

- (BOOL)hasInputMonitoring {
    return IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted;
}

- (void)startHID {
    if (self.hidManager || self.paused) return;
    IOHIDManagerRef mgr = IOHIDManagerCreate(NULL, kIOHIDOptionsTypeNone);
    if (!mgr) return;
    self.hidManager = mgr;
    NSDictionary *match = @{
        @(kIOHIDVendorIDKey): @0x2CA3, @(kIOHIDProductIDKey): @0x4011,
        @(kIOHIDPrimaryUsagePageKey): @0x0C, @(kIOHIDPrimaryUsageKey): @0x01,
        @(kIOHIDTransportKey): @"USB",
    };
    IOHIDManagerSetDeviceMatching(mgr, (__bridge CFDictionaryRef)match);
    NSArray *elements = @[
        @{ @(kIOHIDElementUsagePageKey): @0x0C, @(kIOHIDElementUsageKey): @0xE9 },
        @{ @(kIOHIDElementUsagePageKey): @0x0C, @(kIOHIDElementUsageKey): @0xEA },
    ];
    IOHIDManagerSetInputValueMatchingMultiple(mgr, (__bridge CFArrayRef)elements);
    void *ctx = (__bridge void *)self;
    IOHIDManagerRegisterDeviceMatchingCallback(mgr, matched, ctx);
    IOHIDManagerRegisterDeviceRemovalCallback(mgr, removed, ctx);
    IOHIDManagerRegisterInputValueCallback(mgr, input, ctx);
    IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), kCFRunLoopCommonModes);
    if (IOHIDManagerOpen(mgr, kIOHIDOptionsTypeSeizeDevice) != kIOReturnSuccess)
        [self stopHID];
}

- (void)stopHID {
    IOHIDManagerRef mgr = self.hidManager;
    self.hidManager = NULL;
    self.activeDevice = NULL;
    if (!mgr) return;
    IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), kCFRunLoopCommonModes);
    IOHIDManagerClose(mgr, kIOHIDOptionsTypeNone);
    CFRelease(mgr);
}

- (NSWorkspace *)workspace {
    return NSWorkspace.sharedWorkspace;
}

- (NSURL *)targetURL {
    return [self.workspace URLForApplicationWithBundleIdentifier:superwhisperID];
}

- (void)sendToSuperwhisper:(BOOL)settings {
    if (self.inFlight || (!settings && (self.paused || self.testing))) return;
    NSURL *target = self.targetURL;
    if (!target) {
        self.failed = YES;
        self.message = nil;
        [self refreshUI];
        return;
    }
    self.inFlight = YES;
    self.failed = NO;
    self.message = settings ? @"Opening settings…" : @"Sending toggle…";
    [self refreshUI];
    NSURL *url = [NSURL URLWithString:settings ? @"superwhisper://settings" : @"superwhisper://record"];
    NSWorkspaceOpenConfiguration *config = NSWorkspaceOpenConfiguration.configuration;
    // Only the explicit Settings action should bring another app forward.
    config.activates = settings;
    config.addsToRecentItems = NO;
    config.promptsUserIfNeeded = NO;
    [self.workspace openURLs:@[url] withApplicationAtURL:target configuration:config
           completionHandler:^(NSRunningApplication *app, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.inFlight = NO;
            // Discard queued events without shortening the repeat guard.
            tap.down = 0;
            tap.latest = seconds(mach_absolute_time());
            self.failed = error || ![app.bundleIdentifier isEqualToString:superwhisperID];
            if (self.failed) self.message = @"Check Superwhisper before trying again";
            else self.message = settings ? nil : @"Toggle sent · Check Superwhisper";
            [self refreshUI];
        });
    }];
}

- (void)handleDevice:(IOHIDDeviceRef)device page:(uint32_t)page usage:(uint32_t)usage
               value:(long)value stamp:(double)stamp now:(double)now {
    if (self.paused || self.inFlight ||
        !acceptValue(&tap, device, page, usage, value, stamp, now)) return;
    if (self.testing) {
        self.message = @"Tap detected · No toggle sent";
        [self refreshUI];
    } else if ([self hasInputMonitoring]) {
        [self sendToSuperwhisper:NO];
    } else {
        [self stopHID];
        [self refreshUI];
    }
}

- (NSMenu *)buildMenu {
    NSMenu *menu = [NSMenu new];
    menu.autoenablesItems = NO;
    NSMenuItem *(^item)(NSString *, SEL _Nullable, NSString *) = ^(NSString *title, SEL _Nullable action, NSString *key) {
        NSMenuItem *row = [menu addItemWithTitle:title action:action keyEquivalent:key];
        row.target = self;
        row.enabled = action != NULL;
        return row;
    };
    self.statusLine = [NSMenuItem sectionHeaderWithTitle:@"DJI Superwhisper"];
    [menu addItem:self.statusLine];
    self.detailLine = item(@"", NULL, @"");
    self.permissionItem = item(@"Open Input Monitoring…", @selector(requestInputMonitoring), @"");
    [menu addItem:NSMenuItem.separatorItem];
    self.testItem = item(@"Test Button Without Recording", @selector(toggleTest), @"t");
    self.pauseItem = item(@"Pause Button", @selector(togglePause), @"p");
    [menu addItem:NSMenuItem.separatorItem];
    item(@"Select Wireless Mic Rx in Superwhisper", NULL, @"");
    self.settingsItem = item(@"Superwhisper Settings…", @selector(openSettings), @",");
    [menu addItem:NSMenuItem.separatorItem];
    item(@"With thanks to @phuaky and @Misakago", NULL, @"");
    item(@"Quit DJI Superwhisper", @selector(quitApp), @"q");
    return menu;
}

- (void)refreshUI {
    BOOL permitted = [self hasInputMonitoring];
    BOOL installed = self.targetURL != nil;
    if (installed && !self.message) self.failed = NO;
    NSString *icon = @"mic";
    NSString *status = @"Wireless Mic Rx connected";
    NSString *detail = self.message ?: @"Tap to dictate. Tap again to finish.";
    if (self.paused) {
        icon = @"pause.circle";
        status = @"Button paused";
        detail = @"Resume to reconnect the receiver";
    } else if (!permitted) {
        icon = @"exclamationmark.triangle";
        status = @"Input Monitoring required";
        detail = @"Enable DJI Superwhisper to read the button";
    } else if (!self.hidManager) {
        icon = @"exclamationmark.triangle";
        status = @"Receiver unavailable · Retrying…";
        detail = @"Quit other apps using the DJI button";
    } else if (!self.activeDevice) {
        icon = @"mic.slash";
        status = @"Waiting for Wireless Mic Rx";
        detail = @"Connect the USB-C receiver";
    } else if (self.testing) {
        icon = @"checkmark.circle";
        status = @"Button test · Wireless Mic Rx connected";
        detail = self.message ?: @"Tap the pairing button · No recording";
    } else if (!installed || self.failed) {
        icon = @"exclamationmark.triangle";
        if (!installed) detail = @"Install Superwhisper to enable dictation";
    }
    if (self.failed && installed && permitted && self.message && !self.paused && self.activeDevice) {
        status = @"Couldn’t open Superwhisper";
        detail = self.message;
    }
    self.statusLine.title = status;
    self.detailLine.title = detail;
    self.permissionItem.hidden = permitted;
    self.pauseItem.title = self.paused ? @"Resume Button" : @"Pause Button";
    self.testItem.title = self.testing ? @"End Button Test" : @"Test Button Without Recording";
    self.testItem.enabled = self.testing || (self.activeDevice && !self.inFlight && permitted && !self.paused);
    self.settingsItem.enabled = installed && !self.inFlight && !self.testing;
    NSImage *image = [NSImage imageWithSystemSymbolName:icon accessibilityDescription:@"DJI Superwhisper"];
    image.template = YES;
    self.statusItem.button.image = image;
    self.statusItem.button.toolTip = [NSString stringWithFormat:@"DJI Superwhisper · %@\n%@", status, detail];
}

- (void)requestInputMonitoring {
    IOHIDRequestAccess(kIOHIDRequestTypeListenEvent);
    [self.workspace openURL:[NSURL URLWithString:
        @"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"]];
}

- (void)openSettings {
    [self sendToSuperwhisper:YES];
}

- (void)toggleTest {
    self.testing = !self.testing;
    self.message = nil;
    self.failed = NO;
    resetTap(&tap, self.activeDevice, seconds(mach_absolute_time()));
    [self refreshUI];
}

- (void)pollTick {
    if (self.paused || ![self hasInputMonitoring]) [self stopHID];
    else [self startHID];
    [self refreshUI];
}

- (void)togglePause {
    self.paused = !self.paused;
    [self pollTick];
}

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    self.testing = [NSProcessInfo.processInfo.arguments containsObject:@"--test-button"];
    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    self.statusItem.menu = [self buildMenu];
    [self pollTick];
    [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) {
        [self pollTick];
    }];
}

- (void)applicationWillTerminate:(NSNotification *)note {
    [self stopHID];
}

- (void)quitApp {
    [NSApp terminate:nil];
}
@end

#ifndef DJI_TEST
int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) AppDelegate *delegate = [AppDelegate new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
#endif
