#pragma once

namespace ps2::launcher {

struct Config {
    bool scale_4k = true;          // PS2_SCALE=4 vs 1
    bool widescreen = true;        // g_options.widescreen (16:9 vs 4:3)
    bool fps_60_mode = true;       // g_options.fps_60_mode
    bool true_color_24bit = true;  // g_options.true_color_24bit
    bool hd_smooth_aa = true;      // g_options.hd_3d_smooth + hd_ui_smooth (FXAA 3.11 + 16x AF + smooth 2D/3D)
    bool hd_font = true;           // g_options.hd_font + proportional_kerning
    bool ai_characters = true;     // g_options.hd_ai_textures (characters_4x.pack)
    bool ai_environments = true;   // g_options.hd_ai_environments (environments_4x.pack)
    bool ai_portraits = true;      // g_options.hd_ai_portraits (portraits_2d_4x.pack)
    bool ai_vfx = true;            // g_options.hd_ai_vfx (vfx_4x.pack)
    bool chris_royal_armor = true; // g_options.chris_royal_armor (chris_royal_armor_4x.pack)
    bool hd_4k_fmv = true;         // g_options.hd_4k_fmv (opening_4k.mp4)
    bool spatial_audio = true;     // g_options.spatial_audio (7.1/5.1 CoreAudio for AirPods Max 2)
    bool frontend_menu_bgm = false; // g_options.frontend_menu_bgm (optional piano BGM on Title/Load)
    bool fullscreen = false;       // open_window(fullscreen)
    bool metal_hud = false;        // g_options.metal_hud
};

// Shows the native macOS dark-mode pre-launch configuration modal before SDL2/Metal or .pack mapping.
// Returns true if the player clicked "Play Suikoden III", or false if they quit/closed the window.
bool show_modal(Config &config);

}  // namespace ps2::launcher
