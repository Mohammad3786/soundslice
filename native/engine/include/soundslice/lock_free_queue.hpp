#ifndef SOUNDSLICE_LOCK_FREE_QUEUE_HPP
#define SOUNDSLICE_LOCK_FREE_QUEUE_HPP

#include <array>
#include <atomic>
#include <cstddef>

namespace soundslice {

/*
 * Wait-free single-producer / single-consumer ring buffer.
 * Used to pass parameter/transport updates from the Dart/UI thread
 * to the real-time audio thread with zero locks and zero heap allocations.
 */
template <typename T, size_t Capacity>
class LockFreeSpscQueue {
    static_assert((Capacity & (Capacity - 1)) == 0, "Capacity must be a power of 2");
public:
    bool push(const T& item) noexcept {
        const size_t head = head_.load(std::memory_order_relaxed);
        const size_t next = (head + 1) & kMask;
        if (next == tail_.load(std::memory_order_acquire)) {
            return false; // full
        }
        buffer_[head] = item;
        head_.store(next, std::memory_order_release);
        return true;
    }

    bool pop(T& out) noexcept {
        const size_t tail = tail_.load(std::memory_order_relaxed);
        if (tail == head_.load(std::memory_order_acquire)) {
            return false; // empty
        }
        out = buffer_[tail];
        tail_.store((tail + 1) & kMask, std::memory_order_release);
        return true;
    }

    bool empty() const noexcept {
        return tail_.load(std::memory_order_acquire) == head_.load(std::memory_order_acquire);
    }

    void clear() noexcept {
        tail_.store(head_.load(std::memory_order_acquire), std::memory_order_release);
    }

private:
    static constexpr size_t kMask = Capacity - 1;
    std::array<T, Capacity> buffer_{};
    alignas(64) std::atomic<size_t> head_{0};
    alignas(64) std::atomic<size_t> tail_{0};
};

} // namespace soundslice

#endif // SOUNDSLICE_LOCK_FREE_QUEUE_HPP
