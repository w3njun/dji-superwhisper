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
@property BOOL denied;
@property (strong) NSMutableDictionary *saved;
@end
@implementation MenuFixture
- (NSUserDefaults *)options { return (NSUserDefaults *)self; }
- (BOOL)boolForKey:(NSString *)key { return [self.saved[key] boolValue]; }
- (void)setBool:(BOOL)value forKey:(NSString *)key { self.saved[key] = @(value); }
- (BOOL)hasInputMonitoring { return !self.denied; }
- (void)startHID {
    if (self.hidManager) return;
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
- (NSURL *)targetURL { return [NSURL fileURLWithPath:@"/fake.app"]; }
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
        assert(spy.writes == 1 && !app.settingsItem.enabled);
        puts("ok - identical refreshes leave the image alone and test mode changes it once");
        assert(!app.modeItem.enabled && !app.settingsItem.enabled && !app.detailLine.enabled);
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
        app.denied = YES;
        [app pollTick];
        assert(!app.permissionItem.hidden && !app.retryItem.enabled && !app.testItem.enabled);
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

        app.loginStatus = SMAppServiceStatusRequiresApproval;
        [app refreshUI];
        assert(app.loginItem.state == NSControlStateValueMixed && [app.loginItem.title containsString:@"Approve"]);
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
        NSMenuItem *doubleItem = [menu itemWithTitle:@"Double Tap"];
        NSMenu *actions = doubleItem.submenu;
        assert(doubleItem.enabled && actions && app.finishItem.enabled && app.reviewItem.enabled);
        assert(!app.finishItem.state && !app.reviewItem.state);
        assert([actions itemWithTitle:@"Set Up Double Tap…"].enabled);
        assert([actions itemWithTitle:@"Open Accessibility…"].action == @selector(openAccessibility));
        spy.writes = 0;
        [actions performActionForItemAtIndex:[actions indexOfItem:app.finishItem]];
        assert(app.finishItem.state && !app.reviewItem.state);
        [actions performActionForItemAtIndex:[actions indexOfItem:app.reviewItem]];
        assert(app.finishItem.state && app.reviewItem.state);
        [actions performActionForItemAtIndex:[actions indexOfItem:app.finishItem]];
        assert(!app.finishItem.state && app.reviewItem.state);
        assert(!spy.writes && app.saved.count == 2 && menu.size.width < 480);
        puts("ok - native Double Tap submenu toggles separate checkmarks without rewriting the icon");
        puts("8 menu cases passed");
    }
}
