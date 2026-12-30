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

int main(void) {
    @autoreleasepool {
        checkTaps();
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

        printf("%d passed\n", passed);
    }
}
