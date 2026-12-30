#import <Cocoa/Cocoa.h>
#import <IOKit/hid/IOHIDLib.h>
#import <IOKit/hidsystem/IOHIDLib.h>
#import <mach/mach_time.h>
#import "Sources/Tap.h"
#import "Sources/Input.h"
#import "Sources/Modes.h"
#import "Sources/Menu.h"

static NSString *const superwhisperID = @"com.superduper.superwhisper";

static double seconds(uint64_t ticks) {
    static mach_timebase_info_data_t scale;
    if (!scale.denom) mach_timebase_info(&scale);
    return (double)ticks * scale.numer / scale.denom / NSEC_PER_SEC;
}

@interface AppDelegate : NSObject <NSApplicationDelegate, NSMenuDelegate> {
    Tap tap;
}
@property (strong) NSStatusItem *statusItem;
@property (strong) NSMenuItem *statusLine, *detailLine, *permissionItem, *pauseItem, *testItem, *settingsItem;
@property (strong) NSMenuItem *retryItem, *modeItem, *loginItem;
@property (copy) NSString *displayedIcon;
@property InputState inputState;
@property SMAppServiceStatus loginStatus;
@property BOOL live, checking, loginBusy, loadingModes, tracking;
@property NSUInteger commandNumber, loginRevision;
@property (strong) NSURL *installedURL;
@property (copy) NSArray<NSDictionary *> *modes;
@property (copy) NSArray<NSDictionary *> *documentsModes;
@property BOOL modesDirty;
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
    NSURL *url = [NSURL URLWithString:settings ? @"superwhisper://settings" : @"superwhisper://record"];
    [self openCommand:url];
}

- (void)selectMode:(NSMenuItem *)sender {
    [self openCommand:modeURL(sender.representedObject)];
}

- (void)openCommand:(NSURL *)url {
    BOOL settings = [url.host isEqual:@"settings"];
    BOOL mode = [url.host isEqual:@"mode"];
    if (!url || self.inFlight || self.testing || (!settings && !mode && self.paused)) return;
    NSURL *target = self.targetURL;
    if (self.live) self.installedURL = target;
    if (!target) {
        self.failed = YES;
        self.message = nil;
        [self refreshUI];
        return;
    }
    NSUInteger command = ++self.commandNumber;
    self.inFlight = YES;
    self.failed = NO;
    self.message = settings ? @"Opening settings…" : mode ? @"Switching mode…" : @"Sending toggle…";
    [self refreshUI];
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
            else {
                self.message = settings ? nil : mode ? @"Mode request sent" : @"Toggle sent · Check Superwhisper";
                if (self.message) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC),
                    dispatch_get_main_queue(), ^{
                        if (self.commandNumber == command && !self.testing) {
                            self.message = nil;
                            [self refreshUI];
                        }
                    });
            }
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
    menu.delegate = self;
    menu.minimumWidth = 252;
    self.statusLine = [NSMenuItem sectionHeaderWithTitle:@"Wireless Mic Rx"];
    [menu addItem:self.statusLine];
    self.detailLine = addRow(menu, self, @"Checking input…", nil, NULL, @"");
    self.permissionItem = addRow(menu, self, @"Open Input Monitoring…", @"lock.shield", @selector(requestInputMonitoring), @"");
    [menu addItem:NSMenuItem.separatorItem];
    self.testItem = addRow(menu, self, @"Test Button", @"button.programmable", @selector(toggleTest), @"t");
    self.testItem.toolTip = @"Check the pairing button without recording";
    self.pauseItem = addRow(menu, self, @"Pause Button", @"pause", @selector(togglePause), @"p");
    self.retryItem = addRow(menu, self, @"Retry Connection", @"arrow.clockwise", @selector(retry), @"r");
    [menu addItem:NSMenuItem.separatorItem];
    self.modeItem = addRow(menu, self, @"Superwhisper Mode", @"square.stack", NULL, @"");
    self.modeItem.submenu = [NSMenu new];
    self.modeItem.submenu.autoenablesItems = NO;
    [self rebuildModes];
    self.settingsItem = addRow(menu, self, @"Superwhisper Settings…", @"slider.horizontal.3", @selector(openSettings), @",");
    self.loginItem = addRow(menu, self, @"Launch at Login", nil, @selector(changeLogin), @"");
    [menu addItem:NSMenuItem.separatorItem];
    addRow(menu, self, @"About DJI Superwhisper", @"info.circle", @selector(about), @"");
    addRow(menu, self, @"Quit DJI Superwhisper", @"power", @selector(quitApp), @"q");
    return menu;
}

- (void)refreshUI {
    BOOL permitted = [self hasInputMonitoring];
    BOOL installed = (self.live ? self.installedURL : self.targetURL) != nil;
    if (installed && !self.message && self.failed) self.failed = NO;
    NSString *icon = @"transmitter";
    NSString *status = @"Wireless Mic Rx · Connected";
    NSString *detail;
    switch (self.inputState) {
        case InputReceiver: detail = @"Input · Wireless Mic Rx"; break;
        case InputMismatch: detail = @"Different mic selected"; break;
        case InputUnavailable: detail = @"Selected mic unavailable"; break;
        default: detail = @"Check input in Superwhisper"; break;
    }
    if (self.paused) {
        icon = @"pause.circle";
        status = @"Button paused";
        detail = @"Resume to reconnect";
    } else if (!permitted) {
        icon = @"exclamationmark.triangle";
        status = @"Input Monitoring required";
        detail = @"Allow access to the button";
    } else if (!self.hidManager) {
        icon = @"exclamationmark.triangle";
        status = @"Receiver busy · Retrying…";
        detail = @"Quit other button apps";
    } else if (!self.activeDevice) {
        icon = @"mic.slash";
        status = @"Wireless Mic Rx · Offline";
        detail = @"Connect the USB-C receiver";
    } else if (self.testing) {
        icon = @"checkmark.circle";
        status = @"Wireless Mic Rx · Button test";
        detail = self.message ?: @"Tap the button · No recording";
    } else if (!installed || self.failed) {
        icon = @"exclamationmark.triangle";
        detail = installed ? @"Couldn’t open Superwhisper" : @"Install Superwhisper";
    } else {
        if (self.inputState == InputMismatch || self.inputState == InputUnavailable)
            icon = @"exclamationmark.triangle";
        if (self.message && self.inputState == InputReceiver) detail = self.message;
    }
    setTitle(self.statusLine, status);
    setTitle(self.detailLine, detail);
    setHidden(self.permissionItem, permitted);
    NSString *pause = self.paused ? @"Resume Button" : @"Pause Button";
    if (![self.pauseItem.title isEqual:pause]) {
        self.pauseItem.title = pause;
        self.pauseItem.image = symbol(self.paused ? @"play" : @"pause");
    }
    setTitle(self.testItem, self.testing ? @"End Button Test" : @"Test Button");
    setEnabled(self.testItem, self.testing || (self.activeDevice && !self.inFlight && permitted && !self.paused));
    setEnabled(self.retryItem, permitted && !self.paused && !self.inFlight);
    setEnabled(self.settingsItem, installed && !self.inFlight && !self.testing);
    setEnabled(self.modeItem, self.settingsItem.enabled && !self.loadingModes);
    BOOL approval = self.loginStatus == SMAppServiceStatusRequiresApproval;
    setTitle(self.loginItem, approval ? @"Approve Login in Settings…" : @"Launch at Login");
    NSControlStateValue check = self.loginStatus == SMAppServiceStatusEnabled ? NSControlStateValueOn :
        approval ? NSControlStateValueMixed : NSControlStateValueOff;
    if (self.loginItem.state != check) self.loginItem.state = check;
    setEnabled(self.loginItem, !self.loginBusy);
    if (![self.displayedIcon isEqual:icon]) {
        self.displayedIcon = icon;
        self.statusItem.button.image = [icon isEqual:@"transmitter"] ? transmitter() : symbol(icon);
    }
    NSString *tip = [NSString stringWithFormat:@"DJI Superwhisper · %@\n%@", status, detail];
    if (![self.statusItem.button.toolTip isEqual:tip]) self.statusItem.button.toolTip = tip;
}

- (void)about {
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    showInfo([NSString stringWithFormat:@"DJI Superwhisper %@", version],
        @"Adapted from dji-wispr by Phua Kuan Yu (@phuaky).\n\nInspired by dji-vibe-mic by Yang Xiao (@Misakago), shaanguan/mickey and josh-vincent/dji-mic-mini.\n\nMIT License · Copyright © 2026 Phua Kuan Yu");
}

- (void)retry {
    if (self.paused || self.inFlight) return;
    [self stopHID];
    [self checkEnvironmentIncludingModes:YES];
    self.failed = NO;
    self.message = nil;
    [self pollTick];
}

- (void)setupRules {
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Choose a mode for each app";
    alert.informativeText = @"In Superwhisper Settings, open Modes and edit a mode. Under “Activate for apps”, add the apps that should use it. Superwhisper applies these rules when you dictate.";
    [alert addButtonWithTitle:@"Open Settings"];
    [alert addButtonWithTitle:@"Cancel"];
    [NSApp activate];
    if ([alert runModal] == NSAlertFirstButtonReturn) [self openSettings];
}

- (void)rebuildModes {
    NSMenu *menu = self.modeItem.submenu;
    [menu removeAllItems];
    NSMutableSet *keys = [NSMutableSet set];
    for (NSArray *source in @[self.modes ?: @[], self.documentsModes ?: @[]]) {
        for (NSDictionary *choice in source) {
            if ([keys containsObject:choice[@"key"]]) continue;
            [keys addObject:choice[@"key"]];
            NSMenuItem *row = addRow(menu, self, choice[@"name"], nil, @selector(selectMode:), @"");
            row.representedObject = choice[@"key"];
        }
    }
    if (!keys.count) addRow(menu, self, @"No dictation modes found", nil, NULL, @"");
    [menu addItem:NSMenuItem.separatorItem];
    addRow(menu, self, @"Load from Documents…", @"folder", @selector(loadDocuments), @"");
    addRow(menu, self, @"Set Up App Rules…", @"app.badge", @selector(setupRules), @"");
    self.modesDirty = NO;
}

- (void)loadDocuments {
    if (self.loadingModes) return;
    self.loadingModes = YES;
    [self refreshUI];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *modes = readModes([NSHomeDirectory() stringByAppendingPathComponent:@"Documents/superwhisper/modes"]);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.loadingModes = NO;
            self.documentsModes = modes;
            self.modesDirty = YES;
            if (!self.tracking) [self rebuildModes];
            [self refreshUI];
            if (!modes.count) showInfo(@"No modes loaded", @"Check ~/Documents/superwhisper/modes and allow Documents access in System Settings → Privacy & Security → Files & Folders. Then try again.");
        });
    });
}

- (void)menuWillOpen:(NSMenu *)menu {
    self.tracking = YES;
    [self checkEnvironmentIncludingModes:YES];
}

- (void)menuDidClose:(NSMenu *)menu {
    self.tracking = NO;
    if (self.modesDirty) [self rebuildModes];
}

- (void)checkEnvironmentIncludingModes:(BOOL)includeModes {
    if (!self.live || self.checking) return;
    self.checking = YES;
    NSUInteger revision = self.loginRevision;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSURL *target = self.targetURL;
        InputState input = target ? checkInput(superwhisperID) : InputUnknown;
        SMAppServiceStatus login = SMAppService.mainAppService.status;
        NSArray *modes = nil;
        if (includeModes) modes = readModes([NSHomeDirectory() stringByAppendingPathComponent:@"superwhisper/modes"]) ?: @[];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.checking = NO;
            self.installedURL = target;
            self.inputState = input;
            if (!self.loginBusy && self.loginRevision == revision) self.loginStatus = login;
            if (modes && ![self.modes isEqual:modes]) {
                self.modes = modes;
                self.modesDirty = YES;
                if (!self.tracking) [self rebuildModes];
            }
            [self refreshUI];
        });
    });
}

- (void)changeLogin {
    if (self.loginBusy) return;
    if (self.loginStatus == SMAppServiceStatusRequiresApproval) {
        [SMAppService openSystemSettingsLoginItems];
        return;
    }
    self.loginBusy = YES;
    [self refreshUI];
    BOOL disable = self.loginStatus == SMAppServiceStatusEnabled;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SMAppService *service = SMAppService.mainAppService;
        NSError *error = nil;
        BOOL success = disable ? [service unregisterAndReturnError:&error] : [service registerAndReturnError:&error];
        SMAppServiceStatus status = service.status;
        dispatch_async(dispatch_get_main_queue(), ^{
            self.loginBusy = NO;
            self.loginRevision++;
            self.loginStatus = status;
            [self refreshUI];
            if (status == SMAppServiceStatusRequiresApproval) [SMAppService openSystemSettingsLoginItems];
            else if (!success) showInfo(@"Couldn’t change Launch at Login",
                error.localizedDescription ?: @"Check Login Items in System Settings and try again.");
        });
    });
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
    self.live = YES;
    [self checkEnvironmentIncludingModes:YES];
    self.testing = [NSProcessInfo.processInfo.arguments containsObject:@"--test-button"];
    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    self.statusItem.menu = [self buildMenu];
    [self pollTick];
    [NSTimer scheduledTimerWithTimeInterval:10 repeats:YES block:^(NSTimer *timer) {
        [self checkEnvironmentIncludingModes:NO];
    }];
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
