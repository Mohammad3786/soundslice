#include "soundslice/dsp.hpp"

#include <algorithm>
#include <cmath>

namespace soundslice {
namespace dsp {

namespace {
constexpr float kPi = 3.14159265358979323846f;
constexpr float kTwoPi = 6.28318530717958647692f;
} // namespace

void Biquad::setPeaking(float sampleRate, float freqHz, float q, float gainDb) noexcept {
    const float clampedFreq = std::clamp(freqHz, 20.0f, sampleRate * 0.45f);
    const float A = std::pow(10.0f, gainDb / 40.0f);
    const float omega = kTwoPi * clampedFreq / sampleRate;
    const float sn = std::sin(omega);
    const float cs = std::cos(omega);
    const float alpha = sn / (2.0f * std::max(0.1f, q));

    const float a0 = 1.0f + alpha / A;
    b0 = (1.0f + alpha * A) / a0;
    b1 = (-2.0f * cs) / a0;
    b2 = (1.0f - alpha * A) / a0;
    a1 = (-2.0f * cs) / a0;
    a2 = (1.0f - alpha / A) / a0;
}

void Biquad::setLowShelf(float sampleRate, float freqHz, float slope, float gainDb) noexcept {
    const float clampedFreq = std::clamp(freqHz, 20.0f, sampleRate * 0.45f);
    const float A = std::pow(10.0f, gainDb / 40.0f);
    const float omega = kTwoPi * clampedFreq / sampleRate;
    const float sn = std::sin(omega);
    const float cs = std::cos(omega);
    const float alpha = sn / 2.0f * std::sqrt((A + 1.0f / A) * (1.0f / std::max(0.1f, slope) - 1.0f) + 2.0f);
    const float sqrtA2Alpha = 2.0f * std::sqrt(A) * alpha;

    const float a0 = (A + 1.0f) + (A - 1.0f) * cs + sqrtA2Alpha;
    b0 = (A * ((A + 1.0f) - (A - 1.0f) * cs + sqrtA2Alpha)) / a0;
    b1 = (2.0f * A * ((A - 1.0f) - (A + 1.0f) * cs)) / a0;
    b2 = (A * ((A + 1.0f) - (A - 1.0f) * cs - sqrtA2Alpha)) / a0;
    a1 = (-2.0f * ((A - 1.0f) + (A + 1.0f) * cs)) / a0;
    a2 = ((A + 1.0f) + (A - 1.0f) * cs - sqrtA2Alpha) / a0;
}

void Biquad::setHighShelf(float sampleRate, float freqHz, float slope, float gainDb) noexcept {
    const float clampedFreq = std::clamp(freqHz, 20.0f, sampleRate * 0.45f);
    const float A = std::pow(10.0f, gainDb / 40.0f);
    const float omega = kTwoPi * clampedFreq / sampleRate;
    const float sn = std::sin(omega);
    const float cs = std::cos(omega);
    const float alpha = sn / 2.0f * std::sqrt((A + 1.0f / A) * (1.0f / std::max(0.1f, slope) - 1.0f) + 2.0f);
    const float sqrtA2Alpha = 2.0f * std::sqrt(A) * alpha;

    const float a0 = (A + 1.0f) - (A - 1.0f) * cs + sqrtA2Alpha;
    b0 = (A * ((A + 1.0f) + (A - 1.0f) * cs + sqrtA2Alpha)) / a0;
    b1 = (-2.0f * A * ((A - 1.0f) + (A + 1.0f) * cs)) / a0;
    b2 = (A * ((A + 1.0f) + (A - 1.0f) * cs - sqrtA2Alpha)) / a0;
    a1 = (2.0f * ((A - 1.0f) - (A + 1.0f) * cs)) / a0;
    a2 = ((A + 1.0f) - (A - 1.0f) * cs - sqrtA2Alpha) / a0;
}

// ---------- Eq5Processor ----------
void Eq5Processor::prepare(float sampleRate) noexcept {
    sampleRate_ = std::max(8000.0f, sampleRate);
    const float zeros[5] = {0.0f, 0.0f, 0.0f, 0.0f, 0.0f};
    for (int i = 0; i < 5; ++i) lastGains_[i] = 999.0f;
    updateGains(zeros);
    reset();
}

void Eq5Processor::updateGains(const float gainsDb[5]) noexcept {
    static constexpr float kFreqs[5] = {60.0f, 250.0f, 1000.0f, 4000.0f, 12000.0f};
    for (int i = 0; i < 5; ++i) {
        const float g = std::clamp(gainsDb[i], -12.0f, 12.0f);
        if (std::fabs(g - lastGains_[i]) > 1e-4f) {
            lastGains_[i] = g;
            if (i == 0) bands_[i].setLowShelf(sampleRate_, kFreqs[i], 0.9f, g);
            else if (i == 4) bands_[i].setHighShelf(sampleRate_, kFreqs[i], 0.9f, g);
            else bands_[i].setPeaking(sampleRate_, kFreqs[i], 1.1f, g);
        }
    }
}

void Eq5Processor::reset() noexcept {
    for (int i = 0; i < 5; ++i) bands_[i].reset();
}

void Eq5Processor::process(float* left, float* right, int numFrames) noexcept {
    for (int i = 0; i < numFrames; ++i) {
        float l = left[i];
        float r = right[i];
        for (int b = 0; b < 5; ++b) {
            l = bands_[b].processSample(l, 0);
            r = bands_[b].processSample(r, 1);
        }
        left[i] = l;
        right[i] = r;
    }
}

// ---------- CompressorProcessor ----------
void CompressorProcessor::prepare(float sampleRate) noexcept {
    sampleRate_ = std::max(8000.0f, sampleRate);
    setParams(-18.0f, 3.0f, 10.0f, 120.0f, 2.0f);
    reset();
}

void CompressorProcessor::setParams(float thresholdDb,
                                    float ratio,
                                    float attackMs,
                                    float releaseMs,
                                    float makeupDb) noexcept {
    thresholdDb_ = std::clamp(thresholdDb, -40.0f, 0.0f);
    ratio_ = std::clamp(ratio, 1.0f, 20.0f);
    const float attSec = std::clamp(attackMs, 0.5f, 200.0f) * 0.001f;
    const float relSec = std::clamp(releaseMs, 5.0f, 1000.0f) * 0.001f;
    attackCoeff_ = std::exp(-1.0f / (attSec * sampleRate_));
    releaseCoeff_ = std::exp(-1.0f / (relSec * sampleRate_));
    makeupLin_ = dbToLinear(std::clamp(makeupDb, -12.0f, 24.0f));
}

void CompressorProcessor::reset() noexcept {
    envelope_ = 0.0f;
}

void CompressorProcessor::process(float* left, float* right, int numFrames) noexcept {
    for (int i = 0; i < numFrames; ++i) {
        const float detector = std::max(std::fabs(left[i]), std::fabs(right[i]));
        if (detector > envelope_) {
            envelope_ = attackCoeff_ * envelope_ + (1.0f - attackCoeff_) * detector;
        } else {
            envelope_ = releaseCoeff_ * envelope_ + (1.0f - releaseCoeff_) * detector;
        }
        const float envDb = linearToDb(envelope_);
        float gainDb = 0.0f;
        if (envDb > thresholdDb_) {
            gainDb = (thresholdDb_ + (envDb - thresholdDb_) / ratio_) - envDb;
        }
        const float gain = dbToLinear(gainDb) * makeupLin_;
        left[i] *= gain;
        right[i] *= gain;
    }
}

// ---------- ReverbProcessor ----------
void ReverbProcessor::prepare(float sampleRate) {
    const float scale = std::max(8000.0f, sampleRate) / 44100.0f;
    static constexpr int kCombLenL[4] = {1116, 1188, 1277, 1356};
    static constexpr int kCombLenR[4] = {1139, 1211, 1300, 1379};
    static constexpr int kApLenL[2] = {556, 441};
    static constexpr int kApLenR[2] = {579, 464};

    for (int i = 0; i < 4; ++i) {
        combsL_[i].buf.assign(std::max(16, static_cast<int>(kCombLenL[i] * scale)), 0.0f);
        combsR_[i].buf.assign(std::max(16, static_cast<int>(kCombLenR[i] * scale)), 0.0f);
        combsL_[i].idx = combsR_[i].idx = 0;
        combsL_[i].filterStore = combsR_[i].filterStore = 0.0f;
    }
    for (int i = 0; i < 2; ++i) {
        apL_[i].buf.assign(std::max(16, static_cast<int>(kApLenL[i] * scale)), 0.0f);
        apR_[i].buf.assign(std::max(16, static_cast<int>(kApLenR[i] * scale)), 0.0f);
        apL_[i].idx = apR_[i].idx = 0;
    }
}

void ReverbProcessor::setParams(float roomSize, float damping, float wet) noexcept {
    roomSize_ = std::clamp(roomSize, 0.0f, 0.98f);
    damping_ = std::clamp(damping, 0.0f, 0.95f);
    wet_ = std::clamp(wet, 0.0f, 1.0f);
}

void ReverbProcessor::reset() noexcept {
    for (int i = 0; i < 4; ++i) {
        std::fill(combsL_[i].buf.begin(), combsL_[i].buf.end(), 0.0f);
        std::fill(combsR_[i].buf.begin(), combsR_[i].buf.end(), 0.0f);
        combsL_[i].idx = combsR_[i].idx = 0;
        combsL_[i].filterStore = combsR_[i].filterStore = 0.0f;
    }
    for (int i = 0; i < 2; ++i) {
        std::fill(apL_[i].buf.begin(), apL_[i].buf.end(), 0.0f);
        std::fill(apR_[i].buf.begin(), apR_[i].buf.end(), 0.0f);
        apL_[i].idx = apR_[i].idx = 0;
    }
}

void ReverbProcessor::process(float* left, float* right, int numFrames) noexcept {
    if (wet_ <= 1e-4f || combsL_[0].buf.empty()) return;
    const float feedback = 0.28f + 0.68f * roomSize_;
    const float damp1 = damping_ * 0.4f;
    const float damp2 = 1.0f - damp1;
    const float dry = 1.0f - wet_ * 0.5f;

    for (int n = 0; n < numFrames; ++n) {
        const float inL = left[n];
        const float inR = right[n];
        const float monoIn = (inL + inR) * 0.015f;
        float outL = 0.0f;
        float outR = 0.0f;

        for (int c = 0; c < 4; ++c) {
            auto& cl = combsL_[c];
            float yL = cl.buf[cl.idx];
            cl.filterStore = yL * damp2 + cl.filterStore * damp1;
            cl.buf[cl.idx] = monoIn + cl.filterStore * feedback;
            if (++cl.idx >= cl.buf.size()) cl.idx = 0;
            outL += yL;

            auto& cr = combsR_[c];
            float yR = cr.buf[cr.idx];
            cr.filterStore = yR * damp2 + cr.filterStore * damp1;
            cr.buf[cr.idx] = monoIn + cr.filterStore * feedback;
            if (++cr.idx >= cr.buf.size()) cr.idx = 0;
            outR += yR;
        }

        for (int a = 0; a < 2; ++a) {
            auto& al = apL_[a];
            float bufOutL = al.buf[al.idx];
            al.buf[al.idx] = outL + bufOutL * 0.5f;
            outL = bufOutL - outL;
            if (++al.idx >= al.buf.size()) al.idx = 0;

            auto& ar = apR_[a];
            float bufOutR = ar.buf[ar.idx];
            ar.buf[ar.idx] = outR + bufOutR * 0.5f;
            outR = bufOutR - outR;
            if (++ar.idx >= ar.buf.size()) ar.idx = 0;
        }

        left[n] = inL * dry + outL * wet_;
        right[n] = inR * dry + outR * wet_;
    }
}

// ---------- EchoProcessor ----------
void EchoProcessor::prepare(float sampleRate) {
    sampleRate_ = std::max(8000.0f, sampleRate);
    const size_t maxSamples = static_cast<size_t>(sampleRate_ * 1.5f) + 1;
    bufL_.assign(maxSamples, 0.0f);
    bufR_.assign(maxSamples, 0.0f);
    writeIdx_ = 0;
    setParams(260.0f, 0.35f, 0.2f);
}

void EchoProcessor::setParams(float delayMs, float feedback, float wet) noexcept {
    if (bufL_.empty()) return;
    const float clampedMs = std::clamp(delayMs, 20.0f, 1200.0f);
    delaySamples_ = std::clamp(static_cast<size_t>(clampedMs * 0.001f * sampleRate_),
                               static_cast<size_t>(1), bufL_.size() - 1);
    feedback_ = std::clamp(feedback, 0.0f, 0.9f);
    wet_ = std::clamp(wet, 0.0f, 1.0f);
}

void EchoProcessor::reset() noexcept {
    std::fill(bufL_.begin(), bufL_.end(), 0.0f);
    std::fill(bufR_.begin(), bufR_.end(), 0.0f);
    writeIdx_ = 0;
}

void EchoProcessor::process(float* left, float* right, int numFrames) noexcept {
    if (wet_ <= 1e-4f || bufL_.empty()) return;
    const size_t bufSize = bufL_.size();
    for (int i = 0; i < numFrames; ++i) {
        const size_t readIdx = (writeIdx_ + bufSize - delaySamples_) % bufSize;
        const float dl = bufL_[readIdx];
        const float dr = bufR_[readIdx];
        const float inL = left[i];
        const float inR = right[i];
        bufL_[writeIdx_] = std::clamp(inL + dl * feedback_, -4.0f, 4.0f);
        bufR_[writeIdx_] = std::clamp(inR + dr * feedback_, -4.0f, 4.0f);
        if (++writeIdx_ >= bufSize) writeIdx_ = 0;
        left[i] = inL + dl * wet_;
        right[i] = inR + dr * wet_;
    }
}

// ---------- TrackDspChain ----------
void TrackDspChain::prepare(float sampleRate) {
    eq_.prepare(sampleRate);
    comp_.prepare(sampleRate);
    reverb_.prepare(sampleRate);
    echo_.prepare(sampleRate);
}

void TrackDspChain::reset() noexcept {
    eq_.reset();
    comp_.reset();
    reverb_.reset();
    echo_.reset();
}

void TrackDspChain::applyTrackConfig(const Track& track) noexcept {
    bypass_ = track.bypassEffects;
    gainEnabled_ = false;
    normEnabled_ = false;
    eqEnabled_ = false;
    compEnabled_ = false;
    reverbEnabled_ = false;
    echoEnabled_ = false;

    for (const auto& fx : track.effectChain) {
        switch (fx.type) {
            case EffectType::Gain:
                gainEnabled_ = fx.enabled;
                if (!fx.params.empty()) gainLin_ = dbToLinear(std::clamp(fx.params[0], -24.0f, 24.0f));
                break;
            case EffectType::Normalize:
                normEnabled_ = fx.enabled;
                break;
            case EffectType::Eq5:
                eqEnabled_ = fx.enabled;
                if (fx.params.size() >= 5) {
                    const float g[5] = {fx.params[0], fx.params[1], fx.params[2], fx.params[3], fx.params[4]};
                    eq_.updateGains(g);
                }
                break;
            case EffectType::Compressor:
                compEnabled_ = fx.enabled;
                if (fx.params.size() >= 5) {
                    comp_.setParams(fx.params[0], fx.params[1], fx.params[2], fx.params[3], fx.params[4]);
                }
                break;
            case EffectType::Reverb:
                reverbEnabled_ = fx.enabled;
                if (fx.params.size() >= 3) {
                    reverb_.setParams(fx.params[0], fx.params[1], fx.params[2]);
                }
                break;
            case EffectType::Echo:
                echoEnabled_ = fx.enabled;
                if (fx.params.size() >= 3) {
                    echo_.setParams(fx.params[0], fx.params[1], fx.params[2]);
                }
                break;
        }
    }
}

void TrackDspChain::process(float* left, float* right, int numFrames) noexcept {
    if (bypass_) return;

    if (gainEnabled_) {
        for (int i = 0; i < numFrames; ++i) {
            left[i] *= gainLin_;
            right[i] *= gainLin_;
        }
    }
    if (eqEnabled_) eq_.process(left, right, numFrames);
    if (compEnabled_) comp_.process(left, right, numFrames);
    if (reverbEnabled_) reverb_.process(left, right, numFrames);
    if (echoEnabled_) echo_.process(left, right, numFrames);

    // Silence unused norm field warning while keeping room for offline pre-pass gain
    (void)normEnabled_;
    (void)normGainLin_;
}

float computeNormalizeGainDb(const float* samples, size_t count, float targetPeakDb) noexcept {
    float peak = 0.0f;
    for (size_t i = 0; i < count; ++i) {
        const float a = std::fabs(samples[i]);
        if (a > peak) peak = a;
    }
    if (peak < 1e-6f) return 0.0f;
    const float targetLin = dbToLinear(std::clamp(targetPeakDb, -24.0f, 0.0f));
    return std::clamp(linearToDb(targetLin / peak), -24.0f, 24.0f);
}

} // namespace dsp
} // namespace soundslice
