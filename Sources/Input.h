#pragma once
#import <CoreAudio/CoreAudio.h>

typedef NS_ENUM(NSInteger, InputState) {
    InputUnknown, InputReceiver, InputMismatch, InputUnavailable
};

// A saved UID can be stale while "use default" is on. An absent preference
// doesn't tell us which policy Superwhisper is using.
static InputState inputState(NSDictionary *inputs, NSString *defaultUID, id useDefault, id pin) {
    if (!inputs || !useDefault || CFGetTypeID((__bridge CFTypeRef)useDefault) != CFBooleanGetTypeID())
        return InputUnknown;
    if (![useDefault boolValue] && (![pin isKindOfClass:NSString.class] || ![pin length]))
        return InputUnknown;
    NSString *uid = [useDefault boolValue] ? defaultUID : pin;
    NSString *name = uid ? inputs[uid] : nil;
    if (!name) return InputUnavailable;
    if (!name.length) return InputUnknown;
    if ([name caseInsensitiveCompare:@"Wireless Mic Rx"] != NSOrderedSame) return InputMismatch;
    // The USB button does not identify which of two identical audio inputs it belongs to.
    for (NSString *other in inputs)
        if (![other isEqual:uid] && [inputs[other] caseInsensitiveCompare:name] == NSOrderedSame)
            return InputUnknown;
    return InputReceiver;
}

static NSString *deviceString(AudioDeviceID device, AudioObjectPropertySelector selector) {
    AudioObjectPropertyAddress property = { selector, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    CFStringRef value = NULL;
    UInt32 size = sizeof(value);
    if (AudioObjectGetPropertyData(device, &property, 0, NULL, &size, &value)) return nil;
    return CFBridgingRelease(value);
}

// Only metadata. No audio unit, stream capture or default-device changes.
static InputState checkInput(NSString *bundleID) {
    CFStringRef domain = (__bridge CFStringRef)bundleID;
    id useDefault = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("useDefaultAudioDevice"), domain));
    id pin = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("selectedDeviceID"), domain));
    AudioObjectID system = kAudioObjectSystemObject;
    AudioObjectPropertyAddress property = { kAudioHardwarePropertyDevices,
        kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(system, &property, 0, NULL, &size)) return InputUnknown;
    NSMutableData *buffer = [NSMutableData dataWithLength:size];
    if (size && AudioObjectGetPropertyData(system, &property, 0, NULL, &size, buffer.mutableBytes))
        return InputUnknown;
    AudioDeviceID *devices = buffer.mutableBytes;
    NSMutableDictionary *inputs = [NSMutableDictionary dictionary];
    AudioObjectPropertyAddress streams = { kAudioDevicePropertyStreams,
        kAudioObjectPropertyScopeInput, kAudioObjectPropertyElementMain };
    BOOL incomplete = NO;
    AudioDeviceID receiver = kAudioObjectUnknown;
    for (NSUInteger i = 0; i < size / sizeof(AudioDeviceID); i++) {
        UInt32 bytes = 0;
        if (AudioObjectGetPropertyDataSize(devices[i], &streams, 0, NULL, &bytes)) {
            incomplete = YES;
            continue;
        }
        if (!bytes) continue;
        NSString *uid = deviceString(devices[i], kAudioDevicePropertyDeviceUID);
        if (!uid.length) { incomplete = YES; continue; }
        NSString *name = deviceString(devices[i], kAudioObjectPropertyName) ?: @"";
        inputs[uid] = name;
        if ([name caseInsensitiveCompare:@"Wireless Mic Rx"] == NSOrderedSame) receiver = devices[i];
    }
    NSString *defaultUID = nil;
    if ([useDefault isEqual:@YES]) {
        AudioDeviceID device = kAudioObjectUnknown;
        property.mSelector = kAudioHardwarePropertyDefaultInputDevice;
        size = sizeof(device);
        if (AudioObjectGetPropertyData(system, &property, 0, NULL, &size, &device)) return InputUnknown;
        if (device != kAudioObjectUnknown) {
            defaultUID = deviceString(device, kAudioDevicePropertyDeviceUID);
            if (!defaultUID.length) return InputUnknown;
        }
    }
    InputState state = inputState(inputs, defaultUID, useDefault, pin);
    if (state != InputReceiver) return incomplete && state == InputUnavailable ? InputUnknown : state;
    // A virtual device can use the same display name.
    UInt32 transport = 0;
    size = sizeof(transport);
    property.mSelector = kAudioDevicePropertyTransportType;
    if (AudioObjectGetPropertyData(receiver, &property, 0, NULL, &size, &transport)) return InputUnknown;
    return transport == kAudioDeviceTransportTypeUSB ? InputReceiver : InputMismatch;
}
