#ifndef SOUNDSLICE_ENGINE_HPP
#define SOUNDSLICE_ENGINE_HPP

#include "audio_io.hpp"
#include "dsp.hpp"
#include "lock_free_queue.hpp"
#include "types.hpp"

#include <array>
#include <atomic>
#include <mutex>
#include <string>
#include <vector>

namespace soundslice {

enum class AudioCommandType : int32_t {
    Play,
    Pause,
    Seek,
    SetLoop,
    SetTrackGain,
    SetTrackPan,
    SetTrackMute,
    SetTrackSolo
};

struct AudioCommand {
    AudioCommandType type = AudioCommandType::Pause;
    int32_t trackIndex = -1;
    int32_t flag = 0;
    int64_t posMs = 0;
    int64_t endMs = 0;
    float value = 0.0f;
};

/*
 * Core portable SoundSlice audio engine.
 *
 * Rules enforced from TRD:
 *  - Editing is non-destructive (source files are never mutated).
 *  - processAudioBlock() never allocates memory, never locks mutexes, and never touches disk.
 *  - Audio is processed internally as 32-bit float.
 *  - Long files are streamed from disk via WavStreamReader for offline render and peak caching.
 *  - Undo/redo stack stores >= 100 steps (default 200) and serializes to JSON across restarts.
 */
class Engine {
public:
    Engine(int32_t sampleRate, int32_t maxTracks);
    ~Engine();

    const std::string& lastError() const noexcept { return lastError_; }
    int32_t sampleRate() const noexcept { return sampleRate_; }
    int32_t maxTracks() const noexcept { return maxTracks_; }

    // Project group
    int32_t newProject(const std::string& id, const std::string& name, int32_t sampleRate);
    int32_t openProject(const std::string& jsonPath);
    int32_t saveProject(const std::string& jsonPath);
    int32_t closeProject();
    std::string serializeCurrentProject() const;

    // Source import & peak cache
    int32_t importWavSource(const std::string& sourceId,
                            const std::string& filePath,
                            const std::string& peakCachePath,
                            int32_t binsPerSecond,
                            int64_t* outDurationMs,
                            int32_t* outChannels);

    // Editing group (records EditAction snapshot for persistent undo/redo)
    int32_t addClip(const std::string& trackId,
                    const std::string& clipId,
                    const std::string& sourceId,
                    int64_t timelineStartMs,
                    int64_t sourceInMs,
                    int64_t sourceOutMs);
    int32_t splitClip(const std::string& clipId,
                      int64_t splitAtTimelineMs,
                      const std::string& newRightClipId);
    int32_t trimClip(const std::string& clipId,
                     int64_t newSourceInMs,
                     int64_t newSourceOutMs,
                     int64_t newTimelineStartMs);
    int32_t moveClip(const std::string& clipId,
                     const std::string& targetTrackId,
                     int64_t newTimelineStartMs);
    int32_t removeClip(const std::string& clipId);
    int32_t setClipFades(const std::string& clipId,
                         int64_t fadeInMs,
                         int64_t fadeOutMs,
                         FadeCurve fadeInCurve,
                         FadeCurve fadeOutCurve);
    int32_t undo();
    int32_t redo();
    int32_t undoDepth() const;
    int32_t redoDepth() const;

    // Playback group
    int32_t play();
    int32_t pause();
    int32_t seek(int64_t positionMs);
    int32_t setLoop(bool enabled, int64_t startMs, int64_t endMs);
    void getMeters(ss_meter_frame_t& out) const noexcept;

    // Mix group
    int32_t setTrackGain(const std::string& trackId, float gainDb);
    int32_t setTrackPan(const std::string& trackId, float pan);
    int32_t setTrackMute(const std::string& trackId, bool muted);
    int32_t setTrackSolo(const std::string& trackId, bool solo);
    int32_t setTrackEffect(const std::string& trackId,
                           EffectType type,
                           bool enabled,
                           const float* params,
                           int32_t paramCount);
    int32_t setTrackBypass(const std::string& trackId, bool bypassAll);
    int32_t setTrackSpeedPitch(const std::string& trackId, float speedRatio, float pitchSemitones);

    // Record group
    int32_t armTrack(const std::string& trackId, bool armed);
    int32_t setLatencyOffsetMs(int32_t offsetMs);
    int32_t startRecording(const std::string& outputWavPath);
    int32_t stopRecording();

    // Output group
    int32_t startExport(const std::string& outputPath,
                        const ss_export_options_t& options,
                        ss_export_progress_cb progressCb,
                        void* userData);
    int32_t cancelExport();
    float exportProgress() const noexcept { return exportProgress_.load(std::memory_order_acquire); }
    int64_t estimateExportBytes(const ss_export_options_t& options) const;

    // Real-time lock-free audio callback
    int32_t processAudioBlock(const float* inputInterleaved,
                              float* outputInterleaved,
                              int32_t numFrames,
                              int32_t numChannels) noexcept;

    const Project& project() const noexcept { return project_; }

private:
    struct RtTrackParams {
        std::atomic<float> gainLin{1.0f};
        std::atomic<float> pan{0.0f};
        std::atomic<bool> muted{false};
        std::atomic<bool> solo{false};
        std::atomic<float> peak{0.0f};
    };

    void ensureDefaultTracks();
    void pushUndoAction(const std::string& type, const std::string& beforeJson);
    void syncRtParamsFromProject() noexcept;
    int findTrackIndex(const std::string& trackId) const;
    int32_t setError(int32_t code, const std::string& msg);
    void drainCommandsRt() noexcept;

    mutable std::mutex mutex_; // Never locked on the audio thread!
    int32_t sampleRate_ = 44100;
    int32_t maxTracks_ = kMaxFreeTracks;
    Project project_;
    std::string lastError_;

    // Lock-free real-time state
    LockFreeSpscQueue<AudioCommand, 256> cmdQueue_;
    std::array<RtTrackParams, kMaxSupportedTracks> rtTracks_{};
    std::atomic<bool> isPlaying_{false};
    std::atomic<bool> isRecording_{false};
    std::atomic<bool> loopEnabled_{false};
    std::atomic<int64_t> loopStartMs_{0};
    std::atomic<int64_t> loopEndMs_{0};
    std::atomic<int64_t> playheadSamples_{0};
    std::atomic<float> masterPeakL_{0.0f};
    std::atomic<float> masterPeakR_{0.0f};
    std::atomic<float> inputPeak_{0.0f};

    // Export state
    std::atomic<bool> exportCancelled_{false};
    std::atomic<float> exportProgress_{0.0f};
    std::string recordOutputPath_;

    // Pre-allocated real-time scratch buffers (used by processAudioBlock)
    static constexpr int32_t kMaxRtBlockFrames = 4096;
    std::array<float, kMaxRtBlockFrames> rtMixL_{};
    std::array<float, kMaxRtBlockFrames> rtMixR_{};
};

} // namespace soundslice

#endif // SOUNDSLICE_ENGINE_HPP
