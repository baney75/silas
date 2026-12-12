// Floating macOS permission guide for Silas: docks beside System Settings with
// a draggable Silas.app row tile so the user can drop Silas straight into the
// Accessibility list, hides behind Touch ID or password sheets, retries cold
// Settings launches, and brings Silas back once Accessibility turns on.

#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>
#import <stdbool.h>
#import <stdint.h>
#import <stdlib.h>
#import <unistd.h>

typedef struct {
    double x;
    double y;
    double width;
    double height;
} SilasGuideRect;

typedef struct {
    int32_t pid;
    int32_t layer;
    double alpha;
    SilasGuideRect frame;
    bool is_settings_owner;
    bool is_system_prompt_owner;
    bool is_ignored_chrome;
} SilasGuideWindowInfo;

typedef struct {
    bool has_settings_frame;
    SilasGuideRect settings_frame;
    bool has_blocking_sheet_or_prompt;
} SilasGuideWindowAnalysis;

static NSString *const kSettingsBundleID = @"com.apple.systempreferences";
static NSString *const kAccessibilityURL =
    @"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility";

static NSPanel *gPanel;
static NSTimer *gTimer;
static BOOL gUserMoved;
static BOOL gPlacing;
static BOOL gDone;
static BOOL gSawSettings;
static CFTimeInterval gStartedAt;
static CFTimeInterval gMissingSince;
static CFTimeInterval gDoneSince;
static CFTimeInterval gGrantedAt;
static NSUInteger gSettingsRequest;
static NSTextField *gTitleLabel;
static NSView *gDragRow;
static NSTextField *gFallbackLabel;

static BOOL usesAppPicker(NSOperatingSystemVersion version) {
    return version.majorVersion > 27 || (version.majorVersion == 27 && version.minorVersion >= 3);
}

static NSString *accessibilityListName(NSOperatingSystemVersion version) {
    if (usesAppPicker(version)) return @"System & App Protection Override";
    return version.majorVersion >= 27 ? @"Device Control and Data Access" : @"Accessibility";
}

static BOOL isDarkAppearance(NSAppearance *appearance) {
    NSAppearanceName match = [appearance bestMatchFromAppearancesWithNames:@[
        NSAppearanceNameAqua,
        NSAppearanceNameDarkAqua,
    ]];
    return [match isEqualToString:NSAppearanceNameDarkAqua];
}

static NSString *displayAppName(NSURL *bundleURL) {
    NSString *name = [[NSFileManager defaultManager] displayNameAtPath:bundleURL.path];
    if ([name.pathExtension.lowercaseString isEqualToString:@"app"]) {
        name = name.stringByDeletingPathExtension;
    }
    return name.length > 0 ? name : @"Silas";
}

@interface SilasDragRowView : NSView <NSDraggingSource>
@property(nonatomic, strong) NSURL *bundleURL;
@property(nonatomic, strong) NSImage *appIcon;
@property(nonatomic, copy) NSString *appName;
@property(nonatomic, strong) NSEvent *mouseDownEvent;
@end

@implementation SilasDragRowView

- (instancetype)initWithFrame:(NSRect)frame bundleURL:(NSURL *)bundleURL {
    self = [super initWithFrame:frame];
    if (self) {
        _bundleURL = bundleURL;
        _appIcon = [[NSWorkspace sharedWorkspace] iconForFile:bundleURL.path];
        _appIcon.size = NSMakeSize(30, 30);
        _appName = displayAppName(bundleURL);
        self.toolTip = _appName;
        self.accessibilityElement = YES;
        self.accessibilityRole = NSAccessibilityImageRole;
        self.accessibilityLabel = [NSString stringWithFormat:@"%@ application", _appName];
        self.accessibilityHelp = @"Drag into the list in Settings, or use the Add button there.";
    }
    return self;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}

- (BOOL)mouseDownCanMoveWindow {
    return NO;
}

- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:NSCursor.openHandCursor];
}

- (NSRect)nameFrame {
    return NSMakeRect(48, 0, NSWidth(self.bounds) - 48 - 78, NSHeight(self.bounds));
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    BOOL dark = isDarkAppearance(self.effectiveAppearance);
    NSRect rect = NSInsetRect(self.bounds, 0.5, 0.5);
    NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:9 yRadius:9];
    [[NSColor colorWithWhite:(dark ? 0.20 : 0.91) alpha:1.0] setFill];
    [pill fill];
    [[NSColor colorWithWhite:(dark ? 1.0 : 0.0) alpha:(dark ? 0.14 : 0.12)] setStroke];
    pill.lineWidth = 1.0;
    [pill stroke];

    CGFloat iconY = floor((self.bounds.size.height - 30.0) / 2.0);
    [self.appIcon drawInRect:NSMakeRect(10.0, iconY, 30.0, 30.0)];

    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    style.lineBreakMode = NSLineBreakByTruncatingMiddle;
    NSDictionary *nameAttrs = @{
        NSParagraphStyleAttributeName: style,
        NSFontAttributeName: [NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName: [NSColor colorWithWhite:(dark ? 0.95 : 0.12) alpha:1.0],
    };
    NSSize nameSize = [self.appName sizeWithAttributes:nameAttrs];
    CGFloat textY = floor((self.bounds.size.height - nameSize.height) / 2.0);
    NSRect name = self.nameFrame;
    name.origin.y = textY;
    name.size.height = ceil(nameSize.height);
    [self.appName drawInRect:name withAttributes:nameAttrs];

    NSDictionary *hintAttrs = @{
        NSFontAttributeName: [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: [NSColor colorWithWhite:(dark ? 0.88 : 0.26) alpha:1.0],
    };
    NSString *hint = @"Drag";
    NSSize hintSize = [hint sizeWithAttributes:hintAttrs];
    CGFloat hintX = NSWidth(self.bounds) - hintSize.width - 32;
    [hint drawAtPoint:NSMakePoint(hintX, floor((NSHeight(self.bounds) - hintSize.height) / 2))
       withAttributes:hintAttrs];
    [hintAttrs[NSForegroundColorAttributeName] setFill];
    for (NSInteger x = 0; x < 2; x++) {
        for (NSInteger y = -1; y <= 1; y++) {
            NSPoint dot = NSMakePoint(NSWidth(self.bounds) - 19 + 5*x, NSMidY(self.bounds) + 5*y);
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(dot.x - 1.25, dot.y - 1.25, 2.5, 2.5)] fill];
        }
    }
}

- (void)mouseDown:(NSEvent *)event {
    self.mouseDownEvent = event;
}

- (void)mouseUp:(NSEvent *)event {
    (void)event;
    self.mouseDownEvent = nil;
}

- (NSDraggingItem *)appDragItem {
    // NSURL advertises public.file-url, including when the path needs escaping.
    // Never substitute the display name, executable path or general pasteboard.
    return [[NSDraggingItem alloc] initWithPasteboardWriter:self.bundleURL];
}

- (void)mouseDragged:(NSEvent *)event {
    if (self.mouseDownEvent == nil) {
        return;
    }
    CGFloat dx = event.locationInWindow.x - self.mouseDownEvent.locationInWindow.x;
    CGFloat dy = event.locationInWindow.y - self.mouseDownEvent.locationInWindow.y;
    if (hypot(dx, dy) < 3.0) {
        return;
    }
    NSDraggingItem *item = [self appDragItem];
    NSBitmapImageRep *rep = [self bitmapImageRepForCachingDisplayInRect:self.bounds];
    [self cacheDisplayInRect:self.bounds toBitmapImageRep:rep];
    NSImage *snapshot = [[NSImage alloc] initWithSize:self.bounds.size];
    [snapshot addRepresentation:rep];
    [item setDraggingFrame:self.bounds contents:snapshot];

    NSDraggingSession *session = [self beginDraggingSessionWithItems:@[ item ]
                                                               event:self.mouseDownEvent
                                                              source:self];
    session.animatesToStartingPositionsOnCancelOrFail = YES;
    session.draggingFormation = NSDraggingFormationNone;
    self.mouseDownEvent = nil;
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    (void)session;
    return context == NSDraggingContextOutsideApplication
        ? (NSDragOperationCopy | NSDragOperationLink | NSDragOperationGeneric)
        : NSDragOperationNone;
}

@end

@interface SilasGuidePanel : NSPanel
@end

@implementation SilasGuidePanel
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

static void closeGuideOnMain(void);

@interface SilasGuideDelegate : NSObject <NSWindowDelegate>
@end

@implementation SilasGuideDelegate
- (void)windowDidMove:(NSNotification *)notification {
    (void)notification;
    if (!gPlacing) {
        gUserMoved = YES;
    }
}
- (void)dismissGuide:(id)sender {
    (void)sender;
    closeGuideOnMain();
}
@end

static SilasGuideDelegate *gDelegate;

static BOOL isSystemPromptOwner(NSString *owner) {
    return [owner isEqualToString:@"SecurityAgent"] ||
           [owner isEqualToString:@"CoreServicesUIAgent"] ||
           [owner isEqualToString:@"LocalAuthenticationUIAgent"] ||
           [owner isEqualToString:@"UniversalAccessAuthWarn"] ||
           [owner isEqualToString:@"Open and Save Panel Service"] ||
           [owner isEqualToString:@"UserNotificationCenter"];
}

static BOOL isIgnoredChromeOwner(NSString *owner) {
    return [owner isEqualToString:@"Window Server"] ||
           [owner isEqualToString:@"Dock"] ||
           [owner isEqualToString:@"Control Center"] ||
           [owner isEqualToString:@"SystemUIServer"] ||
           [owner isEqualToString:@"Notification Center"];
}

static bool rectsIntersect(SilasGuideRect a, SilasGuideRect b) {
    return a.x < b.x + b.width &&
           a.x + a.width > b.x &&
           a.y < b.y + b.height &&
           a.y + a.height > b.y;
}

static SilasGuideWindowAnalysis analyzeWindows(
    const SilasGuideWindowInfo *windows,
    size_t count,
    int32_t self_pid
) {
    SilasGuideWindowAnalysis out = { false, {0, 0, 0, 0}, false };
    if (windows == NULL || count == 0) {
        return out;
    }
    size_t settingsIndex = count;
    double bestArea = 0.0;
    for (size_t i = 0; i < count; i++) {
        SilasGuideWindowInfo w = windows[i];
        if (!w.is_settings_owner || w.layer != 0 || w.alpha <= 0.01) continue;
        if (w.frame.width < 300.0 || w.frame.height < 200.0) continue;
        double area = w.frame.width * w.frame.height;
        if (!out.has_settings_frame || area > bestArea) {
            out.has_settings_frame = true;
            out.settings_frame = w.frame;
            settingsIndex = i;
            bestArea = area;
        }
    }
    size_t settingsVisible = 0;
    for (size_t i = 0; i < count; i++) {
        SilasGuideWindowInfo w = windows[i];
        if (w.alpha <= 0.01 || w.frame.width < 100.0 || w.frame.height < 60.0) continue;
        if (w.is_settings_owner) {
            if (w.layer >= 0 && w.layer < 24) {
                settingsVisible += 1;
                if (w.layer > 0) out.has_blocking_sheet_or_prompt = true;
            }
            continue;
        }
        if (w.is_system_prompt_owner && w.layer >= 0) {
            out.has_blocking_sheet_or_prompt = true;
            continue;
        }
        if (!out.has_settings_frame || w.is_ignored_chrome || w.pid == self_pid) continue;
        if (rectsIntersect(w.frame, out.settings_frame)) {
            if (w.layer == 8 || (w.layer == 0 && i < settingsIndex)) {
                out.has_blocking_sheet_or_prompt = true;
            }
        }
    }
    if (settingsVisible > 1) {
        out.has_blocking_sheet_or_prompt = true;
    }
    return out;
}

static SilasGuideWindowAnalysis inspectSettingsWindows(void) {
    NSArray<NSRunningApplication *> *apps =
        [NSRunningApplication runningApplicationsWithBundleIdentifier:kSettingsBundleID];
    pid_t settingsPID = apps.count > 0 ? apps.firstObject.processIdentifier : 0;
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements,
        kCGNullWindowID
    ));
    size_t count = (size_t)windows.count;
    if (count == 0) {
        return analyzeWindows(NULL, 0, (int32_t)getpid());
    }
    SilasGuideWindowInfo *entries = calloc(count, sizeof(SilasGuideWindowInfo));
    if (entries == NULL) {
        return analyzeWindows(NULL, 0, (int32_t)getpid());
    }
    size_t valid = 0;
    for (NSDictionary *w in windows) {
        CGRect frame;
        if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)w[(id)kCGWindowBounds], &frame)) {
            continue;
        }
        NSString *owner = w[(id)kCGWindowOwnerName] ?: @"";
        int32_t pid = (int32_t)[w[(id)kCGWindowOwnerPID] intValue];
        int32_t layer = (int32_t)[w[(id)kCGWindowLayer] integerValue];
        NSNumber *alphaNum = w[(id)kCGWindowAlpha];
        double alpha = alphaNum != nil ? alphaNum.doubleValue : 1.0;
        BOOL isSettings = (settingsPID > 0 && pid == (int32_t)settingsPID) ||
                          [owner isEqualToString:@"System Settings"] ||
                          [owner isEqualToString:@"System Preferences"];
        entries[valid++] = (SilasGuideWindowInfo){
            .pid = pid,
            .layer = layer,
            .alpha = alpha,
            .frame = { frame.origin.x, frame.origin.y, frame.size.width, frame.size.height },
            .is_settings_owner = isSettings,
            .is_system_prompt_owner = isSystemPromptOwner(owner),
            .is_ignored_chrome = isIgnoredChromeOwner(owner),
        };
    }
    SilasGuideWindowAnalysis res = analyzeWindows(entries, valid, (int32_t)getpid());
    free(entries);
    return res;
}

static NSRect appKitRect(SilasGuideRect server) {
    NSScreen *primary = NSScreen.screens.firstObject;
    if (primary == nil) {
        return NSMakeRect(server.x, server.y, server.width, server.height);
    }
    return NSMakeRect(
        server.x,
        primary.frame.size.height - server.y - server.height,
        server.width,
        server.height
    );
}

static CGFloat clampCG(CGFloat v, CGFloat lo, CGFloat hi) {
    if (lo > hi) return lo;
    return MIN(MAX(v, lo), hi);
}

static NSRect visibleFrameForSettings(NSRect settings) {
    NSScreen *bestScreen = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    CGFloat bestOverlap = -1.0;
    for (NSScreen *s in NSScreen.screens) {
        NSRect inter = NSIntersectionRect(s.visibleFrame, settings);
        CGFloat area = NSIsEmptyRect(inter) ? 0.0 : inter.size.width * inter.size.height;
        if (area > bestOverlap) {
            bestOverlap = area;
            bestScreen = s;
        }
    }
    return bestScreen != nil ? bestScreen.visibleFrame : settings;
}

static NSRect placeBesideSettings(NSRect settings, NSRect visible, NSSize panelSize, BOOL protectedMode) {
    const CGFloat gap = 12.0;
    if (protectedMode) {
        CGFloat x = clampCG(NSMidX(settings) - panelSize.width / 2.0, visible.origin.x + gap,
                            NSMaxX(visible) - panelSize.width - gap);
        NSRect above = NSMakeRect(x, NSMaxY(settings) + gap, panelSize.width, panelSize.height);
        if (NSContainsRect(visible, above)) return above;
        NSRect below = NSMakeRect(x, settings.origin.y - gap - panelSize.height, panelSize.width, panelSize.height);
        if (NSContainsRect(visible, below)) return below;
        CGFloat topY = clampCG(NSMaxY(visible) - panelSize.height - gap, visible.origin.y + gap,
                               NSMaxY(visible) - panelSize.height - gap);
        return NSMakeRect(x, topY, panelSize.width, panelSize.height);
    }
    CGFloat topY = MIN(NSMaxY(settings) - 52.0, NSMaxY(visible)) - panelSize.height;
    CGFloat y = clampCG(topY, visible.origin.y + gap, NSMaxY(visible) - panelSize.height - gap);
    NSRect right = NSMakeRect(NSMaxX(settings) + gap, y, panelSize.width, panelSize.height);
    if (NSContainsRect(visible, right)) return right;
    NSRect left = NSMakeRect(settings.origin.x - gap - panelSize.width, y, panelSize.width, panelSize.height);
    if (NSContainsRect(visible, left)) return left;
    CGFloat x = clampCG(settings.origin.x, visible.origin.x + gap, NSMaxX(visible) - panelSize.width - gap);
    NSRect below = NSMakeRect(x, settings.origin.y - gap - panelSize.height, panelSize.width, panelSize.height);
    if (NSContainsRect(visible, below)) return below;
    NSRect above = NSMakeRect(x, NSMaxY(settings) + gap, panelSize.width, panelSize.height);
    if (NSContainsRect(visible, above)) return above;
    return NSMakeRect(clampCG(settings.origin.x + gap, visible.origin.x + gap, NSMaxX(visible) - panelSize.width - gap),
                      clampCG(settings.origin.y + gap, visible.origin.y + gap, NSMaxY(visible) - panelSize.height - gap),
                      panelSize.width, panelSize.height);
}

static void openAccessibilityPaneWithRetry(void) {
    NSURL *url = [NSURL URLWithString:kAccessibilityURL];
    if (url == nil) return;
    BOOL cold = [NSRunningApplication runningApplicationsWithBundleIdentifier:kSettingsBundleID].count == 0;
    NSUInteger req = ++gSettingsRequest;
    [[NSWorkspace sharedWorkspace] openURL:url];
    if (!cold) return;
    for (NSNumber *delay in @[ @0.45, @1.25 ]) {
        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
            dispatch_get_main_queue(),
            ^{
                if (req == gSettingsRequest) {
                    [[NSWorkspace sharedWorkspace] openURL:url];
                }
            }
        );
    }
}

static NSSize guideSize(NSOperatingSystemVersion version) {
    return NSMakeSize(316.0, usesAppPicker(version) ? 88.0 : 138.0);
}

static void buildPanelIfNeeded(NSSize size) {
    if (gPanel != nil) return;
    gPanel = [[SilasGuidePanel alloc]
        initWithContentRect:NSMakeRect(0, 0, size.width, size.height)
                  styleMask:(NSWindowStyleMaskNonactivatingPanel | NSWindowStyleMaskBorderless)
                    backing:NSBackingStoreBuffered
                      defer:YES];
    gPanel.floatingPanel = YES;
    gPanel.level = NSFloatingWindowLevel;
    gPanel.hidesOnDeactivate = NO;
    gPanel.becomesKeyOnlyIfNeeded = YES;
    gPanel.worksWhenModal = YES;
    gPanel.opaque = NO;
    gPanel.backgroundColor = NSColor.clearColor;
    gPanel.hasShadow = YES;
    gPanel.movable = YES;
    gPanel.movableByWindowBackground = YES;
    gPanel.releasedWhenClosed = NO;
    gPanel.collectionBehavior =
        NSWindowCollectionBehaviorFullScreenAuxiliary |
        NSWindowCollectionBehaviorTransient |
        NSWindowCollectionBehaviorIgnoresCycle;
    gDelegate = [[SilasGuideDelegate alloc] init];
    gPanel.delegate = gDelegate;
}

@interface SilasGuideSurface : NSView
@end

@implementation SilasGuideSurface
- (void)drawRect:(NSRect)dirtyRect {
    BOOL dark = isDarkAppearance(self.effectiveAppearance);
    [[NSColor colorWithWhite:dark ? 0.105 : 0.98 alpha:1] setFill];
    NSRectFill(dirtyRect);
}
@end

static NSView *guideContent(NSURL *bundleURL, NSOperatingSystemVersion version) {
    const NSSize size = guideSize(version);
    BOOL picker = usesAppPicker(version);
    NSView *bg = [[SilasGuideSurface alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    bg.wantsLayer = YES;
    bg.layer.cornerRadius = 12.0;
    bg.layer.masksToBounds = YES;
    bg.layer.borderWidth = 1.0;
    bg.layer.borderColor = [NSColor.separatorColor CGColor];

    gTitleLabel = [NSTextField labelWithString:accessibilityListName(version)];
    gTitleLabel.frame = NSMakeRect(14.0, size.height - 31.0, size.width - 48.0, 18.0);
    gTitleLabel.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold];
    gTitleLabel.textColor = NSColor.labelColor;
    [bg addSubview:gTitleLabel];

    NSButton *closeBtn = [NSButton buttonWithTitle:@"×" target:gDelegate action:@selector(dismissGuide:)];
    closeBtn.bordered = NO;
    closeBtn.accessibilityLabel = @"Close permission guide";
    closeBtn.frame = NSMakeRect(size.width - 30.0, size.height - 30.0, 22.0, 22.0);
    closeBtn.font = [NSFont systemFontOfSize:15.0 weight:NSFontWeightMedium];
    [bg addSubview:closeBtn];

    gDragRow = nil;
    if (!picker) {
        gDragRow = [[SilasDragRowView alloc] initWithFrame:NSMakeRect(14.0, 12.0, size.width - 28.0, 44.0)
                                                 bundleURL:bundleURL];
        [bg addSubview:gDragRow];
    }

    NSString *help = picker
        ? @"For keyboard access, use Add to select Silas.\nChoose where Silas can type."
        : @"Drag Silas into the list or use Add (+).\nTurn on Silas for keyboard access.";
    gFallbackLabel = [NSTextField wrappingLabelWithString:help];
    gFallbackLabel.frame = NSMakeRect(14.0, size.height - 72.0, size.width - 28.0, 36.0);
    gFallbackLabel.font = [NSFont systemFontOfSize:12.5];
    gFallbackLabel.textColor = NSColor.labelColor;
    [bg addSubview:gFallbackLabel];
    return bg;
}

static void closeGuideOnMain(void) {
    gSettingsRequest += 1;
    [gTimer invalidate];
    gTimer = nil;
    gDone = NO;
    gSawSettings = NO;
    gUserMoved = NO;
    gMissingSince = 0;
    gDoneSince = 0;
    if (gPanel != nil && gPanel.isVisible) {
        [gPanel orderOut:nil];
    }
}

static void showGranted(void) {
    gTitleLabel.stringValue = @"Keyboard access is on";
    gTitleLabel.alignment = NSTextAlignmentCenter;
    NSRect bounds = gTitleLabel.superview.bounds;
    gTitleLabel.frame = NSMakeRect(14, floor(NSMidY(bounds)) - 26, NSWidth(bounds) - 28, 18);
    NSImage *check = [NSImage imageWithSystemSymbolName:@"checkmark.circle.fill" accessibilityDescription:nil];
    NSImageView *success = [NSImageView imageViewWithImage:check];
    success.imageScaling = NSImageScaleProportionallyUpOrDown;
    success.contentTintColor = [NSColor colorWithSRGBRed:0.84 green:0.68 blue:0.27 alpha:1];
    success.frame = NSMakeRect(NSMidX(bounds) - 12, NSMidY(bounds), 24, 24);
    [gTitleLabel.superview addSubview:success];
    gDragRow.hidden = YES;
    gFallbackLabel.hidden = YES;
}

static NSView *startGuide(NSURL *url, NSOperatingSystemVersion version, BOOL granted, CFTimeInterval now) {
    NSView *content = guideContent(url, version);
    gDone = granted;
    gGrantedAt = now;
    gSawSettings = NO;
    gUserMoved = NO;
    gStartedAt = now;
    gMissingSince = 0;
    gDoneSince = 0;
    if (granted) showGranted();
    return content;
}

static void tickGuide(BOOL granted, CFTimeInterval now, SilasGuideWindowAnalysis analysis) {
    if (gDone && !granted) {
        closeGuideOnMain();
        return;
    }
    if (granted && !gDone) {
        gDone = YES;
        gGrantedAt = now;
        showGranted();
        [NSApp activateIgnoringOtherApps:YES];
    }
    if (gDone && (gDoneSince ? now - gDoneSince >= 1.1 : now - gGrantedAt >= 10.0)) {
        closeGuideOnMain();
        return;
    }

    if (!analysis.has_settings_frame) {
        if (!gSawSettings) {
            if (now - gStartedAt > 10.0) {
                closeGuideOnMain();
            }
            return;
        }
        if (gMissingSince == 0) {
            gMissingSince = now;
        } else if (now - gMissingSince >= 0.8) {
            closeGuideOnMain();
        }
        return;
    }

    gSawSettings = YES;
    gMissingSince = 0;

    if (analysis.has_blocking_sheet_or_prompt) {
        if (gPanel != nil && gPanel.isVisible) {
            [gPanel orderOut:nil];
        }
        return;
    }

    if (!gUserMoved) {
        NSRect settingsAppKit = appKitRect(analysis.settings_frame);
        NSRect target = placeBesideSettings(settingsAppKit, visibleFrameForSettings(settingsAppKit),
                                            gPanel.frame.size, gDragRow == nil);
        gPlacing = YES;
        [gPanel setFrame:target display:YES];
        gPlacing = NO;
    }
    if (!gPanel.isVisible) {
        [gPanel orderFrontRegardless];
    }
    // Cold Settings launches and blocking sheets must not consume the confirmation.
    if (gDone && !gDoneSince && gPanel.isVisible) gDoneSince = now;
}

// Finish the guide command before the host opens the next pane. Otherwise
// a queued show or a cold-launch retry can take the user back to keyboard access.
static void runGuideCommand(dispatch_block_t command) {
    if (NSThread.isMainThread) command();
    else dispatch_sync(dispatch_get_main_queue(), command);
}

void silas_permission_guide_show(void) {
    runGuideCommand(^{
        openAccessibilityPaneWithRetry();
        NSURL *bundleURL = NSBundle.mainBundle.bundleURL;
        if (!bundleURL.isFileURL || ![bundleURL.pathExtension.lowercaseString isEqualToString:@"app"]) {
            return;
        }
        // A repeated request after a grant can show confirmation without taking focus.
        BOOL granted = AXIsProcessTrusted();
        NSOperatingSystemVersion version = NSProcessInfo.processInfo.operatingSystemVersion;
        buildPanelIfNeeded(guideSize(version));
        gPanel.contentView = startGuide(bundleURL, version, granted, CACurrentMediaTime());
        [gTimer invalidate];
        gTimer = [NSTimer scheduledTimerWithTimeInterval:0.25
                                                 repeats:YES
                                                   block:^(NSTimer *t) {
            (void)t;
            tickGuide(AXIsProcessTrusted(), CACurrentMediaTime(), inspectSettingsWindows());
        }];
        [[NSRunLoop mainRunLoop] addTimer:gTimer forMode:NSRunLoopCommonModes];
    });
}

void silas_permission_guide_close(void) {
    runGuideCommand(^{
        closeGuideOnMain();
    });
}
