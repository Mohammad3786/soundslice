#ifndef SOUNDSLICE_AUDIO_IO_HPP
#define SOUNDSLICE_AUDIO_IO_HPP

#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

namespace soundslice {

struct WavHeaderInfo {
    int32_t sampleRate = 44100;
    int32_t channels = 2;
    int32_t bitDepth = 16;   // 16, 24, or 32
    bool isFloat = false;    // IEEE float WAV (format tag 3)
    int64_t totalFrames = 0;
    int64_t dataOffset = 0;
    int64_t dataSizeBytes = 0;
};

/*
 * Streaming WAV disk reader: reads PCM/IEEE-float WAV files in chunks so long
 * recordings (e.g. 60-minute files) are never loaded whole into memory.
 */
class WavStreamReader {
public:
    WavStreamReader() = default;
    ~WavStreamReader();

    WavStreamReader(const WavStreamReader&) = delete;
    WavStreamReader& operator=(const WavStreamReader&) = delete;

    bool open(const std::string& path, std::string& errOut);
    void close();
    bool isOpen() const noexcept { return file_ != nullptr; }
    const WavHeaderInfo& info() const noexcept { return info_; }

    /* Reads up to numFrames starting at frameOffset into interleaved 32-bit float buffer. */
    int64_t readFrames(int64_t frameOffset, float* outInterleaved, int64_t numFrames);

private:
    FILE* file_ = nullptr;
    WavHeaderInfo info_;
    std::vector<uint8_t> scratch_;
};

/*
 * Streaming WAV writer (16-bit PCM, 24-bit PCM, or 32-bit IEEE float).
 * Updates RIFF/data chunk sizes atomically on close().
 */
class WavStreamWriter {
public:
    WavStreamWriter() = default;
    ~WavStreamWriter();

    WavStreamWriter(const WavStreamWriter&) = delete;
    WavStreamWriter& operator=(const WavStreamWriter&) = delete;

    bool open(const std::string& path,
              int32_t sampleRate,
              int32_t channels,
              int32_t bitDepth,
              std::string& errOut);
    bool writeFrames(const float* interleaved, int64_t numFrames);
    bool close();
    bool isOpen() const noexcept { return file_ != nullptr; }

private:
    FILE* file_ = nullptr;
    int32_t sampleRate_ = 44100;
    int32_t channels_ = 2;
    int32_t bitDepth_ = 16;
    int64_t framesWritten_ = 0;
    std::vector<uint8_t> scratch_;
};

/* Utility to compute/read cached waveform peaks (.peaks binary format). */
struct PeakCacheHeader {
    char magic[4];       // "SSPK"
    uint32_t version;    // 1
    int32_t sampleRate;
    int32_t channels;
    int32_t binsPerSec;
    int32_t numBins;
    int64_t durationMs;
};

bool computeAndSavePeakCache(const std::string& wavPath,
                             const std::string& peakCachePath,
                             int32_t binsPerSecond,
                             WavHeaderInfo* outInfo,
                             std::string& errOut);

bool loadPeakCache(const std::string& peakCachePath,
                   PeakCacheHeader& outHeader,
                   std::vector<float>& outMinMaxPairs,
                   std::string& errOut);

} // namespace soundslice

#endif // SOUNDSLICE_AUDIO_IO_HPP
