#ifndef SOUNDSLICE_DSP_HPP
#define SOUNDSLICE_DSP_HPP

#include "types.hpp"

#include <cmath>
#include <cstdint>
#include <vector>

namespace soundslice {
namespace dsp {

inline float dbToLinear(float db) noexcept {
    return std::pow(10.0f, db / 20.0f);
}

inline float linearToDb(float lin) noexcept {
    const float clamped = lin < 1e-6f ? 1e-6f : lin;
    return 20.0f * std::log10(clamped);
}

/* Linear and equal-power fade gain in [0, 1] for normalized position t in [0, 1]. */
inline float fadeGain(float t, FadeCurve curve) noexcept {
    if (t <= 0.0f) return 0.0f;
    if (t >= 1.0f) return 1.0f;
    if (curve == FadeCurve::EqualPower) {
        constexpr float kHalfPi = 1.5707963267948966f;
        return std::sin(t * kHalfPi);
    }
    return t;
}

/* Stereo biquad filter (DF2T) with zero allocations during process(). */
struct Biquad {
    float b0 = 1.0f, b1 = 0.0f, b2 = 0.0f;
    float a1 = 0.0f, a2 = 0.0f;
    float z1[2] = {0.0f, 0.0f};
    float z2[2] = {0.0f, 0.0f};

    void reset() noexcept {
        z1[0] = z1[1] = 0.0f;
        z2[0] = z2[1] = 0.0f;
    }

    void setPeaking(float sampleRate, float freqHz, float q, float gainDb) noexcept;
    void setLowShelf(float sampleRate, float freqHz, float slope, float gainDb) noexcept;
    void setHighShelf(float sampleRate, float freqHz, float slope, float gainDb) noexcept;

    inline float processSample(float x, int ch) noexcept {
        const float y = b0 * x + z1[ch];
        z1[ch] = b1 * x - a1 * y + z2[ch];
        z2[ch] = b2 * x - a2 * y;
        return y;
    }
};

/* 5-band EQ: 60 Hz low shelf, 250 Hz, 1 kHz, 4 kHz peaking, 12 kHz high shelf. */
class Eq5Processor {
public:
    void prepare(float sampleRate) noexcept;
    void updateGains(const float gainsDb[5]) noexcept;
    void reset() noexcept;
    void process(float* left, float* right, int numFrames) noexcept;

private:
    float sampleRate_ = 44100.0f;
    float lastGains_[5] = {0.0f, 0.0f, 0.0f, 0.0f, 0.0f};
    Biquad bands_[5];
};

class CompressorProcessor {
public:
    void prepare(float sampleRate) noexcept;
    void setParams(float thresholdDb, float ratio, float attackMs, float releaseMs, float makeupDb) noexcept;
    void reset() noexcept;
    void process(float* left, float* right, int numFrames) noexcept;

private:
    float sampleRate_ = 44100.0f;
    float thresholdDb_ = -18.0f;
    float ratio_ = 3.0f;
    float attackCoeff_ = 0.0f;
    float releaseCoeff_ = 0.0f;
    float makeupLin_ = 1.0f;
    float envelope_ = 0.0f;
};

/* Lightweight Schroeder/comb-allpass stereo reverb with pre-allocated delay lines. */
class ReverbProcessor {
public:
    void prepare(float sampleRate);
    void setParams(float roomSize, float damping, float wet) noexcept;
    void reset() noexcept;
    void process(float* left, float* right, int numFrames) noexcept;

private:
    struct Comb {
        std::vector<float> buf;
        size_t idx = 0;
        float filterStore = 0.0f;
    };
    struct Allpass {
        std::vector<float> buf;
        size_t idx = 0;
    };

    float roomSize_ = 0.45f;
    float damping_ = 0.4f;
    float wet_ = 0.2f;
    Comb combsL_[4];
    Comb combsR_[4];
    Allpass apL_[2];
    Allpass apR_[2];
};

/* Stereo delay echo with pre-allocated circular buffer (max 1.5s). */
class EchoProcessor {
public:
    void prepare(float sampleRate);
    void setParams(float delayMs, float feedback, float wet) noexcept;
    void reset() noexcept;
    void process(float* left, float* right, int numFrames) noexcept;

private:
    float sampleRate_ = 44100.0f;
    std::vector<float> bufL_;
    std::vector<float> bufR_;
    size_t writeIdx_ = 0;
    size_t delaySamples_ = 11025;
    float feedback_ = 0.35f;
    float wet_ = 0.2f;
};

/* Per-track real-time effect chain (pre-allocated, no allocations in process). */
class TrackDspChain {
public:
    void prepare(float sampleRate);
    void reset() noexcept;
    void applyTrackConfig(const Track& track) noexcept;
    void process(float* left, float* right, int numFrames) noexcept;

private:
    bool bypass_ = false;
    bool gainEnabled_ = false;
    float gainLin_ = 1.0f;
    bool normEnabled_ = false;
    float normGainLin_ = 1.0f;
    bool eqEnabled_ = false;
    bool compEnabled_ = false;
    bool reverbEnabled_ = false;
    bool echoEnabled_ = false;

    Eq5Processor eq_;
    CompressorProcessor comp_;
    ReverbProcessor reverb_;
    EchoProcessor echo_;
};

/* Compute peak normalization gain in dB for a float buffer. */
float computeNormalizeGainDb(const float* samples, size_t count, float targetPeakDb = -0.5f) noexcept;

/*
 * Independent speed (0.5x..2.0x) and pitch (-12..+12 semitones) processor.
 * Uses WSOLA overlap-add time-stretching plus linear/cubic resampling so speed
 * and pitch can be varied independently. Interface is designed so a licensed
 * library (e.g. Signalsmith Stretch or SoundTouch) can be dropped in after
 * listening tests as specified in the TRD.
 */
void applySpeedAndPitch(const std::vector<float>& inLeft,
                        const std::vector<float>& inRight,
                        float speedRatio,
                        float pitchSemitones,
                        float sampleRate,
                        std::vector<float>& outLeft,
                        std::vector<float>& outRight);

} // namespace dsp
} // namespace soundslice

#endif // SOUNDSLICE_DSP_HPP
