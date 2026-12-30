#include "soundslice/audio_io.hpp"
#include "soundslice/dsp.hpp"
#include "soundslice/engine.hpp"
#include "soundslice/soundslice_engine.h"

#include <cassert>
#include <cmath>
#include <cstdio>
#include <iostream>
#include <string>
#include <vector>

namespace {

constexpr float kTwoPi = 6.28318530717958647692f;

bool writeSineWav(const std::string& path, float freqHz, float amp, int sampleRate, float durationSec) {
    soundslice::WavStreamWriter w;
    std::string err;
    if (!w.open(path, sampleRate, 2, 16, err)) return false;
    const int totalFrames = static_cast<int>(sampleRate * durationSec);
    std::vector<float> buf(static_cast<size_t>(totalFrames) * 2);
    for (int i = 0; i < totalFrames; ++i) {
        const float s = amp * std::sin(kTwoPi * freqHz * i / sampleRate);
        buf[i * 2] = s;
        buf[i * 2 + 1] = s;
    }
    return w.writeFrames(buf.data(), totalFrames) && w.close();
}

float rms(const std::vector<float>& interleaved) {
    if (interleaved.empty()) return 0.0f;
    double sum = 0.0;
    for (float s : interleaved) sum += static_cast<double>(s) * s;
    return static_cast<float>(std::sqrt(sum / interleaved.size()));
}

void testEditAndPersistentUndo120Steps() {
    ss_engine_t* eng = ss_engine_create(44100, 4);
    assert(eng != nullptr);
    assert(ss_project_new(eng, "proj_undo", "Undo Test", 44100) == SS_OK);

    // Push 120 edits (exceeds PRD requirement of >= 100 steps)
    for (int i = 0; i < 120; ++i) {
        const std::string clipId = "clip_" + std::to_string(i);
        assert(ss_edit_add_clip(eng, "track_1", clipId.c_str(), "src_1", i * 100, 0, 1000) == SS_OK);
    }
    assert(ss_edit_undo_depth(eng) == 120);

    // Save project JSON & reload in a brand-new engine instance (simulating app restart)
    const std::string path = "/tmp/soundslice_test_project.json";
    assert(ss_project_save(eng, path.c_str()) == SS_OK);
    ss_engine_destroy(eng);

    ss_engine_t* restarted = ss_engine_create(44100, 4);
    assert(ss_project_open(restarted, path.c_str()) == SS_OK);
    assert(ss_edit_undo_depth(restarted) == 120);

    for (int i = 0; i < 105; ++i) {
        assert(ss_edit_undo(restarted) == SS_OK);
    }
    assert(ss_edit_undo_depth(restarted) == 15);
    assert(ss_edit_redo_depth(restarted) == 105);

    for (int i = 0; i < 5; ++i) {
        assert(ss_edit_redo(restarted) == SS_OK);
    }
    assert(ss_edit_undo_depth(restarted) == 20);
    assert(ss_edit_redo_depth(restarted) == 100);

    ss_engine_destroy(restarted);
    std::remove(path.c_str());
    std::cout << "[PASS] testEditAndPersistentUndo120Steps\n";
}

void testClipSplitTrimMoveFade() {
    ss_engine_t* eng = ss_engine_create(44100, 4);
    assert(ss_project_new(eng, "proj_ops", "Ops Test", 44100) == SS_OK);
    assert(ss_edit_add_clip(eng, "track_1", "c1", "src_1", 1000, 0, 5000) == SS_OK);
    assert(ss_edit_split_clip(eng, "c1", 3000, "c2") == SS_OK);
    assert(ss_edit_trim_clip(eng, "c1", 500, 1500, 1200) == SS_OK);
    assert(ss_edit_move_clip(eng, "c2", "track_2", 4000) == SS_OK);
    assert(ss_edit_set_clip_fades(eng, "c2", 250, 500, SS_FADE_LINEAR, SS_FADE_EQUAL_POWER) == SS_OK);
    assert(ss_edit_remove_clip(eng, "c1") == SS_OK);
    assert(ss_edit_undo_depth(eng) == 6);
    assert(ss_edit_undo(eng) == SS_OK); // restores c1
    assert(ss_edit_undo_depth(eng) == 5);
    ss_engine_destroy(eng);
    std::cout << "[PASS] testClipSplitTrimMoveFade\n";
}

void testDspMathAndRegression() {
    using namespace soundslice::dsp;
    // Fade curves
    assert(std::fabs(fadeGain(0.0f, soundslice::FadeCurve::Linear) - 0.0f) < 1e-5f);
    assert(std::fabs(fadeGain(0.5f, soundslice::FadeCurve::Linear) - 0.5f) < 1e-5f);
    assert(std::fabs(fadeGain(0.5f, soundslice::FadeCurve::EqualPower) - std::sin(0.25f * 3.14159265f)) < 1e-5f);
    // Equal-power midpoint sum of squares == 1.0
    const float a = fadeGain(0.5f, soundslice::FadeCurve::EqualPower);
    assert(std::fabs((a * a) + (a * a) - 1.0f) < 1e-4f);

    // Normalize math
    const float buf[4] = {-0.25f, 0.5f, 0.1f, -0.3f};
    const float gainDb = computeNormalizeGainDb(buf, 4, 0.0f);
    assert(std::fabs(gainDb - 6.0206f) < 0.05f);

    // Full chain (EQ + Compressor + Reverb + Echo) produces finite, non-silent audio
    soundslice::Track t;
    t.findEffect(soundslice::EffectType::Gain)->enabled = true;
    t.findEffect(soundslice::EffectType::Gain)->params = {3.0f};
    t.findEffect(soundslice::EffectType::Eq5)->enabled = true;
    t.findEffect(soundslice::EffectType::Eq5)->params = {2.0f, 0.0f, 1.0f, -1.0f, 3.0f};
    t.findEffect(soundslice::EffectType::Compressor)->enabled = true;
    t.findEffect(soundslice::EffectType::Reverb)->enabled = true;
    t.findEffect(soundslice::EffectType::Echo)->enabled = true;

    TrackDspChain chain;
    chain.prepare(44100.0f);
    chain.applyTrackConfig(t);

    std::vector<float> l(4096), r(4096);
    for (size_t i = 0; i < l.size(); ++i) {
        l[i] = r[i] = 0.4f * std::sin(kTwoPi * 440.0f * i / 44100.0f);
    }
    chain.process(l.data(), r.data(), static_cast<int>(l.size()));
    for (size_t i = 0; i < l.size(); ++i) {
        assert(std::isfinite(l[i]) && std::isfinite(r[i]));
    }
    assert(rms(l) > 0.05f);

    // Independent speed & pitch length test
    std::vector<float> inL(44100), inR(44100), outL, outR;
    for (size_t i = 0; i < inL.size(); ++i) {
        inL[i] = inR[i] = 0.5f * std::sin(kTwoPi * 440.0f * i / 44100.0f);
    }
    // 2x speed, +7 semitones -> output duration should be ~0.5 seconds (~22050 frames)
    applySpeedAndPitch(inL, inR, 2.0f, 7.0f, 44100.0f, outL, outR);
    assert(outL.size() > 20000 && outL.size() < 24500);
    assert(rms(outL) > 0.1f);

    std::cout << "[PASS] testDspMathAndRegression\n";
}

void testImportPeakCacheAndOfflineExport() {
    const std::string srcA = "/tmp/ss_src_a.wav";
    const std::string srcB = "/tmp/ss_src_b.wav";
    const std::string peakA = "/tmp/ss_src_a.peaks";
    const std::string peakB = "/tmp/ss_src_b.peaks";
    const std::string outMix = "/tmp/ss_mix_out.wav";

    assert(writeSineWav(srcA, 440.0f, 0.35f, 44100, 1.5f));
    assert(writeSineWav(srcB, 660.0f, 0.25f, 44100, 1.0f));

    ss_engine_t* eng = ss_engine_create(44100, 4);
    assert(ss_project_new(eng, "proj_exp", "Export Test", 44100) == SS_OK);

    int64_t durA = 0, durB = 0;
    int32_t chA = 0, chB = 0;
    assert(ss_source_import_wav(eng, "srcA", srcA.c_str(), peakA.c_str(), 50, &durA, &chA) == SS_OK);
    assert(ss_source_import_wav(eng, "srcB", srcB.c_str(), peakB.c_str(), 50, &durB, &chB) == SS_OK);
    assert(durA >= 1490 && durA <= 1510);
    assert(chA == 2 && chB == 2);

    // Read peak cache back
    int32_t bins = 0;
    assert(ss_source_read_peaks(peakA.c_str(), nullptr, 0, &bins) == SS_OK);
    assert(bins >= 70 && bins <= 80);
    std::vector<float> minMax(static_cast<size_t>(bins) * 2);
    int32_t written = 0;
    assert(ss_source_read_peaks(peakA.c_str(), minMax.data(), bins, &written) == SS_OK);
    assert(written == bins);
    assert(minMax[1] > 0.3f); // max peak near +0.35

    assert(ss_edit_add_clip(eng, "track_1", "cA", "srcA", 0, 0, durA) == SS_OK);
    assert(ss_edit_add_clip(eng, "track_2", "cB", "srcB", 500, 0, durB) == SS_OK);
    assert(ss_edit_set_clip_fades(eng, "cA", 100, 200, SS_FADE_LINEAR, SS_FADE_EQUAL_POWER) == SS_OK);
    assert(ss_mix_set_track_gain(eng, "track_1", -3.0f) == SS_OK);
    assert(ss_mix_set_track_pan(eng, "track_2", 0.3f) == SS_OK);

    ss_export_options_t opts{};
    opts.format = SS_FORMAT_WAV;
    opts.sample_rate = 44100;
    opts.bit_depth = 16;
    opts.channels = 2;

    const int64_t est = ss_export_estimate_bytes(eng, &opts);
    assert(est > 200000);

    float lastProg = 0.0f;
    auto cb = [](float prog, int32_t status, void* ud) {
        assert(status == SS_OK);
        *static_cast<float*>(ud) = prog;
    };
    assert(ss_export_start(eng, outMix.c_str(), &opts, cb, &lastProg) == SS_OK);
    assert(lastProg >= 0.99f);

    // Verify rendered mixdown is non-silent and matches expected duration
    soundslice::WavStreamReader r;
    std::string err;
    assert(r.open(outMix, err));
    assert(r.info().totalFrames > 65000);
    std::vector<float> rendered(static_cast<size_t>(r.info().totalFrames) * 2);
    assert(r.readFrames(0, rendered.data(), r.info().totalFrames) == r.info().totalFrames);
    assert(rms(rendered) > 0.1f);
    r.close();

    ss_engine_destroy(eng);
    std::remove(srcA.c_str());
    std::remove(srcB.c_str());
    std::remove(peakA.c_str());
    std::remove(peakB.c_str());
    std::remove(outMix.c_str());
    std::cout << "[PASS] testImportPeakCacheAndOfflineExport\n";
}

void testRealtimeCallbackAndMeters() {
    ss_engine_t* eng = ss_engine_create(48000, 4);
    assert(ss_playback_set_loop(eng, 1, 0, 50) == SS_OK);
    assert(ss_playback_play(eng) == SS_OK);

    std::vector<float> input(512 * 2, 0.25f);
    std::vector<float> output(512 * 2, 0.0f);
    assert(ss_audio_process_block(eng, input.data(), output.data(), 512, 2) == SS_OK);

    ss_meter_frame_t meters{};
    assert(ss_playback_get_meters(eng, &meters) == SS_OK);
    assert(meters.is_playing == 1);
    assert(std::fabs(meters.input_level - 0.25f) < 1e-4f);
    assert(meters.playhead_ms >= 10);

    assert(ss_playback_pause(eng) == SS_OK);
    assert(ss_audio_process_block(eng, nullptr, output.data(), 512, 2) == SS_OK);
    assert(ss_playback_get_meters(eng, &meters) == SS_OK);
    assert(meters.is_playing == 0);

    ss_engine_destroy(eng);
    std::cout << "[PASS] testRealtimeCallbackAndMeters\n";
}

} // namespace

int main() {
    testEditAndPersistentUndo120Steps();
    testClipSplitTrimMoveFade();
    testDspMathAndRegression();
    testImportPeakCacheAndOfflineExport();
    testRealtimeCallbackAndMeters();
    std::cout << "ALL SOUNDSLICE C++ ENGINE TESTS PASSED.\n";
    return 0;
}
