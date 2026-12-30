// AppDelegate's on-screen demonstration never enters the HID or Send paths.
- (void)showDemo:(NSString *)title hint:(NSString *)hint {
    updateLabel(self.demoReceipt, title);
    updateLabel(self.demoHint, hint);
}

- (void)simulateTap {
    if (!self.setupOpen || !self.testing) return;
    self.demoStarted = !self.demoStarted;
    if (self.demoStarted)
        [self showDemo:@"Tap again to stop" hint:@"Demo started. Click the mic or press Return again."];
    else
        [self showDemo:@"Two taps complete" hint:@"Superwhisper would now paste your dictation. Click to retry."];
}

- (void)simulateDoubleTap {
    if (!self.setupOpen || !self.testing) return;
    self.demoStarted = NO;
    [self showDemo:@"Double tap preview" hint:@"Two quick taps can send a T3 chat message if enabled in Button."];
}

- (NSStackView *)practicePage {
    CGFloat size = self.textSize;
    NSImage *mic = self.setupIcon ?: NSApp.applicationIconImage;
    NSImage *marked = [NSImage imageWithSize:NSMakeSize(168,168) flipped:YES drawingHandler:^BOOL(NSRect rect) {
        [mic drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
               fraction:1 respectFlipped:YES hints:nil];
        // Outline the enamel key on the right edge of AppIcon.svg.
        NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(137,48,22,49) xRadius:11 yRadius:11];
        [NSColor.systemOrangeColor setStroke];
        ring.lineWidth = 2;
        [ring stroke];
        return YES;
    }];
    self.transmitterButton = [NSButton buttonWithImage:marked target:self action:@selector(simulateTap)];
    self.transmitterButton.bordered = NO;
    self.transmitterButton.accessibilityLabel = @"Simulate a tap on the orange pairing button";
    self.transmitterButton.toolTip = @"Simulate a tap (Return)";
    NSView *left = space(), *right = space();
    NSStackView *illustration = line(@[left, self.transmitterButton, right]);
    [left.widthAnchor constraintEqualToAnchor:right.widthAnchor].active = YES;
    self.demoReceipt = label(@"", size+7, NO);
    self.demoReceipt.font = [NSFont systemFontOfSize:size+7 weight:NSFontWeightSemibold];
    self.demoHint = label(@"", size, YES);
    self.demoReceipt.alignment = self.demoHint.alignment = NSTextAlignmentCenter;
    self.doubleDemoButton = actionButton(self, @"Preview Double Tap", @selector(simulateDoubleTap));
    self.practiceReceipt = label(@"", size, NO);
    self.usbCheck = setupSymbol(@"checkmark.circle.fill");
    self.usbCheck.contentTintColor = NSColor.systemGreenColor;
    self.usbCheck.accessibilityLabel = @"USB button press verified";
    NSStackView *result = column(@[label(@"USB button", size-1, YES), self.practiceReceipt], 3);
    NSStackView *usb = line(@[setupSymbol(@"cable.connector"), result, self.usbCheck]);
    [result.widthAnchor constraintGreaterThanOrEqualToAnchor:usb.widthAnchor constant:-60].active = YES;
    [usb.heightAnchor constraintGreaterThanOrEqualToAnchor:result.heightAnchor constant:20].active = YES;
    self.doneButton = actionButton(self, @"Done", @selector(endPractice));
    return column(@[
        illustration,
        column(@[self.demoReceipt, self.demoHint], 5),
        panel(@[usb]),
        label(@"Practice never records, pastes or sends. Only a physical press verifies the USB button.", size, YES),
        line(@[self.doubleDemoButton, space(), self.doneButton])], 16);
}

- (void)refreshPractice:(SetupState)s {
    NSString *text = s.paused ? @"Paused · Resume in Device" :
        s.usb == SetupUSBMissing ? @"Plug in your receiver to test" :
        s.access != SetupAccessGranted ? @"Open Device to check Input Monitoring" :
        !buttonConnected(s) ? @"Check the connection in Device" :
        self.usbReceipt ?: @"Tap the orange pairing button on your mic";
    self.usbCheck.hidden = !buttonConnected(s) || !self.usbVerified;
    updateLabel(self.practiceReceipt, text);
}
