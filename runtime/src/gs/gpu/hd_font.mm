#ifdef __APPLE__

#include "hd_font.hpp"
#include "../queue.hpp"

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <unordered_map>
#include <vector>

extern const char kHdFontShader[];

namespace ps2::gs::hd_font {

namespace {

constexpr std::uint32_t kAtlasW = 4096;
constexpr std::uint32_t kAtlasH = 2048;
constexpr std::uint32_t kCell = 88;
constexpr std::uint32_t kCols = kAtlasW / kCell;   // 46
constexpr std::uint32_t kRows = kAtlasH / kCell;   // 23
constexpr std::uint32_t kMaxSlots = kCols * kRows; // 1058
constexpr float kFontPx = 60.0f;
constexpr float kBaselineTd = 68.0f;  // top-down Y of baseline inside kCell x kCell
constexpr std::uint32_t kMaxQuads = 4096;

struct GlyphEntry {
    float u0, v0, u1, v1;
    float advance;     // horizontal advance in atlas pixels
    float ink_center;  // ink horizontal center from pen origin in atlas pixels
    float lsb;         // left side bearing from pen origin in atlas pixels
    bool valid = false;
};

struct RecordedGlyph {
    std::uint16_t tx, ty, tw, th;
    std::uint16_t sjis;
    std::uint8_t size_idx;
    std::uint32_t fg_rgba;
    std::uint32_t edge_rgba;
};

struct CapturedGlyph {
    float x0;         // left edge X in PS2 coords
    float x1;         // right edge X in PS2 coords
    float cx;         // screen center X in PS2 coords
    float line_y0;    // PS2 screen top of line
    float line_y1;    // PS2 screen bottom of line
    std::uint32_t cp;
    std::uint8_t size_idx;
    std::uint32_t fg_rgba;
    std::uint32_t edge_rgba;
    float v_r, v_g, v_b, v_a;
};

struct QuadKey {
    std::uint32_t fbp;
    std::int32_t tx0, ty0, tx1, ty1;
    std::int32_t sx0, sy0, sx1, sy1;
    bool operator==(const QuadKey &o) const {
        return fbp == o.fbp && tx0 == o.tx0 && ty0 == o.ty0 && tx1 == o.tx1 && ty1 == o.ty1 &&
               sx0 == o.sx0 && sy0 == o.sy0 && sx1 == o.sx1 && sy1 == o.sy1;
    }
};

struct ShaderQuad {
    float pos[4];
    float uv[4];
    float fg[4];
    float edge[4];
};

// Render-thread font tracker state
std::uint32_t g_active_buf_ptr = 0;
std::uint32_t g_font_tbp = ~0u;
bool g_canvas_dirty = false;
std::vector<RecordedGlyph> g_canvas_glyphs;
std::unordered_map<std::uint32_t, std::vector<CapturedGlyph>> g_fb_captured;
std::vector<QuadKey> g_frame_quad_keys;

// Last presented frame data (kept across present_again / live toggles)
std::vector<CapturedGlyph> g_present_glyphs;
std::uint32_t g_last_dbx = 0, g_last_dby = 0, g_last_w = 512, g_last_h = 448;
float g_last_vw = 1280.0f, g_last_vh = 720.0f;

// GPU & CoreText atlas resources
WGPUDevice g_dev = nullptr;
WGPUQueue g_q = nullptr;
WGPUTextureFormat g_fmt = WGPUTextureFormat_Undefined;
WGPUTexture g_atlas_tex = nullptr;
WGPUTextureView g_atlas_view = nullptr;
WGPUSampler g_sampler = nullptr;
WGPUBuffer g_quad_buf = nullptr;
WGPUBindGroupLayout g_bgl = nullptr;
WGPUBindGroup g_bg = nullptr;
WGPURenderPipeline g_pipe = nullptr;

CTFontRef g_ct_font = nullptr;
float g_ct_cap_h = 42.5f;
std::unordered_map<std::uint32_t, GlyphEntry> g_atlas_map;
std::uint32_t g_next_slot = 0;
std::vector<ShaderQuad> g_gpu_quads;
bool g_gpu_ready = false;

WGPUStringView view(const char *s) { return {s, s ? std::strlen(s) : 0}; }

std::uint32_t decode_codepoint(std::uint16_t sjis) {
    if (sjis < 0x20u) return 0;
    if (sjis == 0x0020u || sjis == 0x8140u) return 0;  // space
    if (sjis == 0x8197u) return 0x00AEu;               // PlayStation (R)
    if (sjis == 0x8146u) return 0x003Au;               // ':'
    if (sjis <= 0x007Eu) return sjis;
    if (sjis >= 0x00A1u && sjis <= 0x00DFu) return 0xFF61u + (sjis - 0x00A1u);
    if (sjis < 0x8100u) return 0;

    const std::uint8_t bytes[2] = {static_cast<std::uint8_t>(sjis >> 8), static_cast<std::uint8_t>(sjis & 0xFFu)};
    CFStringRef str = CFStringCreateWithBytes(kCFAllocatorDefault, bytes, 2, kCFStringEncodingDOSJapanese, false);
    if (!str) return 0;
    UniChar u[4] = {};
    const CFIndex len = CFStringGetLength(str);
    std::uint32_t cp = 0;
    if (len >= 1) {
        CFStringGetCharacters(str, CFRangeMake(0, std::min<CFIndex>(len, 2)), u);
        if (len >= 2 && u[0] >= 0xD800u && u[0] <= 0xDBFFu && u[1] >= 0xDC00u && u[1] <= 0xDFFFu) {
            cp = 0x10000u + (((u[0] - 0xD800u) << 10) | (u[1] - 0xDC00u));
        } else if (len == 1) {
            cp = u[0];
        }
    }
    CFRelease(str);
    if (cp >= 0xFF01u && cp <= 0xFF5Eu) cp -= 0xFEE0u;  // Normalize fullwidth ASCII to crisp Western ASCII
    else if (cp == 0x3000u) return 0;
    else if (cp == 0x2212u || cp == 0xFF0Du) cp = 0x2013u;  // En-dash for crisp table dividers
    else if (cp == 0x301Cu || cp == 0xFF5Eu) cp = '~';
    return cp;
}

void init_ct_font() {
    if (g_ct_font) return;
    const char *names[] = {"AvenirNext-DemiBold", "HelveticaNeue-Medium", "Helvetica-Bold"};
    for (const char *name : names) {
        CFStringRef cfName = CFStringCreateWithCString(kCFAllocatorDefault, name, kCFStringEncodingUTF8);
        CTFontRef f = CTFontCreateWithName(cfName, kFontPx, nullptr);
        CFRelease(cfName);
        if (f) {
            g_ct_font = f;
            break;
        }
    }
    if (!g_ct_font) g_ct_font = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, kFontPx, nullptr);
    g_ct_cap_h = static_cast<float>(CTFontGetCapHeight(g_ct_font));
    if (g_ct_cap_h < 10.0f) g_ct_cap_h = kFontPx * 0.71f;
}

bool upload_glyph(std::uint32_t cp, GlyphEntry &out) {
    if (!g_ct_font || !g_atlas_tex || !g_q) return false;
    if (g_next_slot >= kMaxSlots) return false;

    UniChar utf16[2];
    CFIndex utf16_len = 0;
    if (cp <= 0xFFFFu) {
        utf16[0] = static_cast<UniChar>(cp);
        utf16_len = 1;
    } else {
        const std::uint32_t s = cp - 0x10000u;
        utf16[0] = static_cast<UniChar>(0xD800u + (s >> 10));
        utf16[1] = static_cast<UniChar>(0xDC00u + (s & 0x3FFu));
        utf16_len = 2;
    }

    CFStringRef cfStr = CFStringCreateWithCharacters(kCFAllocatorDefault, utf16, utf16_len);
    CTFontRef use_font = CTFontCreateForString(g_ct_font, cfStr, CFRangeMake(0, utf16_len));
    CTFontRef draw_font = use_font ? use_font : g_ct_font;

    CGGlyph glyphs[2] = {};
    if (!CTFontGetGlyphsForCharacters(draw_font, utf16, glyphs, utf16_len) || glyphs[0] == 0) {
        if (use_font) CFRelease(use_font);
        CFRelease(cfStr);
        return false;
    }
    CFRelease(cfStr);

    CGSize adv{};
    CTFontGetAdvancesForGlyphs(draw_font, kCTFontOrientationDefault, glyphs, &adv, 1);
    CGRect bbox = CTFontGetBoundingRectsForGlyphs(draw_font, kCTFontOrientationDefault, glyphs, nullptr, 1);

    std::uint8_t fill[kCell * kCell] = {};
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef ctx = CGBitmapContextCreate(fill, kCell, kCell, 8, kCell, gray, kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!ctx) {
        if (use_font) CFRelease(use_font);
        return false;
    }
    CGContextSetShouldAntialias(ctx, true);
    CGContextSetAllowsFontSmoothing(ctx, false);
    CGContextSetShouldSmoothFonts(ctx, false);
    CGContextSetGrayFillColor(ctx, 1.0, 1.0);

    // Center glyph ink horizontally in kCell, baseline fixed at kBaselineTd from top
    const float bbox_cx = static_cast<float>(bbox.origin.x + bbox.size.width * 0.5);
    const float draw_x = static_cast<float>(kCell) * 0.5f - (bbox.size.width > 0.1 ? bbox_cx : static_cast<float>(adv.width) * 0.5f);
    const float cg_baseline_y = static_cast<float>(kCell) - kBaselineTd;
    const CGPoint pt = CGPointMake(draw_x, cg_baseline_y);
    CTFontDrawGlyphs(draw_font, glyphs, &pt, 1, ctx);
    CGContextRelease(ctx);
    if (use_font) CFRelease(use_font);

    // Build dual-channel glyph + 2px crisp outline + subtle 2px diagonal drop-shadow in RGBA8
    std::array<std::uint8_t, kCell * kCell * 4> rgba{};
    for (int y = 0; y < static_cast<int>(kCell); ++y) {
        for (int x = 0; x < static_cast<int>(kCell); ++x) {
            const std::uint8_t f = fill[y * kCell + x];
            int max_o = 0;
            for (int dy = -2; dy <= 2; ++dy) {
                const int ny = y + dy;
                if (ny < 0 || ny >= static_cast<int>(kCell)) continue;
                for (int dx = -2; dx <= 2; ++dx) {
                    if (dx * dx + dy * dy > 5) continue;
                    const int nx = x + dx;
                    if (nx < 0 || nx >= static_cast<int>(kCell)) continue;
                    max_o = std::max(max_o, static_cast<int>(fill[ny * kCell + nx]));
                }
            }
            int sh = 0;
            if (x >= 2 && y >= 2) sh = static_cast<int>(fill[(y - 2) * kCell + (x - 2)] * 0.70f);
            const std::uint8_t e = static_cast<std::uint8_t>(std::min(255, std::max(max_o, sh)));
            const std::size_t idx = static_cast<std::size_t>((y * kCell + x) * 4);
            rgba[idx + 0] = f;
            rgba[idx + 1] = e;
            rgba[idx + 2] = 255;
            rgba[idx + 3] = std::max(f, e);
        }
    }

    const std::uint32_t slot = g_next_slot++;
    const std::uint32_t sx = (slot % kCols) * kCell;
    const std::uint32_t sy = (slot / kCols) * kCell;

    WGPUTexelCopyTextureInfo dst = WGPU_TEXEL_COPY_TEXTURE_INFO_INIT;
    dst.texture = g_atlas_tex;
    dst.origin = {sx, sy, 0};
    WGPUTexelCopyBufferLayout layout = WGPU_TEXEL_COPY_BUFFER_LAYOUT_INIT;
    layout.bytesPerRow = kCell * 4;
    layout.rowsPerImage = kCell;
    const WGPUExtent3D ext = {kCell, kCell, 1};
    wgpuQueueWriteTexture(g_q, &dst, rgba.data(), rgba.size(), &layout, &ext);

    out.u0 = (static_cast<float>(sx) + 0.5f) / static_cast<float>(kAtlasW);
    out.v0 = (static_cast<float>(sy) + 0.5f) / static_cast<float>(kAtlasH);
    out.u1 = (static_cast<float>(sx + kCell) - 0.5f) / static_cast<float>(kAtlasW);
    out.v1 = (static_cast<float>(sy + kCell) - 0.5f) / static_cast<float>(kAtlasH);
    out.advance = static_cast<float>(adv.width);
    out.ink_center = (bbox.size.width > 0.1) ? bbox_cx : static_cast<float>(adv.width) * 0.5f;
    out.lsb = (bbox.size.width > 0.1) ? static_cast<float>(bbox.origin.x) : 0.0f;
    out.valid = true;
    return true;
}

const GlyphEntry *ensure_glyph(std::uint32_t cp) {
    if (!cp || cp == 0x20u) return nullptr;
    auto it = g_atlas_map.find(cp);
    if (it != g_atlas_map.end()) return it->second.valid ? &it->second : nullptr;
    GlyphEntry entry{};
    if (!upload_glyph(cp, entry)) {
        g_atlas_map[cp] = entry;
        return nullptr;
    }
    auto [ins, _] = g_atlas_map.emplace(cp, entry);
    return &ins->second;
}

void prewarm_atlas() {
    for (std::uint32_t cp = 0x21u; cp <= 0x7Eu; ++cp) ensure_glyph(cp);
    const std::uint32_t extra[] = {
        0x00AEu, 0x2018u, 0x2019u, 0x201Cu, 0x201Du, 0x2026u, 0x2014u, 0x30FCu,
        0x3001u, 0x3002u, 0x300Cu, 0x300Du, 0x300Eu, 0x300Fu, 0x30FBu,
        0x00D7u, 0x00F7u, 0x00B1u, 0x25CBu, 0x25B3u, 0x25A1u, 0x2605u, 0x2606u,
    };
    for (const std::uint32_t cp : extra) ensure_glyph(cp);
}

bool is_tabular_char(std::uint32_t cp) {
    return (cp >= '0' && cp <= '9') || cp == ':' || cp == '/' || cp == '-' || cp == 0x2013u ||
           cp == '+' || cp == '.' || cp == ',' || cp == '%' || cp == '*';
}

bool is_tabular_run(const std::vector<const CapturedGlyph *> &run) {
    int vis_count = 0;
    bool all_tabular = true;
    for (const CapturedGlyph *g : run) {
        if (g->cp == 0x20u) continue;
        ++vis_count;
        if (g->size_idx == 3u || g->size_idx == 4u) return true;
        if (!is_tabular_char(g->cp)) all_tabular = false;
    }
    return vis_count <= 1 || all_tabular;
}

void emit_quad(const CapturedGlyph &g, const GlyphEntry &ge, float cx_px, float line_gs_h,
               std::uint32_t dby, std::uint32_t h, float vw, float vh, float px_per_atlas_x, float px_per_atlas_y) {
    if (g_gpu_quads.size() >= kMaxQuads) return;
    const float cell_px_w = (static_cast<float>(kCell) - 1.0f) * px_per_atlas_x;
    const float cell_px_h = (static_cast<float>(kCell) - 1.0f) * px_per_atlas_y;
    const float baseline_gs_y = g.line_y0 + 0.84f * line_gs_h;
    const float baseline_px_y = ((baseline_gs_y - static_cast<float>(dby)) / static_cast<float>(h)) * vh;

    const float px_x0 = cx_px - cell_px_w * 0.5f;
    const float px_x1 = cx_px + cell_px_w * 0.5f;
    const float px_y0 = baseline_px_y - (kBaselineTd - 0.5f) * px_per_atlas_y;
    const float px_y1 = px_y0 + cell_px_h;

    ShaderQuad sq{};
    sq.pos[0] = (px_x0 / vw) * 2.0f - 1.0f;
    sq.pos[1] = 1.0f - (px_y0 / vh) * 2.0f;
    sq.pos[2] = (px_x1 / vw) * 2.0f - 1.0f;
    sq.pos[3] = 1.0f - (px_y1 / vh) * 2.0f;
    sq.uv[0] = ge.u0;
    sq.uv[1] = ge.v0;
    sq.uv[2] = ge.u1;
    sq.uv[3] = ge.v1;

    const float fg_r = static_cast<float>(g.fg_rgba & 0xFFu) / 255.0f;
    const float fg_g = static_cast<float>((g.fg_rgba >> 8) & 0xFFu) / 255.0f;
    const float fg_b = static_cast<float>((g.fg_rgba >> 16) & 0xFFu) / 255.0f;
    sq.fg[0] = std::min(1.0f, fg_r * g.v_r);
    sq.fg[1] = std::min(1.0f, fg_g * g.v_g);
    sq.fg[2] = std::min(1.0f, fg_b * g.v_b);
    sq.fg[3] = std::clamp(g.v_a, 0.0f, 1.0f);

    const float ed_r = static_cast<float>(g.edge_rgba & 0xFFu) / 255.0f;
    const float ed_g = static_cast<float>((g.edge_rgba >> 8) & 0xFFu) / 255.0f;
    const float ed_b = static_cast<float>((g.edge_rgba >> 16) & 0xFFu) / 255.0f;
    sq.edge[0] = std::min(1.0f, ed_r * g.v_r);
    sq.edge[1] = std::min(1.0f, ed_g * g.v_g);
    sq.edge[2] = std::min(1.0f, ed_b * g.v_b);
    sq.edge[3] = sq.fg[3];

    g_gpu_quads.push_back(sq);
}

float emit_run_fixed(const std::vector<const CapturedGlyph *> &run, std::uint32_t dbx, std::uint32_t dby,
                     std::uint32_t w, std::uint32_t h, float vw, float vh, float px_per_gs_y) {
    const float horiz_expand = ps2::g_options.widescreen ? 1.06f : 1.02f;
    float max_end_px = -1e9f;
    for (const CapturedGlyph *gp : run) {
        const float slot_end_px = ((gp->x1 - static_cast<float>(dbx)) / static_cast<float>(w)) * vw;
        max_end_px = std::max(max_end_px, slot_end_px);
        if (gp->cp == 0x20u) continue;
        const GlyphEntry *ge = ensure_glyph(gp->cp);
        if (!ge) continue;
        const float line_gs_h = std::max(8.0f, gp->line_y1 - gp->line_y0);
        const float cap_ratio = (line_gs_h > 17.0f) ? 0.68f : 0.74f;
        const float px_per_atlas_y = (cap_ratio * line_gs_h * px_per_gs_y) / g_ct_cap_h;
        const float px_per_atlas_x = px_per_atlas_y * horiz_expand;
        const float cx_px = ((gp->cx - static_cast<float>(dbx)) / static_cast<float>(w)) * vw;
        max_end_px = std::max(max_end_px, cx_px + ge->advance * 0.5f * px_per_atlas_x);
        emit_quad(*gp, *ge, cx_px, line_gs_h, dby, h, vw, vh, px_per_atlas_x, px_per_atlas_y);
    }
    return max_end_px;
}

float emit_run_proportional(std::vector<const CapturedGlyph *> &run, std::uint32_t dbx, std::uint32_t dby,
                            std::uint32_t w, std::uint32_t h, float vw, float vh, float px_per_gs_y,
                            float min_anchor_px_x = -1e9f) {
    while (!run.empty() && run.back()->cp == 0x20u) run.pop_back();
    if (run.empty()) return -1e9f;
    if (!ps2::g_options.proportional_kerning || !g_ct_font || is_tabular_run(run)) {
        return emit_run_fixed(run, dbx, dby, w, h, vw, vh, px_per_gs_y);
    }

    // Build UTF-16 string and character->source glyph mapping for CoreText shaping
    std::vector<UniChar> utf16;
    std::vector<std::size_t> char_to_glyph;
    utf16.reserve(run.size() + 4);
    char_to_glyph.reserve(run.size() + 4);
    for (std::size_t idx = 0; idx < run.size(); ++idx) {
        const std::uint32_t cp = run[idx]->cp;
        if (cp <= 0xFFFFu) {
            utf16.push_back(static_cast<UniChar>(cp));
            char_to_glyph.push_back(idx);
        } else {
            const std::uint32_t s = cp - 0x10000u;
            utf16.push_back(static_cast<UniChar>(0xD800u + (s >> 10)));
            utf16.push_back(static_cast<UniChar>(0xDC00u + (s & 0x3FFu)));
            char_to_glyph.push_back(idx);
            char_to_glyph.push_back(idx);
        }
    }
    if (utf16.empty()) return -1e9f;

    CFStringRef cfStr = CFStringCreateWithCharacters(kCFAllocatorDefault, utf16.data(), static_cast<CFIndex>(utf16.size()));
    CFMutableAttributedStringRef astr = CFAttributedStringCreateMutable(kCFAllocatorDefault, 0);
    CFAttributedStringReplaceString(astr, CFRangeMake(0, 0), cfStr);
    const CFRange full_range = CFRangeMake(0, static_cast<CFIndex>(utf16.size()));
    CFAttributedStringSetAttribute(astr, full_range, kCTFontAttributeName, g_ct_font);
    const int zero = 0;
    CFNumberRef no_lig = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &zero);
    CFAttributedStringSetAttribute(astr, full_range, kCTLigatureAttributeName, no_lig);
    CFRelease(no_lig);
    CTLineRef ct_line = CTLineCreateWithAttributedString(astr);
    CFRelease(astr);
    CFRelease(cfStr);
    if (!ct_line) {
        return emit_run_fixed(run, dbx, dby, w, h, vw, vh, px_per_gs_y);
    }

    const CapturedGlyph *first_vis = nullptr;
    for (const CapturedGlyph *gp : run) {
        if (gp->cp != 0x20u) {
            first_vis = gp;
            break;
        }
    }
    if (!first_vis) {
        CFRelease(ct_line);
        return -1e9f;
    }
    const GlyphEntry *first_ge = ensure_glyph(first_vis->cp);
    const float line_gs_h = std::max(8.0f, first_vis->line_y1 - first_vis->line_y0);
    const float cap_ratio = (line_gs_h > 17.0f) ? 0.68f : 0.74f;
    const float px_per_atlas_y = (cap_ratio * line_gs_h * px_per_gs_y) / g_ct_cap_h;
    const float px_per_atlas_x = px_per_atlas_y * (ps2::g_options.widescreen ? 1.06f : 1.02f);

    const float anchor_px_x = std::max(((first_vis->x0 - static_cast<float>(dbx)) / static_cast<float>(w)) * vw, min_anchor_px_x);
    const float first_lsb = first_ge ? first_ge->lsb : 0.0f;
    bool have_first_pen = false;
    double first_pen_x = 0.0;
    float max_end_px = anchor_px_x;

    CFArrayRef ct_runs = CTLineGetGlyphRuns(ct_line);
    const CFIndex run_count = CFArrayGetCount(ct_runs);
    for (CFIndex r = 0; r < run_count; ++r) {
        CTRunRef ct_run = static_cast<CTRunRef>(CFArrayGetValueAtIndex(ct_runs, r));
        const CFIndex n = CTRunGetGlyphCount(ct_run);
        if (n <= 0) continue;
        std::vector<CGPoint> positions(static_cast<std::size_t>(n));
        std::vector<CFIndex> indices(static_cast<std::size_t>(n));
        CTRunGetPositions(ct_run, CFRangeMake(0, n), positions.data());
        CTRunGetStringIndices(ct_run, CFRangeMake(0, n), indices.data());
        for (CFIndex i = 0; i < n; ++i) {
            const CFIndex sidx = indices[static_cast<std::size_t>(i)];
            if (sidx < 0 || static_cast<std::size_t>(sidx) >= char_to_glyph.size()) continue;
            const CapturedGlyph *gp = run[char_to_glyph[static_cast<std::size_t>(sidx)]];
            if (gp->cp == 0x20u) continue;
            if (!have_first_pen) {
                first_pen_x = positions[static_cast<std::size_t>(i)].x;
                have_first_pen = true;
            }
            const GlyphEntry *ge = ensure_glyph(gp->cp);
            if (!ge) continue;
            const float pen_atlas = static_cast<float>(positions[static_cast<std::size_t>(i)].x - first_pen_x);
            const float cx_px = anchor_px_x + (pen_atlas - first_lsb + ge->ink_center) * px_per_atlas_x;
            max_end_px = std::max(max_end_px, anchor_px_x + (pen_atlas - first_lsb + ge->advance) * px_per_atlas_x);
            emit_quad(*gp, *ge, cx_px, line_gs_h, dby, h, vw, vh, px_per_atlas_x, px_per_atlas_y);
        }
    }
    CFRelease(ct_line);
    return max_end_px;
}

void rebuild_quads(std::uint32_t dbx, std::uint32_t dby, std::uint32_t w, std::uint32_t h, float vw, float vh) {
    g_gpu_quads.clear();
    if (!ps2::g_options.hd_font || !g_gpu_ready || g_present_glyphs.empty() || !w || !h || vw <= 1.0f || vh <= 1.0f) return;

    const float px_per_gs_y = vh / static_cast<float>(h);
    // Deduplicate pulsing/highlighted overlay text passes rendered within <= 4.0 PS2 pixels
    std::vector<CapturedGlyph> work;
    work.reserve(g_present_glyphs.size());
    for (const CapturedGlyph &g : g_present_glyphs) {
        if (g.cp != 0x20u) {
            bool dup = false;
            for (CapturedGlyph &existing : work) {
                if (existing.cp == g.cp &&
                    std::fabs(existing.x0 - g.x0) <= 4.0f &&
                    std::fabs(existing.line_y0 - g.line_y0) <= 4.0f) {
                    if (g.v_a > existing.v_a + 0.05f) existing = g;
                    dup = true;
                    break;
                }
            }
            if (dup) continue;
        }
        work.push_back(g);
    }
    std::stable_sort(work.begin(), work.end(), [](const CapturedGlyph &a, const CapturedGlyph &b) {
        if (std::fabs(a.line_y0 - b.line_y0) > 3.0f) return a.line_y0 < b.line_y0;
        return a.x0 < b.x0;
    });

    std::size_t row_begin = 0;
    while (row_begin < work.size()) {
        const float row_y = work[row_begin].line_y0;
        std::size_t row_end = row_begin + 1;
        while (row_end < work.size() && std::fabs(work[row_end].line_y0 - row_y) <= 3.0f) ++row_end;

        std::stable_sort(work.begin() + row_begin, work.begin() + row_end, [](const CapturedGlyph &a, const CapturedGlyph &b) {
            return a.x0 < b.x0;
        });

        // Center timer colons horizontally between adjacent digits and match digit vertical baseline
        for (std::size_t i = row_begin; i < row_end; ++i) {
            if (work[i].cp != 0x003Au) continue;
            const CapturedGlyph *L = nullptr;
            for (std::size_t j = i; j > row_begin; --j) {
                if (work[j - 1].cp != 0x20u) { L = &work[j - 1]; break; }
            }
            const CapturedGlyph *R = nullptr;
            for (std::size_t j = i + 1; j < row_end; ++j) {
                if (work[j].cp != 0x20u) { R = &work[j]; break; }
            }
            if (L && R && L->cp >= '0' && L->cp <= '9' && R->cp >= '0' && R->cp <= '9') {
                const float span = R->cx - L->cx;
                if (span > 4.0f && span <= 32.0f) {
                    const float mid_cx = 0.5f * (L->cx + R->cx);
                    work[i].cx = mid_cx;
                    work[i].x0 = mid_cx - 4.0f;
                    work[i].x1 = mid_cx + 4.0f;
                    work[i].line_y0 = L->line_y0;
                    work[i].line_y1 = L->line_y1;
                }
            }
        }

        std::vector<const CapturedGlyph *> cur_run;
        const CapturedGlyph *last_vis = nullptr;
        int space_streak = 0;
        float row_prev_end_px = -1e9f;
        bool row_prev_was_tabular = false;
        const auto flush_run = [&]() {
            if (cur_run.empty()) return;
            const bool cur_is_tabular = is_tabular_run(cur_run);
            const float min_x = (row_prev_was_tabular && !cur_is_tabular && row_prev_end_px > -1e8f)
                ? (row_prev_end_px + 3.5f * (vw / static_cast<float>(w)))
                : -1e9f;
            const float end_px = emit_run_proportional(cur_run, dbx, dby, w, h, vw, vh, px_per_gs_y, min_x);
            if (end_px > -1e8f) {
                row_prev_end_px = std::max(row_prev_end_px, end_px);
                row_prev_was_tabular = cur_is_tabular;
            }
            cur_run.clear();
        };
        for (std::size_t i = row_begin; i < row_end; ++i) {
            const CapturedGlyph *g = &work[i];
            if (last_vis && std::fabs(g->x0 - last_vis->x0) <= 4.0f && g->cp == last_vis->cp) continue;
            if (g->cp == 0x20u) {
                ++space_streak;
                if (!cur_run.empty() && space_streak == 1 && last_vis && (g->x0 - last_vis->x0) <= 22.0f) {
                    cur_run.push_back(g);
                } else if (!cur_run.empty() && space_streak >= 2) {
                    flush_run();
                    last_vis = nullptr;
                }
                continue;
            }

            if (cur_run.empty()) {
                space_streak = 0;
                cur_run.push_back(g);
                last_vis = g;
                continue;
            }

            const float step = g->x0 - cur_run.back()->x0;
            const float gap = g->x0 - last_vis->x1;
            const float cur_h = g->line_y1 - g->line_y0;
            const float prev_h = last_vis->line_y1 - last_vis->line_y0;
            const bool same_style = std::fabs(cur_h - prev_h) <= 4.0f && g->size_idx == last_vis->size_idx;
            if (step > 0.0f && step <= 22.0f && gap <= 16.0f && same_style && space_streak <= 1 && cur_run.size() < 120) {
                if (space_streak == 0 && gap >= 5.5f && cur_run.back()->cp != 0x20u) {
                    // Synthesize missing word space if PS2 left an explicit space-sized horizontal gap
                    static const CapturedGlyph kSpaceStub{0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0x20u, 0, 0, 0, 1.0f, 1.0f, 1.0f, 1.0f};
                    cur_run.push_back(&kSpaceStub);
                }
                space_streak = 0;
                cur_run.push_back(g);
                last_vis = g;
            } else {
                flush_run();
                space_streak = 0;
                cur_run.push_back(g);
                last_vis = g;
            }
        }
        flush_run();
        row_begin = row_end;
    }

    if (!g_gpu_quads.empty() && g_quad_buf && g_q) {
        wgpuQueueWriteBuffer(g_q, g_quad_buf, 0, g_gpu_quads.data(), g_gpu_quads.size() * sizeof(ShaderQuad));
        static bool logged = false;
        if (!logged) {
            logged = true;
            std::fprintf(stderr, "[hd-font] first active HD text frame rendered (%zu CoreText glyphs, tbp 0x%X)\n",
                         g_gpu_quads.size(), g_font_tbp);
        }
    }
}

}  // namespace

void ee_clear(std::uint32_t buf_ptr, std::uint16_t tx, std::uint16_t ty, std::uint16_t tw, std::uint16_t th) {
    FontOp op{};
    op.kind = static_cast<std::uint8_t>(OpKind::Clear);
    op.tx = tx;
    op.ty = ty;
    op.tw = tw;
    op.th = th;
    op.buf_ptr = buf_ptr;
    if (gs::queue::active()) gs::queue::post(gs::queue::kFontOp, 0, 0, &op, sizeof op);
    else apply_op(&op, sizeof op);
}

void ee_blit(std::uint32_t buf_ptr, std::uint16_t tx, std::uint16_t ty, std::uint16_t tw, std::uint16_t th,
             std::uint16_t sjis, std::uint8_t size_idx, std::uint32_t fg_rgba, std::uint32_t edge_rgba) {
    FontOp op{};
    op.kind = static_cast<std::uint8_t>(OpKind::Blit);
    op.size_idx = size_idx;
    op.sjis = sjis;
    op.tx = tx;
    op.ty = ty;
    op.tw = tw;
    op.th = th;
    op.buf_ptr = buf_ptr;
    op.fg_rgba = fg_rgba;
    op.edge_rgba = edge_rgba;
    if (gs::queue::active()) gs::queue::post(gs::queue::kFontOp, 0, 0, &op, sizeof op);
    else apply_op(&op, sizeof op);
}

void apply_op(const void *data, std::uint32_t bytes) {
    if (!data || bytes < sizeof(FontOp)) return;
    FontOp op;
    std::memcpy(&op, data, sizeof op);
    static const bool hd_log = std::getenv("PS2_HD_LOG") != nullptr;
    if (hd_log) {
        std::fprintf(stderr, "[hd-op] kind=%u buf=0x%08X tx=%u ty=%u tw=%u th=%u sjis=0x%04X sz=%u fg=0x%08X\n",
                     op.kind, op.buf_ptr, op.tx, op.ty, op.tw, op.th, op.sjis, op.size_idx, op.fg_rgba);
    }
    if (op.buf_ptr && g_active_buf_ptr != op.buf_ptr) {
        g_active_buf_ptr = op.buf_ptr;
        g_canvas_glyphs.clear();
    }
    const int x0 = op.tx, y0 = op.ty, x1 = op.tx + op.tw, y1 = op.ty + op.th;
    if (op.kind == static_cast<std::uint8_t>(OpKind::Clear)) {
        std::erase_if(g_canvas_glyphs, [&](const RecordedGlyph &g) {
            const float gcx = static_cast<float>(g.tx) + static_cast<float>(g.tw) * 0.5f;
            const float gcy = static_cast<float>(g.ty) + static_cast<float>(g.th) * 0.5f;
            return gcx >= static_cast<float>(x0) && gcx <= static_cast<float>(x1) &&
                   gcy >= static_cast<float>(y0) && gcy <= static_cast<float>(y1);
        });
    } else if (op.kind == static_cast<std::uint8_t>(OpKind::Blit) && op.tw > 0 && op.th > 0) {
        std::erase_if(g_canvas_glyphs, [&](const RecordedGlyph &g) {
            return std::abs(static_cast<int>(g.tx) - x0) <= 1 && std::abs(static_cast<int>(g.ty) - y0) <= 1;
        });
        g_canvas_glyphs.push_back({op.tx, op.ty, op.tw, op.th, op.sjis, op.size_idx, op.fg_rgba, op.edge_rgba});
    }
    g_canvas_dirty = true;
}

void reset() {
    g_active_buf_ptr = 0;
    g_font_tbp = ~0u;
    g_canvas_dirty = false;
    g_canvas_glyphs.clear();
    g_fb_captured.clear();
    g_frame_quad_keys.clear();
    g_present_glyphs.clear();
    g_gpu_quads.clear();
}

void on_image_begin(std::uint32_t dbp, std::uint32_t dbw, std::uint32_t dpsm) {
    if (dbw == 8u && dpsm == 0x0Au && !g_canvas_glyphs.empty()) {
        g_font_tbp = dbp;
        g_canvas_dirty = false;
    }
}

bool on_draw(std::uint32_t fbp, std::uint32_t prim, std::uint32_t flags, const Vertex *v, int count,
             const std::uint32_t *setup, int ofx, int ofy) {
    if (!ps2::g_options.hd_font || !g_gpu_ready) return false;
    if ((flags & 2u) == 0 || (prim != 5u && prim != 6u)) return false;
    if (g_font_tbp == ~0u || setup[12] != g_font_tbp || setup[13] != 8u || setup[14] != 0x0Au) return false;
    const std::uint32_t tw_log2 = setup[15] & 0xFFu, th_log2 = (setup[15] >> 8) & 0xFFu;
    if (tw_log2 != 9u || th_log2 != 9u) return false;

    const int nverts = (prim == 6u) ? 2 : 3;
    if (!v || count < nverts) return false;
    const bool fst = (flags & 16u) != 0;

    float sx0 = 1e9f, sy0 = 1e9f, sx1 = -1e9f, sy1 = -1e9f;
    float tx0 = 1e9f, ty0 = 1e9f, tx1 = -1e9f, ty1 = -1e9f;
    for (int i = 0; i < nverts; ++i) {
        const float sx = (static_cast<float>(v[i].x) - static_cast<float>(ofx)) / 16.0f;
        const float sy = (static_cast<float>(v[i].y) - static_cast<float>(ofy)) / 16.0f;
        float tx = 0.0f, ty = 0.0f;
        if (fst) {
            tx = static_cast<float>(v[i].u) / 16.0f;
            ty = static_cast<float>(v[i].v) / 16.0f;
        } else {
            const float q = (v[i].q != 0.0f) ? v[i].q : 1.0f;
            tx = (v[i].s / q) * 512.0f;
            ty = (v[i].t / q) * 512.0f;
        }
        sx0 = std::min(sx0, sx);
        sy0 = std::min(sy0, sy);
        sx1 = std::max(sx1, sx);
        sy1 = std::max(sy1, sy);
        tx0 = std::min(tx0, tx);
        ty0 = std::min(ty0, ty);
        tx1 = std::max(tx1, tx);
        ty1 = std::max(ty1, ty);
    }

    const float du = tx1 - tx0, dv = ty1 - ty0;
    const float dsx = sx1 - sx0, dsy = sy1 - sy0;
    if (du < 1.0f || dv < 1.0f || dsx < 1.0f || dsy < 1.0f) return false;

    // Collect tracked glyphs overlapping [tx0..tx1] x [ty0..ty1]
    std::vector<const RecordedGlyph *> matches;
    for (const RecordedGlyph &g : g_canvas_glyphs) {
        const float gcx = static_cast<float>(g.tx) + static_cast<float>(g.tw) * 0.5f;
        const float gcy = static_cast<float>(g.ty) + static_cast<float>(g.th) * 0.5f;
        const float ov_x = std::min(tx1, static_cast<float>(g.tx + g.tw)) - std::max(tx0, static_cast<float>(g.tx));
        const bool center_hit = (gcx >= tx0 - 1.5f && gcx <= tx1 + 1.5f);
        const bool colon_hit = (g.sjis == 0x8146u && ov_x >= 3.0f);
        if ((center_hit || colon_hit) && gcy >= ty0 - 1.5f && gcy <= ty1 + 1.5f) {
            matches.push_back(&g);
        }
    }
    if (matches.empty()) return false;
    static const bool hd_log = std::getenv("PS2_HD_LOG") != nullptr;
    if (hd_log) {
        std::fprintf(stderr, "[hd-draw] fbp=0x%X tbp=0x%X prim=%u tex=(%.1f,%.1f)-(%.1f,%.1f) scr=(%.1f,%.1f)-(%.1f,%.1f) matches=%zu\n",
                     fbp, setup[12], prim, tx0, ty0, tx1, ty1, sx0, sy0, sx1, sy1, matches.size());
    }

    // Ensure every non-space glyph decodes & exists in CoreText atlas before suppressing GS draw;
    // preserve custom PS2 bitmap graphics (oversized glyphs or custom sz=4 icon/label slots like "Support").
    bool has_visible = false;
    for (const RecordedGlyph *g : matches) {
        if (g->tw > 24u || g->th > 30u || (g->size_idx == 4u && g->sjis >= 0x8260u)) return false;
        if (g->sjis == 0x8140u || g->sjis == 0x0020u) continue;
        const std::uint32_t cp = decode_codepoint(g->sjis);
        if (!cp) continue;
        if (!ensure_glyph(cp)) return false;
        has_visible = true;
    }
    if (!has_visible) return false;

    const QuadKey qk{
        fbp,
        static_cast<std::int32_t>(std::lround(tx0 * 4.0f)),
        static_cast<std::int32_t>(std::lround(ty0 * 4.0f)),
        static_cast<std::int32_t>(std::lround(tx1 * 4.0f)),
        static_cast<std::int32_t>(std::lround(ty1 * 4.0f)),
        static_cast<std::int32_t>(std::lround(sx0 * 4.0f)),
        static_cast<std::int32_t>(std::lround(sy0 * 4.0f)),
        static_cast<std::int32_t>(std::lround(sx1 * 4.0f)),
        static_cast<std::int32_t>(std::lround(sy1 * 4.0f)),
    };
    for (const QuadKey &existing : g_frame_quad_keys) {
        if (existing == qk) return true;  // Second triangle of same quad already emitted
    }
    g_frame_quad_keys.push_back(qk);

    const float scale_x = dsx / du;
    const float scale_y = dsy / dv;
    float vr = 0.0f, vg = 0.0f, vb = 0.0f, va = 0.0f;
    for (int i = 0; i < nverts; ++i) {
        vr += static_cast<float>(v[i].r);
        vg += static_cast<float>(v[i].g);
        vb += static_cast<float>(v[i].b);
        va += static_cast<float>(v[i].a);
    }
    const float inv_n = 1.0f / (128.0f * static_cast<float>(nverts));
    vr *= inv_n;
    vg *= inv_n;
    vb *= inv_n;
    va *= inv_n;

    auto &dst = g_fb_captured[fbp];
    for (const RecordedGlyph *g : matches) {
        const bool is_space = (g->sjis == 0x8140u || g->sjis == 0x0020u);
        const std::uint32_t cp = is_space ? 0x20u : decode_codepoint(g->sjis);
        if (!cp) continue;
        // 32x32 blitter (th > 16) stores exact row top in g->ty and line height in g->th;
        // 16x16 blitter packs into 16-px tile rows starting at (ty & ~15) + 1 with 15-px line height.
        const bool tall_bank = g->th > 16u;
        const float row_top_ty = tall_bank ? static_cast<float>(g->ty) : static_cast<float>((g->ty & ~15u) + 1u);
        const float row_cell_h = tall_bank ? static_cast<float>(g->th) : 15.0f;
        const float strip_ty0 = std::max(ty0, row_top_ty);
        const float strip_ty1 = std::min(ty1, row_top_ty + row_cell_h);
        const float line_y0 = sy0 + (row_top_ty - ty0) * scale_y;
        float line_h = std::max(8.0f, strip_ty1 - strip_ty0) * scale_y;
        if (tall_bank || line_y0 >= 312.0f) {
            line_h = std::max(line_h, row_cell_h * std::max(1.0f, scale_y));
        }
        const float line_y1 = line_y0 + line_h;
        const bool clamp_wide = static_cast<float>(g->tw) > du + 2.0f;
        const float used_tx0 = clamp_wide ? std::max(static_cast<float>(g->tx), tx0) : static_cast<float>(g->tx);
        const float used_tx1 = clamp_wide ? std::min(static_cast<float>(g->tx + g->tw), tx1) : static_cast<float>(g->tx + g->tw);
        const float gx0 = sx0 + (used_tx0 - tx0) * scale_x;
        const float gx1 = sx0 + (used_tx1 - tx0) * scale_x;
        const float gcx = (gx0 + gx1) * 0.5f;
        dst.push_back({gx0, gx1, gcx, line_y0, line_y1, cp, g->size_idx, g->fg_rgba, g->edge_rgba, vr, vg, vb, va});
    }
    return true;
}

void on_present(std::uint32_t fbp, std::uint32_t dbx, std::uint32_t dby, std::uint32_t width, std::uint32_t height,
                float vw, float vh) {
    g_last_dbx = dbx;
    g_last_dby = dby;
    g_last_w = width;
    g_last_h = height;
    g_last_vw = vw;
    g_last_vh = vh;
    auto it = g_fb_captured.find(fbp);
    if (it != g_fb_captured.end()) {
        g_present_glyphs = std::move(it->second);
        it->second.clear();
    } else {
        g_present_glyphs.clear();
    }
    g_frame_quad_keys.clear();
    rebuild_quads(dbx, dby, width, height, vw, vh);
}

void on_present_again(float vw, float vh) {
    g_last_vw = vw;
    g_last_vh = vh;
    rebuild_quads(g_last_dbx, g_last_dby, g_last_w, g_last_h, vw, vh);
}

bool active_frame() {
    return ps2::g_options.hd_font && g_gpu_ready && !g_gpu_quads.empty();
}

std::uint32_t font_tbp() {
    return g_font_tbp;
}

void notify_toggle() {
    rebuild_quads(g_last_dbx, g_last_dby, g_last_w, g_last_h, g_last_vw, g_last_vh);
}

bool init_gpu(WGPUDevice device, WGPUQueue queue, WGPUTextureFormat surface_format) {
    if (const char *env = std::getenv("PS2_HD_FONT"); env && env[0] == '0' && env[1] == '\0') {
        ps2::g_options.hd_font = false;
    }
    if (const char *env = std::getenv("PS2_HD_KERN"); env && env[0] == '0' && env[1] == '\0') {
        ps2::g_options.proportional_kerning = false;
    }
    if (!device || !queue || surface_format == WGPUTextureFormat_Undefined) return false;
    if (g_gpu_ready && g_dev == device && g_fmt == surface_format) return true;
    destroy_gpu();
    g_dev = device;
    g_q = queue;
    g_fmt = surface_format;

    init_ct_font();

    WGPUTextureDescriptor td = WGPU_TEXTURE_DESCRIPTOR_INIT;
    td.size = {kAtlasW, kAtlasH, 1};
    td.mipLevelCount = 1;
    td.sampleCount = 1;
    td.dimension = WGPUTextureDimension_2D;
    td.format = WGPUTextureFormat_RGBA8Unorm;
    td.usage = WGPUTextureUsage_TextureBinding | WGPUTextureUsage_CopyDst;
    g_atlas_tex = wgpuDeviceCreateTexture(g_dev, &td);
    g_atlas_view = wgpuTextureCreateView(g_atlas_tex, nullptr);

    WGPUSamplerDescriptor sd = WGPU_SAMPLER_DESCRIPTOR_INIT;
    sd.addressModeU = WGPUAddressMode_ClampToEdge;
    sd.addressModeV = WGPUAddressMode_ClampToEdge;
    sd.magFilter = WGPUFilterMode_Linear;
    sd.minFilter = WGPUFilterMode_Linear;
    sd.maxAnisotropy = 1;
    g_sampler = wgpuDeviceCreateSampler(g_dev, &sd);

    WGPUBufferDescriptor bd = WGPU_BUFFER_DESCRIPTOR_INIT;
    bd.size = kMaxQuads * sizeof(ShaderQuad);
    bd.usage = WGPUBufferUsage_Storage | WGPUBufferUsage_CopyDst;
    g_quad_buf = wgpuDeviceCreateBuffer(g_dev, &bd);

    WGPUShaderSourceWGSL source = WGPU_SHADER_SOURCE_WGSL_INIT;
    source.code = view(kHdFontShader);
    WGPUShaderModuleDescriptor md = WGPU_SHADER_MODULE_DESCRIPTOR_INIT;
    md.nextInChain = &source.chain;
    WGPUShaderModule mod = wgpuDeviceCreateShaderModule(g_dev, &md);

    WGPUBindGroupLayoutEntry le[3] = {
        WGPU_BIND_GROUP_LAYOUT_ENTRY_INIT,
        WGPU_BIND_GROUP_LAYOUT_ENTRY_INIT,
        WGPU_BIND_GROUP_LAYOUT_ENTRY_INIT,
    };
    le[0].binding = 0;
    le[0].visibility = WGPUShaderStage_Vertex;
    le[0].buffer.type = WGPUBufferBindingType_ReadOnlyStorage;
    le[1].binding = 1;
    le[1].visibility = WGPUShaderStage_Fragment;
    le[1].texture.sampleType = WGPUTextureSampleType_Float;
    le[1].texture.viewDimension = WGPUTextureViewDimension_2D;
    le[2].binding = 2;
    le[2].visibility = WGPUShaderStage_Fragment;
    le[2].sampler.type = WGPUSamplerBindingType_Filtering;

    WGPUBindGroupLayoutDescriptor bld = WGPU_BIND_GROUP_LAYOUT_DESCRIPTOR_INIT;
    bld.entryCount = 3;
    bld.entries = le;
    g_bgl = wgpuDeviceCreateBindGroupLayout(g_dev, &bld);

    WGPUBindGroupEntry bge[3] = {
        WGPU_BIND_GROUP_ENTRY_INIT,
        WGPU_BIND_GROUP_ENTRY_INIT,
        WGPU_BIND_GROUP_ENTRY_INIT,
    };
    bge[0].binding = 0;
    bge[0].buffer = g_quad_buf;
    bge[0].size = kMaxQuads * sizeof(ShaderQuad);
    bge[1].binding = 1;
    bge[1].textureView = g_atlas_view;
    bge[2].binding = 2;
    bge[2].sampler = g_sampler;

    WGPUBindGroupDescriptor bgd = WGPU_BIND_GROUP_DESCRIPTOR_INIT;
    bgd.layout = g_bgl;
    bgd.entryCount = 3;
    bgd.entries = bge;
    g_bg = wgpuDeviceCreateBindGroup(g_dev, &bgd);

    WGPUPipelineLayoutDescriptor pld = WGPU_PIPELINE_LAYOUT_DESCRIPTOR_INIT;
    pld.bindGroupLayoutCount = 1;
    pld.bindGroupLayouts = &g_bgl;
    WGPUPipelineLayout pl = wgpuDeviceCreatePipelineLayout(g_dev, &pld);

    WGPUBlendState blend = WGPU_BLEND_STATE_INIT;
    blend.color.operation = WGPUBlendOperation_Add;
    blend.color.srcFactor = WGPUBlendFactor_SrcAlpha;
    blend.color.dstFactor = WGPUBlendFactor_OneMinusSrcAlpha;
    blend.alpha.operation = WGPUBlendOperation_Add;
    blend.alpha.srcFactor = WGPUBlendFactor_One;
    blend.alpha.dstFactor = WGPUBlendFactor_OneMinusSrcAlpha;

    WGPUColorTargetState color = WGPU_COLOR_TARGET_STATE_INIT;
    color.format = g_fmt;
    color.blend = &blend;

    WGPUFragmentState frag = WGPU_FRAGMENT_STATE_INIT;
    frag.module = mod;
    frag.entryPoint = view("fs");
    frag.targetCount = 1;
    frag.targets = &color;

    WGPURenderPipelineDescriptor rpd = WGPU_RENDER_PIPELINE_DESCRIPTOR_INIT;
    rpd.layout = pl;
    rpd.vertex.module = mod;
    rpd.vertex.entryPoint = view("vs");
    rpd.fragment = &frag;
    g_pipe = wgpuDeviceCreateRenderPipeline(g_dev, &rpd);

    wgpuPipelineLayoutRelease(pl);
    wgpuShaderModuleRelease(mod);

    g_atlas_map.clear();
    g_next_slot = 0;
    prewarm_atlas();
    g_gpu_ready = g_pipe != nullptr && g_bg != nullptr;
    return g_gpu_ready;
}

void destroy_gpu() {
    g_gpu_ready = false;
    if (g_pipe) { wgpuRenderPipelineRelease(g_pipe); g_pipe = nullptr; }
    if (g_bg) { wgpuBindGroupRelease(g_bg); g_bg = nullptr; }
    if (g_bgl) { wgpuBindGroupLayoutRelease(g_bgl); g_bgl = nullptr; }
    if (g_quad_buf) { wgpuBufferRelease(g_quad_buf); g_quad_buf = nullptr; }
    if (g_sampler) { wgpuSamplerRelease(g_sampler); g_sampler = nullptr; }
    if (g_atlas_view) { wgpuTextureViewRelease(g_atlas_view); g_atlas_view = nullptr; }
    if (g_atlas_tex) { wgpuTextureRelease(g_atlas_tex); g_atlas_tex = nullptr; }
    g_atlas_map.clear();
    g_next_slot = 0;
    g_dev = nullptr;
    g_q = nullptr;
}

void render_pass(WGPURenderPassEncoder rp) {
    if (!ps2::g_options.hd_font || !g_gpu_ready || g_gpu_quads.empty() || !rp) return;
    wgpuRenderPassEncoderSetPipeline(rp, g_pipe);
    wgpuRenderPassEncoderSetBindGroup(rp, 0, g_bg, 0, nullptr);
    wgpuRenderPassEncoderDraw(rp, static_cast<std::uint32_t>(g_gpu_quads.size() * 6), 1, 0, 0);
}

}  // namespace ps2::gs::hd_font

namespace ps2::hd_font {
void ee_clear(std::uint32_t buf_ptr, std::uint16_t tx, std::uint16_t ty, std::uint16_t tw, std::uint16_t th) {
    ps2::gs::hd_font::ee_clear(buf_ptr, tx, ty, tw, th);
}
void ee_blit(std::uint32_t buf_ptr, std::uint16_t tx, std::uint16_t ty, std::uint16_t tw, std::uint16_t th,
             std::uint16_t sjis, std::uint8_t size_idx, std::uint32_t fg_rgba, std::uint32_t edge_rgba) {
    ps2::gs::hd_font::ee_blit(buf_ptr, tx, ty, tw, th, sjis, size_idx, fg_rgba, edge_rgba);
}
}  // namespace ps2::hd_font

#import <Foundation/Foundation.h>
#import <QuartzCore/CALayer.h>

static void apply_hud_to_layer_tree(CALayer *layer, NSDictionary *props) {
    if (!layer) return;
    if ([layer isKindOfClass:NSClassFromString(@"CAMetalLayer")]) {
        SEL sel = NSSelectorFromString(@"setDeveloperHUDProperties:");
        if ([layer respondsToSelector:sel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            [layer performSelector:sel withObject:props];
#pragma clang diagnostic pop
        }
    }
    for (CALayer *sub in layer.sublayers) {
        apply_hud_to_layer_tree(sub, props);
    }
}

extern "C" void ps2_apply_metal_hud(void *metal_layer, bool enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:(enabled ? YES : NO) forKey:@"MetalHUDForceEnabled"];
    if (!metal_layer) return;
    id obj = (__bridge id)metal_layer;
    if (![obj isKindOfClass:[CALayer class]]) return;
    if (@available(macOS 13.0, *)) {
        NSDictionary *props = @{
            @"mode": enabled ? @"default" : @"disabled",
            @"logging": @"default"
        };
        apply_hud_to_layer_tree((CALayer *)obj, props);
    }
}

#else
namespace ps2::hd_font {
void ee_clear(std::uint32_t, std::uint16_t, std::uint16_t, std::uint16_t, std::uint16_t) {}
void ee_blit(std::uint32_t, std::uint16_t, std::uint16_t, std::uint16_t, std::uint16_t,
             std::uint16_t, std::uint8_t, std::uint32_t, std::uint32_t) {}
}  // namespace ps2::hd_font

extern "C" void ps2_apply_metal_hud(void *, bool) {}
#endif
