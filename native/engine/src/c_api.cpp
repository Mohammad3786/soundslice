#include "soundslice/soundslice_engine.h"
#include "soundslice/audio_io.hpp"
#include "soundslice/engine.hpp"

#include <cstring>
#include <string>
#include <vector>

struct ss_engine {
    soundslice::Engine impl;
    ss_engine(int32_t sr, int32_t maxTracks) : impl(sr, maxTracks) {}
};

namespace {
inline std::string safeStr(const char* s) { return s ? std::string(s) : std::string(); }
}

extern "C" {

SS_API ss_engine_t* ss_engine_create(int32_t sample_rate, int32_t max_tracks) {
    return new ss_engine(sample_rate, max_tracks);
}

SS_API void ss_engine_destroy(ss_engine_t* engine) {
    delete engine;
}

SS_API const char* ss_engine_last_error(const ss_engine_t* engine) {
    return engine ? engine->impl.lastError().c_str() : "Null engine pointer";
}

SS_API const char* ss_engine_version(void) {
    return "0.1.0-v1-scaffold";
}

SS_API int32_t ss_engine_has_juce(void) {
#ifdef SOUNDSLICE_HAS_JUCE
    return 1;
#else
    return 0;
#endif
}

SS_API int32_t ss_engine_has_lame(void) {
#ifdef SOUNDSLICE_HAS_LAME
    return 1;
#else
    return 0;
#endif
}

SS_API int32_t ss_project_open(ss_engine_t* engine, const char* project_json_path) {
    if (!engine || !project_json_path) return SS_ERR_INVALID_ARG;
    return engine->impl.openProject(project_json_path);
}

SS_API int32_t ss_project_new(ss_engine_t* engine, const char* id, const char* name, int32_t sample_rate) {
    if (!engine) return SS_ERR_INVALID_ARG;
    return engine->impl.newProject(safeStr(id), safeStr(name), sample_rate);
}

SS_API int32_t ss_project_save(ss_engine_t* engine, const char* project_json_path) {
    if (!engine || !project_json_path) return SS_ERR_INVALID_ARG;
    return engine->impl.saveProject(project_json_path);
}

SS_API int32_t ss_project_close(ss_engine_t* engine) {
    if (!engine) return SS_ERR_INVALID_ARG;
    return engine->impl.closeProject();
}

SS_API int32_t ss_project_serialize_json(const ss_engine_t* engine, char* out_buf, int32_t out_cap) {
    if (!engine) return SS_ERR_INVALID_ARG;
    const std::string json = engine->impl.serializeCurrentProject();
    const int32_t needed = static_cast<int32_t>(json.size() + 1);
    if (out_buf && out_cap >= needed) {
        std::memcpy(out_buf, json.c_str(), static_cast<size_t>(needed));
    }
    return needed;
}

SS_API int32_t ss_source_import_wav(ss_engine_t* engine,
                                    const char* source_id,
                                    const char* file_path,
                                    const char* peak_cache_path,
                                    int32_t bins_per_second,
                                    int64_t* out_duration_ms,
                                    int32_t* out_channels) {
    if (!engine) return SS_ERR_INVALID_ARG;
    return engine->impl.importWavSource(safeStr(source_id),
                                        safeStr(file_path),
                                        safeStr(peak_cache_path),
                                        bins_per_second,
                                        out_duration_ms,
                                        out_channels);
}

SS_API int32_t ss_source_read_peaks(const char* peak_cache_path,
                                    float* out_min_max_pairs,
                                    int32_t max_bins,
                                    int32_t* out_bins_written) {
    if (!peak_cache_path) return SS_ERR_INVALID_ARG;
    soundslice::PeakCacheHeader header{};
    std::vector<float> pairs;
    std::string err;
    if (!soundslice::loadPeakCache(peak_cache_path, header, pairs, err)) {
        return SS_ERR_IO;
    }
    const int32_t available = header.numBins;
    if (out_min_max_pairs && max_bins > 0) {
        const int32_t count = available < max_bins ? available : max_bins;
        std::memcpy(out_min_max_pairs, pairs.data(), static_cast<size_t>(count) * 2 * sizeof(float));
        if (out_bins_written) *out_bins_written = count;
    } else if (out_bins_written) {
        *out_bins_written = available;
    }
    return SS_OK;
}

SS_API int32_t ss_edit_add_clip(ss_engine_t* engine,
                                const char* track_id,
                                const char* clip_id,
                                const char* source_id,
                                int64_t timeline_start_ms,
                                int64_t source_in_ms,
                                int64_t source_out_ms) {
    if (!engine) return SS_ERR_INVALID_ARG;
    return engine->impl.addClip(safeStr(track_id), safeStr(clip_id), safeStr(source_id),
                                timeline_start_ms, source_in_ms, source_out_ms);
}

SS_API int32_t ss_edit_split_clip(ss_engine_t* engine,
                                  const char* clip_id,
                                  int64_t split_at_timeline_ms,
                                  const char* new_right_clip_id) {
    if (!engine) return SS_ERR_INVALID_ARG;
    return engine->impl.splitClip(safeStr(clip_id), split_at_timeline_ms, safeStr(new_right_clip_id));
}

SS_API int32_t ss_edit_trim_clip(ss_engine_t* engine,
                                 const char* clip_id,
                                 int64_t new_source_in_ms,
                                 int64_t new_source_out_ms,
                                 int64_t new_timeline_start_ms) {
    if (!engine) return SS_ERR_INVALID_ARG;
    return engine->impl.trimClip(safeStr(clip_id), new_source_in_ms, new_source_out_ms, new_timeline_start_ms);
}

SS_API int32_t ss_edit_move_clip(ss_engine_t* engine,
                                 const char* clip_id,
                                 const char* target_track_id,
                                 int64_t new_timeline_start_ms) {
    if (!engine) return SS_ERR_INVALID_ARG;
    return engine->impl.moveClip(safeStr(clip_id), safeStr(target_track_id), new_timeline_start_ms);
}

SS_API int32_t ss_edit_remove_clip(ss_engine_t* engine, const char* clip_id) {
    if (!engine) return SS_ERR_INVALID_ARG;
    return engine->impl.removeClip(safeStr(clip_id));
}

SS_API int32_t ss_edit_set_clip_fades(ss_engine_t* engine,
                                      const char* clip_id,
                                      int64_t fade_in_ms,
                                      int64_t fade_out_ms,
                                      int32_t fade_in_curve,
                                      int32_t fade_out_curve) {
    if (!engine) return SS_ERR_INVALID_ARG;
    return engine->impl.setClipFades(
        safeStr(clip_id),
        fade_in_ms,
        fade_out_ms,
        fade_in_curve == SS_FADE_EQUAL_POWER ? soundslice::FadeCurve::EqualPower : soundslice::FadeCurve::Linear,
        fade_out_curve == SS_FADE_EQUAL_POWER ? soundslice::FadeCurve::EqualPower : soundslice::FadeCurve::Linear);
}

SS_API int32_t ss_edit_undo(ss_engine_t* engine) {
    return engine ? engine->impl.undo() : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_edit_redo(ss_engine_t* engine) {
    return engine ? engine->impl.redo() : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_edit_undo_depth(const ss_engine_t* engine) {
    return engine ? engine->impl.undoDepth() : 0;
}

SS_API int32_t ss_edit_redo_depth(const ss_engine_t* engine) {
    return engine ? engine->impl.redoDepth() : 0;
}

SS_API int32_t ss_playback_play(ss_engine_t* engine) {
    return engine ? engine->impl.play() : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_playback_pause(ss_engine_t* engine) {
    return engine ? engine->impl.pause() : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_playback_seek(ss_engine_t* engine, int64_t position_ms) {
    return engine ? engine->impl.seek(position_ms) : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_playback_set_loop(ss_engine_t* engine, int32_t enabled, int64_t start_ms, int64_t end_ms) {
    return engine ? engine->impl.setLoop(enabled != 0, start_ms, end_ms) : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_playback_get_meters(const ss_engine_t* engine, ss_meter_frame_t* out_meters) {
    if (!engine || !out_meters) return SS_ERR_INVALID_ARG;
    engine->impl.getMeters(*out_meters);
    return SS_OK;
}

SS_API int32_t ss_mix_set_track_gain(ss_engine_t* engine, const char* track_id, float gain_db) {
    return engine ? engine->impl.setTrackGain(safeStr(track_id), gain_db) : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_mix_set_track_pan(ss_engine_t* engine, const char* track_id, float pan) {
    return engine ? engine->impl.setTrackPan(safeStr(track_id), pan) : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_mix_set_track_mute(ss_engine_t* engine, const char* track_id, int32_t muted) {
    return engine ? engine->impl.setTrackMute(safeStr(track_id), muted != 0) : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_mix_set_track_solo(ss_engine_t* engine, const char* track_id, int32_t solo) {
    return engine ? engine->impl.setTrackSolo(safeStr(track_id), solo != 0) : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_mix_set_track_effect(ss_engine_t* engine,
                                       const char* track_id,
                                       int32_t effect_type,
                                       int32_t enabled,
                                       const float* params,
                                       int32_t param_count) {
    if (!engine) return SS_ERR_INVALID_ARG;
    return engine->impl.setTrackEffect(safeStr(track_id),
                                       static_cast<soundslice::EffectType>(effect_type),
                                       enabled != 0,
                                       params,
                                       param_count);
}

SS_API int32_t ss_mix_set_track_bypass(ss_engine_t* engine, const char* track_id, int32_t bypass_all) {
    return engine ? engine->impl.setTrackBypass(safeStr(track_id), bypass_all != 0) : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_mix_set_track_speed_pitch(ss_engine_t* engine,
                                            const char* track_id,
                                            float speed_ratio,
                                            float pitch_semitones) {
    return engine ? engine->impl.setTrackSpeedPitch(safeStr(track_id), speed_ratio, pitch_semitones) : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_record_arm_track(ss_engine_t* engine, const char* track_id, int32_t armed) {
    return engine ? engine->impl.armTrack(safeStr(track_id), armed != 0) : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_record_set_latency_offset_ms(ss_engine_t* engine, int32_t offset_ms) {
    return engine ? engine->impl.setLatencyOffsetMs(offset_ms) : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_record_start(ss_engine_t* engine, const char* output_wav_path) {
    return engine ? engine->impl.startRecording(safeStr(output_wav_path)) : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_record_stop(ss_engine_t* engine) {
    return engine ? engine->impl.stopRecording() : SS_ERR_INVALID_ARG;
}

SS_API int32_t ss_export_start(ss_engine_t* engine,
                               const char* output_path,
                               const ss_export_options_t* options,
                               ss_export_progress_cb progress_cb,
                               void* user_data) {
    if (!engine || !output_path || !options) return SS_ERR_INVALID_ARG;
    return engine->impl.startExport(safeStr(output_path), *options, progress_cb, user_data);
}

SS_API int32_t ss_export_cancel(ss_engine_t* engine) {
    return engine ? engine->impl.cancelExport() : SS_ERR_INVALID_ARG;
}

SS_API float ss_export_progress(const ss_engine_t* engine) {
    return engine ? engine->impl.exportProgress() : 0.0f;
}

SS_API int64_t ss_export_estimate_bytes(const ss_engine_t* engine, const ss_export_options_t* options) {
    if (!engine || !options) return 0;
    return engine->impl.estimateExportBytes(*options);
}

SS_API int32_t ss_audio_process_block(ss_engine_t* engine,
                                      const float* input_interleaved,
                                      float* output_interleaved,
                                      int32_t num_frames,
                                      int32_t num_channels) {
    if (!engine) return SS_ERR_INVALID_ARG;
    return engine->impl.processAudioBlock(input_interleaved, output_interleaved, num_frames, num_channels);
}

} // extern "C"
