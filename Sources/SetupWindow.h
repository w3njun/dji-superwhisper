// AppDelegate's window actions. Build controls once so polling preserves focus.
- (NSStackView *)devicePage {
    CGFloat size = self.textSize;
    NSImageView *icon = [NSImageView imageViewWithImage:self.setupIcon ?: NSApp.applicationIconImage];
    icon.imageScaling = NSImageScaleProportionallyUpOrDown;
    [icon.widthAnchor constraintEqualToConstant:78].active = YES;
    [icon.heightAnchor constraintEqualToConstant:78].active = YES;
    self.headline = label(@"", size + 7, NO);
    self.headline.font = [NSFont systemFontOfSize:size + 7 weight:NSFontWeightSemibold];
    self.instructions = label(@"", size, YES);
    NSStackView *intro = line(@[icon, column(@[self.headline, self.instructions], 5)]);
    self.usbRow = [[SetupRow alloc] initWithName:@"USB receiver" icon:@"cable.connector" size:size];
    self.accessRow = [[SetupRow alloc] initWithName:@"Input Monitoring" icon:@"lock.shield" size:size];
    self.buttonRow = [[SetupRow alloc] initWithName:@"Mic button" icon:@"hand.tap" size:size];
    self.appRow = [[SetupRow alloc] initWithName:@"Superwhisper" icon:@"waveform" size:size];
    self.micRow = [[SetupRow alloc] initWithName:@"Microphone" icon:@"mic" size:size];
    self.loginItem = optionSwitch(self, @"Launch at login", @selector(changeLogin));
    self.loginLabel = label(@"Launch at login", size, NO);
    self.primaryButton = actionButton(self, @"Check Again", @selector(nextStep));
    self.helpButton = linkButton(self, @"Already enabled?", @selector(permissionHelp));
    self.monitorButton = linkButton(self, @"Open Input Monitoring…", @selector(requestInputMonitoring));
    NSButton *about = linkButton(self, @"About", @selector(about));
    about.accessibilityLabel = @"About DJI Superwhisper";
    return column(@[intro,
        panel(@[self.usbRow, self.accessRow, self.buttonRow, self.appRow, self.micRow]),
        panel(@[line(@[setupSymbol(@"power"), self.loginLabel, space(), self.loginItem])]),
        line(@[self.helpButton, space(), self.primaryButton]),
        line(@[about, space(), self.monitorButton])], 15);
}

- (void)updateModeButton {
    if (!self.modeButton) return;
    NSMenu *choices = [self.modeItem.submenu copy] ?: [NSMenu new];
    [choices insertItemWithTitle:@"Choose Mode" action:NULL keyEquivalent:@"" atIndex:0];
    self.modeButton.menu = choices;
}

- (void)switchOption:(NSSwitch *)sender {
    [self toggleOption:sender == self.finishItem ? finishKey : reviewKey];
}

- (NSStackView *)sendRow:(NSString *)name detail:(NSString *)detail control:(NSSwitch *)control {
    NSStackView *copy = column(@[label(name, self.textSize, NO), label(detail, self.textSize-1, YES)], 3);
    NSStackView *row = line(@[copy, control]);
    [control.trailingAnchor constraintEqualToAnchor:row.trailingAnchor].active = YES;
    [row.heightAnchor constraintGreaterThanOrEqualToAnchor:copy.heightAnchor constant:18].active = YES;
    return row;
}

- (NSStackView *)buttonPage {
    CGFloat size = self.textSize;
    self.modeButton = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    self.modeButton.accessibilityLabel = @"Choose Superwhisper mode";
    [self updateModeButton];
    self.finishItem = optionSwitch(self, @"Finish & Send", @selector(switchOption:));
    self.reviewItem = optionSwitch(self, @"Send After Review", @selector(switchOption:));
    self.accessibilityButton = linkButton(self, @"Open Accessibility…", @selector(openAccessibility));
    self.sendHint = label(@"", size-1, YES);
    self.practiceButton = actionButton(self, @"Try in Practice", @selector(showPractice));
    NSTextField *heading = label(@"Double tap in T3 Code", size+3, NO);
    heading.font = [NSFont systemFontOfSize:size+3 weight:NSFontWeightSemibold];
    return column(@[
        panel(@[line(@[setupSymbol(@"hand.tap"), label(@"Single tap", size, NO), space(), label(@"Start or stop dictation", size, YES)]),
                line(@[setupSymbol(@"square.stack"), label(@"Superwhisper", size, NO), space(), self.modeButton])]),
        line(@[linkButton(self, @"Set Up App Rules…", @selector(setupRules)), space(),
               linkButton(self, @"Superwhisper Settings…", @selector(openSettings))]),
        heading,
        panel(@[[self sendRow:@"Finish & Send" detail:@"Stop, paste and send without review." control:self.finishItem],
                [self sendRow:@"Send After Review" detail:@"Stop with one tap. Check the paste, then double tap in the same chat within 30 seconds." control:self.reviewItem]]),
        self.sendHint,
        line(@[linkButton(self, @"Send Setup…", @selector(doubleSetup)), space(),
               self.accessibilityButton]),
        line(@[setupSymbol(@"exclamationmark.triangle"), label(@"Some Mini firmware switches connections on a double tap. Leave both options off if taps go missing.", size-1, YES)]),
        line(@[space(), self.practiceButton])], 14);
}

- (NSStackView *)practicePage {
    self.practiceReceipt = label(@"", self.textSize+3, NO);
    self.doneButton = actionButton(self, @"Done", @selector(endPractice));
    return column(@[self.practiceReceipt, label(@"Practice never records or sends messages.", self.textSize, YES),
                    line(@[space(), self.doneButton])], 16);
}

- (void)buildWindow {
    if (!self.textSize) self.textSize = MAX(13, [NSFont preferredFontForTextStyle:NSFontTextStyleBody options:@{}].pointSize);
    NSRect screen = NSScreen.mainScreen.visibleFrame;
    CGFloat width = MIN(510 + 22 * (self.textSize-13), screen.size.width - 30);
    CGFloat height = MIN(558 + 16 * (self.textSize-13), screen.size.height - 50);
    self.setupWindow = [[SetupWindow alloc] initWithContentRect:NSMakeRect(0,0,width,height)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
        backing:NSBackingStoreBuffered defer:NO];
    self.setupWindow.releasedWhenClosed = NO;
    self.setupWindow.delegate = self;
    self.setupWindow.title = @"DJI Superwhisper";
    self.setupWindow.restorable = NO;
    self.setupWindow.autorecalculatesKeyViewLoop = YES;
    [self.setupWindow center];
    self.setupWindow.titlebarAppearsTransparent = YES;
    self.tabs = [NSSegmentedControl segmentedControlWithLabels:@[@"Device", @"Button", @"Practice"]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(changeTab:)];
    self.tabs.segmentStyle = NSSegmentStyleRounded;
    self.tabs.controlSize = NSControlSizeLarge;
    for (NSInteger i = 0; i < 3; ++i) [self.tabs setWidth:100 forSegment:i];
    [self.tabs sizeToFit];
    [self.tabs setFrameOrigin:NSMakePoint(round((width-NSWidth(self.tabs.frame))/2),height-48)];
    [self.setupWindow.contentView addSubview:self.tabs];
    self.scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,width,height-58)];
    self.scroll.drawsBackground = NO;
    self.scroll.hasVerticalScroller = YES;
    self.scroll.autohidesScrollers = YES;
    [self.setupWindow.contentView addSubview:self.scroll];
    self.pages = @[[self devicePage], [self buttonPage], [self practicePage]];
    SetupDocument *document = [SetupDocument new];
    self.scroll.documentView = document;
    document.translatesAutoresizingMaskIntoConstraints = NO;
    NSClipView *clip = self.scroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [document.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [document.trailingAnchor constraintEqualToAnchor:clip.trailingAnchor],
        [document.topAnchor constraintEqualToAnchor:clip.topAnchor],
    ]];
}

- (void)showTab:(SetupTab)tab {
    [self cancelGesture];
    self.setupOpen = YES;
    self.testing = tab == PracticeTab;
    if (!self.inFlight) self.message = nil;
    if (!self.setupWindow) [self buildWindow];
    self.tabs.selectedSegment = tab;
    NSView *document = self.scroll.documentView;
    NSView *page = self.pages[tab];
    if (page.superview != document) {
        document.subviews = @[page];
        page.translatesAutoresizingMaskIntoConstraints = NO;
        [NSLayoutConstraint activateConstraints:@[
            [page.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:24],
            [page.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-24],
            [page.topAnchor constraintEqualToAnchor:document.topAnchor constant:12],
            [page.bottomAnchor constraintEqualToAnchor:document.bottomAnchor constant:-20]
        ]];
        [document scrollPoint:NSZeroPoint];
    }
    NSArray<NSButton *> *buttons = @[self.primaryButton, self.practiceButton, self.doneButton];
    for (NSButton *button in buttons) button.keyEquivalent = button == buttons[tab] ? @"\r" : @"";
    self.setupWindow.defaultButtonCell = buttons[tab].cell;
    [self refreshUI];
    [self.setupWindow.contentView layoutSubtreeIfNeeded];
    if (self.live && !self.setupWindow.keyWindow) {
        [NSApp activate];
        [self.setupWindow makeKeyAndOrderFront:nil];
    }
}

- (void)changeTab:(NSSegmentedControl *)sender { [self showTab:sender.selectedSegment]; }
- (void)showDevice { [self showTab:DeviceTab]; }
- (void)showPractice { [self showTab:PracticeTab]; }
- (void)endPractice {
    if (self.setupOpen) {
        [self leaveSetup];
        [self.setupWindow close];
    } else if (self.testing) [self toggleTest];
}

- (void)windowWillClose:(NSNotification *)notification {
    [self leaveSetup];
}

- (void)leaveSetup {
    if (!self.setupOpen) return;
    [self cancelGesture];
    self.setupOpen = self.testing = NO;
    if (!self.inFlight) self.message = nil;
    [self refreshUI];
}

- (void)windowDidBecomeKey:(NSNotification *)notification {
    [self checkEnvironmentIncludingModes:YES];
    [self pollTick];
}

- (void)beginSessionAtLogin:(BOOL)login testButton:(BOOL)test {
    [self loadOptions:self.options];
    self.helpRequested = [self.options boolForKey:helpKey];
    self.testing = test;
    if (!login && !test) [self showDevice];
    [self pollTick];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)visible {
    [self showTab:self.setupOpen ? self.tabs.selectedSegment : self.testing ? PracticeTab : DeviceTab];
    return NO;
}

- (void)setPermissionHelp:(BOOL)requested {
    self.helpRequested = requested;
    [self.options setBool:requested forKey:helpKey];
}

- (void)permissionHelp {
    if (self.plan.step == SetupPermissionHelp) {
        [self revealBundle:NSBundle.mainBundle.bundleURL];
    } else {
        [self setPermissionHelp:YES];
        [self refreshUI];
    }
}

- (void)revealBundle:(NSURL *)url {
    [self.workspace activateFileViewerSelectingURLs:@[url]];
}

- (void)nextStep {
    switch (self.plan.action) {
        case SetupResume: if (self.paused) [self togglePause]; break;
        case SetupCheckAgain: [self retry]; break;
        case SetupOpenMonitoring: [self requestInputMonitoring]; break;
        case SetupOpenSuperwhisper: [self openSettings]; break;
        case SetupPractice: [self showPractice]; break;
    }
}

- (void)refreshWindow:(SetupState)s {
    BOOL permitted = s.access == SetupAccessGranted;
    [self.usbRow show:@[@"Unverified", @"Disconnected", @"Detected", @"Multiple receivers"][s.usb]
              verified:s.usb == SetupUSBDetected];
    [self.accessRow show:permitted ? @"Allowed" : @"Access needed" verified:permitted];
    BOOL connected = buttonConnected(s);
    [self.buttonRow show:s.paused ? @"Paused" : !permitted ? @"No access" : connected ? @"Connected" :
        s.usb == SetupUSBMissing ? @"Disconnected" : s.usb != SetupUSBDetected ? @"Unverified" :
        s.hidBlocked ? @"Busy" : @"Waiting" verified:connected];
    [self.appRow show:s.installed ? @"Installed" : @"Not found" verified:s.installed];
    [self.micRow show:@[@"Unverified", @"Wireless Mic Rx", @"Different mic selected", @"Unavailable"][s.input]
             verified:s.input == InputReceiver];

    NSString *title, *detail;
    switch (self.plan.step) {
        case SetupPaused: title = @"Button paused"; detail = @"Resume to reconnect to the receiver."; break;
        case SetupConnect: title = @"Plug in the USB receiver"; detail = @"Connect the receiver to your Mac. We’ll check the mic and button again when it connects."; break;
        case SetupDisconnectExtras: title = @"Choose one receiver"; detail = @"Disconnect the extra USB receivers so we can match the button to your microphone."; break;
        case SetupPermission: title = @"Enable the mic button"; detail = @"Input Monitoring lets DJI Superwhisper detect button presses. Superwhisper handles the audio."; break;
        case SetupPermissionHelp: title = @"Still waiting for access";
            detail = @"In Input Monitoring, select DJI Superwhisper and click −. Click + and add the copy shown in Finder. Choose Quit & Reopen if asked."; break;
        case SetupCheckUSB: title = @"Check the USB receiver"; detail = @"We couldn’t verify the receiver. Reconnect it and check again."; break;
        case SetupBusy: title = @"The button is busy"; detail = @"Quit other apps using the mic button, then check again."; break;
        case SetupWaiting: title = @"Waiting for the button"; detail = @"If the button doesn’t connect, unplug the receiver and plug it back in."; break;
        case SetupInstall: title = @"Install Superwhisper"; detail = @"Install the Superwhisper app in Applications, then check again."; break;
        case SetupChooseInput: title = @"Choose Wireless Mic Rx"; detail = @"In Superwhisper, open Sound and select Wireless Mic Rx. We’ll check again when you return."; break;
        case SetupReady: title = @"Try the pairing button"; detail = @"Practice one tap to start and another to finish without recording. Close settings to dictate."; break;
    }
    updateLabel(self.headline, title);
    updateLabel(self.instructions, detail);
    NSString *action = @[@"Check Again", @"Resume Button", @"Open Input Monitoring…", @"Open Superwhisper…", @"Try the Button"][self.plan.action];
    if (![self.primaryButton.title isEqual:action]) self.primaryButton.title = action;
    self.primaryButton.enabled = !self.inFlight;
    self.helpButton.hidden = self.plan.step != SetupPermission && self.plan.step != SetupPermissionHelp;
    self.monitorButton.hidden = self.plan.step != SetupPermissionHelp;
    NSString *help = self.monitorButton.hidden ? @"Already enabled?" : @"Show in Finder";
    if (![self.helpButton.title isEqual:help]) self.helpButton.title = help;
    BOOL approval = self.loginStatus == SMAppServiceStatusRequiresApproval;
    updateLabel(self.loginLabel, approval ? @"Approve login in System Settings…" : @"Launch at login");
    self.loginItem.enabled = !self.loginBusy;
    BOOL login = self.loginStatus == SMAppServiceStatusEnabled;
    if (self.loginItem.state != login) self.loginItem.state = login;
    self.loginItem.accessibilityLabel = self.loginLabel.stringValue;
    if (self.finishItem.state != self.finishEnabled) self.finishItem.state = self.finishEnabled;
    if (self.reviewItem.state != self.reviewEnabled) self.reviewItem.state = self.reviewEnabled;
    self.modeButton.enabled = s.installed && !self.inFlight && !self.loadingModes;
    self.practiceButton.enabled = !self.inFlight;
    self.accessibilityButton.hidden = !self.finishEnabled && !self.reviewEnabled;
    updateLabel(self.sendHint, self.finishEnabled || self.reviewEnabled ?
        @"Allow Accessibility and keep your T3 chat focused. Single taps now wait 0.4 seconds. See Send Setup for shortcut requirements." :
        @"Both actions are optional. With both off, a single tap works immediately once you close settings.");
    updateLabel(self.practiceReceipt, self.message ?: (connected ? @"Tap the pairing button" : @"Check the receiver in Device"));
}
