#include "AppMenu.hpp"

#ifdef __APPLE__
#import <AVFoundation/AVFoundation.h>
#import <Cocoa/Cocoa.h>
#import <CoreMedia/CoreMedia.h>
#import <QuartzCore/CAMetalLayer.h>
#include <atomic>
#include <cmath>
#include <mutex>
#include <deque>

namespace {

std::mutex g_mutex;
std::deque<ps2::appmenu::Action> g_queue;
ps2::appmenu::State g_state;
std::atomic<int> g_menu_open_depth{0};
NSWindow *g_observed_window = nil;

void push_action(ps2::appmenu::ActionKind kind, int value = 0) {
    std::lock_guard<std::mutex> lock(g_mutex);
    g_queue.push_back({kind, value});
}

void apply_fullscreen_presentation(bool fullscreen) {
    const NSApplicationPresentationOptions opts = fullscreen
        ? (NSApplicationPresentationFullScreen | NSApplicationPresentationAutoHideMenuBar | NSApplicationPresentationAutoHideDock)
        : NSApplicationPresentationDefault;
    if ([NSApp presentationOptions] != opts) {
        [NSApp setPresentationOptions:opts];
    }
}

}  // namespace

@interface SuikodenMenuTarget : NSObject <NSMenuDelegate>
@property(nonatomic, strong) NSMenuItem *fullscreenItem;
@property(nonatomic, strong) NSMenuItem *widescreenItem;
@property(nonatomic, strong) NSMenuItem *hdFontItem;
@property(nonatomic, strong) NSMenuItem *proportionalKerningItem;
@property(nonatomic, strong) NSMenuItem *hdUiSmoothItem;
@property(nonatomic, strong) NSMenuItem *trueColorItem;
@property(nonatomic, strong) NSMenuItem *hd3dSmoothItem;
@property(nonatomic, strong) NSMenuItem *hdAiTexturesItem;
@property(nonatomic, strong) NSMenuItem *hdAiEnvironmentsItem;
@property(nonatomic, strong) NSMenuItem *hdAiPortraitsItem;
@property(nonatomic, strong) NSMenuItem *hdAiVfxItem;
@property(nonatomic, strong) NSMenuItem *chrisRoyalArmorItem;
@property(nonatomic, strong) NSMenuItem *metalHudItem;
@property(nonatomic, strong) NSMenuItem *hd4kFmvItem;
@property(nonatomic, strong) NSMenuItem *fps60Item;
@property(nonatomic, strong) NSMenuItem *spatialAudioItem;
@property(nonatomic, strong) NSMenuItem *frontendMenuBgmItem;
@property(nonatomic, strong) NSMenuItem *scale1xItem;
@property(nonatomic, strong) NSMenuItem *scale3xItem;
@property(nonatomic, strong) NSMenuItem *scale4xItem;
- (void)syncMenuChecks;
@end

@implementation SuikodenMenuTarget

- (void)syncMenuChecks {
    ps2::appmenu::State st;
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        st = g_state;
    }
    self.fullscreenItem.state = st.fullscreen ? NSControlStateValueOn : NSControlStateValueOff;
    self.widescreenItem.state = st.widescreen ? NSControlStateValueOn : NSControlStateValueOff;
    self.hdFontItem.state = st.hd_font ? NSControlStateValueOn : NSControlStateValueOff;
    self.proportionalKerningItem.state = st.proportional_kerning ? NSControlStateValueOn : NSControlStateValueOff;
    self.hdUiSmoothItem.state = st.hd_ui_smooth ? NSControlStateValueOn : NSControlStateValueOff;
    self.trueColorItem.state = st.true_color_24bit ? NSControlStateValueOn : NSControlStateValueOff;
    self.hd3dSmoothItem.state = st.hd_3d_smooth ? NSControlStateValueOn : NSControlStateValueOff;
    self.hdAiTexturesItem.state = st.hd_ai_textures ? NSControlStateValueOn : NSControlStateValueOff;
    self.hdAiEnvironmentsItem.state = st.hd_ai_environments ? NSControlStateValueOn : NSControlStateValueOff;
    self.hdAiPortraitsItem.state = st.hd_ai_portraits ? NSControlStateValueOn : NSControlStateValueOff;
    self.hdAiVfxItem.state = st.hd_ai_vfx ? NSControlStateValueOn : NSControlStateValueOff;
    self.chrisRoyalArmorItem.state = st.chris_royal_armor ? NSControlStateValueOn : NSControlStateValueOff;
    self.metalHudItem.state = st.metal_hud ? NSControlStateValueOn : NSControlStateValueOff;
    self.hd4kFmvItem.state = st.hd_4k_fmv ? NSControlStateValueOn : NSControlStateValueOff;
    self.fps60Item.state = st.fps_60_mode ? NSControlStateValueOn : NSControlStateValueOff;
    self.spatialAudioItem.state = st.spatial_audio ? NSControlStateValueOn : NSControlStateValueOff;
    self.frontendMenuBgmItem.state = st.frontend_menu_bgm ? NSControlStateValueOn : NSControlStateValueOff;
    self.scale1xItem.state = st.scale == 1 ? NSControlStateValueOn : NSControlStateValueOff;
    self.scale3xItem.state = st.scale == 3 ? NSControlStateValueOn : NSControlStateValueOff;
    self.scale4xItem.state = st.scale == 4 ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    (void)menu;
    [self syncMenuChecks];
}

- (void)menuWillOpen:(NSMenu *)menu {
    (void)menu;
    g_menu_open_depth.fetch_add(1, std::memory_order_relaxed);
    ps2::appmenu::set_cursor_visible(true);
    [self syncMenuChecks];
}

- (void)menuDidClose:(NSMenu *)menu {
    (void)menu;
    int prev = g_menu_open_depth.load(std::memory_order_relaxed);
    while (prev > 0 && !g_menu_open_depth.compare_exchange_weak(prev, prev - 1, std::memory_order_relaxed)) {}
}

- (void)onToggleFullscreen:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_fullscreen);
}

- (void)onToggleWidescreen:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_widescreen);
}

- (void)onToggleHdFont:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_hd_font);
}

- (void)onToggleProportionalKerning:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_proportional_kerning);
}

- (void)onToggleHdUiSmooth:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_hd_ui_smooth);
}

- (void)onToggleTrueColor:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_true_color_24bit);
}

- (void)onToggleHd3dSmooth:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_hd_3d_smooth);
}

- (void)onToggleHdAiTextures:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_hd_ai_textures);
}

- (void)onToggleHdAiEnvironments:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_hd_ai_environments);
}

- (void)onToggleHdAiPortraits:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_hd_ai_portraits);
}

- (void)onToggleHdAiVfx:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_hd_ai_vfx);
}

- (void)onToggleChrisRoyalArmor:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_chris_royal_armor);
}

- (void)onToggleMetalHud:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_metal_hud);
}

- (void)onToggleHd4kFmv:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_hd_4k_fmv);
}

- (void)onToggleFps60Mode:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_fps_60_mode);
}

- (void)onToggleSpatialAudio:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_spatial_audio);
}

- (void)onToggleFrontendMenuBgm:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::toggle_frontend_menu_bgm);
}

- (void)onSetScale:(NSMenuItem *)sender {
    push_action(ps2::appmenu::ActionKind::set_scale, static_cast<int>(sender.tag));
}

- (void)onQuickSave:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::quick_save);
}

- (void)onQuickLoad:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::quick_load);
}

- (void)onSaveSlot:(NSMenuItem *)sender {
    push_action(ps2::appmenu::ActionKind::save_slot, static_cast<int>(sender.tag));
}

- (void)onLoadSlot:(NSMenuItem *)sender {
    push_action(ps2::appmenu::ActionKind::load_slot, static_cast<int>(sender.tag));
}

- (void)onSoftReset:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::soft_reset);
}

- (void)onOpenMemcardFolder:(id)sender {
    (void)sender;
    push_action(ps2::appmenu::ActionKind::open_memcard_folder);
}

@end

namespace {
SuikodenMenuTarget *g_target = nil;
}  // namespace

@interface SuikodenWindowObserver : NSObject
@end

@implementation SuikodenWindowObserver
- (void)windowDidEnterFullScreen:(NSNotification *)note {
    NSWindow *win = [note.object isKindOfClass:[NSWindow class]] ? static_cast<NSWindow *>(note.object) : g_observed_window;
    if (win) win.level = NSNormalWindowLevel;
    apply_fullscreen_presentation(true);
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        g_state.fullscreen = true;
    }
    if (g_target) [g_target syncMenuChecks];
}

- (void)windowDidExitFullScreen:(NSNotification *)note {
    NSWindow *win = [note.object isKindOfClass:[NSWindow class]] ? static_cast<NSWindow *>(note.object) : g_observed_window;
    if (win) win.level = NSNormalWindowLevel;
    apply_fullscreen_presentation(false);
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        g_state.fullscreen = false;
    }
    if (g_target) [g_target syncMenuChecks];
}

- (void)windowDidResignKey:(NSNotification *)note {
    (void)note;
    ps2::appmenu::set_cursor_visible(true);
}

- (void)windowWillClose:(NSNotification *)note {
    if (note.object == g_observed_window) g_observed_window = nil;
}

- (void)appDidResignActive:(NSNotification *)note {
    (void)note;
    ps2::appmenu::set_cursor_visible(true);
}
@end

namespace {

SuikodenWindowObserver *g_window_observer = nil;
bool g_installed = false;

NSMenuItem *make_item(NSString *title, SEL action, NSString *key, NSEventModifierFlags mods, NSInteger tag = 0) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:key];
    item.target = g_target;
    item.keyEquivalentModifierMask = mods;
    item.tag = tag;
    return item;
}

}  // namespace

@interface SuikodenFmvView : NSView
@property(nonatomic, strong) AVPlayerLayer *playerLayer;
@end

@implementation SuikodenFmvView
- (void)layout {
    [super layout];
    if (self.playerLayer) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.playerLayer.frame = self.bounds;
        if (self.window) self.playerLayer.contentsScale = self.window.backingScaleFactor;
        [CATransaction commit];
    }
}
@end

namespace ps2::appmenu {

void install(const State &initial) {
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        g_state = initial;
    }
    if (g_installed) {
        sync(initial);
        return;
    }
    g_installed = true;
    g_target = [[SuikodenMenuTarget alloc] init];

    NSMenu *mainMenu = [NSApp mainMenu];
    if (!mainMenu) {
        mainMenu = [[NSMenu alloc] initWithTitle:@""];
        [NSApp setMainMenu:mainMenu];
    }

    // Ensure clean App menu name
    if (mainMenu.numberOfItems == 0) {
        NSMenuItem *appItem = [[NSMenuItem alloc] init];
        NSMenu *appSub = [[NSMenu alloc] initWithTitle:@"Suikoden III"];
        [appSub addItemWithTitle:@"About Suikoden III" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
        [appSub addItem:[NSMenuItem separatorItem]];
        [appSub addItemWithTitle:@"Hide Suikoden III" action:@selector(hide:) keyEquivalent:@"h"];
        [appSub addItem:[NSMenuItem separatorItem]];
        [appSub addItemWithTitle:@"Quit Suikoden III" action:@selector(terminate:) keyEquivalent:@"q"];
        appSub.delegate = g_target;
        appItem.submenu = appSub;
        [mainMenu addItem:appItem];
    } else if ([mainMenu itemAtIndex:0].submenu && ![mainMenu itemAtIndex:0].submenu.delegate) {
        [mainMenu itemAtIndex:0].submenu.delegate = g_target;
    }

    // Remove any existing Display / System / Window menus we don't own if re-run
    for (NSInteger i = mainMenu.numberOfItems - 1; i >= 1; --i) {
        NSString *t = [mainMenu itemAtIndex:i].title;
        if ([t isEqualToString:@"Display"] || [t isEqualToString:@"System"]) {
            [mainMenu removeItemAtIndex:i];
        }
    }

    // Display Menu
    NSMenuItem *displayTop = [[NSMenuItem alloc] initWithTitle:@"Display" action:nil keyEquivalent:@""];
    NSMenu *displayMenu = [[NSMenu alloc] initWithTitle:@"Display"];
    displayMenu.delegate = g_target;

    NSMenuItem *fsItem = make_item(@"Toggle Fullscreen", @selector(onToggleFullscreen:), @"f", NSEventModifierFlagCommand);
    NSMenuItem *wsItem = make_item(@"16:9 Widescreen (Uncheck for 4:3)", @selector(onToggleWidescreen:), @"w", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *hdItem = make_item(@"HD TrueType Font", @selector(onToggleHdFont:), @"t", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *kernItem = make_item(@"Proportional Kerning", @selector(onToggleProportionalKerning:), @"k", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *uiSmoothItem = make_item(@"Smooth 2D Portraits & UI", @selector(onToggleHdUiSmooth:), @"u", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *trueColorItem = make_item(@"24-Bit True Color (No Dither)", @selector(onToggleTrueColor:), @"d", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *hd3dSmoothItem = make_item(@"Smooth 3D Models & AA", @selector(onToggleHd3dSmooth:), @"g", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *hdAiTexturesItem = make_item(@"4x AI Character & Enemy Textures", @selector(onToggleHdAiTextures:), @"c", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *hdAiEnvironmentsItem = make_item(@"4x AI Environment Textures", @selector(onToggleHdAiEnvironments:), @"e", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *hdAiPortraitsItem = make_item(@"4x AI 2D Portraits & Art", @selector(onToggleHdAiPortraits:), @"p", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *hdAiVfxItem = make_item(@"4x AI Magic & Battle VFX", @selector(onToggleHdAiVfx:), @"v", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *chrisRoyalArmorItem = make_item(@"Chris Royal Armor", @selector(onToggleChrisRoyalArmor:), @"a", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *metalHudItem = make_item(@"Metal Performance HUD", @selector(onToggleMetalHud:), @"m", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    NSMenuItem *hd4kFmvItem = make_item(@"4K AI Opening FMV", @selector(onToggleHd4kFmv:), @"f", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    g_target.fullscreenItem = fsItem;
    g_target.widescreenItem = wsItem;
    g_target.hdFontItem = hdItem;
    g_target.proportionalKerningItem = kernItem;
    g_target.hdUiSmoothItem = uiSmoothItem;
    g_target.trueColorItem = trueColorItem;
    g_target.hd3dSmoothItem = hd3dSmoothItem;
    g_target.hdAiTexturesItem = hdAiTexturesItem;
    g_target.hdAiEnvironmentsItem = hdAiEnvironmentsItem;
    g_target.hdAiPortraitsItem = hdAiPortraitsItem;
    g_target.hdAiVfxItem = hdAiVfxItem;
    g_target.chrisRoyalArmorItem = chrisRoyalArmorItem;
    g_target.metalHudItem = metalHudItem;
    g_target.hd4kFmvItem = hd4kFmvItem;

    [displayMenu addItem:fsItem];
    [displayMenu addItem:wsItem];
    [displayMenu addItem:hdItem];
    [displayMenu addItem:kernItem];
    [displayMenu addItem:uiSmoothItem];
    [displayMenu addItem:trueColorItem];
    [displayMenu addItem:hd3dSmoothItem];
    [displayMenu addItem:hdAiTexturesItem];
    [displayMenu addItem:hdAiEnvironmentsItem];
    [displayMenu addItem:hdAiPortraitsItem];
    [displayMenu addItem:hdAiVfxItem];
    [displayMenu addItem:chrisRoyalArmorItem];
    [displayMenu addItem:hd4kFmvItem];
    [displayMenu addItem:metalHudItem];
    [displayMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *scaleHeader = [[NSMenuItem alloc] initWithTitle:@"Resolution Scale" action:nil keyEquivalent:@""];
    scaleHeader.enabled = NO;
    [displayMenu addItem:scaleHeader];

    NSMenuItem *s1 = make_item(@"1x Native (640x448)", @selector(onSetScale:), @"1", NSEventModifierFlagCommand, 1);
    NSMenuItem *s3 = make_item(@"3x (1440p)", @selector(onSetScale:), @"3", NSEventModifierFlagCommand, 3);
    NSMenuItem *s4 = make_item(@"4x (4K UHD)", @selector(onSetScale:), @"4", NSEventModifierFlagCommand, 4);
    g_target.scale1xItem = s1;
    g_target.scale3xItem = s3;
    g_target.scale4xItem = s4;
    [displayMenu addItem:s1];
    [displayMenu addItem:s3];
    [displayMenu addItem:s4];

    displayTop.submenu = displayMenu;
    [mainMenu addItem:displayTop];

    // System Menu
    NSMenuItem *systemTop = [[NSMenuItem alloc] initWithTitle:@"System" action:nil keyEquivalent:@""];
    NSMenu *systemMenu = [[NSMenu alloc] initWithTitle:@"System"];
    systemMenu.delegate = g_target;

    [systemMenu addItem:make_item(@"Quick Save", @selector(onQuickSave:), @"s", NSEventModifierFlagCommand)];
    [systemMenu addItem:make_item(@"Quick Load", @selector(onQuickLoad:), @"l", NSEventModifierFlagCommand)];

    NSMenuItem *saveSlotsItem = [[NSMenuItem alloc] initWithTitle:@"Save State Slot" action:nil keyEquivalent:@""];
    NSMenu *saveSlotsMenu = [[NSMenu alloc] initWithTitle:@"Save State Slot"];
    for (int slot = 1; slot <= 5; ++slot) {
        NSString *label = [NSString stringWithFormat:@"Slot %d", slot];
        [saveSlotsMenu addItem:make_item(label, @selector(onSaveSlot:), @"", 0, slot)];
    }
    saveSlotsItem.submenu = saveSlotsMenu;
    [systemMenu addItem:saveSlotsItem];

    NSMenuItem *loadSlotsItem = [[NSMenuItem alloc] initWithTitle:@"Load State Slot" action:nil keyEquivalent:@""];
    NSMenu *loadSlotsMenu = [[NSMenu alloc] initWithTitle:@"Load State Slot"];
    for (int slot = 1; slot <= 5; ++slot) {
        NSString *label = [NSString stringWithFormat:@"Slot %d", slot];
        [loadSlotsMenu addItem:make_item(label, @selector(onLoadSlot:), @"", 0, slot)];
    }
    loadSlotsItem.submenu = loadSlotsMenu;
    [systemMenu addItem:loadSlotsItem];

    [systemMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *fps60Item = make_item(@"60 FPS Smooth Motion", @selector(onToggleFps60Mode:), @"6", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    g_target.fps60Item = fps60Item;
    [systemMenu addItem:fps60Item];
    [systemMenu addItem:[NSMenuItem separatorItem]];
    [systemMenu addItem:make_item(@"Soft Reset", @selector(onSoftReset:), @"r", NSEventModifierFlagCommand)];
    [systemMenu addItem:make_item(@"Open Memory Card Folder", @selector(onOpenMemcardFolder:), @"o", NSEventModifierFlagCommand | NSEventModifierFlagShift)];

    systemTop.submenu = systemMenu;
    [mainMenu addItem:systemTop];

    // Audio Menu
    NSMenuItem *audioTop = [[NSMenuItem alloc] initWithTitle:@"Audio" action:nil keyEquivalent:@""];
    NSMenu *audioMenu = [[NSMenu alloc] initWithTitle:@"Audio"];
    audioMenu.delegate = g_target;

    NSMenuItem *spatialAudioItem = make_item(@"Spatial Surround Sound (7.1/5.1)", @selector(onToggleSpatialAudio:), @"s", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    g_target.spatialAudioItem = spatialAudioItem;
    [audioMenu addItem:spatialAudioItem];

    NSMenuItem *frontendMenuBgmItem = make_item(@"Frontend Menu Piano BGM", @selector(onToggleFrontendMenuBgm:), @"b", NSEventModifierFlagCommand | NSEventModifierFlagShift);
    g_target.frontendMenuBgmItem = frontendMenuBgmItem;
    [audioMenu addItem:frontendMenuBgmItem];

    audioTop.submenu = audioMenu;
    [mainMenu addItem:audioTop];

    [g_target syncMenuChecks];
}

void sync(const State &state) {
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        g_state = state;
    }
    if (g_target) [g_target syncMenuChecks];
}

bool pop_action(Action &out) {
    std::lock_guard<std::mutex> lock(g_mutex);
    if (g_queue.empty()) return false;
    out = g_queue.front();
    g_queue.pop_front();
    return true;
}

void open_folder_in_finder(const std::string &path) {
    if (path.empty()) return;
    NSString *nsPath = [NSString stringWithUTF8String:path.c_str()];
    if (!nsPath) return;
    [[NSFileManager defaultManager] createDirectoryAtPath:nsPath withIntermediateDirectories:YES attributes:nil error:nil];
    [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:nsPath isDirectory:YES]];
}

void configure_window(void *ns_window) {
    NSWindow *win = static_cast<NSWindow *>(ns_window);
    if (!win) return;
    g_observed_window = win;
    win.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
    win.level = NSNormalWindowLevel;
    win.acceptsMouseMovedEvents = YES;

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    if (g_window_observer) {
        [nc removeObserver:g_window_observer];
    } else {
        g_window_observer = [[SuikodenWindowObserver alloc] init];
    }
    [nc addObserver:g_window_observer selector:@selector(windowDidEnterFullScreen:) name:NSWindowDidEnterFullScreenNotification object:win];
    [nc addObserver:g_window_observer selector:@selector(windowDidExitFullScreen:) name:NSWindowDidExitFullScreenNotification object:win];
    [nc addObserver:g_window_observer selector:@selector(windowDidResignKey:) name:NSWindowDidResignKeyNotification object:win];
    [nc addObserver:g_window_observer selector:@selector(windowWillClose:) name:NSWindowWillCloseNotification object:win];
    [nc addObserver:g_window_observer selector:@selector(appDidResignActive:) name:NSApplicationDidResignActiveNotification object:NSApp];

    if (win.styleMask & NSWindowStyleMaskFullScreen) {
        apply_fullscreen_presentation(true);
    }
}

void toggle_fullscreen(void *ns_window) {
    NSWindow *win = ns_window ? static_cast<NSWindow *>(ns_window) : g_observed_window;
    if (!win) return;
    win.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
    win.level = NSNormalWindowLevel;
    [win toggleFullScreen:nil];
}

bool is_fullscreen(void *ns_window) {
    NSWindow *win = ns_window ? static_cast<NSWindow *>(ns_window) : g_observed_window;
    return win ? ((win.styleMask & NSWindowStyleMaskFullScreen) != 0) : false;
}

void set_cursor_visible(bool visible) {
    if (![NSThread isMainThread]) return;
    if (visible) {
        [NSCursor setHiddenUntilMouseMoves:NO];
        [[NSCursor arrowCursor] set];
        if (NSWindow *win = g_observed_window) {
            if (win.contentView) [win invalidateCursorRectsForView:win.contentView];
        }
    }
}

bool cursor_near_top(void *ns_window, double threshold_px, bool *out_moved) {
    if (![NSThread isMainThread]) return false;
    NSWindow *win = ns_window ? static_cast<NSWindow *>(ns_window) : g_observed_window;
    const NSPoint loc = [NSEvent mouseLocation];
    static NSPoint last_loc = {NAN, NAN};
    if (!std::isnan(last_loc.x) && (loc.x != last_loc.x || loc.y != last_loc.y)) {
        if (out_moved && ([NSApp isActive] || (win && win.isKeyWindow))) {
            *out_moved = true;
        }
    }
    last_loc = loc;

    NSScreen *screen = (win && win.screen) ? win.screen : [NSScreen mainScreen];
    if (!screen) return false;
    const NSRect sf = screen.frame;
    const double from_top = NSMaxY(sf) - loc.y;
    return loc.x >= NSMinX(sf) && loc.x <= NSMaxX(sf) && from_top >= 0.0 && from_top <= threshold_px;
}

bool is_menu_tracking() {
    return g_menu_open_depth.load(std::memory_order_relaxed) > 0;
}

static void apply_hud_to_layer_tree(CALayer *layer, NSDictionary *props) {
    if (!layer) return;
    if ([layer isKindOfClass:[CAMetalLayer class]]) {
        if (@available(macOS 13.0, *)) {
            if ([layer respondsToSelector:@selector(setDeveloperHUDProperties:)]) {
                static_cast<CAMetalLayer *>(layer).developerHUDProperties = props;
            }
        }
    }
    for (CALayer *sub in layer.sublayers) {
        apply_hud_to_layer_tree(sub, props);
    }
}

static void apply_hud_to_view_tree(NSView *view, NSDictionary *props) {
    if (!view) return;
    if (view.layer) apply_hud_to_layer_tree(view.layer, props);
    for (NSView *sub in view.subviews) {
        apply_hud_to_view_tree(sub, props);
    }
}

void set_metal_hud(void *metal_layer, void *ns_window, bool enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:(enabled ? YES : NO) forKey:@"MetalHUDForceEnabled"];
    if (@available(macOS 13.0, *)) {
        NSDictionary *props = @{
            @"mode": enabled ? @"default" : @"disabled",
            @"logging": @"default"
        };
        if (metal_layer) {
            id obj = (__bridge id)metal_layer;
            if ([obj isKindOfClass:[CALayer class]]) {
                apply_hud_to_layer_tree((CALayer *)obj, props);
            }
        }
        NSWindow *win = ns_window ? static_cast<NSWindow *>(ns_window) : g_observed_window;
        if (win && win.contentView) {
            apply_hud_to_view_tree(win.contentView, props);
        }
    }
}

namespace {
AVPlayer *g_fmv_player = nil;
AVPlayerLayer *g_fmv_layer = nil;
SuikodenFmvView *g_fmv_view = nil;
id g_fmv_end_observer = nil;
bool g_fmv_playing = false;
std::string g_fmv_loaded_path;
}  // namespace

void fmv_update(void *ns_window, bool should_play, const std::string &mp4_path) {
    if (![NSThread isMainThread]) return;
    NSWindow *win = ns_window ? static_cast<NSWindow *>(ns_window) : g_observed_window;
    if (!win || !win.contentView) return;

    if (should_play && !mp4_path.empty()) {
        if (!g_fmv_player || g_fmv_loaded_path != mp4_path) {
            fmv_shutdown();
            NSString *pathStr = [NSString stringWithUTF8String:mp4_path.c_str()];
            NSURL *url = [NSURL fileURLWithPath:pathStr];
            AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
            g_fmv_player = [AVPlayer playerWithPlayerItem:item];
            g_fmv_player.actionAtItemEnd = AVPlayerActionAtItemEndPause;

            g_fmv_view = [[SuikodenFmvView alloc] initWithFrame:win.contentView.bounds];
            g_fmv_view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
            g_fmv_view.wantsLayer = YES;
            g_fmv_view.layer.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
            g_fmv_view.hidden = YES;

            g_fmv_layer = [AVPlayerLayer playerLayerWithPlayer:g_fmv_player];
            g_fmv_layer.videoGravity = AVLayerVideoGravityResizeAspect;
            g_fmv_layer.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
            g_fmv_layer.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
            g_fmv_layer.frame = g_fmv_view.bounds;
            g_fmv_layer.contentsScale = win.backingScaleFactor;
            g_fmv_view.playerLayer = g_fmv_layer;
            [g_fmv_view.layer addSublayer:g_fmv_layer];

            [win.contentView addSubview:g_fmv_view positioned:NSWindowAbove relativeTo:nil];
            g_fmv_loaded_path = mp4_path;

            g_fmv_end_observer = [[NSNotificationCenter defaultCenter]
                addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
                            object:item
                             queue:[NSOperationQueue mainQueue]
                        usingBlock:^(NSNotification *note) {
                            (void)note;
                            if (g_fmv_view) g_fmv_view.hidden = YES;
                            g_fmv_playing = false;
                        }];
        }
        if (g_fmv_view && g_fmv_layer) {
            if (g_fmv_view.superview != win.contentView) {
                [win.contentView addSubview:g_fmv_view positioned:NSWindowAbove relativeTo:nil];
            }
            if (!NSEqualRects(g_fmv_view.frame, win.contentView.bounds)) {
                g_fmv_view.frame = win.contentView.bounds;
            }
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            g_fmv_layer.frame = g_fmv_view.bounds;
            g_fmv_layer.contentsScale = win.backingScaleFactor;
            [CATransaction commit];
            g_fmv_view.hidden = NO;
        }
        if (!g_fmv_playing) {
            [g_fmv_player seekToTime:kCMTimeZero toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
            [g_fmv_player play];
            g_fmv_playing = true;
            std::fprintf(stderr, "[fmv] playing 4K AI Opening FMV: %s\n", mp4_path.c_str());
        }
    } else if (g_fmv_playing || (g_fmv_view && !g_fmv_view.hidden)) {
        if (g_fmv_player) [g_fmv_player pause];
        if (g_fmv_view) g_fmv_view.hidden = YES;
        if (g_fmv_playing) {
            std::fprintf(stderr, "[fmv] stopped 4K AI Opening FMV overlay\n");
        }
        g_fmv_playing = false;
    }
}

void fmv_shutdown() {
    if (![NSThread isMainThread]) return;
    if (g_fmv_end_observer) {
        [[NSNotificationCenter defaultCenter] removeObserver:g_fmv_end_observer];
        g_fmv_end_observer = nil;
    }
    if (g_fmv_player) {
        [g_fmv_player pause];
        g_fmv_player = nil;
    }
    if (g_fmv_layer) {
        [g_fmv_layer removeFromSuperlayer];
        g_fmv_layer = nil;
    }
    if (g_fmv_view) {
        [g_fmv_view removeFromSuperview];
        g_fmv_view = nil;
    }
    g_fmv_playing = false;
    g_fmv_loaded_path.clear();
}

namespace {
AVAudioPlayer *g_bgm_player = nil;
std::string g_bgm_loaded_path;
bool g_bgm_active = false;
bool g_bgm_fading_out = false;
CFAbsoluteTime g_bgm_fade_start = 0.0;
}  // namespace

void frontend_bgm_update(bool should_play, const std::string &audio_path) {
    if (![NSThread isMainThread]) return;
    if (should_play && !audio_path.empty()) {
        if (!g_bgm_player || g_bgm_loaded_path != audio_path) {
            frontend_bgm_shutdown();
            NSString *pathStr = [NSString stringWithUTF8String:audio_path.c_str()];
            NSURL *url = [NSURL fileURLWithPath:pathStr];
            NSError *err = nil;
            g_bgm_player = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:&err];
            if (!g_bgm_player || err) {
                std::fprintf(stderr, "[bgm] failed to load %s: %s\n", audio_path.c_str(),
                             err ? err.localizedDescription.UTF8String : "unknown error");
                g_bgm_player = nil;
                return;
            }
            g_bgm_player.numberOfLoops = -1;
            g_bgm_player.volume = 0.0f;
            [g_bgm_player prepareToPlay];
            g_bgm_loaded_path = audio_path;
        }
        if (!g_bgm_active || g_bgm_fading_out) {
            if (!g_bgm_player.isPlaying) {
                g_bgm_player.volume = 0.0f;
                [g_bgm_player play];
            }
            [g_bgm_player setVolume:0.55f fadeDuration:0.6];
            g_bgm_active = true;
            g_bgm_fading_out = false;
            std::fprintf(stderr, "[bgm] playing Frontend Menu Piano BGM (fade-in): %s\n", audio_path.c_str());
        }
    } else if (g_bgm_active) {
        if (!g_bgm_fading_out) {
            if (g_bgm_player && g_bgm_player.isPlaying) {
                [g_bgm_player setVolume:0.0f fadeDuration:0.8];
            }
            g_bgm_fading_out = true;
            g_bgm_fade_start = CFAbsoluteTimeGetCurrent();
            std::fprintf(stderr, "[bgm] fading out Frontend Menu Piano BGM\n");
        } else if (CFAbsoluteTimeGetCurrent() - g_bgm_fade_start >= 0.85) {
            if (g_bgm_player) {
                [g_bgm_player pause];
                g_bgm_player.currentTime = 0.0;
                g_bgm_player.volume = 0.0f;
            }
            g_bgm_active = false;
            g_bgm_fading_out = false;
            std::fprintf(stderr, "[bgm] stopped Frontend Menu Piano BGM\n");
        }
    }
}

void frontend_bgm_shutdown() {
    if (![NSThread isMainThread]) return;
    if (g_bgm_player) {
        [g_bgm_player stop];
        g_bgm_player = nil;
    }
    g_bgm_active = false;
    g_bgm_fading_out = false;
    g_bgm_loaded_path.clear();
}

}  // namespace ps2::appmenu

#endif
