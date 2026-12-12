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
    NSURL *url = [NSURL fileURLWithPath:@"/Synthetic Apps/Silas résumé.app" isDirectory:YES];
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
    NSURL *destination = [NSURL URLWithString:file];
    assert(destination.isFileURL && [destination.path isEqualToString:url.path]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        checkIconDrag();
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
