#include "soundslice/dsp.hpp"

#include <algorithm>
#include <cmath>
#include <vector>

namespace soundslice {
namespace dsp {

namespace {

constexpr float kTwoPi = 6.28318530717958647692f;

void linearResampleStereo(const std::vector<float>& inL,
                          const std::vector<float>& inR,
                          double rateRatio,
                          std::vector<float>& outL,
                          std::vector<float>& outR) {
    if (inL.empty() || rateRatio <= 0.0) {
        outL.clear();
        outR.clear();
        return;
    }
    const size_t outFrames = std::max<size_t>(1, static_cast<size_t>(std::llround(inL.size() / rateRatio)));
    outL.resize(outFrames);
    outR.resize(outFrames);
    const size_t maxIdx = inL.size() - 1;
    for (size_t i = 0; i < outFrames; ++i) {
        const double srcPos = i * rateRatio;
        const size_t idx = std::min<size_t>(static_cast<size_t>(srcPos), maxIdx);
        const size_t next = std::min<size_t>(idx + 1, maxIdx);
        const float frac = static_cast<float>(srcPos - idx);
        outL[i] = inL[idx] + (inL[next] - inL[idx]) * frac;
        outR[i] = inR[idx] + (inR[next] - inR[idx]) * frac;
    }
}

/*
 * Overlap-add WSOLA time-stretcher.
 * Stretch factor > 1.0 makes audio longer (slower).
 * Stretch factor < 1.0 makes audio shorter (faster).
 */
void wsolaTimeStretch(const std::vector<float>& inL,
                      const std::vector<float>& inR,
                      double stretchFactor,
                      float sampleRate,
                      std::vector<float>& outL,
                      std::vector<float>& outR) {
    const size_t inLen = inL.size();
    if (inLen == 0) {
        outL.clear();
        outR.clear();
        return;
    }
    if (std::fabs(stretchFactor - 1.0) < 1e-3 || inLen < 2048) {
        outL = inL;
        outR = inR;
        return;
    }

    const size_t winSize = std::clamp<size_t>(static_cast<size_t>(sampleRate * 0.040f), 512, 4096);
    const size_t synthHop = winSize / 2;
    const double analysisHop = synthHop / stretchFactor;
    const size_t searchRadius = winSize / 4;
    const size_t outLen = std::max<size_t>(winSize, static_cast<size_t>(std::llround(inLen * stretchFactor)));

    outL.assign(outLen + winSize, 0.0f);
    outR.assign(outLen + winSize, 0.0f);
    std::vector<float> winSum(outLen + winSize, 0.0f);

    std::vector<float> hann(winSize);
    for (size_t i = 0; i < winSize; ++i) {
        hann[i] = 0.5f * (1.0f - std::cos(kTwoPi * static_cast<float>(i) / static_cast<float>(winSize)));
    }

    size_t writePos = 0;
    double nominalRead = 0.0;
    size_t prevEnd = 0;

    while (writePos + winSize < outL.size() && static_cast<size_t>(nominalRead) + winSize <= inLen) {
        size_t bestRead = static_cast<size_t>(nominalRead);
        if (writePos > 0 && prevEnd + synthHop <= inLen) {
            // Find phase-coherent splice offset via normalized dot product
            const size_t base = static_cast<size_t>(nominalRead);
            const size_t lo = base > searchRadius ? base - searchRadius : 0;
            const size_t hi = std::min(inLen - winSize, base + searchRadius);
            double bestCorr = -1e30;
            for (size_t cand = lo; cand <= hi; cand += 8) {
                double corr = 0.0;
                for (size_t k = 0; k < synthHop; k += 4) {
                    const size_t refIdx = std::min(inLen - 1, prevEnd + k);
                    corr += static_cast<double>(inL[refIdx]) * inL[cand + k];
                }
                if (corr > bestCorr) {
                    bestCorr = corr;
                    bestRead = cand;
                }
            }
        }

        for (size_t i = 0; i < winSize; ++i) {
            const float w = hann[i];
            outL[writePos + i] += inL[bestRead + i] * w;
            outR[writePos + i] += inR[bestRead + i] * w;
            winSum[writePos + i] += w;
        }

        prevEnd = bestRead + synthHop;
        writePos += synthHop;
        nominalRead += analysisHop;
    }

    outL.resize(outLen);
    outR.resize(outLen);
    for (size_t i = 0; i < outLen; ++i) {
        if (winSum[i] > 1e-4f) {
            outL[i] /= winSum[i];
            outR[i] /= winSum[i];
        }
    }
}

} // namespace

void applySpeedAndPitch(const std::vector<float>& inLeft,
                        const std::vector<float>& inRight,
                        float speedRatio,
                        float pitchSemitones,
                        float sampleRate,
                        std::vector<float>& outLeft,
                        std::vector<float>& outRight) {
    const float clampedSpeed = std::clamp(speedRatio, 0.5f, 2.0f);
    const float clampedPitch = std::clamp(pitchSemitones, -12.0f, 12.0f);
    const double pitchRatio = std::pow(2.0, clampedPitch / 12.0);

    if (std::fabs(clampedSpeed - 1.0f) < 1e-3f && std::fabs(clampedPitch) < 1e-3f) {
        outLeft = inLeft;
        outRight = inRight;
        return;
    }

    // Step 1: Time-stretch to compensate for pitch resampling plus target speed.
    // Resampling by pitchRatio scales duration by (1 / pitchRatio).
    // Desired final duration is (inLen / clampedSpeed).
    // So time-stretch factor = pitchRatio / clampedSpeed.
    const double stretchFactor = pitchRatio / static_cast<double>(clampedSpeed);
    std::vector<float> stretchedL;
    std::vector<float> stretchedR;
    wsolaTimeStretch(inLeft, inRight, stretchFactor, sampleRate, stretchedL, stretchedR);

    // Step 2: Resample to achieve target pitch shift without changing target duration.
    if (std::fabs(pitchRatio - 1.0) < 1e-3) {
        outLeft = std::move(stretchedL);
        outRight = std::move(stretchedR);
    } else {
        linearResampleStereo(stretchedL, stretchedR, pitchRatio, outLeft, outRight);
    }
}

} // namespace dsp
} // namespace soundslice
