#include "SpatialAudio.hpp"

#ifdef __APPLE__
#import <AudioToolbox/AudioToolbox.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstring>

namespace {

constexpr double kSampleRate = 48000.0;
constexpr std::size_t kChunkFrames = 2048;
constexpr std::size_t kRingSize = 2048;  // power of 2
constexpr std::size_t kRingMask = kRingSize - 1;

struct BiquadState {
    float b0 = 0.0f, b1 = 0.0f, b2 = 0.0f;
    float a1 = 0.0f, a2 = 0.0f;
    float z1 = 0.0f, z2 = 0.0f;

    void configure_butterworth_lp(float fc_hz, float sample_rate) {
        const float w0 = 2.0f * 3.14159265358979323846f * (fc_hz / sample_rate);
        const float cos_w0 = std::cos(w0);
        const float sin_w0 = std::sin(w0);
        constexpr float q = 0.7071067811865475f;  // 1/sqrt(2)
        const float alpha = sin_w0 / (2.0f * q);
        const float inv_a0 = 1.0f / (1.0f + alpha);
        b0 = ((1.0f - cos_w0) * 0.5f) * inv_a0;
        b1 = (1.0f - cos_w0) * inv_a0;
        b2 = ((1.0f - cos_w0) * 0.5f) * inv_a0;
        a1 = (-2.0f * cos_w0) * inv_a0;
        a2 = (1.0f - alpha) * inv_a0;
        z1 = z2 = 0.0f;
    }

    float process(float x) {
        const float y = b0 * x + z1;
        z1 = b1 * x - a1 * y + z2;
        z2 = b2 * x - a2 * y;
        return y;
    }
};

struct SpatialDspState {
    std::array<float, kRingSize> ring_l{};
    std::array<float, kRingSize> ring_r{};
    std::size_t ring_pos = 0;

    float lpf_sl = 0.0f;
    float lpf_sr = 0.0f;
    float air_alpha = 0.0f;

    float corr_env = 0.5f;
    float corr_alpha = 0.0f;

    BiquadState lr4_stage1{};
    BiquadState lr4_stage2{};

    std::array<std::int16_t, kChunkFrames * 2> scratch_s16{};

    void reset() {
        ring_l.fill(0.0f);
        ring_r.fill(0.0f);
        ring_pos = 0;
        lpf_sl = 0.0f;
        lpf_sr = 0.0f;
        corr_env = 0.5f;
        // 7.5 kHz 1-pole air roll-off
        air_alpha = 1.0f - std::exp(-2.0f * 3.14159265358979323846f * (7500.0f / static_cast<float>(kSampleRate)));
        // ~15 ms center correlation smoothing envelope
        corr_alpha = 1.0f - std::exp(-1.0f / (0.015f * static_cast<float>(kSampleRate)));
        // 4th-order Linkwitz-Riley (two cascaded 2nd-order Butterworth LP at 85 Hz)
        lr4_stage1.configure_butterworth_lp(85.0f, static_cast<float>(kSampleRate));
        lr4_stage2.configure_butterworth_lp(85.0f, static_cast<float>(kSampleRate));
    }
};

inline float soft_clip(float x, float ceiling = 0.98f) {
    return ceiling * std::tanh(x / ceiling);
}

inline float tap_velvet(const std::array<float, kRingSize> &ring, std::size_t write_pos,
                        const std::size_t (&delays)[8], const float (&signs)[8]) {
    constexpr float kNorm = 0.35355339059f;  // 1 / sqrt(8)
    float sum = 0.0f;
    for (int k = 0; k < 8; ++k) {
        sum += signs[k] * ring[(write_pos - delays[k]) & kRingMask];
    }
    return sum * kNorm;
}

AudioComponentInstance g_unit = nullptr;
std::atomic<bool> g_running{false};
std::atomic<int> g_channels{0};
ps2::spatial_audio::StereoRenderFn g_render_fn = nullptr;
SpatialDspState g_dsp;

OSStatus render_callback(void *inRefCon,
                         AudioUnitRenderActionFlags *ioActionFlags,
                         const AudioTimeStamp *inTimeStamp,
                         UInt32 inBusNumber,
                         UInt32 inNumberFrames,
                         AudioBufferList *ioData) {
    (void)inRefCon;
    (void)ioActionFlags;
    (void)inTimeStamp;
    (void)inBusNumber;

    const int channels = g_channels.load(std::memory_order_relaxed);
    const auto render_fn = g_render_fn;
    if (!ioData || !render_fn || static_cast<int>(ioData->mNumberBuffers) < channels) {
        if (ioData) {
            for (UInt32 c = 0; c < ioData->mNumberBuffers; ++c) {
                if (ioData->mBuffers[c].mData && ioData->mBuffers[c].mDataByteSize > 0) {
                    std::memset(ioData->mBuffers[c].mData, 0, ioData->mBuffers[c].mDataByteSize);
                }
            }
        }
        return noErr;
    }

    // Sparse alternating-polarity velvet-noise taps: 14 ms (~672 samples) for sides, 22 ms (~1056 samples) for rears
    static constexpr std::size_t kSideDelays[8] = {528, 571, 619, 672, 709, 751, 797, 839};
    static constexpr float kSideSigns[8] = {1.0f, -1.0f, 1.0f, -1.0f, -1.0f, 1.0f, -1.0f, 1.0f};
    static constexpr std::size_t kBackDelays[8] = {907, 953, 1009, 1056, 1103, 1151, 1193, 1249};
    static constexpr float kBackSigns[8] = {1.0f, -1.0f, -1.0f, 1.0f, 1.0f, -1.0f, 1.0f, -1.0f};

    std::size_t offset = 0;
    while (offset < inNumberFrames) {
        const std::size_t todo = std::min<std::size_t>(inNumberFrames - offset, kChunkFrames);
        render_fn(g_dsp.scratch_s16.data(), todo);

        if (channels == 8) {
            // kAudioChannelLayoutTag_MPEG_7_1_C: 0=FL, 1=FR, 2=FC, 3=LFE, 4=SL, 5=SR, 6=BL, 7=BR
            float *out_fl = static_cast<float *>(ioData->mBuffers[0].mData) + offset;
            float *out_fr = static_cast<float *>(ioData->mBuffers[1].mData) + offset;
            float *out_fc = static_cast<float *>(ioData->mBuffers[2].mData) + offset;
            float *out_lfe = static_cast<float *>(ioData->mBuffers[3].mData) + offset;
            float *out_sl = static_cast<float *>(ioData->mBuffers[4].mData) + offset;
            float *out_sr = static_cast<float *>(ioData->mBuffers[5].mData) + offset;
            float *out_bl = static_cast<float *>(ioData->mBuffers[6].mData) + offset;
            float *out_br = static_cast<float *>(ioData->mBuffers[7].mData) + offset;

            for (std::size_t i = 0; i < todo; ++i) {
                const float L = static_cast<float>(g_dsp.scratch_s16[i * 2 + 0]) * (1.0f / 32768.0f);
                const float R = static_cast<float>(g_dsp.scratch_s16[i * 2 + 1]) * (1.0f / 32768.0f);

                // Center correlation & Dolby Pro Logic II Center Focus (-3 dB)
                const float denom = L * L + R * R + 1e-6f;
                const float corr = std::clamp((2.0f * L * R) / denom, 0.0f, 1.0f);
                g_dsp.corr_env += g_dsp.corr_alpha * (corr - g_dsp.corr_env);
                const float mono = 0.5f * (L + R);
                const float fc = mono * 0.70710678f * (0.45f + 0.55f * g_dsp.corr_env);
                const float fl = L - 0.22f * fc;
                const float fr = R - 0.22f * fc;

                // Asymmetric out-of-phase extraction + 7.5 kHz air roll-off + Haas velvet-noise diffuser
                const float diff_l = 0.68f * (L - 0.85f * R);
                const float diff_r = 0.68f * (R - 0.85f * L);
                g_dsp.lpf_sl += g_dsp.air_alpha * (diff_l - g_dsp.lpf_sl);
                g_dsp.lpf_sr += g_dsp.air_alpha * (diff_r - g_dsp.lpf_sr);

                const std::size_t wp = g_dsp.ring_pos;
                g_dsp.ring_l[wp & kRingMask] = g_dsp.lpf_sl;
                g_dsp.ring_r[wp & kRingMask] = g_dsp.lpf_sr;

                const float side_l = tap_velvet(g_dsp.ring_l, wp, kSideDelays, kSideSigns);
                const float side_r = tap_velvet(g_dsp.ring_r, wp, kSideDelays, kSideSigns);
                const float rear_l_raw = tap_velvet(g_dsp.ring_l, wp, kBackDelays, kBackSigns);
                const float rear_r_raw = tap_velvet(g_dsp.ring_r, wp, kBackDelays, kBackSigns);
                const float back_l = 0.85f * rear_l_raw + 0.15f * rear_r_raw;
                const float back_r = 0.85f * rear_r_raw + 0.15f * rear_l_raw;
                g_dsp.ring_pos = (wp + 1) & kRingMask;

                // 4th-order Linkwitz-Riley 85 Hz LFE sub-bass crossover (+2 dB headroom-protected)
                const float lp1 = g_dsp.lr4_stage1.process(mono);
                const float lp2 = g_dsp.lr4_stage2.process(lp1);
                const float lfe = soft_clip(lp2 * 1.2589254f, 0.95f);

                out_fl[i] = soft_clip(fl);
                out_fr[i] = soft_clip(fr);
                out_fc[i] = soft_clip(fc);
                out_lfe[i] = lfe;
                out_sl[i] = soft_clip(side_l);
                out_sr[i] = soft_clip(side_r);
                out_bl[i] = soft_clip(back_l);
                out_br[i] = soft_clip(back_r);
            }
        } else if (channels == 6) {
            // kAudioChannelLayoutTag_MPEG_5_1_D: 0=FC, 1=FL, 2=FR, 3=SL, 4=SR, 5=LFE
            float *out_fc = static_cast<float *>(ioData->mBuffers[0].mData) + offset;
            float *out_fl = static_cast<float *>(ioData->mBuffers[1].mData) + offset;
            float *out_fr = static_cast<float *>(ioData->mBuffers[2].mData) + offset;
            float *out_sl = static_cast<float *>(ioData->mBuffers[3].mData) + offset;
            float *out_sr = static_cast<float *>(ioData->mBuffers[4].mData) + offset;
            float *out_lfe = static_cast<float *>(ioData->mBuffers[5].mData) + offset;

            for (std::size_t i = 0; i < todo; ++i) {
                const float L = static_cast<float>(g_dsp.scratch_s16[i * 2 + 0]) * (1.0f / 32768.0f);
                const float R = static_cast<float>(g_dsp.scratch_s16[i * 2 + 1]) * (1.0f / 32768.0f);

                const float denom = L * L + R * R + 1e-6f;
                const float corr = std::clamp((2.0f * L * R) / denom, 0.0f, 1.0f);
                g_dsp.corr_env += g_dsp.corr_alpha * (corr - g_dsp.corr_env);
                const float mono = 0.5f * (L + R);
                const float fc = mono * 0.70710678f * (0.45f + 0.55f * g_dsp.corr_env);
                const float fl = L - 0.22f * fc;
                const float fr = R - 0.22f * fc;

                const float diff_l = 0.68f * (L - 0.85f * R);
                const float diff_r = 0.68f * (R - 0.85f * L);
                g_dsp.lpf_sl += g_dsp.air_alpha * (diff_l - g_dsp.lpf_sl);
                g_dsp.lpf_sr += g_dsp.air_alpha * (diff_r - g_dsp.lpf_sr);

                const std::size_t wp = g_dsp.ring_pos;
                g_dsp.ring_l[wp & kRingMask] = g_dsp.lpf_sl;
                g_dsp.ring_r[wp & kRingMask] = g_dsp.lpf_sr;

                const float sl = 0.65f * tap_velvet(g_dsp.ring_l, wp, kSideDelays, kSideSigns) +
                                 0.45f * tap_velvet(g_dsp.ring_l, wp, kBackDelays, kBackSigns);
                const float sr = 0.65f * tap_velvet(g_dsp.ring_r, wp, kSideDelays, kSideSigns) +
                                 0.45f * tap_velvet(g_dsp.ring_r, wp, kBackDelays, kBackSigns);
                g_dsp.ring_pos = (wp + 1) & kRingMask;

                const float lp1 = g_dsp.lr4_stage1.process(mono);
                const float lp2 = g_dsp.lr4_stage2.process(lp1);
                const float lfe = soft_clip(lp2 * 1.2589254f, 0.95f);

                out_fc[i] = soft_clip(fc);
                out_fl[i] = soft_clip(fl);
                out_fr[i] = soft_clip(fr);
                out_sl[i] = soft_clip(sl);
                out_sr[i] = soft_clip(sr);
                out_lfe[i] = lfe;
            }
        }
        offset += todo;
    }

    return noErr;
}

bool try_open_unit(int channels, AudioChannelLayoutTag layout_tag) {
    AudioComponentDescription desc{};
    desc.componentType = kAudioUnitType_Output;
    desc.componentSubType = kAudioUnitSubType_DefaultOutput;
    desc.componentManufacturer = kAudioUnitManufacturer_Apple;

    AudioComponent comp = AudioComponentFindNext(nullptr, &desc);
    if (!comp) return false;

    AudioComponentInstance unit = nullptr;
    if (AudioComponentInstanceNew(comp, &unit) != noErr || !unit) return false;

    AudioStreamBasicDescription asbd{};
    asbd.mSampleRate = kSampleRate;
    asbd.mFormatID = kAudioFormatLinearPCM;
    asbd.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved;
    asbd.mBytesPerPacket = sizeof(float);
    asbd.mFramesPerPacket = 1;
    asbd.mBytesPerFrame = sizeof(float);
    asbd.mChannelsPerFrame = static_cast<UInt32>(channels);
    asbd.mBitsPerChannel = 32;

    if (AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &asbd, sizeof(asbd)) != noErr) {
        AudioComponentInstanceDispose(unit);
        return false;
    }

    AudioChannelLayout layout{};
    layout.mChannelLayoutTag = layout_tag;
    if (AudioUnitSetProperty(unit, kAudioUnitProperty_AudioChannelLayout, kAudioUnitScope_Input, 0, &layout, sizeof(layout)) != noErr) {
        AudioComponentInstanceDispose(unit);
        return false;
    }

    AURenderCallbackStruct cb{};
    cb.inputProc = render_callback;
    cb.inputProcRefCon = nullptr;
    if (AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, sizeof(cb)) != noErr) {
        AudioComponentInstanceDispose(unit);
        return false;
    }

    g_channels.store(channels, std::memory_order_relaxed);
    g_dsp.reset();

    if (AudioUnitInitialize(unit) != noErr) {
        AudioComponentInstanceDispose(unit);
        return false;
    }
    if (AudioOutputUnitStart(unit) != noErr) {
        AudioUnitUninitialize(unit);
        AudioComponentInstanceDispose(unit);
        return false;
    }

    g_unit = unit;
    return true;
}

}  // namespace

namespace ps2::spatial_audio {

bool start(StereoRenderFn render_fn, StartInfo *out_info) {
    stop();
    if (!render_fn) return false;
    g_render_fn = render_fn;

    if (try_open_unit(8, kAudioChannelLayoutTag_MPEG_7_1_C)) {
        g_running.store(true, std::memory_order_release);
        if (out_info) {
            out_info->channels = 8;
            out_info->layout_name = "7.1 (kAudioChannelLayoutTag_MPEG_7_1_C)";
        }
        return true;
    }
    if (try_open_unit(6, kAudioChannelLayoutTag_MPEG_5_1_D)) {
        g_running.store(true, std::memory_order_release);
        if (out_info) {
            out_info->channels = 6;
            out_info->layout_name = "5.1 (kAudioChannelLayoutTag_MPEG_5_1_D)";
        }
        return true;
    }

    g_render_fn = nullptr;
    g_channels.store(0, std::memory_order_relaxed);
    return false;
}

void stop() {
    g_running.store(false, std::memory_order_release);
    if (g_unit) {
        AudioOutputUnitStop(g_unit);
        AudioUnitUninitialize(g_unit);
        AudioComponentInstanceDispose(g_unit);
        g_unit = nullptr;
    }
    g_channels.store(0, std::memory_order_relaxed);
    g_render_fn = nullptr;
}

bool is_running() {
    return g_running.load(std::memory_order_acquire);
}

int active_channels() {
    return g_channels.load(std::memory_order_relaxed);
}

}  // namespace ps2::spatial_audio
#endif
