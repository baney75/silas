// clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit -framework QuartzCore \
//   -framework CoreGraphics -framework ApplicationServices tests/permission-guide.m -o /tmp/silas-guide-test
// Pure offscreen checks. No guide window, drag session, clipboard or permission prompt.
#import "../src-tauri/native/permission_guide.m"
#import <assert.h>

static void checkVersion(NSInteger major, NSInteger minor, NSString *name, BOOL expectsDrag) {
    NSURL *url = [NSURL fileURLWithPath:@"/Synthetic Apps/Silas résumé.app" isDirectory:YES];
    NSView *content = guideContent(url, (NSOperatingSystemVersion){major, minor, 0});
    assert([gTitleLabel.stringValue isEqualToString:name]);
    assert((gDragRow != nil) == expectsDrag);
    assert(NSContainsRect(content.bounds, gFallbackLabel.frame));
    for (NSTextField *label in @[gTitleLabel, gFallbackLabel]) {
        NSSize fit = [label.cell cellSizeForBounds:NSMakeRect(0, 0, label.frame.size.width, 1000)];
        assert(fit.height <= label.frame.size.height && fit.width <= label.frame.size.width);
    }
    if (!expectsDrag) {
        assert(![gFallbackLabel.stringValue containsString:@"Drag"]);
        return;
    }
    SilasDragRowView *row = (SilasDragRowView *)gDragRow;
    assert([row acceptsFirstMouse:nil] && !row.mouseDownCanMoveWindow);
    assert(!NSIntersectsRect(gFallbackLabel.frame, row.frame));
    NSDraggingItem *item = [row appDragItem];
    id<NSPasteboardWriting> writer = [item item];
    NSString *file = [writer pasteboardPropertyListForType:NSPasteboardTypeFileURL];
    assert([NSURL URLWithString:file].isFileURL);
    assert([[NSURL URLWithString:file].path isEqualToString:url.path]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        checkVersion(15, 7, @"Accessibility", YES);
        checkVersion(27, 2, @"Device Control and Data Access", YES);
        checkVersion(27, 3, @"System & App Protection Override", NO);
        checkVersion(28, 0, @"System & App Protection Override", NO);

        NSSize size = guideSize((NSOperatingSystemVersion){27, 2, 0});
        NSRect visible = NSMakeRect(-1280, 25, 1280, 800);
        NSRect clipped = NSInsetRect(visible, -150, -50);
        assert(NSContainsRect(visible, placeBesideSettings(clipped, visible, size, NO)));
        NSRect centered = NSMakeRect(-980, 80, 610, 680);
        NSRect panel = placeBesideSettings(centered, visible, size, NO);
        assert(NSContainsRect(visible, panel) && !NSIntersectsRect(centered, panel));

        SilasGuideWindowInfo windows[] = {
            {.alpha = 1, .frame = {20, 20, 300, 180}, .is_system_prompt_owner = true},
            {.alpha = 1, .frame = {0, 0, 600, 500}, .is_settings_owner = true},
        };
        assert(analyzeWindows(windows, 2, 123).has_blocking_sheet_or_prompt);
        assert(!analyzeWindows(windows + 1, 1, 123).has_blocking_sheet_or_prompt);
        // A switch to microphone must cancel the outstanding cold-launch
        // retries before its own pane opens, even on the main thread.
        NSUInteger pending = gSettingsRequest;
        gTimer = [NSTimer timerWithTimeInterval:5 repeats:NO block:^(NSTimer *t) { (void)t; }];
        silas_permission_guide_close();
        assert(gSettingsRequest != pending && gTimer == nil);
        puts("Mac guide: pane names, file URL, fallback, fit, placement and prompt passed");
    }
}
