#pragma once
#import "Setup.h"

typedef NS_ENUM(NSInteger, SetupTab) { DeviceTab, ButtonTab, PracticeTab };
static NSString *const helpKey = @"RequestedInputMonitoringHelp";

// HID removal and the registry snapshot can arrive in either order.
static BOOL buttonConnected(SetupState state) {
    return state.usb == SetupUSBDetected && state.access == SetupAccessGranted &&
           state.activeDevice && !state.hidBlocked && !state.paused;
}

// An accessory app has no main menu to dispatch the usual window shortcut.
@interface SetupWindow : NSWindow
@end
@implementation SetupWindow
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if ((event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask) == NSEventModifierFlagCommand &&
        [event.charactersIgnoringModifiers isEqual:@"w"]) {
        [self performClose:nil];
        return YES;
    }
    return [super performKeyEquivalent:event];
}
@end

@interface SetupDocument : NSView
@end
@implementation SetupDocument
- (BOOL)isFlipped { return YES; }
@end

@interface SetupPanel : NSStackView
@end
@implementation SetupPanel
- (void)drawRect:(NSRect)dirtyRect {
    NSBezierPath *outline = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, .5, .5)
                                                         xRadius:12 yRadius:12];
    [NSColor.controlBackgroundColor setFill];
    [outline fill];
    [NSColor.separatorColor setStroke];
    outline.lineWidth = .5;
    [outline stroke];
}
@end

static NSStackView *column(NSArray<NSView *> *views, CGFloat spacing) {
    NSStackView *stack = [NSStackView stackViewWithViews:views];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = spacing;
    for (NSView *view in views) [view.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
    return stack;
}

static NSStackView *line(NSArray<NSView *> *views) {
    NSStackView *stack = [NSStackView stackViewWithViews:views];
    stack.spacing = 10;
    stack.alignment = NSLayoutAttributeCenterY;
    return stack;
}

static NSView *space(void) {
    NSView *view = [NSView new];
    [view setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    return view;
}

static NSTextField *label(NSString *value, CGFloat size, BOOL secondary) {
    NSTextField *field = [NSTextField wrappingLabelWithString:value];
    field.font = [NSFont systemFontOfSize:size];
    if (secondary) field.textColor = NSColor.secondaryLabelColor;
    [field setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];
    [field setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return field;
}

static void updateLabel(NSTextField *field, NSString *text) {
    if (![field.stringValue isEqual:text]) field.stringValue = text;
}

static NSStackView *panel(NSArray<NSView *> *rows) {
    SetupPanel *group = [SetupPanel new];
    group.orientation = NSUserInterfaceLayoutOrientationVertical;
    group.alignment = NSLayoutAttributeLeading;
    group.edgeInsets = NSEdgeInsetsMake(2, 16, 2, 16);
    group.spacing = 0;
    for (NSView *row in rows) {
        if (group.arrangedSubviews.count) {
            NSBox *rule = [NSBox new];
            rule.boxType = NSBoxSeparator;
            [group addArrangedSubview:rule];
            [rule.widthAnchor constraintEqualToAnchor:group.widthAnchor constant:-32].active = YES;
        }
        [group addArrangedSubview:row];
        [row.widthAnchor constraintEqualToAnchor:group.widthAnchor constant:-32].active = YES;
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:43].active = YES;
    }
    return group;
}

static NSButton *actionButton(id target, NSString *name, SEL action) {
    NSButton *button = [NSButton buttonWithTitle:name target:target action:action];
    button.bezelStyle = NSBezelStyleRounded;
    button.controlSize = NSControlSizeLarge;
    return button;
}

static NSButton *linkButton(id target, NSString *name, SEL action) {
    NSButton *button = [NSButton buttonWithTitle:name target:target action:action];
    button.bordered = NO;
    button.contentTintColor = NSColor.linkColor;
    return button;
}

static NSSwitch *optionSwitch(id target, NSString *title, SEL action) {
    NSSwitch *control = [NSSwitch new];
    control.target = target;
    control.action = action;
    control.accessibilityLabel = title;
    return control;
}

static NSImageView *setupSymbol(NSString *name) {
    NSImageView *view = [NSImageView imageViewWithImage:symbol(name)];
    view.contentTintColor = NSColor.secondaryLabelColor;
    view.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:15 weight:NSFontWeightRegular];
    [view.widthAnchor constraintEqualToConstant:20].active = YES;
    return view;
}

// Each row reports only what that particular observation establishes.
@interface SetupRow : NSStackView
@property (strong) NSTextField *value;
@property (strong) NSImageView *indicator;
- (instancetype)initWithName:(NSString *)name icon:(NSString *)icon size:(CGFloat)size;
- (void)show:(NSString *)value verified:(BOOL)ok;
@end
@implementation SetupRow
- (instancetype)initWithName:(NSString *)name icon:(NSString *)icon size:(CGFloat)size {
    if ((self = [super init])) {
        self.spacing = 8;
        self.alignment = NSLayoutAttributeCenterY;
        self.value = label(@"", size, YES);
        self.value.alignment = NSTextAlignmentRight;
        self.indicator = setupSymbol(@"minus.circle");
        [self addArrangedSubview:setupSymbol(icon)];
        NSTextField *title = label(name, size, NO);
        [self addArrangedSubview:title];
        [title.widthAnchor constraintGreaterThanOrEqualToAnchor:self.widthAnchor multiplier:.34].active = YES;
        [self addArrangedSubview:space()];
        [self addArrangedSubview:self.value];
        [self addArrangedSubview:self.indicator];
    }
    return self;
}
- (void)show:(NSString *)value verified:(BOOL)ok {
    if ([self.value.stringValue isEqual:value]) return;
    updateLabel(self.value, value);
    self.indicator.image = symbol(ok ? @"checkmark.circle.fill" : @"exclamationmark.circle.fill");
    self.indicator.contentTintColor = ok ? NSColor.systemGreenColor : NSColor.systemOrangeColor;
}
@end

// LaunchServices can supply the reason as the open event’s property data.
static BOOL isBackgroundLaunch(NSAppleEventDescriptor *event) {
    OSType reason = [event paramDescriptorForKeyword:keyAEPropData].enumCodeValue;
    return reason == keyAELaunchedAsLogInItem || reason == keyAELaunchedAsServiceItem ||
        [event paramDescriptorForKeyword:keyAELaunchedAsLogInItem] ||
        [event paramDescriptorForKeyword:keyAELaunchedAsServiceItem];
}
