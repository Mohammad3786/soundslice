#include "soundslice/audio_io.hpp"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <vector>

namespace soundslice {

bool computeAndSavePeakCache(const std::string& wavPath,
                             const std::string& peakCachePath,
                             int32_t binsPerSecond,
                             WavHeaderInfo* outInfo,
                             std::string& errOut) {
    WavStreamReader reader;
    if (!reader.open(wavPath, errOut)) {
        return false;
    }
    const WavHeaderInfo info = reader.info();
    if (outInfo) *outInfo = info;

    const int32_t bps = std::clamp(binsPerSecond, 10, 200);
    const int64_t framesPerBin = std::max<int64_t>(1, info.sampleRate / bps);
    const int64_t durationMs = info.sampleRate > 0
        ? (info.totalFrames * 1000LL) / info.sampleRate
        : 0;

    std::vector<float> minMaxPairs;
    minMaxPairs.reserve(static_cast<size_t>((info.totalFrames / framesPerBin + 1) * 2));

    constexpr int64_t kChunkFrames = 4096;
    std::vector<float> chunk(static_cast<size_t>(kChunkFrames * info.channels));

    int64_t cursor = 0;
    float binMin = 1.0f;
    float binMax = -1.0f;
    int64_t binCount = 0;

    while (cursor < info.totalFrames) {
        const int64_t got = reader.readFrames(cursor, chunk.data(), kChunkFrames);
        if (got <= 0) break;
        for (int64_t f = 0; f < got; ++f) {
            float mono = 0.0f;
            for (int32_t c = 0; c < info.channels; ++c) {
                mono += chunk[static_cast<size_t>(f * info.channels + c)];
            }
            mono /= static_cast<float>(info.channels);
            if (mono < binMin) binMin = mono;
            if (mono > binMax) binMax = mono;
            if (++binCount >= framesPerBin) {
                minMaxPairs.push_back(binMin);
                minMaxPairs.push_back(binMax);
                binMin = 1.0f;
                binMax = -1.0f;
                binCount = 0;
            }
        }
        cursor += got;
    }

    if (binCount > 0) {
        minMaxPairs.push_back(binMin);
        minMaxPairs.push_back(binMax);
    }

    FILE* out = std::fopen(peakCachePath.c_str(), "wb");
    if (!out) {
        errOut = "Cannot write peak cache file: " + peakCachePath;
        return false;
    }

    PeakCacheHeader header{};
    std::memcpy(header.magic, "SSPK", 4);
    header.version = 1;
    header.sampleRate = info.sampleRate;
    header.channels = info.channels;
    header.binsPerSec = bps;
    header.numBins = static_cast<int32_t>(minMaxPairs.size() / 2);
    header.durationMs = durationMs;

    const bool okHeader = std::fwrite(&header, sizeof(header), 1, out) == 1;
    const bool okData = minMaxPairs.empty() ||
                        std::fwrite(minMaxPairs.data(), sizeof(float), minMaxPairs.size(), out) == minMaxPairs.size();
    std::fclose(out);

    if (!okHeader || !okData) {
        errOut = "Failed writing peak cache binary data.";
        return false;
    }
    return true;
}

bool loadPeakCache(const std::string& peakCachePath,
                   PeakCacheHeader& outHeader,
                   std::vector<float>& outMinMaxPairs,
                   std::string& errOut) {
    FILE* f = std::fopen(peakCachePath.c_str(), "rb");
    if (!f) {
        errOut = "Cannot open peak cache file: " + peakCachePath;
        return false;
    }
    if (std::fread(&outHeader, sizeof(outHeader), 1, f) != 1 ||
        std::memcmp(outHeader.magic, "SSPK", 4) != 0 ||
        outHeader.version != 1 ||
        outHeader.numBins < 0) {
        std::fclose(f);
        errOut = "Invalid or corrupted peak cache header.";
        return false;
    }
    const size_t floatCount = static_cast<size_t>(outHeader.numBins) * 2;
    outMinMaxPairs.resize(floatCount);
    const bool ok = floatCount == 0 ||
                    std::fread(outMinMaxPairs.data(), sizeof(float), floatCount, f) == floatCount;
    std::fclose(f);
    if (!ok) {
        errOut = "Truncated peak cache file.";
        return false;
    }
    return true;
}

} // namespace soundslice
