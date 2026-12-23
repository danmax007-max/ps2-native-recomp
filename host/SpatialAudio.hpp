#pragma once

#include <cstddef>
#include <cstdint>

namespace ps2::spatial_audio {

using StereoRenderFn = void (*)(std::int16_t *stereo_out, std::size_t frames);

struct StartInfo {
    int channels = 0;
    const char *layout_name = "";
};

// Opens a 48 kHz float32 non-interleaved CoreAudio DefaultOutput stream (7.1 MPEG_7_1_C with 5.1 MPEG_5_1_D fallback)
// running a Dolby Pro Logic II matrix decoder + velvet-noise Haas room diffuser + LR4 85 Hz LFE crossover.
bool start(StereoRenderFn render_fn, StartInfo *out_info = nullptr);
void stop();
bool is_running();
int active_channels();

}  // namespace ps2::spatial_audio
