#include "soundslice/audio_io.hpp"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace soundslice {

namespace {

uint16_t readU16LE(const uint8_t* p) noexcept {
    return static_cast<uint16_t>(p[0] | (p[1] << 8));
}

uint32_t readU32LE(const uint8_t* p) noexcept {
    return static_cast<uint32_t>(p[0] | (p[1] << 8) | (p[2] << 16) | (p[3] << 24));
}

void writeU16LE(uint8_t* p, uint16_t v) noexcept {
    p[0] = static_cast<uint8_t>(v & 0xFF);
    p[1] = static_cast<uint8_t>((v >> 8) & 0xFF);
}

void writeU32LE(uint8_t* p, uint32_t v) noexcept {
    p[0] = static_cast<uint8_t>(v & 0xFF);
    p[1] = static_cast<uint8_t>((v >> 8) & 0xFF);
    p[2] = static_cast<uint8_t>((v >> 16) & 0xFF);
    p[3] = static_cast<uint8_t>((v >> 24) & 0xFF);
}

int32_t readI24LE(const uint8_t* p) noexcept {
    int32_t val = static_cast<int32_t>(p[0] | (p[1] << 8) | (p[2] << 16));
    if (val & 0x800000) val |= ~0xFFFFFF;
    return val;
}

} // namespace

WavStreamReader::~WavStreamReader() {
    close();
}

bool WavStreamReader::open(const std::string& path, std::string& errOut) {
    close();
    file_ = std::fopen(path.c_str(), "rb");
    if (!file_) {
        errOut = "Cannot open WAV file: " + path;
        return false;
    }

    uint8_t riff[12];
    if (std::fread(riff, 1, 12, file_) != 12 ||
        std::memcmp(riff, "RIFF", 4) != 0 ||
        std::memcmp(riff + 8, "WAVE", 4) != 0) {
        close();
        errOut = "Unsupported or corrupted WAV header (missing RIFF/WAVE).";
        return false;
    }

    bool foundFmt = false;
    bool foundData = false;
    uint16_t audioFormat = 0;

    while (!std::feof(file_)) {
        uint8_t chunkHeader[8];
        if (std::fread(chunkHeader, 1, 8, file_) != 8) break;
        const uint32_t chunkSize = readU32LE(chunkHeader + 4);
        const long nextPos = std::ftell(file_) + static_cast<long>(chunkSize) + (chunkSize & 1);

        if (std::memcmp(chunkHeader, "fmt ", 4) == 0 && chunkSize >= 16) {
            uint8_t fmt[16];
            if (std::fread(fmt, 1, 16, file_) != 16) {
                close();
                errOut = "Truncated WAV fmt chunk.";
                return false;
            }
            audioFormat = readU16LE(fmt + 0);
            info_.channels = static_cast<int32_t>(readU16LE(fmt + 2));
            info_.sampleRate = static_cast<int32_t>(readU32LE(fmt + 4));
            info_.bitDepth = static_cast<int32_t>(readU16LE(fmt + 14));
            info_.isFloat = (audioFormat == 3);
            foundFmt = true;
        } else if (std::memcmp(chunkHeader, "data", 4) == 0) {
            info_.dataOffset = static_cast<int64_t>(std::ftell(file_));
            info_.dataSizeBytes = static_cast<int64_t>(chunkSize);
            foundData = true;
            break;
        }

        if (std::fseek(file_, nextPos, SEEK_SET) != 0) break;
    }

    if (!foundFmt || !foundData) {
        close();
        errOut = "WAV file missing fmt or data chunk.";
        return false;
    }
    if ((audioFormat != 1 && audioFormat != 3) || info_.channels <= 0 || info_.channels > 8 ||
        info_.sampleRate <= 0 || (info_.bitDepth != 16 && info_.bitDepth != 24 && info_.bitDepth != 32)) {
        close();
        errOut = "Unsupported WAV encoding (supports PCM 16/24/32-bit and IEEE float 32-bit).";
        return false;
    }

    const int64_t bytesPerFrame = static_cast<int64_t>(info_.channels) * (info_.bitDepth / 8);
    info_.totalFrames = bytesPerFrame > 0 ? (info_.dataSizeBytes / bytesPerFrame) : 0;
    return true;
}

void WavStreamReader::close() {
    if (file_) {
        std::fclose(file_);
        file_ = nullptr;
    }
    info_ = WavHeaderInfo{};
}

int64_t WavStreamReader::readFrames(int64_t frameOffset, float* outInterleaved, int64_t numFrames) {
    if (!file_ || !outInterleaved || numFrames <= 0 || frameOffset >= info_.totalFrames) {
        return 0;
    }
    const int64_t clampedStart = std::max<int64_t>(0, frameOffset);
    const int64_t framesToRead = std::min(numFrames, info_.totalFrames - clampedStart);
    const int bytesPerSample = info_.bitDepth / 8;
    const int64_t bytesPerFrame = static_cast<int64_t>(info_.channels) * bytesPerSample;
    const size_t totalBytes = static_cast<size_t>(framesToRead * bytesPerFrame);

    if (scratch_.size() < totalBytes) scratch_.resize(totalBytes);
    const long bytePos = static_cast<long>(info_.dataOffset + clampedStart * bytesPerFrame);
    if (std::fseek(file_, bytePos, SEEK_SET) != 0) return 0;
    const size_t bytesRead = std::fread(scratch_.data(), 1, totalBytes, file_);
    const int64_t framesRead = static_cast<int64_t>(bytesRead / bytesPerFrame);
    const size_t sampleCount = static_cast<size_t>(framesRead * info_.channels);

    const uint8_t* ptr = scratch_.data();
    for (size_t i = 0; i < sampleCount; ++i) {
        if (info_.bitDepth == 16) {
            const int16_t s = static_cast<int16_t>(readU16LE(ptr));
            outInterleaved[i] = static_cast<float>(s) / 32768.0f;
            ptr += 2;
        } else if (info_.bitDepth == 24) {
            const int32_t s = readI24LE(ptr);
            outInterleaved[i] = static_cast<float>(s) / 8388608.0f;
            ptr += 3;
        } else if (info_.isFloat) {
            float f = 0.0f;
            std::memcpy(&f, ptr, sizeof(float));
            outInterleaved[i] = std::isfinite(f) ? f : 0.0f;
            ptr += 4;
        } else {
            const int32_t s = static_cast<int32_t>(readU32LE(ptr));
            outInterleaved[i] = static_cast<float>(s) / 2147483648.0f;
            ptr += 4;
        }
    }
    return framesRead;
}

// ---------- WavStreamWriter ----------
WavStreamWriter::~WavStreamWriter() {
    close();
}

bool WavStreamWriter::open(const std::string& path,
                           int32_t sampleRate,
                           int32_t channels,
                           int32_t bitDepth,
                           std::string& errOut) {
    close();
    if (sampleRate <= 0 || channels <= 0 || channels > 8 ||
        (bitDepth != 16 && bitDepth != 24 && bitDepth != 32)) {
        errOut = "Invalid WAV output parameters.";
        return false;
    }
    file_ = std::fopen(path.c_str(), "wb");
    if (!file_) {
        errOut = "Cannot create output WAV file: " + path;
        return false;
    }
    sampleRate_ = sampleRate;
    channels_ = channels;
    bitDepth_ = bitDepth;
    framesWritten_ = 0;

    // Write placeholder 44-byte header
    uint8_t header[44] = {0};
    std::memcpy(header + 0, "RIFF", 4);
    std::memcpy(header + 8, "WAVE", 4);
    std::memcpy(header + 12, "fmt ", 4);
    writeU32LE(header + 16, 16);
    writeU16LE(header + 20, bitDepth_ == 32 ? 3 : 1); // IEEE float for 32-bit, PCM for 16/24-bit
    writeU16LE(header + 22, static_cast<uint16_t>(channels_));
    writeU32LE(header + 24, static_cast<uint32_t>(sampleRate_));
    const uint16_t blockAlign = static_cast<uint16_t>(channels_ * (bitDepth_ / 8));
    writeU32LE(header + 28, static_cast<uint32_t>(sampleRate_ * blockAlign));
    writeU16LE(header + 32, blockAlign);
    writeU16LE(header + 34, static_cast<uint16_t>(bitDepth_));
    std::memcpy(header + 36, "data", 4);
    return std::fwrite(header, 1, 44, file_) == 44;
}

bool WavStreamWriter::writeFrames(const float* interleaved, int64_t numFrames) {
    if (!file_ || !interleaved || numFrames <= 0) return false;
    const size_t sampleCount = static_cast<size_t>(numFrames * channels_);
    const size_t bytesPerSample = static_cast<size_t>(bitDepth_ / 8);
    const size_t totalBytes = sampleCount * bytesPerSample;
    if (scratch_.size() < totalBytes) scratch_.resize(totalBytes);

    uint8_t* ptr = scratch_.data();
    for (size_t i = 0; i < sampleCount; ++i) {
        const float clamped = std::clamp(interleaved[i], -1.0f, 1.0f);
        if (bitDepth_ == 16) {
            const int16_t s = static_cast<int16_t>(std::lrint(clamped * 32767.0f));
            writeU16LE(ptr, static_cast<uint16_t>(s));
            ptr += 2;
        } else if (bitDepth_ == 24) {
            const int32_t s = static_cast<int32_t>(std::lrint(clamped * 8388607.0f));
            ptr[0] = static_cast<uint8_t>(s & 0xFF);
            ptr[1] = static_cast<uint8_t>((s >> 8) & 0xFF);
            ptr[2] = static_cast<uint8_t>((s >> 16) & 0xFF);
            ptr += 3;
        } else {
            std::memcpy(ptr, &clamped, sizeof(float));
            ptr += 4;
        }
    }

    if (std::fwrite(scratch_.data(), 1, totalBytes, file_) != totalBytes) {
        return false;
    }
    framesWritten_ += numFrames;
    return true;
}

bool WavStreamWriter::close() {
    if (!file_) return true;
    const uint32_t dataBytes = static_cast<uint32_t>(framesWritten_ * channels_ * (bitDepth_ / 8));
    const uint32_t riffSize = 36 + dataBytes;
    uint8_t sz[4];

    bool ok = true;
    if (std::fseek(file_, 4, SEEK_SET) == 0) {
        writeU32LE(sz, riffSize);
        ok = ok && (std::fwrite(sz, 1, 4, file_) == 4);
    }
    if (std::fseek(file_, 40, SEEK_SET) == 0) {
        writeU32LE(sz, dataBytes);
        ok = ok && (std::fwrite(sz, 1, 4, file_) == 4);
    }
    if (std::fclose(file_) != 0) ok = false;
    file_ = nullptr;
    framesWritten_ = 0;
    return ok;
}

} // namespace soundslice
