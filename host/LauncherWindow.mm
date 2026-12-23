#include "LauncherWindow.hpp"

#ifdef __APPLE__
#import <Cocoa/Cocoa.h>

namespace {

NSString *const kPrefScale4k = @"SuikodenIII.launcher.scale4k";
NSString *const kPrefWidescreen = @"SuikodenIII.launcher.widescreen";
NSString *const kPrefFps60 = @"SuikodenIII.launcher.fps60";
NSString *const kPrefTrueColor24Bit = @"SuikodenIII.launcher.trueColor24Bit";
NSString *const kPrefHdSmoothAA = @"SuikodenIII.launcher.hdSmoothAA";
NSString *const kPrefHdFont = @"SuikodenIII.launcher.hdFont";
NSString *const kPrefAiCharacters = @"SuikodenIII.launcher.aiCharacters";
NSString *const kPrefAiEnvironments = @"SuikodenIII.launcher.aiEnvironments";
NSString *const kPrefAiPortraits = @"SuikodenIII.launcher.aiPortraits";
NSString *const kPrefAiVfx = @"SuikodenIII.launcher.aiVfx";
NSString *const kPrefChrisRoyalArmor = @"SuikodenIII.launcher.chrisRoyalArmor";
NSString *const kPrefHd4kFmv = @"SuikodenIII.launcher.hd4kFmv";
NSString *const kPrefSpatialAudio = @"SuikodenIII.launcher.spatialAudio";
NSString *const kPrefFrontendMenuBgm = @"SuikodenIII.launcher.frontendMenuBgm";
NSString *const kPrefFullscreen = @"SuikodenIII.launcher.fullscreen";
NSString *const kPrefMetalHud = @"SuikodenIII.launcher.metalHud";

NSButton *make_checkbox(NSString *title, BOOL checked) {
    NSButton *btn = [NSButton checkboxWithTitle:title target:nil action:nil];
    btn.state = checked ? NSControlStateValueOn : NSControlStateValueOff;
    btn.font = [NSFont systemFontOfSize:13.0];
    btn.lineBreakMode = NSLineBreakByClipping;
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    [btn setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [btn setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];
    return btn;
}

NSTextField *make_section_header(NSString *title) {
    NSTextField *lbl = [NSTextField labelWithString:title];
    lbl.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightSemibold];
    lbl.textColor = [NSColor secondaryLabelColor];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    [lbl setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [lbl setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];
    return lbl;
}

NSBox *make_separator() {
    NSBox *sep = [[NSBox alloc] initWithFrame:NSZeroRect];
    sep.boxType = NSBoxSeparator;
    sep.translatesAutoresizingMaskIntoConstraints = NO;
    [sep.heightAnchor constraintEqualToConstant:1.0].active = YES;
    return sep;
}

NSImage *load_app_icon() {
    NSString *iconPath = [[NSBundle mainBundle] pathForResource:@"AppIcon" ofType:@"icns"];
    if (iconPath.length > 0) {
        NSImage *img = [[NSImage alloc] initWithContentsOfFile:iconPath];
        if (img) return img;
    }
    return [NSImage imageNamed:NSImageNameApplicationIcon];
}

void lock_button_size(NSButton *btn) {
    [btn setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [btn setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [btn setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];
}

}  // namespace

@interface SuikodenLauncherController : NSObject <NSWindowDelegate>
@property(nonatomic, strong) NSButton *chkScale4k;
@property(nonatomic, strong) NSButton *chkWidescreen;
@property(nonatomic, strong) NSButton *chkFps60;
@property(nonatomic, strong) NSButton *chkTrueColor24Bit;
@property(nonatomic, strong) NSButton *chkHdSmoothAA;
@property(nonatomic, strong) NSButton *chkHdFont;
@property(nonatomic, strong) NSButton *chkAiCharacters;
@property(nonatomic, strong) NSButton *chkAiEnvironments;
@property(nonatomic, strong) NSButton *chkAiPortraits;
@property(nonatomic, strong) NSButton *chkAiVfx;
@property(nonatomic, strong) NSButton *chkChrisRoyalArmor;
@property(nonatomic, strong) NSButton *chkHd4kFmv;
@property(nonatomic, strong) NSButton *chkSpatialAudio;
@property(nonatomic, strong) NSButton *chkFrontendMenuBgm;
@property(nonatomic, strong) NSButton *chkFullscreen;
@property(nonatomic, strong) NSButton *chkMetalHud;
@end

@implementation SuikodenLauncherController

- (void)onPresetAll4k:(id)sender {
    (void)sender;
    for (NSButton *b in @[
             self.chkScale4k,
             self.chkWidescreen,
             self.chkFps60,
             self.chkTrueColor24Bit,
             self.chkHdSmoothAA,
             self.chkHdFont,
             self.chkAiCharacters,
             self.chkAiEnvironments,
             self.chkAiPortraits,
             self.chkAiVfx,
             self.chkChrisRoyalArmor,
             self.chkHd4kFmv,
             self.chkSpatialAudio,
         ]) {
        b.state = NSControlStateValueOn;
    }
}

- (void)onPresetBaseline:(id)sender {
    (void)sender;
    for (NSButton *b in @[
             self.chkScale4k,
             self.chkWidescreen,
             self.chkFps60,
             self.chkTrueColor24Bit,
             self.chkHdSmoothAA,
             self.chkHdFont,
             self.chkAiCharacters,
             self.chkAiEnvironments,
             self.chkAiPortraits,
             self.chkAiVfx,
             self.chkChrisRoyalArmor,
             self.chkHd4kFmv,
             self.chkSpatialAudio,
             self.chkFrontendMenuBgm,
         ]) {
        b.state = NSControlStateValueOff;
    }
}

- (void)onPlay:(id)sender {
    (void)sender;
    [NSApp stopModalWithCode:NSModalResponseOK];
}

- (void)onQuit:(id)sender {
    (void)sender;
    [NSApp stopModalWithCode:NSModalResponseCancel];
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    [sender orderOut:nil];
    [NSApp stopModalWithCode:NSModalResponseCancel];
    return NO;
}

@end

namespace ps2::launcher {

bool show_modal(Config &config) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [defaults registerDefaults:@{
            kPrefScale4k: @YES,
            kPrefWidescreen: @YES,
            kPrefFps60: @YES,
            kPrefTrueColor24Bit: @YES,
            kPrefHdSmoothAA: @YES,
            kPrefHdFont: @YES,
            kPrefAiCharacters: @YES,
            kPrefAiEnvironments: @YES,
            kPrefAiPortraits: @YES,
            kPrefAiVfx: @YES,
            kPrefChrisRoyalArmor: @YES,
            kPrefHd4kFmv: @YES,
            kPrefSpatialAudio: @YES,
            kPrefFrontendMenuBgm: @NO,
            kPrefFullscreen: @NO,
            kPrefMetalHud: @NO,
        }];

        SuikodenLauncherController *ctrl = [[SuikodenLauncherController alloc] init];
        ctrl.chkScale4k = make_checkbox(@"4K Internal Render Scale (3840\u00D72160)", [defaults boolForKey:kPrefScale4k]);
        ctrl.chkWidescreen = make_checkbox(@"16:9 Widescreen (Uncheck for 4:3 Original)", [defaults boolForKey:kPrefWidescreen]);
        ctrl.chkFps60 = make_checkbox(@"60 FPS Smooth Motion Frame Pacing Patch", [defaults boolForKey:kPrefFps60]);
        ctrl.chkTrueColor24Bit = make_checkbox(@"24-Bit True Color (No PS2 Dithering)", [defaults boolForKey:kPrefTrueColor24Bit]);
        ctrl.chkHdSmoothAA = make_checkbox(@"FXAA 3.11, 16x Anisotropic Filtering & Smooth 2D/3D", [defaults boolForKey:kPrefHdSmoothAA]);
        ctrl.chkHdFont = make_checkbox(@"CoreText HD Typography & Proportional Kerning", [defaults boolForKey:kPrefHdFont]);

        ctrl.chkAiCharacters = make_checkbox(@"4x AI Character & Enemy Textures (2.9 GB)", [defaults boolForKey:kPrefAiCharacters]);
        ctrl.chkAiEnvironments = make_checkbox(@"4x AI Environment & World Textures (11 GB)", [defaults boolForKey:kPrefAiEnvironments]);
        ctrl.chkAiPortraits = make_checkbox(@"4x/8x AI 2D Portraits, Title & Splash Art (1.0 GB)", [defaults boolForKey:kPrefAiPortraits]);
        ctrl.chkAiVfx = make_checkbox(@"4x AI Magic & Battle VFX Textures (320 MB)", [defaults boolForKey:kPrefAiVfx]);
        ctrl.chkChrisRoyalArmor = make_checkbox(@"Chris Royal Armor (4x)", [defaults boolForKey:kPrefChrisRoyalArmor]);
        ctrl.chkHd4kFmv = make_checkbox(@"4K AI Opening Anime FMV Cutscene (401 MB)", [defaults boolForKey:kPrefHd4kFmv]);

        ctrl.chkSpatialAudio = make_checkbox(@"Spatial Surround Sound (7.1 / 5.1 for AirPods Max 2)", [defaults boolForKey:kPrefSpatialAudio]);
        ctrl.chkFrontendMenuBgm = make_checkbox(@"Frontend Menu Piano BGM (Title & Load Screens)", [defaults boolForKey:kPrefFrontendMenuBgm]);
        ctrl.chkFullscreen = make_checkbox(@"Launch in Fullscreen", [defaults boolForKey:kPrefFullscreen]);
        ctrl.chkMetalHud = make_checkbox(@"Show Live Metal Performance HUD on Start", [defaults boolForKey:kPrefMetalHud]);

        NSWindow *window = [[NSWindow alloc]
            initWithContentRect:NSMakeRect(0, 0, 560, 580)
                      styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable)
                        backing:NSBackingStoreBuffered
                          defer:NO];
        window.title = @"Suikoden III \u2014 Recompiled Edition (Mac Version)";
        window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        window.releasedWhenClosed = NO;
        window.delegate = ctrl;

        NSView *content = window.contentView;

        // 1. Header Row: Chris Lightfellow icon + title + subtitle
        NSImageView *iconView = [[NSImageView alloc] initWithFrame:NSZeroRect];
        iconView.image = load_app_icon();
        iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
        iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [NSLayoutConstraint activateConstraints:@[
            [iconView.widthAnchor constraintEqualToConstant:64.0],
            [iconView.heightAnchor constraintEqualToConstant:64.0],
        ]];

        NSTextField *titleLabel = [NSTextField labelWithString:@"Suikoden III"];
        titleLabel.font = [NSFont systemFontOfSize:18.0 weight:NSFontWeightBold];
        titleLabel.textColor = [NSColor labelColor];
        [titleLabel setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];

        NSTextField *subtitleLabel = [NSTextField labelWithString:@"Recompiled Edition \u2014 Mac Version"];
        subtitleLabel.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium];
        subtitleLabel.textColor = [NSColor secondaryLabelColor];
        [subtitleLabel setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];

        NSStackView *titleStack = [NSStackView stackViewWithViews:@[titleLabel, subtitleLabel]];
        titleStack.orientation = NSUserInterfaceLayoutOrientationVertical;
        titleStack.alignment = NSLayoutAttributeLeading;
        titleStack.spacing = 3.0;

        NSStackView *headerStack = [NSStackView stackViewWithViews:@[iconView, titleStack]];
        headerStack.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        headerStack.alignment = NSLayoutAttributeCenterY;
        headerStack.spacing = 14.0;
        headerStack.translatesAutoresizingMaskIntoConstraints = NO;
        [headerStack setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];

        // 2-4. Section headers + separators
        NSTextField *sec1Header = make_section_header(@"Graphics & Resolution");
        NSBox *sec1Sep = make_separator();

        NSTextField *sec2Header = make_section_header(@"AI HD Texture & Video Add-Ons");
        NSBox *sec2Sep = make_separator();

        NSTextField *sec3Header = make_section_header(@"Audio, Window & Telemetry");
        NSBox *sec3Sep = make_separator();

        NSBox *footerSep = make_separator();

        // 5. Footer Action Bar
        NSButton *btnAll4k = [NSButton buttonWithTitle:@"All 4K AI Add-Ons" target:ctrl action:@selector(onPresetAll4k:)];
        btnAll4k.bezelStyle = NSBezelStyleRounded;
        lock_button_size(btnAll4k);

        NSButton *btnBaseline = [NSButton buttonWithTitle:@"Original PS2 Baseline" target:ctrl action:@selector(onPresetBaseline:)];
        btnBaseline.bezelStyle = NSBezelStyleRounded;
        lock_button_size(btnBaseline);

        NSButton *btnQuit = [NSButton buttonWithTitle:@"Quit" target:ctrl action:@selector(onQuit:)];
        btnQuit.bezelStyle = NSBezelStyleRounded;
        btnQuit.keyEquivalent = @"\x1b";
        lock_button_size(btnQuit);

        NSButton *btnPlay = [NSButton buttonWithTitle:@"Play Suikoden III" target:ctrl action:@selector(onPlay:)];
        btnPlay.bezelStyle = NSBezelStyleRounded;
        btnPlay.keyEquivalent = @"\r";
        lock_button_size(btnPlay);

        NSView *spacer = [[NSView alloc] initWithFrame:NSZeroRect];
        spacer.translatesAutoresizingMaskIntoConstraints = NO;
        [spacer setContentHuggingPriority:1.0 forOrientation:NSLayoutConstraintOrientationHorizontal];
        [spacer setContentCompressionResistancePriority:1.0 forOrientation:NSLayoutConstraintOrientationHorizontal];

        NSStackView *actionRow = [NSStackView stackViewWithViews:@[btnAll4k, btnBaseline, spacer, btnQuit, btnPlay]];
        actionRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        actionRow.alignment = NSLayoutAttributeCenterY;
        actionRow.spacing = 8.0;
        actionRow.translatesAutoresizingMaskIntoConstraints = NO;
        [actionRow setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];

        // Flat top-down root stack
        NSStackView *rootStack = [NSStackView stackViewWithViews:@[
            headerStack,
            sec1Header,
            sec1Sep,
            ctrl.chkScale4k,
            ctrl.chkWidescreen,
            ctrl.chkFps60,
            ctrl.chkTrueColor24Bit,
            ctrl.chkHdSmoothAA,
            ctrl.chkHdFont,
            sec2Header,
            sec2Sep,
            ctrl.chkAiCharacters,
            ctrl.chkAiEnvironments,
            ctrl.chkAiPortraits,
            ctrl.chkAiVfx,
            ctrl.chkChrisRoyalArmor,
            ctrl.chkHd4kFmv,
            sec3Header,
            sec3Sep,
            ctrl.chkSpatialAudio,
            ctrl.chkFrontendMenuBgm,
            ctrl.chkFullscreen,
            ctrl.chkMetalHud,
            footerSep,
            actionRow,
        ]];
        rootStack.orientation = NSUserInterfaceLayoutOrientationVertical;
        rootStack.alignment = NSLayoutAttributeLeading;
        rootStack.spacing = 8.0;
        rootStack.edgeInsets = NSEdgeInsetsMake(20.0, 20.0, 20.0, 20.0);
        rootStack.translatesAutoresizingMaskIntoConstraints = NO;

        [rootStack setCustomSpacing:14.0 afterView:headerStack];
        [rootStack setCustomSpacing:4.0 afterView:sec1Header];
        [rootStack setCustomSpacing:8.0 afterView:sec1Sep];
        [rootStack setCustomSpacing:14.0 afterView:ctrl.chkHdFont];
        [rootStack setCustomSpacing:4.0 afterView:sec2Header];
        [rootStack setCustomSpacing:8.0 afterView:sec2Sep];
        [rootStack setCustomSpacing:14.0 afterView:ctrl.chkHd4kFmv];
        [rootStack setCustomSpacing:4.0 afterView:sec3Header];
        [rootStack setCustomSpacing:8.0 afterView:sec3Sep];
        [rootStack setCustomSpacing:14.0 afterView:ctrl.chkMetalHud];
        [rootStack setCustomSpacing:12.0 afterView:footerSep];

        [content addSubview:rootStack];
        [NSLayoutConstraint activateConstraints:@[
            [rootStack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
            [rootStack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
            [rootStack.topAnchor constraintEqualToAnchor:content.topAnchor],
            [rootStack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
            [rootStack.widthAnchor constraintGreaterThanOrEqualToConstant:560.0],
            [sec1Sep.widthAnchor constraintEqualToAnchor:rootStack.widthAnchor constant:-40.0],
            [sec2Sep.widthAnchor constraintEqualToAnchor:rootStack.widthAnchor constant:-40.0],
            [sec3Sep.widthAnchor constraintEqualToAnchor:rootStack.widthAnchor constant:-40.0],
            [footerSep.widthAnchor constraintEqualToAnchor:rootStack.widthAnchor constant:-40.0],
            [actionRow.widthAnchor constraintEqualToAnchor:rootStack.widthAnchor constant:-40.0],
        ]];

        [window layoutIfNeeded];
        const NSSize fit = rootStack.fittingSize;
        [window setContentSize:NSMakeSize(MAX(560.0, fit.width), fit.height)];
        [window layoutIfNeeded];
        [window center];
        [window makeFirstResponder:btnPlay];
        [NSApp activateIgnoringOtherApps:YES];

        const NSModalResponse resp = [NSApp runModalForWindow:window];

        const bool accepted = (resp == NSModalResponseOK);
        if (accepted) {
            config.scale_4k = (ctrl.chkScale4k.state == NSControlStateValueOn);
            config.widescreen = (ctrl.chkWidescreen.state == NSControlStateValueOn);
            config.fps_60_mode = (ctrl.chkFps60.state == NSControlStateValueOn);
            config.true_color_24bit = (ctrl.chkTrueColor24Bit.state == NSControlStateValueOn);
            config.hd_smooth_aa = (ctrl.chkHdSmoothAA.state == NSControlStateValueOn);
            config.hd_font = (ctrl.chkHdFont.state == NSControlStateValueOn);
            config.ai_characters = (ctrl.chkAiCharacters.state == NSControlStateValueOn);
            config.ai_environments = (ctrl.chkAiEnvironments.state == NSControlStateValueOn);
            config.ai_portraits = (ctrl.chkAiPortraits.state == NSControlStateValueOn);
            config.ai_vfx = (ctrl.chkAiVfx.state == NSControlStateValueOn);
            config.chris_royal_armor = (ctrl.chkChrisRoyalArmor.state == NSControlStateValueOn);
            config.hd_4k_fmv = (ctrl.chkHd4kFmv.state == NSControlStateValueOn);
            config.spatial_audio = (ctrl.chkSpatialAudio.state == NSControlStateValueOn);
            config.frontend_menu_bgm = (ctrl.chkFrontendMenuBgm.state == NSControlStateValueOn);
            config.fullscreen = (ctrl.chkFullscreen.state == NSControlStateValueOn);
            config.metal_hud = (ctrl.chkMetalHud.state == NSControlStateValueOn);

            [defaults setBool:config.scale_4k forKey:kPrefScale4k];
            [defaults setBool:config.widescreen forKey:kPrefWidescreen];
            [defaults setBool:config.fps_60_mode forKey:kPrefFps60];
            [defaults setBool:config.true_color_24bit forKey:kPrefTrueColor24Bit];
            [defaults setBool:config.hd_smooth_aa forKey:kPrefHdSmoothAA];
            [defaults setBool:config.hd_font forKey:kPrefHdFont];
            [defaults setBool:config.ai_characters forKey:kPrefAiCharacters];
            [defaults setBool:config.ai_environments forKey:kPrefAiEnvironments];
            [defaults setBool:config.ai_portraits forKey:kPrefAiPortraits];
            [defaults setBool:config.ai_vfx forKey:kPrefAiVfx];
            [defaults setBool:config.chris_royal_armor forKey:kPrefChrisRoyalArmor];
            [defaults setBool:config.hd_4k_fmv forKey:kPrefHd4kFmv];
            [defaults setBool:config.spatial_audio forKey:kPrefSpatialAudio];
            [defaults setBool:config.frontend_menu_bgm forKey:kPrefFrontendMenuBgm];
            [defaults setBool:config.fullscreen forKey:kPrefFullscreen];
            [defaults setBool:config.metal_hud forKey:kPrefMetalHud];
            [defaults synchronize];
        }

        [window orderOut:nil];
        window.delegate = nil;
        [window close];

        while (NSEvent *ev = [NSApp nextEventMatchingMask:NSEventMaskAny
                                                untilDate:nil
                                                   inMode:NSDefaultRunLoopMode
                                                  dequeue:YES]) {
            [NSApp sendEvent:ev];
        }

        return accepted;
    }
}

}  // namespace ps2::launcher
#endif
