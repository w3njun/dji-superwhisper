// Uses Fixture's fake workspace and completion path. No system defaults,
// permissions, AX, process lookups, timers, hardware or posted keys.
@interface MemoryOptions : NSObject
@property BOOL finish, review;
@end
@implementation MemoryOptions
- (BOOL)boolForKey:(NSString *)key { return [key isEqual:finishKey] ? self.finish : self.review; }
- (void)setBool:(BOOL)value forKey:(NSString *)key {
    if ([key isEqual:finishKey]) self.finish = value;
    else { assert([key isEqual:reviewKey]); self.review = value; }
}
@end

@interface GestureFixture : Fixture
@property (strong) MemoryOptions *prefs;
@property (copy) dispatch_block_t timer, expire;
@property double clock;
@property int reads, finishes, returns;
@property BOOL deny, failDelivery;
@property (strong) SendContext *target;
@end
@implementation GestureFixture
- (double)now { return self.clock; }
- (NSUserDefaults *)options { return (NSUserDefaults *)self.prefs; }
- (BOOL)hasInputMonitoring { return !self.deny; }
- (void)stopHID { self.activeDevice = NULL; }
- (void)startHID { abort(); }
- (void)after:(double)delay run:(dispatch_block_t)block {
    if (delay == 30) self.expire = block;
    else { assert(fabs(delay - 0.4) < 0.001); self.timer = block; }
}
- (SendContext *)context { self.reads++; return self.target; }
- (BOOL)deliverFinish:(BOOL)finish pid:(pid_t)pid {
    assert(pid == 123);
    if (finish) self.finishes++; else self.returns++;
    return !self.failDelivery;
}
- (void)pulseAt:(double)t width:(double)width {
    self.clock = t;
    [self handleDevice:self.activeDevice page:12 usage:0xe9 value:1 stamp:t now:t];
    self.clock += width;
    [self handleDevice:self.activeDevice page:12 usage:0xe9 value:0 stamp:self.clock now:self.clock];
}
- (void)tapAt:(double)t {
    self.clock = t + .05;
    [self pressAt:t];
}
- (void)fire {
    self.clock += .4;
    dispatch_block_t timer = self.timer;
    self.timer = nil;
    if (timer) timer();
}
- (void)pairAt:(double)t {
    [self tapAt:t];
    [self tapAt:t+.225];
    [self fire];
}
- (void)expectNone {
    assert(!self.calls && !self.finishes && !self.returns);
}
@end

static SendContext *chat(CaptureState capture, NSInteger characters) {
    SendContext *state = [SendContext new];
    state.capture = capture;
    state.characters = characters;
    state.pid = 123;
    state.window = @"window";
    state.composer = @"composer";
    state.access = YES;
    state.shortcut = YES;
    state.whisperPID = 456;
    return state;
}

static GestureFixture *fixture(BOOL finish, BOOL review) {
    GestureFixture *app = [GestureFixture new];
    app.clock = 1;
    app.activeDevice = (IOHIDDeviceRef)&receiver;
    app.target = chat(CaptureActive, 2);
    app.prefs = [MemoryOptions new];
    app.prefs.finish = finish;
    app.prefs.review = review;
    [app loadOptions:app.options];
    return app;
}

static GestureFixture *stopped(void) {
    GestureFixture *app = fixture(NO, YES);
    [app tapAt:2];
    assert(!app.calls);
    [app fire];
    assert(app.calls == 1 && app.inFlight && [app.route isEqual:@"superwhisper://record"]);
    app.target = chat(CaptureIdle, 5);
    [app complete:YES];
    assert(app.reviewUntil > app.clock);
    return app;
}

static void checkDoubleTap(void) {
    GestureFixture *app = fixture(NO, NO);
    [app tapAt:2];
    assert(app.calls == 1 && !app.reads && !app.timer);
    [app complete:YES];
    [app tapAt:2.225];
    assert(app.calls == 1 && !app.reads);
    pass("both off keeps immediate universal toggle, suppression and no focus checks");

    for (double width = 0; width < 0.011; width += 0.001) {
        app = fixture(NO, YES);
        app.activeDevice = NULL;
        app.activeDevice = (IOHIDDeviceRef)&other;
        [app pulseAt:2 width:width];
        [app pulseAt:2.025 width:width]; // contact bounce
        assert(!app.calls && app.pendingUntil);
        [app fire];
        assert(app.calls == 1 && !app.finishes && !app.returns);
        app.target = chat(CaptureIdle, 5);
        [app complete:YES];
        [app pulseAt:3 width:width]; [app pulseAt:3.2 width:width];
        [app fire];
        assert(app.calls == 1 && app.returns == 1 && !app.finishes);
    }
    pass("short pulses after replug toggle once and only a separate reviewed pair can send");

    app = fixture(NO, YES);
    app.target = chat(CaptureIdle, 5);
    [app pulseAt:2 width:0.001]; [app pulseAt:2.2 width:0.001];
    [app fire]; [app expectNone];
    app = stopped();
    [app pulseAt:3 width:0]; app.target.composer = @"elsewhere";
    [app pulseAt:3.2 width:0]; [app fire];
    assert(!app.returns && !app.finishes && app.calls == 1);
    pass("short pairs never bypass review or changed-focus guards");

    app = fixture(NO, NO);
    NSMenuItem *item = [NSMenuItem new];
    item.representedObject = finishKey;
    [app changeOption:item];
    GestureFixture *relaunch = fixture(NO, NO);
    [relaunch loadOptions:app.options];
    assert(relaunch.finishEnabled && !relaunch.reviewEnabled);
    item.representedObject = reviewKey;
    [app changeOption:item];
    item.representedObject = finishKey;
    [app changeOption:item];
    [relaunch loadOptions:app.options];
    assert(!relaunch.finishEnabled && relaunch.reviewEnabled);
    pass("separate option keys reload independently in disposable defaults");

    for (int enabled = 0; enabled <= 1; enabled++) {
        app = fixture(enabled, enabled);
        [app toggleTest];
        [app pairAt:2];
        [app expectNone];
        assert(!app.reads && [app.message containsString:@"Double tap detected"]);
    }
    pass("225 ms double in Test Button with options on or off never reads focus or delivers");

    app = fixture(YES, NO);
    app.target.pid = 789;
    app.target.window = app.target.composer = nil;
    app.target.access = NO;
    [app tapAt:2];
    assert(!app.calls);
    [app fire];
    assert(app.calls == 1);
    [app pairAt:3];
    assert(app.calls == 1 && !app.finishes);
    [app complete:YES];
    pass("opted-in single works outside T3 without AX and busy gestures never queue");

    app = fixture(YES, NO);
    [app pairAt:2];
    [app tapAt:2.6];
    assert(app.finishes == 1 && !app.returns && !app.calls && !app.timer);
    pass("active double consumes one pair and suppresses a third press");

    app = fixture(NO, YES);
    [app pairAt:2];
    [app expectNone];
    assert([app.message containsString:@"off"]);
    app = fixture(YES, NO);
    app.target = chat(CaptureIdle, 4);
    [app pairAt:2];
    [app expectNone];
    pass("disabled action never falls through to another action or toggle");

    assert(exactSendShortcut(@"{\"carbonKeyCode\":1,\"carbonModifiers\":6400}"));
    for (id bad in @[NSNull.null, @"{}", @"bad", @"{\"carbonKeyCode\":true,\"carbonModifiers\":6400}",
                     @"{\"carbonKeyCode\":1,\"carbonModifiers\":256}",
                     @"{\"carbonKeyCode\":2,\"carbonModifiers\":6400}"])
        assert(!exactSendShortcut(bad));
    assert(!exactSendShortcut(nil));
    app = fixture(YES, YES);
    [app tapAt:2];
    app.target = chat(CaptureActive, 2);
    app.target.shortcut = NO;
    [app tapAt:2.225];
    [app fire];
    [app expectNone];
    assert([app.message containsString:@"⌃⌥⌘S"]);
    pass("unset, malformed or changed Send shortcut never triggers Return");

    NSArray *classes = @[@"composer-tiptap"];
    assert(chatMetadata(@"AXTextArea", @YES, classes, @0));
    assert(!chatMetadata(@"AXTextField", @YES, classes, @2));
    assert(!chatMetadata(@"AXTextArea", @NO, classes, @2));
    assert(!chatMetadata(@"AXTextArea", @YES, @[@"composer-tiptap-other"], @2));
    assert(!chatMetadata(@"AXTextArea", @YES, classes, @(-1)));
    assert(!chatMetadata(@"AXTextArea", @YES, classes, nil));
    pass("composer requires exact role, focus, class and character metadata");

    for (int test = 0; test < 8; test++) {
        app = fixture(YES, YES);
        [app tapAt:2];
        app.target = chat(CaptureActive, 2);
        switch (test) {
            case 0: app.target.pid++; break;
            case 1: app.target.window = @"other"; break;
            case 2: app.target.composer = @"other"; break;
            case 3: app.target.capture = CaptureIdle; break;
            case 4: app.target.capture = CaptureUnknown; break;
            case 5: app.target.access = NO; break;
            case 6: app.target.whisperPID++; break;
            case 7: app.target.blockReason = @"Secure input or held modifiers"; break;
        }
        [app tapAt:2.225];
        [app fire];
        [app expectNone];
    }
    pass("changed PID, window, composer, capture, permission, process or keyboard blocks pair");

    app = fixture(YES, YES);
    app.failDelivery = YES;
    [app pairAt:2];
    assert(app.finishes == 1 && !app.returns && !app.calls);
    pass("failed chord posting has no retry or raw Return fallback");

    app = fixture(NO, YES);
    app.target = chat(CaptureIdle, 5);
    [app pairAt:2];
    [app expectNone];
    pass("idle nonempty chat alone cannot authorize Return");

    app = stopped();
    [app pairAt:3];
    [app pairAt:4];
    assert(app.calls == 1 && !app.finishes && app.returns == 1 && !app.review);
    pass("successful helper stop and changed count arm one explicit reviewed Return");

    app = stopped();
    [app pairAt:33];
    assert(!app.returns && app.calls == 1);
    pass("expired stop fails even before expiry timer runs");

    for (int test = 0; test < 6; test++) {
        app = stopped();
        switch (test) {
            case 0: app.target.characters = 0; break;
            case 1: app.target.characters = 2; break;
            case 2: app.target.composer = @"different"; break;
            case 3: app.target.window = @"different"; break;
            case 4: app.target.pid++; break;
            case 5: app.target.capture = CaptureActive; break;
        }
        [app pairAt:3];
        assert(!app.returns && !app.finishes && app.calls == 1 && !app.review);
    }
    pass("empty, unchanged, different chat, window, PID or active input consumes review safely");

    app = stopped();
    [app tapAt:3];
    app.target = chat(CaptureIdle, 6);
    [app tapAt:3.225];
    [app fire];
    assert(!app.returns && app.calls == 1);
    pass("paste or edit during the pair blocks Return");

    app = fixture(NO, YES);
    [app tapAt:2];
    [app fire];
    [app complete:NO];
    app.target = chat(CaptureIdle, 5);
    [app pairAt:3];
    assert(!app.returns && app.calls == 1);
    pass("failed stop cannot arm review");

    app = fixture(NO, YES);
    app.target.whisperPID = 789;
    [app tapAt:2];
    [app fire];
    [app complete:YES]; // fake workspace reports the expected bundle, but PID 456
    assert(!app.review && !app.reviewUntil);
    pass("another Superwhisper process cannot acknowledge the stop");

    app = stopped();
    [app focusChanged];
    [app pairAt:3];
    assert(!app.returns && app.calls == 1 && !app.review);
    pass("switching away and back invalidates an armed review");

    app = fixture(YES, YES);
    [app tapAt:2];
    app.deny = YES;
    [app tapAt:2.225];
    [app fire];
    [app expectNone];
    assert(!app.activeDevice);
    pass("input permission lost between taps cancels the pair and disconnects");

    app = fixture(YES, YES);
    [app tapAt:2];
    app.target = chat(CaptureActive, 2);
    app.target.access = NO;
    [app fire];
    [app expectNone];
    pass("losing posting access during a queued single cancels the handoff");

    app = fixture(NO, YES);
    [app tapAt:2];
    [app fire];
    [app togglePause];
    [app complete:YES];
    assert(!app.review && !app.reviewUntil);
    pass("pause during stop cannot rearm on callback");

    for (int test = 0; test < 7; test++) {
        app = fixture(YES, NO);
        [app tapAt:2];
        switch (test) {
            case 0: [app togglePause]; break;
            case 1: [app toggleTest]; break;
            case 2: app.activeDevice = NULL; break;
            case 3: app.deny = YES; break;
            case 4: [app changeOption:item]; break;
            case 5: [app focusChanged]; break;
            case 6: app.inFlight = YES; break;
        }
        [app fire];
        [app expectNone];
    }
    pass("pause, test, disconnect, permission loss, option, focus and busy cancel queued singles");

    for (int mode = 0; mode <= 1; mode++) {
        app = fixture(YES, YES);
        [app tapAt:2];
        if (mode) {
            item.representedObject = @"voice";
            [app selectMode:item];
        } else [app openSettings];
        [app complete:YES];
        [app fire];
        assert(app.calls == 1 && ![app.route containsString:@"record"]);
    }
    pass("mode and settings commands invalidate pending toggle even after completion");

    app = fixture(YES, YES);
    [app tapAt:2];
    [app tapAt:2.07];
    [app fire];
    assert(!app.finishes && !app.returns && app.calls == 1);
    [app complete:YES];
    pass("contact bounce stays a single toggle");

    app = fixture(YES, NO);
    for (int down = 1; down >= 0; down--) {
        app.clock = 2 + (1-down)*.05;
        for (unsigned usage = 0xe9; usage <= 0xea; usage++)
            [app handleDevice:app.activeDevice page:12 usage:usage value:down stamp:app.clock now:app.clock];
    }
    [app fire];
    assert(!app.finishes && app.calls == 1);
    [app complete:YES];
    pass("E9 and EA duplicate report is one opted-in single");

    for (int test = 0; test < 5; test++) {
        app = fixture(YES, YES);
        [app tapAt:2];
        app.clock = 2.225;
        double stamp = test == 0 ? 2 : test == 1 ? NAN : test == 2 ? 2.06 : app.clock;
        [app handleDevice:app.activeDevice page:12 usage:0xea value:test == 3 ? 2 : 1 stamp:stamp now:app.clock];
        [app fire];
        [app handleDevice:app.activeDevice page:12 usage:0xea value:0 stamp:3.5 now:3.5];
        [app expectNone];
    }
    pass("replay, NaN, stale, malformed and held second press cannot send or toggle");

    app = fixture(YES, NO);
    [app tapAt:2];
    app.clock += .5;
    [app fire];
    [app expectNone];
    pass("late timer cannot resurrect a stale toggle");

    app = fixture(YES, NO);
    [app tapAt:2];
    [app handleDevice:(IOHIDDeviceRef)&other page:12 usage:0xea value:1 stamp:2.2 now:2.2];
    [app handleDevice:(IOHIDDeviceRef)&other page:12 usage:0xea value:0 stamp:2.25 now:2.25];
    [app fire];
    assert(app.calls == 1 && !app.finishes);
    [app complete:YES];
    pass("another receiver cannot complete a double");
}
