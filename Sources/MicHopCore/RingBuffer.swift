import Foundation
import os

/// Thread-safe Float32 circular jitter buffer for real-time audio playback.
public final class AudioRingBuffer: @unchecked Sendable {
    private struct State {
        var buffer: [Float]
        var readIndex: Int = 0
        var writeIndex: Int = 0
        var available: Int = 0
        var primed: Bool = false
        var underruns: UInt64 = 0
        var overruns: UInt64 = 0
    }

    private let capacity: Int
    private let prebufferSamples: Int
    private let lock: OSAllocatedUnfairLock<State>

    /// - Parameters:
    ///   - capacity: Maximum samples held before oldest samples are dropped (default 120 ms @ 48 kHz = 5760).
    ///   - prebufferSamples: Minimum buffered samples before starting playback after silence (default 20 ms = 960).
    public init(capacity: Int = 5760, prebufferSamples: Int = 960) {
        self.capacity = max(1, capacity)
        self.prebufferSamples = min(max(0, prebufferSamples), max(1, capacity))
        self.lock = OSAllocatedUnfairLock(initialState: State(buffer: [Float](repeating: 0, count: max(1, capacity))))
    }

    public func write(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        lock.withLock { state in
            for s in samples {
                if state.available == capacity {
                    state.readIndex = (state.readIndex + 1) % capacity
                    state.available -= 1
                    state.overruns += 1
                }
                state.buffer[state.writeIndex] = s
                state.writeIndex = (state.writeIndex + 1) % capacity
                state.available += 1
            }
            if !state.primed && state.available >= prebufferSamples {
                state.primed = true
            }
        }
    }

    /// Reads `count` samples into `destination`. Fills with 0.0 (silence) when not primed or on underrun.
    @discardableResult
    public func read(into destination: UnsafeMutablePointer<Float>, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return lock.withLockUnchecked { state in
            guard state.primed else {
                for i in 0..<count { destination[i] = 0 }
                return 0
            }

            if state.available < count {
                // Output whatever is left, pad with silence, and re-prime to absorb jitter.
                let toRead = state.available
                for i in 0..<toRead {
                    destination[i] = state.buffer[state.readIndex]
                    state.readIndex = (state.readIndex + 1) % capacity
                }
                for i in toRead..<count {
                    destination[i] = 0
                }
                state.available = 0
                state.primed = false
                state.underruns += 1
                return toRead
            }

            for i in 0..<count {
                destination[i] = state.buffer[state.readIndex]
                state.readIndex = (state.readIndex + 1) % capacity
            }
            state.available -= count
            return count
        }
    }

    public func readArray(count: Int) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        out.withUnsafeMutableBufferPointer { ptr in
            if let base = ptr.baseAddress {
                _ = read(into: base, count: count)
            }
        }
        return out
    }

    public func reset() {
        lock.withLock { state in
            state.readIndex = 0
            state.writeIndex = 0
            state.available = 0
            state.primed = false
        }
    }

    public var availableSamples: Int {
        lock.withLock { $0.available }
    }

    public var stats: (underruns: UInt64, overruns: UInt64) {
        lock.withLock { ($0.underruns, $0.overruns) }
    }
}
