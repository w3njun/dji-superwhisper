// Exercise the actual Core Graphics event construction in memory. The two
// posting functions and all privacy/keyboard checks are replaced before import.
#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#include <assert.h>

@interface FakeFront : NSObject
@end
@implementation FakeFront
- (id)frontmostApplication { return self; }
- (pid_t)processIdentifier { return 123; }
- (NSString *)bundleIdentifier { return @"local.fixture.editor"; }
@end

static BOOL trusted, allowed, secure, finish;
static CGEventFlags flags;
static int received;

static void inspect(CGEventRef event, BOOL global, pid_t pid) {
    assert(global == finish && pid == (global ? 0 : 123));
    assert(received < 2 && CGEventGetType(event) == (received ? kCGEventKeyUp : kCGEventKeyDown));
    assert(CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode) == (global ? kVK_ANSI_S : kVK_Return));
    CGEventFlags chord = kCGEventFlagMaskControl | kCGEventFlagMaskAlternate | kCGEventFlagMaskCommand;
    assert(CGEventGetFlags(event) == (global ? chord : 0));
    received++;
}

#define CGEventPost(tap, event) inspect(event, YES, 0)
#define CGEventPostToPid(pid, event) inspect(event, NO, pid)
#define AXIsProcessTrusted() trusted
#define CGPreflightPostEventAccess() allowed
#define IsSecureEventInputEnabled() secure
#define CGEventSourceFlagsState(source) flags
#import "../Sources/Send.h"

int main(void) {
    @autoreleasepool {
        NSWorkspace *workspace = (NSWorkspace *)[FakeFront new];
        SendContext *denied = readContext(workspace, YES);
        trusted = allowed = YES;
        SendContext *wrongApp = readContext(workspace, YES);
        assert(!denied.access && wrongApp.access && wrongApp.blockReason && !sameChat(denied, wrongApp));
        assert(!sameChat(wrongApp, wrongApp) && !received);
        puts("ok - missing access and a non-chat application both stop before a field lookup");
        for (int mask = 0; mask < 64; ++mask) {
            received = 0;
            finish = (mask & 1) != 0;
            trusted = !(mask & 2);
            allowed = !(mask & 4);
            secure = (mask & 8) != 0;
            flags = (mask & 16) ? kCGEventFlagMaskCommand : 0;
            pid_t target = (mask & 32) ? 456 : 123;
            assert(postSend(workspace, finish, target) == (mask < 2));
            assert(received == (mask < 2 ? 2 : 0));
        }
        puts("ok - 64 intercepted combinations, only the Send chord is global and Return targets the chat PID");
    }
}
