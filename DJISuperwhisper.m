#import <Cocoa/Cocoa.h>
#import <IOKit/hid/IOHIDLib.h>
#import <IOKit/hidsystem/IOHIDLib.h>
#import <mach/mach_time.h>
#import "Sources/Tap.h"
#import "Sources/Input.h"
#import "Sources/Modes.h"
#import "Sources/Menu.h"

#import "Sources/Send.h"

static double seconds(uint64_t ticks) {
    static mach_timebase_info_data_t scale;
    if (!scale.denom) mach_timebase_info(&scale);
    return (double)ticks * scale.numer / scale.denom / NSEC_PER_SEC;
}

@interface AppDelegate : NSObject <NSApplicationDelegate, NSMenuDelegate> {
    Tap tap;
    AXObserverRef focusObserver;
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
@property (strong) NSMenuItem *finishItem, *reviewItem;
@property BOOL finishEnabled, reviewEnabled, canPair;
@property double pendingUntil, reviewUntil;
@property NSUInteger gesture;
@property (strong) SendContext *first, *review;
- (NSUserDefaults *)options;
- (void)cancelGesture;
- (void)focusChanged;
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

static void changedFocus(AXObserverRef observer, AXUIElementRef element, CFStringRef notification, void *ctx) {
    [(__bridge AppDelegate *)ctx focusChanged];
}

@implementation AppDelegate

- (double)now { return seconds(mach_absolute_time()); }

- (void)stopWatching {
    if (!self.live) return;
    [self.workspace.notificationCenter removeObserver:self name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [self.workspace.notificationCenter removeObserver:self name:NSWorkspaceWillSleepNotification object:nil];
    if (focusObserver) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(focusObserver), kCFRunLoopCommonModes);
        CFRelease(focusObserver);
        focusObserver = NULL;
    }
}

- (void)watchFocus:(SendContext *)context {
    if (!self.live) return;
    [self stopWatching];
    [self.workspace.notificationCenter addObserver:self selector:@selector(activationChanged:)
        name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [self.workspace.notificationCenter addObserver:self selector:@selector(activationChanged:)
        name:NSWorkspaceWillSleepNotification object:nil];
    if (!context.composer || AXObserverCreate(context.pid, changedFocus, &focusObserver)) return;
    AXUIElementRef app = AXUIElementCreateApplication(context.pid);
    if (app) {
        AXObserverAddNotification(focusObserver, app, kAXFocusedUIElementChangedNotification, (__bridge void *)self);
        AXObserverAddNotification(focusObserver, app, kAXFocusedWindowChangedNotification, (__bridge void *)self);
        CFRelease(app);
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(focusObserver), kCFRunLoopCommonModes);
    }
}

- (void)activationChanged:(NSNotification *)note { [self focusChanged]; }

- (void)cancelGesture {
    self.gesture++;
    self.pendingUntil = self.reviewUntil = 0;
    self.first = self.review = nil;
    [self stopWatching];
    tap.down = 0;
    tap.latest = fmax(tap.latest, self.now);
}

- (void)receipt:(NSString *)message {
    NSUInteger command = ++self.commandNumber;
    self.message = message;
    self.failed = NO;
    [self refreshUI];
    if (self.live && !self.testing) [self after:8 run:^{
        if (self.commandNumber == command && !self.testing) {
            self.message = nil;
            [self refreshUI];
        }
    }];
}

- (void)focusChanged {
    if (!self.first && !self.review) return;
    [self cancelGesture];
    [self receipt:@"Focus changed · Check Superwhisper"];
}

- (SendContext *)context { return readContext(self.workspace, self.finishEnabled); }
- (BOOL)deliverFinish:(BOOL)finish pid:(pid_t)pid { return postSend(self.workspace, finish, pid); }
- (void)after:(double)delay run:(dispatch_block_t)block {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), block);
}

- (void)doubleTap {
    SendContext *first = self.first, *review = self.review;
    double expiry = self.reviewUntil, deadline = self.pendingUntil;
    [self cancelGesture]; // consume even if the second check or event creation fails
    SendContext *last = self.context;
    BOOL finish = first.capture == CaptureActive;
    NSString *reason = first.blockReason ?: last.blockReason;
    if (!reason && (!sameChat(first, last) || first.capture != last.capture ||
        last.capture == CaptureUnknown || self.now > deadline + 0.12))
        reason = @"Check chat and Superwhisper";
    if (!reason && finish) {
        if (!self.finishEnabled) reason = @"Finish & Send is off";
        else if (!first.shortcut || !last.shortcut) reason = @"Set Send to ⌃⌥⌘S";
    } else if (!reason) {
        if (!self.reviewEnabled) reason = @"Send After Review is off";
        else if (!sameChat(review, last) || self.now >= expiry)
            reason = @"Stop with a single tap first";
        else if (!last.characters || first.characters != last.characters || last.characters == review.characters)
            reason = @"Check pasted text · Send manually";
    }
    if (!reason && (![self hasInputMonitoring] || ![self deliverFinish:finish pid:last.pid]))
        reason = @"Check permissions and keyboard";
    [self receipt:reason ?: (finish ? @"Send shortcut posted · Check T3" : @"Return posted · Check T3")];
}

- (void)singleTap:(NSUInteger)gesture {
    if (gesture != self.gesture || !self.pendingUntil) return;
    double deadline = self.pendingUntil;
    SendContext *first = self.first;
    self.pendingUntil = 0;
    self.first = self.review = nil;
    self.reviewUntil = 0;
    [self stopWatching];
    if (self.paused || self.inFlight || self.testing || !self.activeDevice || ![self hasInputMonitoring]) {
        [self cancelGesture];
        return;
    }
    SendContext *last = self.context;
    if (tap.down || self.now > deadline + 0.12 || (first.access && !last.access) || !sameFocus(first, last)) {
        [self cancelGesture];
        [self receipt:@"Tap cancelled · Try again"];
        return;
    }
    // Hold a pre-paste baseline only for this command. It is armed by its
    // successful completion, and only if no cancellation intervened.
    if (self.reviewEnabled && sameChat(first, last) &&
        first.capture == CaptureActive && last.capture == CaptureActive) {
        self.review = last;
        [self watchFocus:last];
    }
    [self sendToSuperwhisper:NO];
}

- (void)completeStop:(BOOL)success {
    if (!self.review) return;
    if (!success || ![self hasInputMonitoring] || !sameChat(self.review, self.context)) {
        [self cancelGesture];
        return;
    }
    self.reviewUntil = self.now + 30;
    SendContext *armed = self.review;
    [self after:30 run:^{
        if (self.review == armed) {
            self.review = nil;
            self.reviewUntil = 0;
            if (!self.first) [self stopWatching];
        }
    }];
}

- (void)setActiveDevice:(IOHIDDeviceRef)device {
    if (_activeDevice != device && !self.inFlight && !self.failed) self.message = nil;
    [self cancelGesture];
    _activeDevice = device;
    resetTap(&tap, device, self.now);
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
    if (settings || mode || self.pendingUntil) [self cancelGesture];
    NSURL *target = self.targetURL;
    if (self.live) self.installedURL = target;
    if (!target) {
        [self cancelGesture];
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
            tap.latest = fmax(tap.latest, self.now);
            self.failed = error || ![app.bundleIdentifier isEqualToString:superwhisperID];
            if (self.review) [self completeStop:!self.failed && self.review.whisperPID == app.processIdentifier];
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
    if (self.paused || self.inFlight) return;
    BOOL pairing = self.testing || self.finishEnabled || self.reviewEnabled;
    Press press = readPress(&tap, device, page, usage, value, stamp, now, pairing,
                            self.pendingUntil > 0);
    if (press == DoublePress && !self.canPair) press = InvalidPress;
    if (press == NoPress) return;
    if (press == InvalidPress) {
        if (pairing && (self.pendingUntil || self.review)) {
            [self cancelGesture];
            [self receipt:@"Tap cancelled · Try again"];
        }
        return;
    }
    if (![self hasInputMonitoring]) {
        [self stopHID];
        [self refreshUI];
        return;
    }
    if (!pairing) {
        [self sendToSuperwhisper:NO];
        return;
    }
    if (press == DoublePress) {
        if (self.testing) {
            self.pendingUntil = 0;
            [self receipt:@"Double tap detected · No toggle sent"];
        } else [self doubleTap];
        return;
    }
    if (stamp - tap.start < 0.01) {
        [self cancelGesture];
        [self receipt:@"Press briefly, then release"];
        return;
    }
    self.canPair = stamp - tap.start <= 0.3;
    self.pendingUntil = stamp + pairWindow;
    if (self.testing) {
        [self receipt:@"Tap detected · No toggle sent"];
        return;
    }
    NSUInteger gesture = ++self.gesture;
    self.first = self.context;
    [self watchFocus:self.first];
    [self after:fmax(0, self.pendingUntil - self.now) run:^{ [self singleTap:gesture]; }];
}

- (void)loadOptions:(NSUserDefaults *)defaults {
    self.finishEnabled = [defaults boolForKey:finishKey];
    self.reviewEnabled = [defaults boolForKey:reviewKey];
}

- (void)changeOption:(NSMenuItem *)sender {
    [self cancelGesture];
    NSString *key = sender.representedObject;
    NSUserDefaults *defaults = self.options;
    [defaults setBool:![defaults boolForKey:key] forKey:key];
    [self loadOptions:defaults];
    self.message = nil;
    [self refreshUI];
}

- (NSUserDefaults *)options { return NSUserDefaults.standardUserDefaults; }

- (void)openAccessibility {
    [self cancelGesture];
    [self.workspace openURL:[NSURL URLWithString:
        @"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
}

- (void)doubleSetup {
    [self cancelGesture];
    showInfo(@"Double Tap in T3 Code",
        @"Use Test Button first. Some Mini firmware uses a double tap to switch connections. Leave both options off if the receiver misses taps.\n\n"
        @"On macOS 14.2 or later, choose Open Accessibility and allow DJI Superwhisper. Focus your T3 chat and release modifier keys. Single taps wait 0.4 seconds.\n\n"
        @"Finish & Send during dictation requires Superwhisper 3.4+ and Settings → Shortcuts → Send set to ⌃⌥⌘S. Superwhisper pastes and sends without review.\n\n"
        @"Send After Review posts Return. Stop with one tap, check the paste, then double tap within 30 seconds in the same chat.");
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
    NSMenuItem *doubleItem = addRow(menu, self, @"Double Tap", @"hand.tap", NULL, @"");
    NSMenu *actions = [NSMenu new];
    doubleItem.submenu = actions;
    doubleItem.enabled = YES;
    actions.autoenablesItems = NO;
    [actions addItem:[NSMenuItem sectionHeaderWithTitle:@"T3 Code chat only"]];
    self.finishItem = addRow(actions, self, @"Finish & Send", nil, @selector(changeOption:), @"");
    self.finishItem.representedObject = finishKey;
    self.finishItem.toolTip = @"While dictating, double tap to paste and send without review";
    self.reviewItem = addRow(actions, self, @"Send After Review", nil, @selector(changeOption:), @"");
    self.reviewItem.representedObject = reviewKey;
    self.reviewItem.toolTip = @"Stop with one tap. Review the pasted text, then double tap within 30 seconds.";
    [actions addItem:NSMenuItem.separatorItem];
    addRow(actions, self, @"Set Up Double Tap…", @"info.circle", @selector(doubleSetup), @"");
    addRow(actions, self, @"Open Accessibility…", @"lock.shield", @selector(openAccessibility), @"");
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
    NSString *status = @"USB receiver connected";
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
        status = @"USB receiver offline";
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
        if (self.message && (self.inputState == InputReceiver || self.finishEnabled || self.reviewEnabled)) detail = self.message;
    }
    if (self.finishItem.state != self.finishEnabled) self.finishItem.state = self.finishEnabled;
    if (self.reviewItem.state != self.reviewEnabled) self.reviewItem.state = self.reviewEnabled;
    setTitle(self.statusLine, status);
    setTitle(self.detailLine, detail);
    BOOL canInspect = self.activeDevice && permitted && installed && !self.inFlight &&
                      !self.failed && !self.paused && !self.testing && !self.message;
    if (canInspect != self.detailLine.enabled) {
        self.detailLine.action = canInspect ? @selector(openSettings) : NULL;
        self.detailLine.image = canInspect ? symbol(@"mic") : nil;
        self.detailLine.toolTip = canInspect ? @"Check the microphone in Superwhisper Settings → Sound" : nil;
        self.detailLine.enabled = canInspect;
    }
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
    alert.informativeText = @"In Superwhisper, open Dictate and choose a mode. Under “Activate for apps”, add the apps or websites where you want to use it. Superwhisper switches modes when you dictate.";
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
    [self cancelGesture];
    self.testing = !self.testing;
    self.message = nil;
    self.failed = NO;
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
    [self loadOptions:self.options];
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
