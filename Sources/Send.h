#pragma once
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <CoreAudio/CoreAudio.h>

static NSString *const superwhisperID = @"com.superduper.superwhisper";
static NSString *const finishKey = @"FinishAndSend";
static NSString *const reviewKey = @"SendAfterReview";

typedef NS_ENUM(NSInteger, CaptureState) { CaptureUnknown, CaptureIdle, CaptureActive };

// A process using an input stream is only a guard. It cannot prove dictation.
static CaptureState captureState(pid_t *pid) {
    if (@available(macOS 14.2, *)) {
        NSArray *apps = [NSRunningApplication runningApplicationsWithBundleIdentifier:superwhisperID];
        if (apps.count != 1) return CaptureUnknown;
        *pid = [apps.firstObject processIdentifier];
        if (*pid <= 0) return CaptureUnknown;
        AudioObjectPropertyAddress property = { kAudioHardwarePropertyTranslatePIDToProcessObject,
            kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
        AudioObjectID process = kAudioObjectUnknown;
        UInt32 size = sizeof(process);
        if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &property, sizeof(*pid), pid,
            &size, &process) || size != sizeof(process) || !process) return CaptureUnknown;
        property.mSelector = kAudioProcessPropertyIsRunningInput;
        UInt32 running = 0;
        size = sizeof(running);
        if (AudioObjectGetPropertyData(process, &property, 0, NULL, &size, &running) ||
            size != sizeof(running) || running > 1) return CaptureUnknown;
        return running ? CaptureActive : CaptureIdle;
    }
    return CaptureUnknown;
}

static BOOL integerMetadata(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) == CFNumberGetTypeID() &&
        !CFNumberIsFloatType((__bridge CFNumberRef)value);
}

static BOOL exactSendShortcut(id value) {
    if ([value isKindOfClass:NSString.class]) value = [value dataUsingEncoding:NSUTF8StringEncoding];
    if (![value isKindOfClass:NSData.class]) return NO;
    id json = [NSJSONSerialization JSONObjectWithData:value options:0 error:NULL];
    return [json isKindOfClass:NSDictionary.class] &&
        integerMetadata(json[@"carbonKeyCode"]) && integerMetadata(json[@"carbonModifiers"]) &&
        [json isEqual:@{@"carbonKeyCode": @1, @"carbonModifiers": @6400}];
}

@interface SendContext : NSObject
@property pid_t pid, whisperPID;
@property (strong) id window, composer;
@property NSInteger characters;
@property CaptureState capture;
@property BOOL shortcut, access;
@property (copy) NSString *blockReason;
@end
@implementation SendContext
@end

static BOOL sameFocus(SendContext *a, SendContext *b) {
    return a.pid > 0 && a.pid == b.pid &&
        (a.window == b.window || [a.window isEqual:b.window]) &&
        (a.composer == b.composer || [a.composer isEqual:b.composer]);
}

static BOOL sameChat(SendContext *a, SendContext *b) {
    return a.window && a.composer && a.access && b.access && !a.blockReason && !b.blockReason &&
        sameFocus(a, b) && a.whisperPID > 0 && a.whisperPID == b.whisperPID;
}

static id attribute(id element, CFStringRef name) {
    CFTypeRef result = NULL;
    if (!element || AXUIElementCopyAttributeValue((__bridge AXUIElementRef)element, name, &result))
        return nil;
    return CFBridgingRelease(result);
}

static BOOL belongsTo(id element, pid_t pid) {
    pid_t owner = 0;
    return element && CFGetTypeID((__bridge CFTypeRef)element) == AXUIElementGetTypeID() &&
        AXUIElementGetPid((__bridge AXUIElementRef)element, &owner) == kAXErrorSuccess && owner == pid;
}

static BOOL chatMetadata(id role, id focused, id classes, id count) {
    return [role isEqual:@"AXTextArea"] && focused == (__bridge id)kCFBooleanTrue &&
        [classes isKindOfClass:NSArray.class] && [classes containsObject:@"composer-tiptap"] &&
        integerMetadata(count) && [count integerValue] >= 0;
}

static BOOL unsafeKeyboard(void) {
    CGEventFlags modifiers = kCGEventFlagMaskShift | kCGEventFlagMaskControl | kCGEventFlagMaskAlternate |
        kCGEventFlagMaskCommand | kCGEventFlagMaskSecondaryFn | kCGEventFlagMaskAlphaShift;
    return IsSecureEventInputEnabled() || (CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState) & modifiers);
}

// Called only with an opt-in. Never request permission or fetch AXValue.
static SendContext *readContext(NSWorkspace *workspace, BOOL finish) {
    SendContext *state = [SendContext new];
    NSRunningApplication *front = workspace.frontmostApplication;
    state.pid = front.processIdentifier;
    state.access = AXIsProcessTrusted() && CGPreflightPostEventAccess();
    if (!state.access) {
        state.blockReason = @"Allow Accessibility in Settings";
        return state;
    }
    state.blockReason = @"Focus a T3 Code chat";
    if (![front.bundleIdentifier isEqual:@"com.t3tools.t3code"] || state.pid <= 0) return state;
    id app = CFBridgingRelease(AXUIElementCreateApplication(state.pid));
    if (!app) return state;
    AXUIElementSetMessagingTimeout((__bridge AXUIElementRef)app, 0.1);
    id field = attribute(app, kAXFocusedUIElementAttribute);
    id window = attribute(app, kAXFocusedWindowAttribute);
    if (!belongsTo(field, state.pid) || !belongsTo(window, state.pid) ||
        ![window isEqual:attribute(field, kAXWindowAttribute)]) return state;
    state.window = window;
    state.composer = field;
    id count = attribute(field, kAXNumberOfCharactersAttribute);
    if (!chatMetadata(attribute(field, kAXRoleAttribute), attribute(field, kAXFocusedAttribute),
                      attribute(field, CFSTR("AXDOMClassList")), count)) return state;
    state.characters = [count integerValue];
    pid_t pid = 0;
    state.capture = captureState(&pid);
    state.whisperPID = pid;
    if (state.capture == CaptureUnknown) {
        state.blockReason = @"Check Superwhisper input";
        return state;
    }
    if (finish && state.capture == CaptureActive) {
        state.shortcut = exactSendShortcut(CFBridgingRelease(CFPreferencesCopyAppValue(
            CFSTR("KeyboardShortcuts_sendDictation"), (__bridge CFStringRef)superwhisperID)));
    }
    if (workspace.frontmostApplication.processIdentifier != state.pid ||
        ![window isEqual:attribute(app, kAXFocusedWindowAttribute)] ||
        ![field isEqual:attribute(app, kAXFocusedUIElementAttribute)]) return state;
    state.blockReason = unsafeKeyboard() ? @"Check secure input and modifiers" : nil;
    return state;
}

// Only Superwhisper's registered chord may be posted globally. Reviewed Return
// goes straight to the checked PID. Neither API acknowledges receipt.
static BOOL postSend(NSWorkspace *workspace, BOOL finish, pid_t pid) {
    if (pid <= 0 || unsafeKeyboard() || !AXIsProcessTrusted() || !CGPreflightPostEventAccess() ||
        workspace.frontmostApplication.processIdentifier != pid) return NO;
    CGKeyCode code = finish ? kVK_ANSI_S : kVK_Return;
    CGEventRef down = CGEventCreateKeyboardEvent(NULL, code, true);
    CGEventRef up = CGEventCreateKeyboardEvent(NULL, code, false);
    if (down && up) {
        CGEventFlags flags = finish ? kCGEventFlagMaskControl | kCGEventFlagMaskAlternate | kCGEventFlagMaskCommand : 0;
        CGEventSetFlags(down, flags);
        CGEventSetFlags(up, flags);
        if (finish) {
            CGEventPost(kCGHIDEventTap, down);
            CGEventPost(kCGHIDEventTap, up);
        } else {
            CGEventPostToPid(pid, down);
            CGEventPostToPid(pid, up);
        }
    }
    BOOL sent = down && up;
    if (down) CFRelease(down);
    if (up) CFRelease(up);
    return sent;
}
