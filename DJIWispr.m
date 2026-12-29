#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#import <IOKit/hid/IOHIDLib.h>
#import <IOKit/hidsystem/IOHIDLib.h>

static const uint32_t kDJIVendorID  = 0x2CA3; // DJI Technology Co., Ltd.
static const uint32_t kDJIProductID = 0x4011; // Wireless Mic Rx (DJI Mic Mini)
static const CFTimeInterval kDebounceSec = 0.25;
static NSString *const kShortcutPrefKey = @"shortcutIndex";

typedef struct {
    const char *label;
    CGKeyCode key;
    CGEventFlags flags;
} ShortcutPreset;

static const ShortcutPreset kPresets[] = {
    { "⌥ Space (Option + Space)",          49, kCGEventFlagMaskAlternate },
    { "⌃ ⌥ Space (Control + Option + Space)", 49, kCGEventFlagMaskControl | kCGEventFlagMaskAlternate },
    { "⌃ ⌥ D (Control + Option + D)",       2, kCGEventFlagMaskControl | kCGEventFlagMaskAlternate },
    { "⌘ ⇧ Space (Command + Shift + Space)", 49, kCGEventFlagMaskCommand | kCGEventFlagMaskShift },
};
static const NSInteger kPresetCount = (NSInteger)(sizeof(kPresets) / sizeof(kPresets[0]));

static void postShortcut(ShortcutPreset preset) {
    CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStatePrivate);
    if (!src) return;

    struct { CGKeyCode code; CGEventFlags flag; } mods[] = {
        { 59, kCGEventFlagMaskControl },
        { 58, kCGEventFlagMaskAlternate },
        { 56, kCGEventFlagMaskShift },
        { 55, kCGEventFlagMaskCommand },
    };

    CGEventFlags held = 0;
    for (int i = 0; i < 4; i++) {
        if (preset.flags & mods[i].flag) {
            held |= mods[i].flag;
            CGEventRef ev = CGEventCreateKeyboardEvent(src, mods[i].code, true);
            if (ev) {
                CGEventSetType(ev, kCGEventFlagsChanged);
                CGEventSetFlags(ev, held);
                CGEventPost(kCGHIDEventTap, ev);
                CFRelease(ev);
                usleep(6000);
            }
        }
    }

    CGEventRef down = CGEventCreateKeyboardEvent(src, preset.key, true);
    CGEventRef up   = CGEventCreateKeyboardEvent(src, preset.key, false);
    if (down && up) {
        CGEventSetFlags(down, preset.flags);
        CGEventSetFlags(up, preset.flags);
        CGEventPost(kCGHIDEventTap, down);
        usleep(12000);
        CGEventPost(kCGHIDEventTap, up);
        usleep(6000);
    }
    if (down) CFRelease(down);
    if (up)   CFRelease(up);

    for (int i = 3; i >= 0; i--) {
        if (preset.flags & mods[i].flag) {
            held &= ~mods[i].flag;
            CGEventRef ev = CGEventCreateKeyboardEvent(src, mods[i].code, false);
            if (ev) {
                CGEventSetType(ev, kCGEventFlagsChanged);
                CGEventSetFlags(ev, held);
                CGEventPost(kCGHIDEventTap, ev);
                CFRelease(ev);
                usleep(6000);
            }
        }
    }

    CFRelease(src);
}

@interface AppDelegate : NSObject <NSApplicationDelegate>
@property (strong) NSStatusItem *statusItem;
@property (strong) NSMenuItem *statusLine;
@property (strong) NSMenuItem *lastEventLine;
@property (strong) NSMenuItem *inputPermItem;
@property (strong) NSMenuItem *axPermItem;
@property (strong) NSMenuItem *testItem;
@property (strong) NSMenuItem *pauseItem;
@property (strong) NSArray<NSMenuItem *> *presetItems;
@property (strong) NSTimer *pollTimer;
@property (assign) IOHIDManagerRef hidManager;
@property (assign) IOHIDDeviceRef activeDevice;
@property (assign) BOOL paused;
@property (assign) BOOL hidSeized;
@property (assign) uint32_t activeUsageMask;
@property (assign) CFTimeInterval lastFireTime;
@property (assign) NSInteger shortcutIndex;
@property (copy) NSString *lastEventText;
@end

static void onDeviceMatched(void *ctx, IOReturn res, void *sender, IOHIDDeviceRef device) {
    if (res != kIOReturnSuccess) return;
    AppDelegate *app = (__bridge AppDelegate *)ctx;
    app.activeDevice = device;
    app.activeUsageMask = 0;
    [app performSelectorOnMainThread:@selector(refreshUI) withObject:nil waitUntilDone:NO];
}

static void onDeviceRemoved(void *ctx, IOReturn res, void *sender, IOHIDDeviceRef device) {
    AppDelegate *app = (__bridge AppDelegate *)ctx;
    if (app.activeDevice == device) {
        app.activeDevice = NULL;
        app.activeUsageMask = 0;
        [app performSelectorOnMainThread:@selector(refreshUI) withObject:nil waitUntilDone:NO];
    }
}

static void onInputValue(void *ctx, IOReturn res, void *sender, IOHIDValueRef value) {
    if (res != kIOReturnSuccess) return;
    AppDelegate *app = (__bridge AppDelegate *)ctx;
    if (app.paused) return;

    IOHIDElementRef elem = IOHIDValueGetElement(value);
    uint32_t page  = IOHIDElementGetUsagePage(elem);
    uint32_t usage = IOHIDElementGetUsage(elem);
    CFIndex pressed = IOHIDValueGetIntegerValue(value);

    // Consumer Control page (0x0C): Volume Up (0xE9), Volume Down (0xEA)
    if (page != 0x0C || (usage != 0xE9 && usage != 0xEA)) return;

    uint32_t bit = (usage == 0xE9) ? 1u : 2u;
    uint32_t prev = app.activeUsageMask;
    if (pressed) app.activeUsageMask |= bit;
    else         app.activeUsageMask &= ~bit;

    // Fire immediately on rising edge of union (0 -> non-zero) with debounce
    if (prev == 0 && app.activeUsageMask != 0) {
        CFTimeInterval now = CFAbsoluteTimeGetCurrent();
        if (now - app.lastFireTime >= kDebounceSec) {
            app.lastFireTime = now;
            ShortcutPreset preset = kPresets[app.shortcutIndex];
            NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
            fmt.dateFormat = @"HH:mm:ss";
            app.lastEventText = [NSString stringWithFormat:@"Last press: %@ (0x%02X)",
                                 [fmt stringFromDate:[NSDate date]], usage];
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
                postShortcut(preset);
            });
            [app performSelectorOnMainThread:@selector(refreshUI) withObject:nil waitUntilDone:NO];
        }
    }
}

@implementation AppDelegate

- (BOOL)hasInputMonitoring {
    return IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted;
}

- (BOOL)hasAccessibility {
    return AXIsProcessTrusted() || CGPreflightPostEventAccess();
}

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    NSInteger saved = [[NSUserDefaults standardUserDefaults] integerForKey:kShortcutPrefKey];
    self.shortcutIndex = (saved >= 0 && saved < kPresetCount) ? saved : 0;
    self.lastEventText = @"Last press: none yet";
    [self setupMenuBar];
    [self startHIDIfReady];
    [self refreshUI];

    // Lightweight 2s poll only to notice permission changes or recover seize
    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:2.0
                                                      target:self
                                                    selector:@selector(pollTick)
                                                    userInfo:nil
                                                     repeats:YES];
}

- (void)applicationWillTerminate:(NSNotification *)note {
    [self stopHID];
}

- (void)setupMenuBar {
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    NSMenu *menu = [[NSMenu alloc] init];

    self.statusLine = [[NSMenuItem alloc] initWithTitle:@"Starting..." action:nil keyEquivalent:@""];
    self.statusLine.enabled = NO;
    [menu addItem:self.statusLine];

    self.lastEventLine = [[NSMenuItem alloc] initWithTitle:self.lastEventText action:nil keyEquivalent:@""];
    self.lastEventLine.enabled = NO;
    [menu addItem:self.lastEventLine];

    [menu addItem:[NSMenuItem separatorItem]];

    self.inputPermItem = [[NSMenuItem alloc] initWithTitle:@"Grant Input Monitoring..."
                                                    action:@selector(requestInputMonitoring)
                                             keyEquivalent:@""];
    self.inputPermItem.target = self;
    [menu addItem:self.inputPermItem];

    self.axPermItem = [[NSMenuItem alloc] initWithTitle:@"Grant Accessibility..."
                                                 action:@selector(requestAccessibility)
                                          keyEquivalent:@""];
    self.axPermItem.target = self;
    [menu addItem:self.axPermItem];

    NSMenuItem *shortcutMenuParent = [[NSMenuItem alloc] initWithTitle:@"Hands-Free Shortcut"
                                                                action:nil
                                                         keyEquivalent:@""];
    NSMenu *shortcutSubmenu = [[NSMenu alloc] init];
    NSMutableArray<NSMenuItem *> *items = [NSMutableArray array];
    for (NSInteger i = 0; i < kPresetCount; i++) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@(kPresets[i].label)
                                                      action:@selector(selectPreset:)
                                               keyEquivalent:@""];
        item.target = self;
        item.tag = i;
        [shortcutSubmenu addItem:item];
        [items addObject:item];
    }
    self.presetItems = items;
    shortcutMenuParent.submenu = shortcutSubmenu;
    [menu addItem:shortcutMenuParent];

    [menu addItem:[NSMenuItem separatorItem]];

    self.testItem = [[NSMenuItem alloc] initWithTitle:@"Test Trigger"
                                               action:@selector(testTrigger)
                                        keyEquivalent:@""];
    self.testItem.target = self;
    [menu addItem:self.testItem];

    self.pauseItem = [[NSMenuItem alloc] initWithTitle:@"Pause"
                                                action:@selector(togglePause)
                                         keyEquivalent:@""];
    self.pauseItem.target = self;
    [menu addItem:self.pauseItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Quit DJIWispr"
                                                      action:@selector(quitApp)
                                               keyEquivalent:@"q"];
    quitItem.target = self;
    [menu addItem:quitItem];

    self.statusItem.menu = menu;
}

- (void)startHIDIfReady {
    if (self.paused || self.hidManager != NULL || ![self hasInputMonitoring]) return;

    IOHIDManagerRef mgr = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    NSDictionary *match = @{
        @(kIOHIDVendorIDKey): @(kDJIVendorID),
        @(kIOHIDProductIDKey): @(kDJIProductID),
        @(kIOHIDPrimaryUsagePageKey): @(0x0C),
        @(kIOHIDPrimaryUsageKey): @(0x01),
        @(kIOHIDTransportKey): @"USB",
    };
    IOHIDManagerSetDeviceMatching(mgr, (__bridge CFDictionaryRef)match);

    NSArray *elements = @[
        @{ @(kIOHIDElementUsagePageKey): @(0x0C), @(kIOHIDElementUsageKey): @(0xE9) },
        @{ @(kIOHIDElementUsagePageKey): @(0x0C), @(kIOHIDElementUsageKey): @(0xEA) },
    ];
    IOHIDManagerSetInputValueMatchingMultiple(mgr, (__bridge CFArrayRef)elements);

    void *ctx = (__bridge void *)self;
    IOHIDManagerRegisterDeviceMatchingCallback(mgr, onDeviceMatched, ctx);
    IOHIDManagerRegisterDeviceRemovalCallback(mgr, onDeviceRemoved, ctx);
    IOHIDManagerRegisterInputValueCallback(mgr, onInputValue, ctx);
    IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), kCFRunLoopCommonModes);

    IOReturn rc = IOHIDManagerOpen(mgr, kIOHIDOptionsTypeSeizeDevice);
    if (rc == kIOReturnSuccess) {
        self.hidManager = mgr;
        self.hidSeized = YES;
    } else {
        IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), kCFRunLoopCommonModes);
        CFRelease(mgr);
        self.hidSeized = NO;
    }
}

- (void)stopHID {
    if (self.hidManager) {
        IOHIDManagerUnscheduleFromRunLoop(self.hidManager, CFRunLoopGetMain(), kCFRunLoopCommonModes);
        IOHIDManagerClose(self.hidManager, kIOHIDOptionsTypeNone);
        CFRelease(self.hidManager);
        self.hidManager = NULL;
    }
    self.activeDevice = NULL;
    self.activeUsageMask = 0;
    self.hidSeized = NO;
}

- (void)pollTick {
    if (!self.paused && self.hidManager == NULL && [self hasInputMonitoring]) {
        [self startHIDIfReady];
    }
    [self refreshUI];
}

- (void)refreshUI {
    BOOL hasIn = [self hasInputMonitoring];
    BOOL hasAX = [self hasAccessibility];

    self.inputPermItem.hidden = hasIn;
    self.axPermItem.hidden = hasAX;
    self.lastEventLine.title = self.lastEventText;
    self.pauseItem.title = self.paused ? @"Resume" : @"Pause";

    for (NSMenuItem *item in self.presetItems) {
        item.state = (item.tag == self.shortcutIndex) ? NSControlStateValueOn : NSControlStateValueOff;
    }
    NSString *shortLabel = [@(kPresets[self.shortcutIndex].label) componentsSeparatedByString:@" ("].firstObject;
    self.testItem.title = [NSString stringWithFormat:@"Test Wispr Toggle (%@)", shortLabel];

    NSString *icon = @"mic.slash";
    NSString *status = @"Waiting for DJI Wireless Mic Rx...";

    if (self.paused) {
        icon = @"pause.circle";
        status = @"Paused";
    } else if (!hasIn || !hasAX) {
        icon = @"exclamationmark.triangle";
        status = !hasIn ? @"Needs Input Monitoring permission" : @"Needs Accessibility permission";
    } else if (self.activeDevice != NULL) {
        icon = @"mic.fill";
        status = [NSString stringWithFormat:@"DJI RX Connected → %@", shortLabel];
    } else if (!self.hidSeized) {
        icon = @"exclamationmark.triangle";
        status = @"HID busy (retrying...)";
    }

    self.statusLine.title = status;
    NSImage *img = [NSImage imageWithSystemSymbolName:icon accessibilityDescription:@"DJIWispr"];
    img.template = YES;
    self.statusItem.button.image = img;
}

- (void)selectPreset:(NSMenuItem *)sender {
    if (sender.tag >= 0 && sender.tag < kPresetCount) {
        self.shortcutIndex = sender.tag;
        [[NSUserDefaults standardUserDefaults] setInteger:self.shortcutIndex forKey:kShortcutPrefKey];
        [self refreshUI];
    }
}

- (void)requestInputMonitoring {
    IOHIDRequestAccess(kIOHIDRequestTypeListenEvent);
    [[NSWorkspace sharedWorkspace] openURL:
        [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"]];
}

- (void)requestAccessibility {
    NSDictionary *opts = @{ (__bridge id)kAXTrustedCheckOptionPrompt: @YES };
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)opts);
    [[NSWorkspace sharedWorkspace] openURL:
        [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
}

- (void)testTrigger {
    ShortcutPreset preset = kPresets[self.shortcutIndex];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
        postShortcut(preset);
    });
}

- (void)togglePause {
    self.paused = !self.paused;
    if (self.paused) [self stopHID];
    else             [self startHIDIfReady];
    [self refreshUI];
}

- (void)quitApp {
    [NSApp terminate:nil];
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        AppDelegate *delegate = [[AppDelegate alloc] init];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
