#define DJI_TEST
#import "../DJISuperwhisper.m"
#include <assert.h>

@interface ButtonSpy : NSObject
@property int writes;
@property (nonatomic, strong) NSImage *image;
@property (copy) NSString *toolTip;
@end
@implementation ButtonSpy
- (id)button { return self; }
- (void)setImage:(NSImage *)image { _image = image; self.writes++; }
@end

@interface MenuFixture : AppDelegate
@property int starts, stops;
@property BOOL denied, missingApp, busy;
@property int requests;
@property (strong) NSURL *revealed;
@property double clock;
@property (copy) dispatch_block_t timer;
@property (strong) NSMutableDictionary *saved;
@end
@implementation MenuFixture
- (instancetype)init {
    if ((self = [super init])) {
        self.saved = [NSMutableDictionary dictionary];
        self.usb = SetupUSBDetected;
        self.clock = 1;
    }
    return self;
}
- (double)now { return self.clock; }
- (void)openMonitoringPane { self.requests++; }
- (void)revealBundle:(NSURL *)url { self.revealed = url; }
- (NSWorkspace *)workspace { abort(); }
- (void)loadDocuments { abort(); }
- (void)about { abort(); }
- (void)doubleSetup { abort(); }
- (void)setupRules { abort(); }
- (SendContext *)context { return [SendContext new]; }
- (BOOL)deliverFinish:(BOOL)finish pid:(pid_t)pid { abort(); }
- (void)after:(double)delay run:(dispatch_block_t)block { self.timer = block; }
- (void)press:(long)value at:(double)stamp {
    self.clock = stamp;
    [self handleDevice:self.activeDevice page:12 usage:0xE9 value:value stamp:stamp now:stamp];
}
- (NSUserDefaults *)options { return (NSUserDefaults *)self; }
- (BOOL)boolForKey:(NSString *)key { return [self.saved[key] boolValue]; }
- (void)setBool:(BOOL)value forKey:(NSString *)key { self.saved[key] = @(value); }
- (BOOL)hasInputMonitoring { return !self.denied; }
- (void)startHID {
    if (self.hidManager || self.busy || self.usb != SetupUSBDetected) return;
    self.starts++;
    self.hidManager = (IOHIDManagerRef)(__bridge void *)self;
    self.activeDevice = (IOHIDDeviceRef)(__bridge void *)self;
}
- (void)stopHID {
    self.stops++;
    self.hidManager = NULL;
    self.activeDevice = NULL;
}
- (void)openCommand:(NSURL *)url { abort(); }
- (NSURL *)targetURL { return self.missingApp ? nil : [NSURL fileURLWithPath:@"/fake.app"]; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        MenuFixture *app = [MenuFixture new];
        ButtonSpy *spy = [ButtonSpy new];
        app.statusItem = (NSStatusItem *)spy;
        app.inputState = InputReceiver;
        NSMenu *menu = [app buildMenu];
        menu.font = [NSFont menuFontOfSize:20];
        [app pollTick];
        assert(spy.image && menu.numberOfItems && app.testItem.enabled);
        spy.writes = 0;
        for (int i = 0; i < 20; i++) [app refreshUI];
        if (spy.writes) {
            fprintf(stderr, "Expected no idle image writes, got %d\n", spy.writes);
            return 1;
        }
        [app toggleTest];
        assert(spy.writes == 1 && app.settingsItem.enabled);
        puts("ok - identical refreshes leave the image alone and test mode changes it once");
        assert(!app.modeItem.enabled && app.settingsItem.enabled && !app.detailLine.enabled);
        [app toggleTest];
        assert(app.modeItem.enabled && app.settingsItem.enabled);
        assert([app.detailLine.title containsString:@"Wireless Mic Rx"]);
        app.inputState = InputMismatch;
        [app refreshUI];
        assert([app.detailLine.title containsString:@"Different"]);
        assert(app.detailLine.enabled && app.detailLine.action == @selector(openSettings));
        app.inputState = InputUnavailable;
        [app refreshUI];
        assert([app.detailLine.title containsString:@"unavailable"]);
        app.inputState = InputUnknown;
        [app refreshUI];
        assert([app.detailLine.title containsString:@"Check"]);
        puts("ok - connected button does not imply the selected microphone is correct");

        NSInteger testIndex = [menu indexOfItem:app.testItem];
        NSInteger retryIndex = [menu indexOfItem:app.retryItem];
        assert(testIndex >= 0 && retryIndex > testIndex);
        [menu performActionForItemAtIndex:retryIndex];
        assert(app.stops == 1 && app.starts == 2 && app.activeDevice);
        [menu performActionForItemAtIndex:[menu indexOfItem:app.pauseItem]];
        assert(app.paused && !app.activeDevice && !app.retryItem.enabled);
        [menu performActionForItemAtIndex:[menu indexOfItem:app.pauseItem]];
        assert(!app.paused && app.activeDevice && app.testItem.enabled);
        assert([menu indexOfItem:app.testItem] == testIndex && [menu indexOfItem:app.retryItem] == retryIndex);
        assert(menu.size.width < 480);
        puts("ok - 20 pt menu actions retry, pause and resume without commands or reordering");
        app.inputState = InputReceiver;
        app.denied = YES;
        [app pollTick];
        assert([app.detailLine.title containsString:@"Wireless Mic Rx"]);
        assert([app respondsToSelector:@selector(applicationShouldHandleReopen:hasVisibleWindows:)]);
        [app pollTick];
        assert(!app.permissionItem.hidden && !app.retryItem.enabled && app.testItem.enabled);
        app.denied = NO;
        [app pollTick];
        assert(app.permissionItem.hidden && app.retryItem.enabled && app.testItem.enabled);
        puts("ok - permission loss and recovery without requesting access");

        app.activeDevice = NULL;
        [app refreshUI];
        assert([app.statusLine.title containsString:@"offline"] && !app.paused && !app.detailLine.enabled);
        app.activeDevice = (IOHIDDeviceRef)(__bridge void *)app;
        [app refreshUI];
        assert([app.statusLine.title containsString:@"connected"] && app.detailLine.enabled);
        puts("ok - disconnected and paused states stay distinct and input settings recover");

        [app showDevice];
        for (SetupUSB usb = SetupUSBUnknown; usb <= SetupUSBMultiple; ++usb) {
            app.usb = usb;
            [app refreshUI];
            NSString *expected = usb == SetupUSBDetected ? @"Connected" :
                usb == SetupUSBMissing ? @"Disconnected" : @"Unverified";
            assert([app.buttonRow.value.stringValue isEqual:expected]);
        }
        [app pollTick];
        assert(!app.activeDevice);
        app.usb = SetupUSBDetected;
        [app pollTick];
        assert(app.activeDevice && [app.buttonRow.value.stringValue isEqual:@"Connected"]);
        puts("ok - stale HID state cannot verify a missing, unknown or ambiguous receiver");
        app.loginStatus = SMAppServiceStatusRequiresApproval;
        [app refreshUI];
        assert(!app.loginItem.state && [app.loginLabel.stringValue containsString:@"Approve"]);
        app.loginStatus = SMAppServiceStatusEnabled;
        [app refreshUI];
        assert(app.loginItem.state == NSControlStateValueOn);
        app.loginStatus = SMAppServiceStatusNotRegistered;
        [app refreshUI];
        assert(app.loginItem.state == NSControlStateValueOff);
        puts("ok - OS login status maps to approval, enabled and disabled");

        app.modes = @[@{@"name": @"Home", @"key": @"same"}];
        app.documentsModes = @[@{@"name": @"Older", @"key": @"same"}, @{@"name": @"Notes", @"key": @"notes"}];
        [app rebuildModes];
        NSArray *rows = app.modeItem.submenu.itemArray;
        assert([rows[0] isKindOfClass:NSMenuItem.class] && [[rows[0] title] isEqual:@"Home"]);
        assert([[rows[1] representedObject] isEqual:@"notes"] && [rows[2] isSeparatorItem]);
        puts("ok - current modes take precedence over duplicate Documents keys");
        app.saved = [NSMutableDictionary dictionary];
        [app showTab:ButtonTab];
        assert(![menu itemWithTitle:@"Double Tap"] && app.finishItem.enabled && app.reviewItem.enabled);
        assert(!app.finishItem.state && !app.reviewItem.state && app.accessibilityButton.hidden);
        spy.writes = 0;
        [app.finishItem performClick:nil];
        assert(app.finishItem.state && !app.reviewItem.state && !app.accessibilityButton.hidden);
        [app.reviewItem performClick:nil];
        assert(app.finishItem.state && app.reviewItem.state);
        [app.finishItem performClick:nil];
        assert(!app.finishItem.state && app.reviewItem.state);
        assert(!spy.writes && app.saved.count == 2 && menu.size.width < 480);
        puts("ok - Button switches independently persist without rewriting the icon");
        [app.setupWindow close];

        app = [MenuFixture new];
        menu = [app buildMenu];
        [app beginSessionAtLogin:YES testButton:NO];
        [app menuWillOpen:menu];
        [app menuDidClose:menu];
        assert(!app.setupWindow && !app.saved.count);
        [app applicationShouldHandleReopen:NSApp hasVisibleWindows:NO];
        NSWindow *window = app.setupWindow;
        assert(window && !window.visible && app.tabs.selectedSegment == DeviceTab);
        [app applicationShouldHandleReopen:NSApp hasVisibleWindows:YES];
        assert(window == app.setupWindow);
        puts("ok - quiet login and menu tracking, reopen reuses one window");
        app.denied = YES;
        app.inputState = InputReceiver;
        [app pollTick];
        assert([app.micRow.value.stringValue isEqual:@"Wireless Mic Rx"] && !app.requests);
        [app.helpButton performClick:nil];
        assert(app.plan.step == SetupPermissionHelp && !app.requests);
        [app.helpButton performClick:nil];
        assert([app.revealed isEqual:NSBundle.mainBundle.bundleURL]);
        [app.monitorButton performClick:nil];
        assert(app.requests == 1);
        [app.primaryButton performClick:nil];
        assert(app.requests == 1 && app.plan.step == SetupPermissionHelp);
        [window close];
        MenuFixture *next = [MenuFixture new];
        next.saved = app.saved;
        next.denied = YES;
        [next buildMenu];
        [next beginSessionAtLogin:NO testButton:NO];
        assert(next.setupOpen && next.plan.step == SetupPermissionHelp && !next.requests);
        next.denied = NO;
        [next windowDidBecomeKey:[NSNotification notificationWithName:NSWindowDidBecomeKeyNotification object:next.setupWindow]];
        assert(!next.helpRequested && ![next.saved[helpKey] boolValue] && !next.requests);
        [next.setupWindow close];
        puts("ok - explicit permission help survives relaunch, recovery clears it without a request");

        app.denied = NO;
        [app pollTick];
        app.finishEnabled = YES;
        [app press:1 at:2]; [app press:0 at:2.05];
        assert(app.pendingUntil && app.timer);
        [app showDevice];
        app.timer();
        assert(!app.pendingUntil);
        [app press:1 at:3]; [app press:0 at:3.05];
        assert(!app.pendingUntil && !app.message);
        [app.primaryButton performClick:nil];
        assert(app.testing && app.tabs.selectedSegment == PracticeTab);
        [app press:1 at:4]; [app press:0 at:4.05];
        assert([app.message containsString:@"Tap detected"]);
        [app showTab:ButtonTab];
        assert(!app.testing && !app.pendingUntil);
        [app showPractice];
        [app press:1 at:5];
        [app.doneButton performClick:nil];
        assert(!app.testing && !app.setupOpen);
        [app press:0 at:5.05];
        assert(!app.pendingUntil);
        puts("ok - setup and Practice drain deferred taps, pairs and partial presses");
        app = [MenuFixture new];
        app.usb = SetupUSBMissing;
        app.denied = YES;
        app.textSize = 20;
        [app buildMenu];
        [app pollTick];
        [app showPractice];
        assert([app.setupWindow.defaultButtonCell image] && !app.doneButton.keyEquivalent.length);
        assert(app.transmitterButton.enabled && app.transmitterButton.image &&
               app.transmitterButton.accessibilityLabel.length && [app.transmitterButton.keyEquivalent isEqual:@"\r"]);
        NSImageView *confirmation = app.usbCheck;
        assert(confirmation && confirmation.hidden);
        assert(app.practiceReceipt.frame.size.width >= 0.65 * app.setupWindow.contentView.bounds.size.width);
        NSString *offline = app.practiceReceipt.stringValue;
        assert([offline containsString:@"receiver"]);
        [app.transmitterButton performClick:nil];
        [app pollTick];
        assert([app.demoReceipt.stringValue containsString:@"stop"] && [app.practiceReceipt.stringValue isEqual:offline]);
        app.usb = SetupUSBDetected;
        [app pollTick];
        assert([app.practiceReceipt.stringValue containsString:@"Device"]);
        [app.transmitterButton performClick:nil];
        assert([app.demoReceipt.stringValue containsString:@"complete"]);
        [app.doubleDemoButton performClick:nil];
        assert([app.demoReceipt.stringValue containsString:@"Double tap"] && !app.message && !app.pendingUntil);
        assert(!app.requests && !app.saved.count && !app.finishEnabled && !app.reviewEnabled);
        puts("ok - 20 pt offline illustration, Return and double demo work without USB or access");

        app.denied = NO;
        [app pollTick];
        NSString *waiting = app.practiceReceipt.stringValue;
        assert([waiting containsString:@"pairing button"]);
        [app simulateTap];
        assert([app.practiceReceipt.stringValue isEqual:waiting] && !app.pendingUntil && confirmation.hidden);
        [app press:0 at:1.05];
        assert(confirmation.hidden && !app.pendingUntil && !app.usbStarted);
        [app press:1 at:1.1]; [app press:0 at:1.105];
        assert(!confirmation.hidden && app.pendingUntil && app.timer);
        app.clock = 1.51;
        app.timer();
        assert(app.usbStarted && [app.practiceReceipt.stringValue containsString:@"stop"]);
        app.usb = SetupUSBMissing; [app pollTick];
        app.usb = SetupUSBDetected; [app pollTick];
        assert(confirmation.hidden && !app.usbStarted);
        puts("ok - a 5 ms USB pulse verifies Practice, an orphan release never does");
        [app press:1 at:2]; [app press:0 at:2.05];
        assert([app.practiceReceipt.stringValue containsString:@"Tap detected"] && app.timer && !confirmation.hidden);
        [app simulateTap];
        [app press:1 at:2.2]; [app press:0 at:2.25];
        app.clock = 2.5;
        app.timer();
        assert(!app.pendingUntil && [app.practiceReceipt.stringValue containsString:@"Double tap detected"]);
        assert([app.demoReceipt.stringValue containsString:@"complete"]);
        [app press:1 at:3];
        [app handleDevice:app.activeDevice page:12 usage:0xEA value:1 stamp:3 now:3];
        [app press:0 at:3.05];
        assert(!app.pendingUntil);
        app.clock = 3.05;
        [app handleDevice:app.activeDevice page:12 usage:0xEA value:0 stamp:3.05 now:3.05];
        [app press:1 at:3.07]; [app press:0 at:3.09];
        app.clock = 3.46;
        app.timer();
        assert(!app.pendingUntil && [app.practiceReceipt.stringValue containsString:@"stop"]);
        [app simulateDoubleTap];
        assert([app.practiceReceipt.stringValue containsString:@"stop"]);
        [app press:1 at:4]; [app press:0 at:4.05];
        app.clock = 4.46;
        app.timer();
        assert([app.practiceReceipt.stringValue containsString:@"complete"]);
        puts("ok - independent USB and demo receipts, overlapping usages, bounce and double without phantom start");

        for (int exit = 0; exit < 7; exit++) {
            double t = 5 + exit;
            [app press:1 at:t]; [app press:0 at:t+.05];
            assert(app.pendingUntil);
            dispatch_block_t stale = app.timer;
            switch (exit) {
                case 0: [app showDevice]; [app showPractice]; break;
                case 1: [app.setupWindow close]; assert(!app.setupOpen); [app showPractice]; break;
                case 2: [app togglePause]; [app togglePause]; break;
                case 3: app.usb = SetupUSBMissing; [app pollTick]; app.usb = SetupUSBDetected; [app pollTick]; break;
                case 4: app.denied = YES; [app pollTick]; app.denied = NO; [app pollTick]; break;
                case 5: app.denied = YES; [app refreshUI]; app.denied = NO; [app refreshUI]; break;
                case 6: app.usb = SetupUSBMultiple; [app refreshUI]; app.usb = SetupUSBDetected; [app refreshUI]; break;
            }
            assert(!app.pendingUntil);
            stale();
            assert([app.practiceReceipt.stringValue isEqual:waiting] && !app.message && confirmation.hidden);
        }
        [app.doneButton performClick:nil];
        assert(!app.setupOpen && !app.testing && !app.saved.count);
        puts("ok - tab, close, pause, disconnect and permission loss invalidate delayed USB feedback");

        NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass
            eventID:kAEOpenApplication targetDescriptor:NSAppleEventDescriptor.currentProcessDescriptor
            returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
        assert(!isBackgroundLaunch(event) && !isBackgroundLaunch(nil));
        [event setParamDescriptor:[NSAppleEventDescriptor descriptorWithEnumCode:keyAELaunchedAsLogInItem] forKeyword:keyAEPropData];
        assert(isBackgroundLaunch(event));
        MenuFixture *cli = [MenuFixture new];
        [cli buildMenu];
        [cli beginSessionAtLogin:NO testButton:YES];
        assert(cli.testing && !cli.setupWindow);
        [cli press:1 at:2]; [cli press:0 at:2.05];
        assert([cli.detailLine.title containsString:@"Tap detected"]);
        [cli endPractice];
        assert(!cli.testing && !cli.pendingUntil);
        puts("ok - login event detection and --test-button receipt without a window");
        for (int order = 0; order < 3; order++) {
            MenuFixture *plug = [MenuFixture new];
            [plug buildMenu]; [plug pollTick]; [plug showPractice];
            // A fast replug can happen entirely between two inventory polls.
            static int previous;
            IOHIDDeviceRef old = (IOHIDDeviceRef)&previous;
            IOHIDDeviceRef current = plug.activeDevice;
            plug.activeDevice = old;
            [plug press:1 at:2]; [plug press:0 at:2.005];
            dispatch_block_t stale = plug.timer;
            void *ctx = (__bridge void *)plug;
            if (order != 2) matched(ctx, kIOReturnSuccess, plug.hidManager, current);
            if (order != 1) removed(ctx, kIOReturnSuccess, plug.hidManager, old);
            plug.clock = 4; [plug pollTick];
            assert(plug.activeDevice == current && !plug.pendingUntil && !plug.usbVerified);
            assert(stale); stale();
            assert(!plug.usbStarted);
            [plug handleDevice:old page:12 usage:0xea value:0 stamp:4.1 now:4.1];
            [plug press:1 at:5]; [plug press:0 at:5.001];
            assert(plug.usbVerified && plug.pendingUntil);
            plug.clock = 5.41; plug.timer();
            assert(plug.usbStarted && !plug.pendingUntil);
            [plug.setupWindow close];
        }
        puts("ok - replacement before removal or a missing callback rebinds without replaying a gesture");
        puts("18 menu cases passed");
        return 0;
    }
}
