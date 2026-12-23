#pragma once

#include <string>

namespace ps2::appmenu {

enum class ActionKind {
    none,
    toggle_fullscreen,
    toggle_widescreen,
    toggle_hd_font,
    toggle_proportional_kerning,
    toggle_hd_ui_smooth,
    toggle_true_color_24bit,
    toggle_hd_3d_smooth,
    toggle_hd_ai_textures,
    toggle_hd_ai_environments,
    toggle_hd_ai_portraits,
    toggle_hd_ai_vfx,
    toggle_chris_royal_armor,
    toggle_fps_60_mode,
    toggle_metal_hud,
    toggle_hd_4k_fmv,
    toggle_spatial_audio,
    toggle_frontend_menu_bgm,
    set_scale,
    quick_save,
    quick_load,
    save_slot,
    load_slot,
    soft_reset,
    open_memcard_folder,
};

struct Action {
    ActionKind kind = ActionKind::none;
    int value = 0;  // scale (1, 3, 4) or slot (1..5)
};

struct State {
    bool fullscreen = false;
    bool widescreen = true;
    bool hd_font = true;
    bool proportional_kerning = true;
    bool hd_ui_smooth = true;
    bool true_color_24bit = true;
    bool hd_3d_smooth = true;
    bool hd_ai_textures = true;
    bool hd_ai_environments = true;
    bool hd_ai_portraits = true;
    bool hd_ai_vfx = true;
    bool chris_royal_armor = true;
    bool fps_60_mode = true;
    bool metal_hud = false;
    bool hd_4k_fmv = true;
    bool spatial_audio = true;
    bool frontend_menu_bgm = false;
    int scale = 4;
    std::string memcard_dir;
};

void install(const State &initial);
void sync(const State &state);
bool pop_action(Action &out);
void open_folder_in_finder(const std::string &path);
void configure_window(void *ns_window);
void toggle_fullscreen(void *ns_window);
bool is_fullscreen(void *ns_window);
void set_cursor_visible(bool visible);
void set_metal_hud(void *metal_layer, void *ns_window, bool enabled);
void fmv_update(void *ns_window, bool should_play, const std::string &mp4_path);
void fmv_shutdown();
void frontend_bgm_update(bool should_play, const std::string &audio_path);
void frontend_bgm_shutdown();
bool cursor_near_top(void *ns_window, double threshold_px, bool *out_moved = nullptr);
bool is_menu_tracking();

}  // namespace ps2::appmenu
