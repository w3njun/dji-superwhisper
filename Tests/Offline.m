#define DJI_TEST
#import "../DJISuperwhisper.m"
#include <assert.h>

static int passed;
static void pass(const char *name) {
    printf("ok %d - %s\n", ++passed, name);
}

static int receiver, other;
static Tap state;
static bool event(unsigned usage, long value, double t) {
    return acceptValue(&state, &receiver, 12, usage, value, t, t);
}

static void checkTaps(void) {
    resetTap(&state, &receiver, 1);
    assert(!event(0xE9, 1, 2));
    assert(event(0xE9, 0, 2.05));
    pass("one short tap fires once on release");

    assert(!event(0xEA, 1, 2.30));
    assert(!event(0xEA, 0, 2.35));
    assert(!event(0xEA, 1, 3));
    assert(event(0xEA, 0, 3.05));
    pass("300 ms repeat suppressed, later tap succeeds");

    assert(!event(0xE9, 1, 4));
    assert(!event(0xE9, 1, 5.95));
    assert(!event(0xE9, 0, 6));
    pass("two-second pairing hold with repeated down");

    assert(!event(0xE9, 1, 7));
    assert(!event(0xEA, 1, 7));
    assert(!event(0xE9, 0, 7.05));
    assert(event(0xEA, 0, 7.05));
    assert(!event(0xEA, 0, 7.06));
    pass("both usages form one press, duplicate release ignored");

    assert(!event(0xE9, 1, 7.07));
    assert(!event(0xE9, 0, 7.08));
    pass("contact bounce suppressed");

    assert(!event(0xE2, 1, 8));
    assert(!acceptValue(&state, &receiver, 7, 0xEA, 1, 8, 8));
    assert(!acceptValue(&state, &other, 12, 0xEA, 1, 8, 8));
    assert(!event(0xEA, 0, 8.05));
    assert(!state.down);
    pass("wrong keys, page and device ignored");

    assert(!event(0xE9, 1, 9));
    resetTap(&state, NULL, 9.01);
    assert(!event(0xE9, 0, 9.02));
    resetTap(&state, &receiver, 9.03);
    assert(!event(0xE9, 0, 9.04));
    assert(!event(0xE9, 1, 10));
    assert(event(0xE9, 0, 10.05));
    pass("disconnect drops incomplete press, reconnect accepts a fresh tap");

    assert(!acceptValue(&state, &receiver, 12, 0xE9, 1, 11, 12));
    assert(!event(0xE9, 0, 12.01));
    assert(!event(0xE9, 1, 13));
    assert(!event(0xE9, 0, 12.95));
    assert(!event(0xE9, 0, 13.05));
    pass("old and out-of-order input discarded");
}

static void checkInputs(void) {
    NSDictionary *devices = @{@"rx": @"Wireless Mic Rx", @"other": @"MacBook Microphone"};
    assert(inputState(devices, @"rx", @NO, @"other") == InputMismatch);
    pass("pinned laptop mic overrides the correct macOS default");
    assert(inputState(devices, @"other", @NO, @"rx") == InputReceiver);
    pass("pinned USB receiver overrides the wrong default");
    assert(inputState(devices, @"rx", @YES, @"other") == InputReceiver);
    assert(inputState(devices, @"other", @YES, @"rx") == InputMismatch);
    pass("use-default follows macOS even with a stale pinned UID");
    NSDictionary *twins = @{@"a": @"Wireless Mic Rx", @"b": @"wireless mic rx"};
    assert(inputState(twins, @"a", @YES, nil) == InputUnknown);
    assert(inputState(twins, @"a", @NO, @"b") == InputUnknown);
    pass("two matching receiver names cannot identify the connected button");
    assert(inputState(devices, @"rx", @NO, @"disconnected") == InputUnavailable);
    assert(inputState(devices, nil, @YES, @"rx") == InputUnavailable);
    pass("disconnected pin or absent default is unavailable");
    assert(inputState(nil, @"rx", @YES, nil) == InputUnknown);
    assert(inputState(devices, @"rx", nil, @"rx") == InputUnknown);
    assert(inputState(devices, @"rx", @"false", @"rx") == InputUnknown);
    assert(inputState(devices, @"rx", @NO, @"") == InputUnknown);
    assert(inputState(devices, @"rx", @NO, @123) == InputUnknown);
    pass("unknown preferences, malformed pin and failed enumeration stay unknown");
}

static void checkModes(void) {
    char temp[PATH_MAX];
    assert(realpath(NSTemporaryDirectory().fileSystemRepresentation, temp));
    NSString *root = [@(temp) stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSFileManager *fm = NSFileManager.defaultManager;
    assert(!readModes(root));
    assert([fm createDirectoryAtPath:root withIntermediateDirectories:NO attributes:nil error:NULL]);
    NSArray *data = @[
        @{@"name": @"Zebra", @"key": @"a &+#?=/字", @"type": @"custom", @"prompt": @"private"},
        @{@"name": @"Alpha", @"key": @"two", @"type": @"voice"},
        @{@"name": @"Hidden", @"key": @"hidden", @"type": @"meeting"},
        @{@"name": @"Bad", @"key": @123, @"type": @"voice"},
        @{@"name": @" ", @"key": @"empty", @"type": @"voice"},
        @{@"name": @"Missing", @"key": @"missing"},
        @[], @{}
    ];
    for (NSUInteger i = 0; i < data.count; ++i) {
        NSString *file = [root stringByAppendingPathComponent:[NSString stringWithFormat:@"%lu.json", i]];
        assert([[NSJSONSerialization dataWithJSONObject:data[i] options:0 error:NULL] writeToFile:file atomically:YES]);
    }
    assert([@"{" writeToFile:[root stringByAppendingPathComponent:@"invalid.json"]
                   atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    NSArray *modes = readModes(root);
    assert(modes.count == 2 && [modes[0][@"name"] isEqual:@"Alpha"]);
    assert([modes[1] count] == 2 && !modes[1][@"prompt"]);
    pass("mode discovery sorts names, excludes meetings and malformed files, discards prompts");
    assert([modeURL(modes[1][@"key"]).absoluteString isEqual:
            @"superwhisper://mode?key=a%20%26%2B%23%3F%3D%2F%E5%AD%97"]);
    pass("mode key is a single percent-encoded query value");
    NSString *link = [root stringByAppendingString:@"-link"];
    assert([fm createSymbolicLinkAtPath:link withDestinationPath:root error:NULL]);
    assert(!readModes(link));
    assert([fm removeItemAtPath:link error:NULL]);
    assert([fm removeItemAtPath:root error:NULL]);
    pass("missing and symlinked mode directories are skipped");
}

// No NSApplication, hardware, privacy checks, Launch Services or real URLs.
@interface Fixture : AppDelegate
@property int calls;
@property BOOL missing;
@property (copy) NSString *route;
@property (copy) void (^finish)(NSRunningApplication *, NSError *);
@end

@implementation Fixture
- (void)refreshUI {}
- (BOOL)hasInputMonitoring { return YES; }
- (NSWorkspace *)workspace { return (NSWorkspace *)self; }
- (pid_t)processIdentifier { return 456; }
- (NSString *)bundleIdentifier { return @"com.superduper.superwhisper"; }
- (NSURL *)URLForApplicationWithBundleIdentifier:(NSString *)identifier {
    assert([identifier isEqualToString:@"com.superduper.superwhisper"]);
    return self.missing ? nil : [NSURL fileURLWithPath:@"/fake.app"];
}
- (void)openURLs:(NSArray<NSURL *> *)urls withApplicationAtURL:(NSURL *)target
   configuration:(NSWorkspaceOpenConfiguration *)config
   completionHandler:(void (^)(NSRunningApplication *, NSError *))finish {
    assert(urls.count == 1 && [target.path isEqualToString:@"/fake.app"]);
    assert(config.activates == [urls.firstObject.host isEqualToString:@"settings"]);
    assert(!config.addsToRecentItems && !config.promptsUserIfNeeded);
    self.calls++;
    self.route = urls.firstObject.absoluteString;
    self.finish = finish;
}
- (void)complete:(BOOL)success {
    self.finish(success ? (NSRunningApplication *)self : nil,
                success ? nil : [NSError errorWithDomain:@"fake" code:1 userInfo:nil]);
    self.finish = nil;
    NSDate *timeout = [NSDate dateWithTimeIntervalSinceNow:1];
    while (self.inFlight && timeout.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    assert(!self.inFlight && self.failed != success);
}
- (void)pressAt:(double)t {
    [self handleDevice:self.activeDevice page:12 usage:0xEA value:1 stamp:t now:t];
    [self handleDevice:self.activeDevice page:12 usage:0xEA value:0 stamp:t+.05 now:t+.05];
}
@end

#import "DoubleTap.h"

int main(void) {
    @autoreleasepool {
        checkTaps();
        checkDoubleTap();
        checkInputs();
        checkModes();
        Fixture *app = [Fixture new];
        app.activeDevice = (IOHIDDeviceRef)&receiver;
        double t = seconds(mach_absolute_time()) + 10;
        [app toggleTest];
        [app pressAt:t];
        assert(!app.calls && [app.message containsString:@"Tap detected"]);
        [app toggleTest];
        pass("button test detects a tap without opening any URL");

        [app handleDevice:app.activeDevice page:12 usage:0xE9 value:1 stamp:t+.10 now:t+.10];
        [app toggleTest];
        [app handleDevice:app.activeDevice page:12 usage:0xE9 value:0 stamp:t+.20 now:t+.20];
        assert(!app.calls);
        [app toggleTest];
        pass("no partial press crosses the test boundary");

        [app pressAt:t+1];
        assert(app.calls == 1 && [app.route isEqualToString:@"superwhisper://record"]);
        [app pressAt:t+2];
        assert(app.calls == 1);
        [app complete:NO];
        assert(app.calls == 1 && [app.message containsString:@"Check Superwhisper"]);
        pass("explicit background target, no in-flight duplicate or replay on error");

        [app pressAt:t+3];
        [app complete:YES];
        assert(app.calls == 2 && [app.message containsString:@"Toggle sent"]);
        pass("fresh tap after failure reports handoff only");

        [app openSettings];
        assert(app.calls == 3 && [app.route isEqualToString:@"superwhisper://settings"]);
        [app complete:YES];
        pass("settings uses its own explicit route");

        app.missing = YES;
        [app pressAt:t+4];
        assert(app.failed && !app.inFlight && app.calls == 3);
        pass("missing app cannot fall back to another URL handler");

        app.paused = YES;
        app.missing = NO;
        [app pressAt:t+5];
        assert(app.calls == 3);
        pass("paused input ignored");
        app.paused = NO;
        [app pressAt:t+6];
        assert(app.inFlight && app.calls == 4);
        app.finish(nil, nil);
        app.finish = nil;
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1];
        while (app.inFlight && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        assert(app.failed && !app.inFlight && app.calls == 4);
        pass("a missing receiving application cannot be reported as delivered");

        NSMenuItem *mode = [NSMenuItem new];
        mode.representedObject = @"a&b";
        [app selectMode:mode];
        assert(app.calls == 5 && [app.route isEqual:@"superwhisper://mode?key=a%26b"]);
        [app complete:YES];
        [app pressAt:t+8];
        assert(app.calls == 6 && [app.route isEqual:@"superwhisper://record"]);
        [app complete:YES];
        pass("explicit mode request goes to Superwhisper, next tap only toggles");
        [app toggleTest];
        [app selectMode:mode];
        [app openSettings];
        assert(app.calls == 6);
        pass("test mode blocks mode and settings commands");

        printf("%d passed\n", passed);
    }
}
