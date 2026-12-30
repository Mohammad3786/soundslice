#ifndef SOUNDSLICE_TYPES_HPP
#define SOUNDSLICE_TYPES_HPP

#include "soundslice_engine.h"

#include <cstdint>
#include <string>
#include <vector>

namespace soundslice {

constexpr int kSchemaVersion = 1;
constexpr int kDefaultUndoLimit = 200; // Exceeds PRD requirement of >= 100 steps
constexpr int kMaxFreeTracks = 4;
constexpr int kMaxSupportedTracks = 8;

enum class FadeCurve : int32_t {
    Linear = SS_FADE_LINEAR,
    EqualPower = SS_FADE_EQUAL_POWER
};

enum class EffectType : int32_t {
    Gain = SS_EFFECT_GAIN,
    Normalize = SS_EFFECT_NORMALIZE,
    Eq5 = SS_EFFECT_EQ5,
    Compressor = SS_EFFECT_COMPRESSOR,
    Reverb = SS_EFFECT_REVERB,
    Echo = SS_EFFECT_ECHO
};

struct Effect {
    EffectType type = EffectType::Gain;
    bool enabled = false;
    std::vector<float> params;
    // Parameter layouts:
    // Gain:       [gainDb (-24..+24)]
    // Normalize:  [targetPeakDb (-12..0)]
    // Eq5:        [60HzDb, 250HzDb, 1kHzDb, 4kHzDb, 12kHzDb] (-12..+12)
    // Compressor: [thresholdDb (-40..0), ratio (1..12), attackMs (1..100), releaseMs (20..500), makeupDb (0..18)]
    // Reverb:     [roomSize (0..1), damping (0..1), wet (0..1)]
    // Echo:       [delayMs (40..1000), feedback (0..0.9), wet (0..1)]

    static Effect makeDefault(EffectType t) {
        Effect e;
        e.type = t;
        e.enabled = false;
        switch (t) {
            case EffectType::Gain:
                e.params = {0.0f};
                break;
            case EffectType::Normalize:
                e.params = {-0.5f};
                break;
            case EffectType::Eq5:
                e.params = {0.0f, 0.0f, 0.0f, 0.0f, 0.0f};
                break;
            case EffectType::Compressor:
                e.params = {-18.0f, 3.0f, 10.0f, 120.0f, 2.0f};
                break;
            case EffectType::Reverb:
                e.params = {0.45f, 0.4f, 0.2f};
                break;
            case EffectType::Echo:
                e.params = {260.0f, 0.35f, 0.2f};
                break;
        }
        return e;
    }
};

struct Source {
    std::string id;
    std::string filePath;
    std::string format; // "wav", "mp3", "m4a", "flac"
    int64_t durationMs = 0;
    int32_t sampleRate = 44100;
    int32_t channels = 2;
    std::string peakCachePath;
};

struct Clip {
    std::string id;
    std::string sourceId;
    int64_t timelineStartMs = 0;
    int64_t sourceInMs = 0;
    int64_t sourceOutMs = 0;
    int64_t fadeInMs = 0;
    int64_t fadeOutMs = 0;
    FadeCurve fadeInCurve = FadeCurve::Linear;
    FadeCurve fadeOutCurve = FadeCurve::EqualPower;

    int64_t durationMs() const {
        return sourceOutMs > sourceInMs ? (sourceOutMs - sourceInMs) : 0;
    }

    int64_t timelineEndMs() const {
        return timelineStartMs + durationMs();
    }
};

struct Track {
    std::string id;
    std::string name;
    int32_t order = 0;
    float volumeDb = 0.0f; // -60..+6 dB
    float pan = 0.0f;      // -1.0 (L) .. +1.0 (R)
    bool muted = false;
    bool solo = false;
    bool armed = false;
    bool bypassEffects = false;
    float speedRatio = 1.0f;      // 0.5 .. 2.0
    float pitchSemitones = 0.0f;  // -12 .. +12
    std::vector<Effect> effectChain;
    std::vector<Clip> clips;

    Track() {
        effectChain.push_back(Effect::makeDefault(EffectType::Gain));
        effectChain.push_back(Effect::makeDefault(EffectType::Normalize));
        effectChain.push_back(Effect::makeDefault(EffectType::Eq5));
        effectChain.push_back(Effect::makeDefault(EffectType::Compressor));
        effectChain.push_back(Effect::makeDefault(EffectType::Reverb));
        effectChain.push_back(Effect::makeDefault(EffectType::Echo));
    }

    Effect* findEffect(EffectType t) {
        for (auto& fx : effectChain) {
            if (fx.type == t) return &fx;
        }
        return nullptr;
    }

    const Effect* findEffect(EffectType t) const {
        for (const auto& fx : effectChain) {
            if (fx.type == t) return &fx;
        }
        return nullptr;
    }
};

struct EditAction {
    std::string type;
    std::string beforeJson;
    std::string afterJson;
    int64_t timestampMs = 0;
};

struct Project {
    std::string id;
    std::string name = "Untitled Project";
    int32_t sampleRate = 44100;
    int64_t createdMs = 0;
    int64_t modifiedMs = 0;
    int32_t schemaVersion = kSchemaVersion;
    int32_t latencyOffsetMs = 0;
    std::vector<Source> sources;
    std::vector<Track> tracks;
    std::vector<EditAction> undoStack;
    std::vector<EditAction> redoStack;

    int64_t totalDurationMs() const {
        int64_t maxEnd = 0;
        for (const auto& t : tracks) {
            for (const auto& c : t.clips) {
                const int64_t end = c.timelineEndMs();
                if (end > maxEnd) maxEnd = end;
            }
        }
        return maxEnd;
    }

    Track* findTrack(const std::string& trackId) {
        for (auto& t : tracks) {
            if (t.id == trackId) return &t;
        }
        return nullptr;
    }

    const Track* findTrack(const std::string& trackId) const {
        for (const auto& t : tracks) {
            if (t.id == trackId) return &t;
        }
        return nullptr;
    }

    Source* findSource(const std::string& sourceId) {
        for (auto& s : sources) {
            if (s.id == sourceId) return &s;
        }
        return nullptr;
    }

    const Source* findSource(const std::string& sourceId) const {
        for (const auto& s : sources) {
            if (s.id == sourceId) return &s;
        }
        return nullptr;
    }
};

inline const char* effectTypeToString(EffectType t) {
    switch (t) {
        case EffectType::Gain: return "gain";
        case EffectType::Normalize: return "normalize";
        case EffectType::Eq5: return "eq5";
        case EffectType::Compressor: return "compressor";
        case EffectType::Reverb: return "reverb";
        case EffectType::Echo: return "echo";
    }
    return "gain";
}

inline EffectType effectTypeFromString(const std::string& s) {
    if (s == "normalize") return EffectType::Normalize;
    if (s == "eq5") return EffectType::Eq5;
    if (s == "compressor") return EffectType::Compressor;
    if (s == "reverb") return EffectType::Reverb;
    if (s == "echo") return EffectType::Echo;
    return EffectType::Gain;
}

} // namespace soundslice

#endif // SOUNDSLICE_TYPES_HPP
