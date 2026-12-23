#pragma once

#include "../gs.hpp"

#include <webgpu/webgpu.h>
#include <cstdint>

namespace ps2::gs::hd_font {

enum class OpKind : std::uint8_t { Clear = 0, Blit = 1 };

struct FontOp {
    std::uint8_t kind;
    std::uint8_t size_idx;
    std::uint16_t sjis;
    std::uint16_t tx;
    std::uint16_t ty;
    std::uint16_t tw;
    std::uint16_t th;
    std::uint32_t buf_ptr;
    std::uint32_t fg_rgba;
    std::uint32_t edge_rgba;
};

#ifdef __APPLE__
// EE thread hooks (called by Suikoden III recompiled units)
void ee_clear(std::uint32_t buf_ptr, std::uint16_t tx, std::uint16_t ty, std::uint16_t tw, std::uint16_t th);
void ee_blit(std::uint32_t buf_ptr, std::uint16_t tx, std::uint16_t ty, std::uint16_t tw, std::uint16_t th,
             std::uint16_t sjis, std::uint8_t size_idx, std::uint32_t fg_rgba, std::uint32_t edge_rgba);

// Render thread queue/upload/draw hooks
void apply_op(const void *data, std::uint32_t bytes);
void reset();
void on_image_begin(std::uint32_t dbp, std::uint32_t dbw, std::uint32_t dpsm);
bool on_draw(std::uint32_t fbp, std::uint32_t prim, std::uint32_t flags, const Vertex *v, int count,
             const std::uint32_t *setup, int ofx, int ofy);
void on_present(std::uint32_t fbp, std::uint32_t dbx, std::uint32_t dby, std::uint32_t width, std::uint32_t height,
                float vw, float vh);
void on_present_again(float vw, float vh);
bool active_frame();
std::uint32_t font_tbp();
void notify_toggle();

// WebGPU setup & render inside encode_present()
bool init_gpu(WGPUDevice device, WGPUQueue queue, WGPUTextureFormat surface_format);
void destroy_gpu();
void render_pass(WGPURenderPassEncoder rp);
#else
inline void ee_clear(std::uint32_t, std::uint16_t, std::uint16_t, std::uint16_t, std::uint16_t) {}
inline void ee_blit(std::uint32_t, std::uint16_t, std::uint16_t, std::uint16_t, std::uint16_t,
                    std::uint16_t, std::uint8_t, std::uint32_t, std::uint32_t) {}
inline void apply_op(const void *, std::uint32_t) {}
inline void reset() {}
inline void on_image_begin(std::uint32_t, std::uint32_t, std::uint32_t) {}
inline bool on_draw(std::uint32_t, std::uint32_t, std::uint32_t, const Vertex *, int,
                    const std::uint32_t *, int, int) { return false; }
inline void on_present(std::uint32_t, std::uint32_t, std::uint32_t, std::uint32_t, std::uint32_t, float, float) {}
inline void on_present_again(float, float) {}
inline bool active_frame() { return false; }
inline std::uint32_t font_tbp() { return ~0u; }
inline void notify_toggle() {}
inline bool init_gpu(WGPUDevice, WGPUQueue, WGPUTextureFormat) { return true; }
inline void destroy_gpu() {}
inline void render_pass(WGPURenderPassEncoder) {}
#endif

}  // namespace ps2::gs::hd_font
