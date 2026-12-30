#include "soundslice/engine.hpp"
#include "soundslice/project_store.hpp"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <map>
#include <memory>

namespace soundslice {

namespace {

int64_t nowMs() {
    using namespace std::chrono;
    return duration_cast<milliseconds>(system_clock::now().time_since_epoch()).count();
}

std::string formatFromPath(const std::string& path) {
    const size_t dot = path.find_last_of('.');
    if (dot == std::string::npos) return "wav";
    std::string ext = path.substr(dot + 1);
    std::transform(ext.begin(), ext.end(), ext.begin(), [](unsigned char c) {
        return static_cast<char>(std::tolower(c));
    });
    return ext;
}

} // namespace

Engine::Engine(int32_t sampleRate, int32_t maxTracks)
    : sampleRate_(std::clamp(sampleRate, 8000, 192000)),
      maxTracks_(std::clamp(maxTracks, 1, kMaxSupportedTracks)) {
    project_.id = "default";
    project_.sampleRate = sampleRate_;
    project_.createdMs = nowMs();
    project_.modifiedMs = project_.createdMs;
    ensureDefaultTracks();
    syncRtParamsFromProject();
}

Engine::~Engine() = default;

int32_t Engine::setError(int32_t code, const std::string& msg) {
    lastError_ = msg;
    return code;
}

void Engine::ensureDefaultTracks() {
    if (!project_.tracks.empty()) return;
    static const char* kNames[4] = {"Track 1", "Track 2", "Track 3", "Track 4"};
    const int count = std::min(4, maxTracks_);
    for (int i = 0; i < count; ++i) {
        Track t;
        t.id = "track_" + std::to_string(i + 1);
        t.name = kNames[i];
        t.order = i;
        project_.tracks.push_back(std::move(t));
    }
}

int Engine::findTrackIndex(const std::string& trackId) const {
    for (size_t i = 0; i < project_.tracks.size(); ++i) {
        if (project_.tracks[i].id == trackId) return static_cast<int>(i);
    }
    return -1;
}

void Engine::pushUndoAction(const std::string& type, const std::string& beforeJson) {
    EditAction action;
    action.type = type;
    action.beforeJson = beforeJson;
    action.afterJson = serializeTracksSnapshot(project_);
    action.timestampMs = nowMs();

    project_.undoStack.push_back(std::move(action));
    if (project_.undoStack.size() > static_cast<size_t>(kDefaultUndoLimit)) {
        project_.undoStack.erase(project_.undoStack.begin());
    }
    project_.redoStack.clear();
    project_.modifiedMs = action.timestampMs;
}

void Engine::syncRtParamsFromProject() noexcept {
    for (size_t i = 0; i < rtTracks_.size(); ++i) {
        if (i < project_.tracks.size()) {
            const auto& t = project_.tracks[i];
            rtTracks_[i].gainLin.store(dsp::dbToLinear(t.volumeDb), std::memory_order_release);
            rtTracks_[i].pan.store(std::clamp(t.pan, -1.0f, 1.0f), std::memory_order_release);
            rtTracks_[i].muted.store(t.muted, std::memory_order_release);
            rtTracks_[i].solo.store(t.solo, std::memory_order_release);
        } else {
            rtTracks_[i].gainLin.store(0.0f, std::memory_order_release);
            rtTracks_[i].pan.store(0.0f, std::memory_order_release);
            rtTracks_[i].muted.store(true, std::memory_order_release);
            rtTracks_[i].solo.store(false, std::memory_order_release);
        }
    }
}

int32_t Engine::newProject(const std::string& id, const std::string& name, int32_t sampleRate) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (id.empty()) return setError(SS_ERR_INVALID_ARG, "Project ID cannot be empty.");
    project_ = Project{};
    project_.id = id;
    project_.name = name.empty() ? "Untitled Project" : name;
    project_.sampleRate = std::clamp(sampleRate, 8000, 192000);
    sampleRate_ = project_.sampleRate;
    project_.createdMs = nowMs();
    project_.modifiedMs = project_.createdMs;
    ensureDefaultTracks();
    playheadSamples_.store(0, std::memory_order_release);
    isPlaying_.store(false, std::memory_order_release);
    isRecording_.store(false, std::memory_order_release);
    syncRtParamsFromProject();
    lastError_.clear();
    return SS_OK;
}

int32_t Engine::openProject(const std::string& jsonPath) {
    std::lock_guard<std::mutex> lock(mutex_);
    Project loaded;
    std::string err;
    if (!loadProjectFile(jsonPath, loaded, err)) {
        return setError(SS_ERR_IO, err);
    }
    project_ = std::move(loaded);
    sampleRate_ = std::clamp(project_.sampleRate, 8000, 192000);
    ensureDefaultTracks();
    playheadSamples_.store(0, std::memory_order_release);
    syncRtParamsFromProject();
    lastError_.clear();
    return SS_OK;
}

int32_t Engine::saveProject(const std::string& jsonPath) {
    std::lock_guard<std::mutex> lock(mutex_);
    project_.modifiedMs = nowMs();
    std::string err;
    if (!saveProjectAtomic(project_, jsonPath, err)) {
        return setError(SS_ERR_IO, err);
    }
    lastError_.clear();
    return SS_OK;
}

int32_t Engine::closeProject() {
    std::lock_guard<std::mutex> lock(mutex_);
    isPlaying_.store(false, std::memory_order_release);
    isRecording_.store(false, std::memory_order_release);
    playheadSamples_.store(0, std::memory_order_release);
    project_ = Project{};
    project_.sampleRate = sampleRate_;
    ensureDefaultTracks();
    syncRtParamsFromProject();
    lastError_.clear();
    return SS_OK;
}

std::string Engine::serializeCurrentProject() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return serializeProjectJson(project_);
}

int32_t Engine::importWavSource(const std::string& sourceId,
                                const std::string& filePath,
                                const std::string& peakCachePath,
                                int32_t binsPerSecond,
                                int64_t* outDurationMs,
                                int32_t* outChannels) {
    if (sourceId.empty() || filePath.empty()) {
        return setError(SS_ERR_INVALID_ARG, "Source ID and file path are required.");
    }

    WavHeaderInfo info;
    std::string err;
    if (!peakCachePath.empty()) {
        if (!computeAndSavePeakCache(filePath, peakCachePath, binsPerSecond, &info, err)) {
            return setError(SS_ERR_UNSUPPORTED_FORMAT, err);
        }
    } else {
        WavStreamReader reader;
        if (!reader.open(filePath, err)) {
            return setError(SS_ERR_UNSUPPORTED_FORMAT, err);
        }
        info = reader.info();
    }

    const int64_t durationMs = info.sampleRate > 0
        ? (info.totalFrames * 1000LL) / info.sampleRate
        : 0;

    std::lock_guard<std::mutex> lock(mutex_);
    Source* existing = project_.findSource(sourceId);
    Source src;
    src.id = sourceId;
    src.filePath = filePath;
    src.format = formatFromPath(filePath);
    src.durationMs = durationMs;
    src.sampleRate = info.sampleRate;
    src.channels = info.channels;
    src.peakCachePath = peakCachePath;

    if (existing) *existing = src;
    else project_.sources.push_back(src);
    project_.modifiedMs = nowMs();

    if (outDurationMs) *outDurationMs = durationMs;
    if (outChannels) *outChannels = info.channels;
    lastError_.clear();
    return SS_OK;
}

int32_t Engine::addClip(const std::string& trackId,
                        const std::string& clipId,
                        const std::string& sourceId,
                        int64_t timelineStartMs,
                        int64_t sourceInMs,
                        int64_t sourceOutMs) {
    std::lock_guard<std::mutex> lock(mutex_);
    Track* track = project_.findTrack(trackId);
    if (!track) return setError(SS_ERR_NOT_FOUND, "Track not found: " + trackId);
    if (clipId.empty() || sourceId.empty() || sourceOutMs <= sourceInMs || timelineStartMs < 0) {
        return setError(SS_ERR_INVALID_ARG, "Invalid clip range or identifier.");
    }

    const std::string before = serializeTracksSnapshot(project_);
    Clip clip;
    clip.id = clipId;
    clip.sourceId = sourceId;
    clip.timelineStartMs = timelineStartMs;
    clip.sourceInMs = sourceInMs;
    clip.sourceOutMs = sourceOutMs;
    track->clips.push_back(std::move(clip));
    pushUndoAction("addClip", before);
    lastError_.clear();
    return SS_OK;
}

int32_t Engine::splitClip(const std::string& clipId,
                          int64_t splitAtTimelineMs,
                          const std::string& newRightClipId) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (newRightClipId.empty()) return setError(SS_ERR_INVALID_ARG, "Right clip ID is required.");

    for (auto& track : project_.tracks) {
        for (size_t i = 0; i < track.clips.size(); ++i) {
            Clip& c = track.clips[i];
            if (c.id != clipId) continue;

            const int64_t start = c.timelineStartMs;
            const int64_t end = c.timelineEndMs();
            if (splitAtTimelineMs <= start || splitAtTimelineMs >= end) {
                return setError(SS_ERR_INVALID_ARG, "Split point must lie strictly inside clip bounds.");
            }

            const std::string before = serializeTracksSnapshot(project_);
            const int64_t offsetMs = splitAtTimelineMs - start;

            Clip right = c;
            right.id = newRightClipId;
            right.timelineStartMs = splitAtTimelineMs;
            right.sourceInMs = c.sourceInMs + offsetMs;
            right.fadeInMs = 0;

            c.sourceOutMs = c.sourceInMs + offsetMs;
            c.fadeOutMs = 0;

            track.clips.insert(track.clips.begin() + static_cast<ptrdiff_t>(i + 1), std::move(right));
            pushUndoAction("splitClip", before);
            lastError_.clear();
            return SS_OK;
        }
    }
    return setError(SS_ERR_NOT_FOUND, "Clip not found: " + clipId);
}

int32_t Engine::trimClip(const std::string& clipId,
                         int64_t newSourceInMs,
                         int64_t newSourceOutMs,
                         int64_t newTimelineStartMs) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (newSourceOutMs <= newSourceInMs || newSourceInMs < 0 || newTimelineStartMs < 0) {
        return setError(SS_ERR_INVALID_ARG, "Invalid trim bounds.");
    }

    for (auto& track : project_.tracks) {
        for (auto& c : track.clips) {
            if (c.id != clipId) continue;
            const std::string before = serializeTracksSnapshot(project_);
            c.sourceInMs = newSourceInMs;
            c.sourceOutMs = newSourceOutMs;
            c.timelineStartMs = newTimelineStartMs;
            const int64_t dur = c.durationMs();
            if (c.fadeInMs > dur) c.fadeInMs = dur;
            if (c.fadeOutMs > dur) c.fadeOutMs = dur;
            pushUndoAction("trimClip", before);
            lastError_.clear();
            return SS_OK;
        }
    }
    return setError(SS_ERR_NOT_FOUND, "Clip not found: " + clipId);
}

int32_t Engine::moveClip(const std::string& clipId,
                         const std::string& targetTrackId,
                         int64_t newTimelineStartMs) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (newTimelineStartMs < 0) return setError(SS_ERR_INVALID_ARG, "Timeline start cannot be negative.");
    Track* dest = project_.findTrack(targetTrackId);
    if (!dest) return setError(SS_ERR_NOT_FOUND, "Target track not found: " + targetTrackId);

    for (auto& srcTrack : project_.tracks) {
        for (size_t i = 0; i < srcTrack.clips.size(); ++i) {
            if (srcTrack.clips[i].id != clipId) continue;
            const std::string before = serializeTracksSnapshot(project_);
            Clip moved = srcTrack.clips[i];
            moved.timelineStartMs = newTimelineStartMs;
            if (srcTrack.id == targetTrackId) {
                srcTrack.clips[i] = std::move(moved);
            } else {
                srcTrack.clips.erase(srcTrack.clips.begin() + static_cast<ptrdiff_t>(i));
                // Refresh dest pointer safety: project_.tracks didn't reallocate
                Track* target = project_.findTrack(targetTrackId);
                target->clips.push_back(std::move(moved));
            }
            pushUndoAction("moveClip", before);
            lastError_.clear();
            return SS_OK;
        }
    }
    return setError(SS_ERR_NOT_FOUND, "Clip not found: " + clipId);
}

int32_t Engine::removeClip(const std::string& clipId) {
    std::lock_guard<std::mutex> lock(mutex_);
    for (auto& track : project_.tracks) {
        for (size_t i = 0; i < track.clips.size(); ++i) {
            if (track.clips[i].id != clipId) continue;
            const std::string before = serializeTracksSnapshot(project_);
            track.clips.erase(track.clips.begin() + static_cast<ptrdiff_t>(i));
            pushUndoAction("removeClip", before);
            lastError_.clear();
            return SS_OK;
        }
    }
    return setError(SS_ERR_NOT_FOUND, "Clip not found: " + clipId);
}

int32_t Engine::setClipFades(const std::string& clipId,
                             int64_t fadeInMs,
                             int64_t fadeOutMs,
                             FadeCurve fadeInCurve,
                             FadeCurve fadeOutCurve) {
    std::lock_guard<std::mutex> lock(mutex_);
    for (auto& track : project_.tracks) {
        for (auto& c : track.clips) {
            if (c.id != clipId) continue;
            const std::string before = serializeTracksSnapshot(project_);
            const int64_t dur = c.durationMs();
            c.fadeInMs = std::clamp<int64_t>(fadeInMs, 0, dur);
            c.fadeOutMs = std::clamp<int64_t>(fadeOutMs, 0, dur);
            c.fadeInCurve = fadeInCurve;
            c.fadeOutCurve = fadeOutCurve;
            pushUndoAction("setClipFades", before);
            lastError_.clear();
            return SS_OK;
        }
    }
    return setError(SS_ERR_NOT_FOUND, "Clip not found: " + clipId);
}

int32_t Engine::undo() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (project_.undoStack.empty()) {
        return setError(SS_ERR_NOT_FOUND, "Nothing to undo.");
    }
    EditAction action = std::move(project_.undoStack.back());
    project_.undoStack.pop_back();

    std::string err;
    if (!restoreTracksSnapshot(project_, action.beforeJson, err)) {
        return setError(SS_ERR_INTERNAL, err);
    }
    project_.redoStack.push_back(std::move(action));
    project_.modifiedMs = nowMs();
    syncRtParamsFromProject();
    lastError_.clear();
    return SS_OK;
}

int32_t Engine::redo() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (project_.redoStack.empty()) {
        return setError(SS_ERR_NOT_FOUND, "Nothing to redo.");
    }
    EditAction action = std::move(project_.redoStack.back());
    project_.redoStack.pop_back();

    std::string err;
    if (!restoreTracksSnapshot(project_, action.afterJson, err)) {
        return setError(SS_ERR_INTERNAL, err);
    }
    project_.undoStack.push_back(std::move(action));
    project_.modifiedMs = nowMs();
    syncRtParamsFromProject();
    lastError_.clear();
    return SS_OK;
}

int32_t Engine::undoDepth() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return static_cast<int32_t>(project_.undoStack.size());
}

int32_t Engine::redoDepth() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return static_cast<int32_t>(project_.redoStack.size());
}

int32_t Engine::play() {
    AudioCommand cmd;
    cmd.type = AudioCommandType::Play;
    cmdQueue_.push(cmd);
    isPlaying_.store(true, std::memory_order_release);
    return SS_OK;
}

int32_t Engine::pause() {
    AudioCommand cmd;
    cmd.type = AudioCommandType::Pause;
    cmdQueue_.push(cmd);
    isPlaying_.store(false, std::memory_order_release);
    return SS_OK;
}

int32_t Engine::seek(int64_t positionMs) {
    const int64_t clamped = std::max<int64_t>(0, positionMs);
    AudioCommand cmd;
    cmd.type = AudioCommandType::Seek;
    cmd.posMs = clamped;
    cmdQueue_.push(cmd);
    playheadSamples_.store((clamped * sampleRate_) / 1000LL, std::memory_order_release);
    return SS_OK;
}

int32_t Engine::setLoop(bool enabled, int64_t startMs, int64_t endMs) {
    AudioCommand cmd;
    cmd.type = AudioCommandType::SetLoop;
    cmd.flag = enabled ? 1 : 0;
    cmd.posMs = std::max<int64_t>(0, startMs);
    cmd.endMs = std::max(cmd.posMs, endMs);
    cmdQueue_.push(cmd);
    loopEnabled_.store(enabled, std::memory_order_release);
    loopStartMs_.store(cmd.posMs, std::memory_order_release);
    loopEndMs_.store(cmd.endMs, std::memory_order_release);
    return SS_OK;
}

void Engine::getMeters(ss_meter_frame_t& out) const noexcept {
    out.master_left = masterPeakL_.load(std::memory_order_acquire);
    out.master_right = masterPeakR_.load(std::memory_order_acquire);
    for (int i = 0; i < 8; ++i) {
        out.track_peaks[i] = rtTracks_[i].peak.load(std::memory_order_acquire);
    }
    out.input_level = inputPeak_.load(std::memory_order_acquire);
    const int64_t samples = playheadSamples_.load(std::memory_order_acquire);
    out.playhead_ms = sampleRate_ > 0 ? (samples * 1000LL) / sampleRate_ : 0;
    out.is_playing = isPlaying_.load(std::memory_order_acquire) ? 1 : 0;
    out.is_recording = isRecording_.load(std::memory_order_acquire) ? 1 : 0;
}

int32_t Engine::setTrackGain(const std::string& trackId, float gainDb) {
    std::lock_guard<std::mutex> lock(mutex_);
    const int idx = findTrackIndex(trackId);
    if (idx < 0) return setError(SS_ERR_NOT_FOUND, "Track not found: " + trackId);
    project_.tracks[idx].volumeDb = std::clamp(gainDb, -60.0f, 12.0f);
    AudioCommand cmd;
    cmd.type = AudioCommandType::SetTrackGain;
    cmd.trackIndex = idx;
    cmd.value = dsp::dbToLinear(project_.tracks[idx].volumeDb);
    cmdQueue_.push(cmd);
    rtTracks_[idx].gainLin.store(cmd.value, std::memory_order_release);
    return SS_OK;
}

int32_t Engine::setTrackPan(const std::string& trackId, float pan) {
    std::lock_guard<std::mutex> lock(mutex_);
    const int idx = findTrackIndex(trackId);
    if (idx < 0) return setError(SS_ERR_NOT_FOUND, "Track not found: " + trackId);
    project_.tracks[idx].pan = std::clamp(pan, -1.0f, 1.0f);
    AudioCommand cmd;
    cmd.type = AudioCommandType::SetTrackPan;
    cmd.trackIndex = idx;
    cmd.value = project_.tracks[idx].pan;
    cmdQueue_.push(cmd);
    rtTracks_[idx].pan.store(cmd.value, std::memory_order_release);
    return SS_OK;
}

int32_t Engine::setTrackMute(const std::string& trackId, bool muted) {
    std::lock_guard<std::mutex> lock(mutex_);
    const int idx = findTrackIndex(trackId);
    if (idx < 0) return setError(SS_ERR_NOT_FOUND, "Track not found: " + trackId);
    project_.tracks[idx].muted = muted;
    rtTracks_[idx].muted.store(muted, std::memory_order_release);
    return SS_OK;
}

int32_t Engine::setTrackSolo(const std::string& trackId, bool solo) {
    std::lock_guard<std::mutex> lock(mutex_);
    const int idx = findTrackIndex(trackId);
    if (idx < 0) return setError(SS_ERR_NOT_FOUND, "Track not found: " + trackId);
    project_.tracks[idx].solo = solo;
    rtTracks_[idx].solo.store(solo, std::memory_order_release);
    return SS_OK;
}

int32_t Engine::setTrackEffect(const std::string& trackId,
                               EffectType type,
                               bool enabled,
                               const float* params,
                               int32_t paramCount) {
    std::lock_guard<std::mutex> lock(mutex_);
    Track* track = project_.findTrack(trackId);
    if (!track) return setError(SS_ERR_NOT_FOUND, "Track not found: " + trackId);
    Effect* fx = track->findEffect(type);
    if (!fx) {
        track->effectChain.push_back(Effect::makeDefault(type));
        fx = &track->effectChain.back();
    }
    fx->enabled = enabled;
    if (params && paramCount > 0) {
        fx->params.assign(params, params + paramCount);
    }
    project_.modifiedMs = nowMs();
    return SS_OK;
}

int32_t Engine::setTrackBypass(const std::string& trackId, bool bypassAll) {
    std::lock_guard<std::mutex> lock(mutex_);
    Track* track = project_.findTrack(trackId);
    if (!track) return setError(SS_ERR_NOT_FOUND, "Track not found: " + trackId);
    track->bypassEffects = bypassAll;
    return SS_OK;
}

int32_t Engine::setTrackSpeedPitch(const std::string& trackId, float speedRatio, float pitchSemitones) {
    std::lock_guard<std::mutex> lock(mutex_);
    Track* track = project_.findTrack(trackId);
    if (!track) return setError(SS_ERR_NOT_FOUND, "Track not found: " + trackId);
    track->speedRatio = std::clamp(speedRatio, 0.5f, 2.0f);
    track->pitchSemitones = std::clamp(pitchSemitones, -12.0f, 12.0f);
    project_.modifiedMs = nowMs();
    return SS_OK;
}

int32_t Engine::armTrack(const std::string& trackId, bool armed) {
    std::lock_guard<std::mutex> lock(mutex_);
    Track* track = project_.findTrack(trackId);
    if (!track) return setError(SS_ERR_NOT_FOUND, "Track not found: " + trackId);
    track->armed = armed;
    return SS_OK;
}

int32_t Engine::setLatencyOffsetMs(int32_t offsetMs) {
    std::lock_guard<std::mutex> lock(mutex_);
    project_.latencyOffsetMs = std::clamp(offsetMs, -500, 500);
    return SS_OK;
}

int32_t Engine::startRecording(const std::string& outputWavPath) {
    if (outputWavPath.empty()) return setError(SS_ERR_INVALID_ARG, "Output recording path is required.");
    std::lock_guard<std::mutex> lock(mutex_);
    recordOutputPath_ = outputWavPath;
    isRecording_.store(true, std::memory_order_release);
    isPlaying_.store(true, std::memory_order_release);
    return SS_OK;
}

int32_t Engine::stopRecording() {
    isRecording_.store(false, std::memory_order_release);
    isPlaying_.store(false, std::memory_order_release);
    return SS_OK;
}

int64_t Engine::estimateExportBytes(const ss_export_options_t& options) const {
    std::lock_guard<std::mutex> lock(mutex_);
    const int64_t durMs = project_.totalDurationMs();
    const double seconds = durMs > 0 ? (durMs / 1000.0) : 0.0;
    const int32_t channels = std::clamp(options.channels, 1, 2);
    const int32_t sr = options.sample_rate > 0 ? options.sample_rate : sampleRate_;

    switch (options.format) {
        case SS_FORMAT_WAV: {
            const int32_t bytesPerSample = std::max(16, options.bit_depth) / 8;
            return static_cast<int64_t>(44 + seconds * sr * channels * bytesPerSample);
        }
        case SS_FORMAT_FLAC: {
            const int32_t bytesPerSample = std::max(16, options.bit_depth) / 8;
            return static_cast<int64_t>(seconds * sr * channels * bytesPerSample * 0.58);
        }
        case SS_FORMAT_MP3:
        case SS_FORMAT_M4A:
        default: {
            const int32_t kbps = std::clamp(options.bitrate_kbps > 0 ? options.bitrate_kbps : 192, 64, 320);
            return static_cast<int64_t>(seconds * (kbps * 1000.0 / 8.0));
        }
    }
}

int32_t Engine::cancelExport() {
    exportCancelled_.store(true, std::memory_order_release);
    return SS_OK;
}

int32_t Engine::startExport(const std::string& outputPath,
                            const ss_export_options_t& options,
                            ss_export_progress_cb progressCb,
                            void* userData) {
    if (outputPath.empty()) {
        return setError(SS_ERR_INVALID_ARG, "Output path cannot be empty.");
    }

    Project snapshot;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        snapshot = project_;
    }

    const int32_t outSr = options.sample_rate > 0 ? options.sample_rate : snapshot.sampleRate;
    const int32_t outChannels = std::clamp(options.channels > 0 ? options.channels : 2, 1, 2);
    const int32_t outBitDepth = (options.bit_depth == 24 || options.bit_depth == 32) ? options.bit_depth : 16;

    exportCancelled_.store(false, std::memory_order_release);
    exportProgress_.store(0.0f, std::memory_order_release);

    const int64_t totalDurationMs = snapshot.totalDurationMs();
    const int64_t totalFrames = std::max<int64_t>(1, (totalDurationMs * outSr) / 1000LL);

    // Check solo state
    bool anySolo = false;
    for (const auto& t : snapshot.tracks) {
        if (t.solo) anySolo = true;
    }

    // Prepare per-track DSP chains and source readers (streaming!)
    std::vector<std::unique_ptr<dsp::TrackDspChain>> chains;
    chains.reserve(snapshot.tracks.size());
    for (const auto& t : snapshot.tracks) {
        auto chain = std::make_unique<dsp::TrackDspChain>();
        chain->prepare(static_cast<float>(outSr));
        chain->applyTrackConfig(t);
        chains.push_back(std::move(chain));
    }

    // Map sourceId -> WavStreamReader (only WAV sources decoded directly in headless build;
    // MP3/M4A/FLAC use OS codecs / JUCE / LAME when SOUNDSLICE_ENABLE_JUCE / LAME are ON).
    std::map<std::string, std::unique_ptr<WavStreamReader>> readers;
    for (const auto& src : snapshot.sources) {
        if (src.format != "wav" || src.filePath.empty()) continue;
        auto r = std::make_unique<WavStreamReader>();
        std::string openErr;
        if (r->open(src.filePath, openErr)) {
            readers[src.id] = std::move(r);
        }
    }

    WavStreamWriter writer;
    std::string err;
    if (!writer.open(outputPath, outSr, outChannels, outBitDepth, err)) {
        return setError(SS_ERR_IO, err);
    }

    constexpr int64_t kBlockFrames = 2048;
    std::vector<float> masterL(kBlockFrames, 0.0f);
    std::vector<float> masterR(kBlockFrames, 0.0f);
    std::vector<float> trackL(kBlockFrames, 0.0f);
    std::vector<float> trackR(kBlockFrames, 0.0f);
    std::vector<float> clipBuf;
    std::vector<float> interleaved(static_cast<size_t>(kBlockFrames * outChannels), 0.0f);

    int64_t renderedFrames = 0;
    while (renderedFrames < totalFrames) {
        if (exportCancelled_.load(std::memory_order_acquire)) {
            writer.close();
            if (progressCb) progressCb(exportProgress_.load(), SS_ERR_CANCELLED, userData);
            return SS_ERR_CANCELLED;
        }

        const int64_t blockFrames = std::min(kBlockFrames, totalFrames - renderedFrames);
        std::fill(masterL.begin(), masterL.begin() + blockFrames, 0.0f);
        std::fill(masterR.begin(), masterR.begin() + blockFrames, 0.0f);

        const int64_t blockStartMs = (renderedFrames * 1000LL) / outSr;
        const int64_t blockEndMs = ((renderedFrames + blockFrames) * 1000LL) / outSr;

        for (size_t ti = 0; ti < snapshot.tracks.size(); ++ti) {
            const Track& track = snapshot.tracks[ti];
            if (track.muted) continue;
            if (anySolo && !track.solo) continue;

            std::fill(trackL.begin(), trackL.begin() + blockFrames, 0.0f);
            std::fill(trackR.begin(), trackR.begin() + blockFrames, 0.0f);
            bool hasAudio = false;

            for (const auto& clip : track.clips) {
                const int64_t clipStart = clip.timelineStartMs;
                const int64_t clipEnd = clip.timelineEndMs();
                if (clipEnd <= blockStartMs || clipStart >= blockEndMs) continue;

                auto rIt = readers.find(clip.sourceId);
                if (rIt == readers.end()) continue;
                WavStreamReader* reader = rIt->second.get();
                const auto& info = reader->info();

                const int64_t overlapStartMs = std::max(blockStartMs, clipStart);
                const int64_t overlapEndMs = std::min(blockEndMs, clipEnd);
                const int64_t dstOffset = ((overlapStartMs - blockStartMs) * outSr) / 1000LL;
                const int64_t srcOffsetFrames = (((clip.sourceInMs + (overlapStartMs - clipStart)) * info.sampleRate) / 1000LL);
                const int64_t framesNeeded = std::min<int64_t>(blockFrames - dstOffset,
                                                               ((overlapEndMs - overlapStartMs) * outSr) / 1000LL);
                if (framesNeeded <= 0) continue;

                const size_t neededSamples = static_cast<size_t>(framesNeeded * info.channels);
                if (clipBuf.size() < neededSamples) clipBuf.resize(neededSamples);
                const int64_t got = reader->readFrames(srcOffsetFrames, clipBuf.data(), framesNeeded);
                if (got <= 0) continue;

                hasAudio = true;
                const int64_t clipDurMs = std::max<int64_t>(1, clip.durationMs());
                for (int64_t f = 0; f < got; ++f) {
                    const int64_t dst = dstOffset + f;
                    if (dst < 0 || dst >= blockFrames) break;

                    float sL = clipBuf[static_cast<size_t>(f * info.channels)];
                    float sR = info.channels > 1 ? clipBuf[static_cast<size_t>(f * info.channels + 1)] : sL;

                    const int64_t relMs = (overlapStartMs - clipStart) + (f * 1000LL) / outSr;
                    float env = 1.0f;
                    if (clip.fadeInMs > 0 && relMs < clip.fadeInMs) {
                        const float t = static_cast<float>(relMs) / static_cast<float>(clip.fadeInMs);
                        env *= dsp::fadeGain(t, clip.fadeInCurve);
                    }
                    const int64_t fromEndMs = clipDurMs - relMs;
                    if (clip.fadeOutMs > 0 && fromEndMs < clip.fadeOutMs) {
                        const float t = static_cast<float>(std::max<int64_t>(0, fromEndMs)) / static_cast<float>(clip.fadeOutMs);
                        env *= dsp::fadeGain(t, clip.fadeOutCurve);
                    }

                    trackL[dst] += sL * env;
                    trackR[dst] += sR * env;
                }
            }

            if (!hasAudio) continue;

            chains[ti]->process(trackL.data(), trackR.data(), static_cast<int>(blockFrames));

            const float gain = dsp::dbToLinear(track.volumeDb);
            // Constant-power pan law
            const float angle = (std::clamp(track.pan, -1.0f, 1.0f) + 1.0f) * 0.7853981633974483f;
            const float panL = std::cos(angle) * gain;
            const float panR = std::sin(angle) * gain;

            for (int64_t f = 0; f < blockFrames; ++f) {
                masterL[f] += trackL[f] * panL;
                masterR[f] += trackR[f] * panR;
            }
        }

        for (int64_t f = 0; f < blockFrames; ++f) {
            if (outChannels == 1) {
                interleaved[f] = std::clamp(0.5f * (masterL[f] + masterR[f]), -1.0f, 1.0f);
            } else {
                interleaved[f * 2] = std::clamp(masterL[f], -1.0f, 1.0f);
                interleaved[f * 2 + 1] = std::clamp(masterR[f], -1.0f, 1.0f);
            }
        }

        if (!writer.writeFrames(interleaved.data(), blockFrames)) {
            writer.close();
            return setError(SS_ERR_IO, "Failed writing output audio frames.");
        }

        renderedFrames += blockFrames;
        const float prog = static_cast<float>(renderedFrames) / static_cast<float>(totalFrames);
        exportProgress_.store(prog, std::memory_order_release);
        if (progressCb) progressCb(prog, SS_OK, userData);
    }

    writer.close();
    exportProgress_.store(1.0f, std::memory_order_release);
    lastError_.clear();
    return SS_OK;
}

void Engine::drainCommandsRt() noexcept {
    AudioCommand cmd;
    while (cmdQueue_.pop(cmd)) {
        switch (cmd.type) {
            case AudioCommandType::Play:
                isPlaying_.store(true, std::memory_order_release);
                break;
            case AudioCommandType::Pause:
                isPlaying_.store(false, std::memory_order_release);
                break;
            case AudioCommandType::Seek:
                playheadSamples_.store((cmd.posMs * sampleRate_) / 1000LL, std::memory_order_release);
                break;
            case AudioCommandType::SetLoop:
                loopEnabled_.store(cmd.flag != 0, std::memory_order_release);
                loopStartMs_.store(cmd.posMs, std::memory_order_release);
                loopEndMs_.store(cmd.endMs, std::memory_order_release);
                break;
            case AudioCommandType::SetTrackGain:
                if (cmd.trackIndex >= 0 && cmd.trackIndex < kMaxSupportedTracks) {
                    rtTracks_[cmd.trackIndex].gainLin.store(cmd.value, std::memory_order_release);
                }
                break;
            case AudioCommandType::SetTrackPan:
                if (cmd.trackIndex >= 0 && cmd.trackIndex < kMaxSupportedTracks) {
                    rtTracks_[cmd.trackIndex].pan.store(cmd.value, std::memory_order_release);
                }
                break;
            case AudioCommandType::SetTrackMute:
                if (cmd.trackIndex >= 0 && cmd.trackIndex < kMaxSupportedTracks) {
                    rtTracks_[cmd.trackIndex].muted.store(cmd.flag != 0, std::memory_order_release);
                }
                break;
            case AudioCommandType::SetTrackSolo:
                if (cmd.trackIndex >= 0 && cmd.trackIndex < kMaxSupportedTracks) {
                    rtTracks_[cmd.trackIndex].solo.store(cmd.flag != 0, std::memory_order_release);
                }
                break;
        }
    }
}

int32_t Engine::processAudioBlock(const float* inputInterleaved,
                                  float* outputInterleaved,
                                  int32_t numFrames,
                                  int32_t numChannels) noexcept {
    // STRICT REAL-TIME CONTRACT: NO heap allocations, NO locks, NO disk I/O.
    if (!outputInterleaved || numFrames <= 0 || numChannels <= 0 || numChannels > 2) {
        return SS_ERR_INVALID_ARG;
    }

    drainCommandsRt();

    // Update input meter peak from live microphone buffer if supplied
    float inPeak = 0.0f;
    if (inputInterleaved) {
        const int32_t count = numFrames * numChannels;
        for (int32_t i = 0; i < count; ++i) {
            const float a = std::fabs(inputInterleaved[i]);
            if (a > inPeak) inPeak = a;
        }
    }
    inputPeak_.store(inPeak, std::memory_order_release);

    const int32_t frames = std::min(numFrames, kMaxRtBlockFrames);
    for (int32_t i = 0; i < frames; ++i) {
        rtMixL_[i] = 0.0f;
        rtMixR_[i] = 0.0f;
    }

    float peakL = 0.0f;
    float peakR = 0.0f;
    if (isPlaying_.load(std::memory_order_acquire)) {
        const int64_t pos = playheadSamples_.load(std::memory_order_acquire);
        int64_t nextPos = pos + numFrames;
        if (loopEnabled_.load(std::memory_order_acquire)) {
            const int64_t loopEndSamples = (loopEndMs_.load(std::memory_order_acquire) * sampleRate_) / 1000LL;
            const int64_t loopStartSamples = (loopStartMs_.load(std::memory_order_acquire) * sampleRate_) / 1000LL;
            if (loopEndSamples > loopStartSamples && nextPos >= loopEndSamples) {
                nextPos = loopStartSamples;
            }
        }
        playheadSamples_.store(nextPos, std::memory_order_release);
    }

    for (int32_t i = 0; i < numFrames; ++i) {
        const float l = (i < frames) ? rtMixL_[i] : 0.0f;
        const float r = (i < frames) ? rtMixR_[i] : 0.0f;
        if (std::fabs(l) > peakL) peakL = std::fabs(l);
        if (std::fabs(r) > peakR) peakR = std::fabs(r);
        if (numChannels == 1) {
            outputInterleaved[i] = 0.5f * (l + r);
        } else {
            outputInterleaved[i * 2] = l;
            outputInterleaved[i * 2 + 1] = r;
        }
    }

    masterPeakL_.store(peakL, std::memory_order_release);
    masterPeakR_.store(peakR, std::memory_order_release);
    return SS_OK;
}

} // namespace soundslice
