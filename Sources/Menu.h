#pragma once
#import <ServiceManagement/ServiceManagement.h>

static NSImage *symbol(NSString *name) {
    return [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
}

// A transmitter with five grille slots cut through the template.
static NSImage *transmitter(void) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(18, 18) flipped:NO drawingHandler:^BOOL(NSRect bounds) {
        [NSColor.blackColor setFill];
        NSBezierPath *body = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1, 1, 15, 16) xRadius:4 yRadius:4];
        body.windingRule = NSWindingRuleEvenOdd;
        const CGFloat heights[] = { 3, 7, 10, 6, 3 };
        for (int i = 0; i < 5; ++i) {
            NSRect slot = NSMakeRect(3 + i * 2.4, 9 - heights[i]/2, 1.5, heights[i]);
            [body appendBezierPathWithRoundedRect:slot xRadius:0.75 yRadius:0.75];
        }
        [body fill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(16.5, 8, 1.5, 5) xRadius:0.75 yRadius:0.75] fill];
        return YES;
    }];
    image.template = YES;
    image.accessibilityDescription = @"DJI Superwhisper";
    return image;
}

static NSMenuItem *addRow(NSMenu *menu, id target, NSString *title, NSString *icon, SEL action, NSString *key) {
    NSMenuItem *row = [menu addItemWithTitle:title action:action keyEquivalent:key];
    if (icon) row.image = symbol(icon);
    row.target = target;
    row.enabled = action != NULL;
    return row;
}

static void setTitle(NSMenuItem *row, NSString *title) {
    if (![row.title isEqual:title]) row.title = title;
}

static void setEnabled(NSMenuItem *row, BOOL enabled) {
    if (row.enabled != enabled) row.enabled = enabled;
}

static void setHidden(NSMenuItem *row, BOOL hidden) {
    if (row.hidden != hidden) row.hidden = hidden;
}

static void showInfo(NSString *title, NSString *text) {
    NSAlert *alert = [NSAlert new];
    alert.messageText = title;
    alert.informativeText = text;
    [NSApp activate];
    [alert runModal];
}
