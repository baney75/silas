// clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit -framework QuartzCore \
//   -framework CoreGraphics -framework ApplicationServices tests/permission-guide.m -o /tmp/silas-guide-test
// Pure offscreen checks. No guide window, drag session, clipboard or permission prompt.
#import "../src-tauri/native/permission_guide.m"
#import <assert.h>

// Stop at AppKit's drag boundary. The test never begins a system drag.
@interface DragProbe : SilasDragRowView
@property(nonatomic, strong) NSDraggingItem *captured;
@property(nonatomic) NSUInteger starts;
@end
@implementation DragProbe
- (NSDraggingSession *)beginDraggingSessionWithItems:(NSArray<NSDraggingItem *> *)items
                                              event:(NSEvent *)event source:(id<NSDraggingSource>)source {
    assert(source == self && items.count == 1 && event == self.mouseDownEvent);
    self.starts++;
    self.captured = items.firstObject;
    return (NSDraggingSession *)[self emptySession];
}
- (id)emptySession { return nil; }
@end

static NSEvent *mouse(NSEventType type, CGFloat delta) {
    return [NSEvent mouseEventWithType:type location:NSMakePoint(24 + delta, 20) modifierFlags:0
                             timestamp:0 windowNumber:0 context:nil eventNumber:1 clickCount:1 pressure:1];
}

static void checkIconDrag(void) {
    NSURL *url = [NSURL fileURLWithPath:@"/Synthetic Apps/Silas résumé extra long name with spaces beta release.app" isDirectory:YES];
    DragProbe *row = [[DragProbe alloc] initWithFrame:NSMakeRect(0, 0, 270, 44) bundleURL:url];
    assert(row.appIcon != nil);
    assert([row hitTest:NSMakePoint(24, 20)] == row);
    NSEvent *down = mouse(NSEventTypeLeftMouseDown, 0);
    NSEvent *drag = mouse(NSEventTypeLeftMouseDragged, 3);
    [row mouseDown:down];
    [row mouseDragged:mouse(NSEventTypeLeftMouseDragged, 2)];
    assert(row.starts == 0);
    [row mouseUp:mouse(NSEventTypeLeftMouseUp, 2)];
    [row mouseDragged:drag];
    assert(row.starts == 0);
    [row mouseDown:down];
    [row mouseDragged:drag];
    assert(row.starts == 1);
    [row mouseDragged:mouse(NSEventTypeLeftMouseDragged, 12)];
    assert(row.starts == 1 && row.mouseDownEvent == nil);
    assert(NSEqualRects(row.captured.draggingFrame, row.bounds));
    NSString *file = [row.captured.item pasteboardPropertyListForType:NSPasteboardTypeFileURL];
    NSURL *destination = [NSURL URLWithString:file];
    assert(destination.isFileURL && [destination.path isEqualToString:url.path]);
}

static void checkGrip(NSView *row) {
    NSRect bounds = row.bounds;
    for (NSAppearanceName name in @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]) {
        row.appearance = [NSAppearance appearanceNamed:name];
        NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
            pixelsWide:2*NSWidth(bounds) pixelsHigh:2*NSHeight(bounds) bitsPerSample:8
            samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace
            bytesPerRow:0 bitsPerPixel:0];
        bitmap.size = bounds.size;
        [row displayRectIgnoringOpacity:bounds inContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap]];
        for (NSInteger y = -1; y <= 1; y++) {
            NSInteger py = 2*(NSMidY(bounds) + 5*y);
            CGFloat background = [bitmap colorAtX:2*(NSWidth(bounds) - 7) y:py].brightnessComponent;
            for (NSInteger x = 0; x < 2; x++) {
                NSInteger px = 2*(NSWidth(bounds) - 19 + 5*x);
                CGFloat dot = [bitmap colorAtX:px y:py].brightnessComponent;
                assert(fabs(dot - background) > 0.22);
            }
        }
    }
}

// Simulate visibility at the panel boundary without displaying a system window.
@interface PanelProbe : NSObject
@property BOOL visible;
@end
@implementation PanelProbe
- (BOOL)isVisible { return self.visible; }
- (void)orderFrontRegardless { self.visible = YES; }
- (void)orderOut:(id)sender { (void)sender; self.visible = NO; }
@end

static void checkAlreadyGranted(void) {
    NSURL *url = [NSURL fileURLWithPath:@"/Synthetic Apps/Silas.app" isDirectory:YES];
    NSView *view = startGuide(url, (NSOperatingSystemVersion){27, 2, 0}, YES, 10);
    assert(view && gDone && gDragRow.hidden && gFallbackLabel.hidden);
    assert([gTitleLabel.stringValue containsString:@"Keyboard access is on"]);
    SilasGuideWindowAnalysis missing = {0};
    tickGuide(YES, 12, missing);
    assert(gDone && !gDoneSince);
    PanelProbe *panel = [PanelProbe new];
    gPanel = (NSPanel *)panel;
    gUserMoved = YES;
    SilasGuideWindowAnalysis settings = {.has_settings_frame = true, .has_blocking_sheet_or_prompt = true};
    tickGuide(YES, 12.5, settings);
    assert(!gDoneSince && !panel.visible);
    settings.has_blocking_sheet_or_prompt = false;
    tickGuide(YES, 13, settings);
    assert(panel.visible && gDoneSince == 13);
    tickGuide(YES, 14, settings);
    assert(gDone);
    tickGuide(YES, 14.2, settings);
    assert(!gDone);
    view = startGuide(url, (NSOperatingSystemVersion){27, 3, 0}, YES, 15);
    assert(view && gDone && !gDragRow && gFallbackLabel.hidden);
    tickGuide(NO, 15.1, missing);
    assert(!gDone && !panel.visible);
    view = startGuide(url, (NSOperatingSystemVersion){27, 2, 0}, YES, 20);
    settings.has_blocking_sheet_or_prompt = true;
    gTimer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *t) { (void)t; }];
    for (int i = 1; i <= 44 && gTimer; ++i) tickGuide(YES, 20 + i * 0.25, settings);
    assert(!gTimer && !panel.visible);
    gPanel = nil;
    assert(!gDone);
}

static void checkVersion(NSInteger major, NSInteger minor, NSString *name, BOOL expectsDrag) {
    NSURL *url = [NSURL fileURLWithPath:@"/Synthetic Apps/Silas résumé extra long name with spaces beta release.app" isDirectory:YES];
    NSView *content = guideContent(url, (NSOperatingSystemVersion){major, minor, 0});
    assert([gTitleLabel.stringValue isEqualToString:name]);
    assert((gDragRow != nil) == expectsDrag);
    assert([gFallbackLabel.stringValue containsString:@"keyboard"]);
    assert([gFallbackLabel.stringValue containsString:@"Add"]);
    assert(!NSIntersectsRect(gTitleLabel.frame, gFallbackLabel.frame));
    NSButton *close = nil;
    for (NSView *child in content.subviews) {
        assert(NSContainsRect(content.bounds, child.frame));
        if ([child isKindOfClass:NSButton.class]) close = (NSButton *)child;
    }
    assert(close != nil && !NSIntersectsRect(close.frame, gTitleLabel.frame));
    assert(!NSIntersectsRect(close.frame, gFallbackLabel.frame));
    assert(NSContainsRect(content.bounds, gFallbackLabel.frame));
    for (NSTextField *label in @[gTitleLabel, gFallbackLabel]) {
        NSSize fit = [label.cell cellSizeForBounds:NSMakeRect(0, 0, label.frame.size.width, 1000)];
        assert(fit.height <= label.frame.size.height && fit.width <= label.frame.size.width);
    }
    NSView *rowView = gDragRow;
    if (expectsDrag) checkGrip(rowView);
    showGranted();
    assert([gTitleLabel.stringValue containsString:@"Keyboard access is on"]);
    assert(gFallbackLabel.hidden && (!rowView || rowView.hidden));
    assert(!NSIntersectsRect(close.frame, gTitleLabel.frame));
    if (!expectsDrag) {
        assert(![gFallbackLabel.stringValue containsString:@"Drag"]);
        return;
    }
    SilasDragRowView *row = (SilasDragRowView *)gDragRow;
    assert(NSContainsRect(row.bounds, row.nameFrame));
    assert(NSMaxX(row.nameFrame) <= NSWidth(row.bounds) - 72);
    assert([row.toolTip isEqualToString:row.appName] && row.appName.length > 40);
    assert([row acceptsFirstMouse:nil] && !row.mouseDownCanMoveWindow);
    assert(!NSIntersectsRect(gFallbackLabel.frame, row.frame));
    NSDraggingItem *item = [row appDragItem];
    id<NSPasteboardWriting> writer = [item item];
    NSString *file = [writer pasteboardPropertyListForType:NSPasteboardTypeFileURL];
    assert([NSURL URLWithString:file].isFileURL);
    NSURL *destination = [NSURL URLWithString:file];
    assert(destination.isFileURL && [destination.path isEqualToString:url.path]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        checkIconDrag();
        checkAlreadyGranted();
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
