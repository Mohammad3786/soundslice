#ifndef SOUNDSLICE_ENGINE_H
#define SOUNDSLICE_ENGINE_H

#include <stddef.h>
#include <stdint.h>

#if defined(_WIN32)
  #if defined(SOUNDSLICE_BUILDING_DLL)
    #define SS_API __declspec(dllexport)
  #else
    #define SS_API __declspec(dllimport)
  #endif
#else
  #define SS_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* Status codes returned by C ABI functions */
typedef enum ss_status {
    SS_OK = 0,
    SS_ERR_INVALID_ARG = -1,
    SS_ERR_NOT_FOUND = -2,
    SS_ERR_IO = -3,
    SS_ERR_UNSUPPORTED_FORMAT = -4,
    SS_ERR_LOW_STORAGE = -5,
    SS_ERR_TRACK_LIMIT = -6,
    SS_ERR_INTERNAL = -7,
    SS_ERR_CANCELLED = -8
} ss_status_t;

typedef enum ss_fade_curve {
    SS_FADE_LINEAR = 0,
    SS_FADE_EQUAL_POWER = 1
} ss_fade_curve_t;

typedef enum ss_effect_type {
    SS_EFFECT_GAIN = 0,
    SS_EFFECT_NORMALIZE = 1,
    SS_EFFECT_EQ5 = 2,
    SS_EFFECT_COMPRESSOR = 3,
    SS_EFFECT_REVERB = 4,
    SS_EFFECT_ECHO = 5
} ss_effect_type_t;

typedef enum ss_export_format {
    SS_FORMAT_MP3 = 0,
    SS_FORMAT_M4A = 1,
    SS_FORMAT_WAV = 2,
    SS_FORMAT_FLAC = 3
} ss_export_format_t;

typedef struct ss_engine ss_engine_t;

typedef struct ss_export_options {
    int32_t format;        /* ss_export_format_t */
    int32_t sample_rate;   /* e.g. 44100 or 48000 */
    int32_t bitrate_kbps;  /* MP3/M4A bitrate: 128, 192, 256, 320 */
    int32_t bit_depth;     /* WAV/FLAC: 16, 24, 32 */
    int32_t channels;      /* 1 (mono) or 2 (stereo) */
} ss_export_options_t;

typedef struct ss_meter_frame {
    float master_left;
    float master_right;
    float track_peaks[8];
    float input_level;
    int64_t playhead_ms;
    int32_t is_playing;
    int32_t is_recording;
} ss_meter_frame_t;

typedef void (*ss_export_progress_cb)(float progress, int32_t status, void* user_data);

/* Lifecycle */
SS_API ss_engine_t* ss_engine_create(int32_t sample_rate, int32_t max_tracks);
SS_API void ss_engine_destroy(ss_engine_t* engine);
SS_API const char* ss_engine_last_error(const ss_engine_t* engine);
SS_API const char* ss_engine_version(void);
SS_API int32_t ss_engine_has_juce(void);
SS_API int32_t ss_engine_has_lame(void);

/* Project group: open, save, close */
SS_API int32_t ss_project_open(ss_engine_t* engine, const char* project_json_path);
SS_API int32_t ss_project_new(ss_engine_t* engine, const char* id, const char* name, int32_t sample_rate);
SS_API int32_t ss_project_save(ss_engine_t* engine, const char* project_json_path);
SS_API int32_t ss_project_close(ss_engine_t* engine);
/* Copies full project JSON (including undo/redo stack) into out_buf. Returns required length (>0) or error (<0). */
SS_API int32_t ss_project_serialize_json(const ss_engine_t* engine, char* out_buf, int32_t out_cap);

/* Source & waveform peak cache */
SS_API int32_t ss_source_import_wav(ss_engine_t* engine,
                                    const char* source_id,
                                    const char* file_path,
                                    const char* peak_cache_path,
                                    int32_t bins_per_second,
                                    int64_t* out_duration_ms,
                                    int32_t* out_channels);
SS_API int32_t ss_source_read_peaks(const char* peak_cache_path,
                                    float* out_min_max_pairs,
                                    int32_t max_bins,
                                    int32_t* out_bins_written);

/* Editing group: addClip, splitClip, trimClip, moveClip, removeClip, undo, redo */
SS_API int32_t ss_edit_add_clip(ss_engine_t* engine,
                                const char* track_id,
                                const char* clip_id,
                                const char* source_id,
                                int64_t timeline_start_ms,
                                int64_t source_in_ms,
                                int64_t source_out_ms);
SS_API int32_t ss_edit_split_clip(ss_engine_t* engine,
                                  const char* clip_id,
                                  int64_t split_at_timeline_ms,
                                  const char* new_right_clip_id);
SS_API int32_t ss_edit_trim_clip(ss_engine_t* engine,
                                 const char* clip_id,
                                 int64_t new_source_in_ms,
                                 int64_t new_source_out_ms,
                                 int64_t new_timeline_start_ms);
SS_API int32_t ss_edit_move_clip(ss_engine_t* engine,
                                 const char* clip_id,
                                 const char* target_track_id,
                                 int64_t new_timeline_start_ms);
SS_API int32_t ss_edit_remove_clip(ss_engine_t* engine, const char* clip_id);
SS_API int32_t ss_edit_set_clip_fades(ss_engine_t* engine,
                                      const char* clip_id,
                                      int64_t fade_in_ms,
                                      int64_t fade_out_ms,
                                      int32_t fade_in_curve,
                                      int32_t fade_out_curve);
SS_API int32_t ss_edit_undo(ss_engine_t* engine);
SS_API int32_t ss_edit_redo(ss_engine_t* engine);
SS_API int32_t ss_edit_undo_depth(const ss_engine_t* engine);
SS_API int32_t ss_edit_redo_depth(const ss_engine_t* engine);

/* Playback group: play, pause, seek, setLoop */
SS_API int32_t ss_playback_play(ss_engine_t* engine);
SS_API int32_t ss_playback_pause(ss_engine_t* engine);
SS_API int32_t ss_playback_seek(ss_engine_t* engine, int64_t position_ms);
SS_API int32_t ss_playback_set_loop(ss_engine_t* engine, int32_t enabled, int64_t start_ms, int64_t end_ms);
SS_API int32_t ss_playback_get_meters(const ss_engine_t* engine, ss_meter_frame_t* out_meters);

/* Mix group: setTrackGain, setPan, setEffect, mute/solo, speed/pitch */
SS_API int32_t ss_mix_set_track_gain(ss_engine_t* engine, const char* track_id, float gain_db);
SS_API int32_t ss_mix_set_track_pan(ss_engine_t* engine, const char* track_id, float pan);
SS_API int32_t ss_mix_set_track_mute(ss_engine_t* engine, const char* track_id, int32_t muted);
SS_API int32_t ss_mix_set_track_solo(ss_engine_t* engine, const char* track_id, int32_t solo);
SS_API int32_t ss_mix_set_track_effect(ss_engine_t* engine,
                                       const char* track_id,
                                       int32_t effect_type,
                                       int32_t enabled,
                                       const float* params,
                                       int32_t param_count);
SS_API int32_t ss_mix_set_track_bypass(ss_engine_t* engine, const char* track_id, int32_t bypass_all);
SS_API int32_t ss_mix_set_track_speed_pitch(ss_engine_t* engine,
                                            const char* track_id,
                                            float speed_ratio,
                                            float pitch_semitones);

/* Record group: armTrack, startRecording, stopRecording */
SS_API int32_t ss_record_arm_track(ss_engine_t* engine, const char* track_id, int32_t armed);
SS_API int32_t ss_record_set_latency_offset_ms(ss_engine_t* engine, int32_t offset_ms);
SS_API int32_t ss_record_start(ss_engine_t* engine, const char* output_wav_path);
SS_API int32_t ss_record_stop(ss_engine_t* engine);

/* Output group: startExport (with progress), cancelExport */
SS_API int32_t ss_export_start(ss_engine_t* engine,
                               const char* output_path,
                               const ss_export_options_t* options,
                               ss_export_progress_cb progress_cb,
                               void* user_data);
SS_API int32_t ss_export_cancel(ss_engine_t* engine);
SS_API float ss_export_progress(const ss_engine_t* engine);
SS_API int64_t ss_export_estimate_bytes(const ss_engine_t* engine, const ss_export_options_t* options);

/* Real-time audio callback (lock-free, allocation-free, disk-free).
 * Called by Oboe (Android), Core Audio (iOS), or test harnesses. */
SS_API int32_t ss_audio_process_block(ss_engine_t* engine,
                                      const float* input_interleaved,
                                      float* output_interleaved,
                                      int32_t num_frames,
                                      int32_t num_channels);

#ifdef __cplusplus
}
#endif

#endif /* SOUNDSLICE_ENGINE_H */
