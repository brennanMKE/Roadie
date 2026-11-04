import AVFoundation
import Foundation
import Testing
@testable import AudioCore

@MainActor
@Suite struct MonoFeedReaderTests {
    private func makeTap(_ rate: Double = 48_000) -> AnalyzerTap {
        let tap = AnalyzerTap()
        tap.prepare(sampleRate: rate)
        return tap
    }

    /// Mono, sample value = absolute frame index, so contiguity is checkable.
    private func ramp(from start: Int, frames: Int, sampleRate: Double = 48_000) -> AVAudioPCMBuffer {
        TapBuffers.make(frames: frames, channels: 1, sampleRate: sampleRate) { _, i in Float(start + i) }
    }

    @Test func testFirstReadReturnsAWindowAfterEnoughAudio() throws {
        let tap = makeTap()
        let reader = MonoFeedReader(tap: tap)
        for _ in 0..<10 { #expect(reader.read(elapsed: 1.0 / 60) == nil) }
        tap.deliver(ramp(from: 0, frames: 500))
        for _ in 0..<10 { #expect(reader.read(elapsed: 1.0 / 60) == nil) }
        tap.deliver(ramp(from: 500, frames: 4_300))
        var first: (samples: UnsafeBufferPointer<Float>, frames: Int, sampleRate: Double)?
        for _ in 0..<30 where first == nil { first = reader.read(elapsed: 1.0 / 60) }
        let r = try #require(first)
        #expect(r.frames == MonoFeedReader.window)
        #expect(r.samples.count == r.frames)
        #expect(r.sampleRate == 48_000)
    }

    @Test func testReadsArePacedByElapsedTime() {
        let tap = makeTap()
        let reader = MonoFeedReader(tap: tap)
        var written = 0
        var reads: [(count: Int, first: Float, last: Float)] = []
        for tick in 0..<240 {
            if tick % 6 == 0 { tap.deliver(ramp(from: written, frames: 4_800)); written += 4_800 }
            if let r = reader.read(elapsed: 1.0 / 60) {
                reads.append((r.frames, r.samples[0], r.samples[r.frames - 1]))
            }
        }
        let steady = Array(reads.suffix(120))
        #expect(steady.count == 120)
        for (i, r) in steady.enumerated() {
            #expect((799...801).contains(r.count))
            if i > 0 { #expect(r.first == steady[i - 1].last + 1) }
        }
    }

    @Test func testNothingNewReturnsNil() {
        let tap = makeTap()
        let reader = MonoFeedReader(tap: tap)
        var written = 0
        for tick in 0..<120 {
            if tick % 6 == 0 { tap.deliver(ramp(from: written, frames: 4_800)); written += 4_800 }
            _ = reader.read(elapsed: 1.0 / 60)
        }
        // Paused: the buffered tail may play out, then nothing.
        for tick in 0..<120 {
            let r = reader.read(elapsed: 1.0 / 60)
            if tick >= 30 { #expect(r == nil) }
        }
    }

    @Test func testRateChangeResets() throws {
        let tap = makeTap(44_100)
        let reader = MonoFeedReader(tap: tap)
        var written = 0
        for tick in 0..<60 {
            if tick % 6 == 0 { tap.deliver(ramp(from: written, frames: 4_410, sampleRate: 44_100)); written += 4_410 }
            if let r = reader.read(elapsed: 1.0 / 60) { #expect(r.sampleRate == 44_100) }
        }
        tap.prepare(sampleRate: 48_000)
        tap.deliver(ramp(from: written, frames: 4_800))
        let r = try #require(reader.read(elapsed: 1.0 / 60))
        #expect(r.sampleRate == 48_000)
        #expect(r.frames == MonoFeedReader.window)
    }

    @Test func testLongStallKeepsOnlyTheNewestFrames() throws {
        let tap = makeTap()
        let reader = MonoFeedReader(tap: tap)
        var written = 0
        var previousLast: Float = -1
        for tick in 0..<60 {
            if tick % 6 == 0 { tap.deliver(ramp(from: written, frames: 4_800)); written += 4_800 }
            if let r = reader.read(elapsed: 1.0 / 60) { previousLast = r.samples[r.frames - 1] }
        }
        // A stall: the next read comes 150 ms (7,200 frames) later, more than maxFrames, with one delivery between.
        // (Several deliveries between reads would grow the cursor's learned lag and re-lag it instead.)
        tap.deliver(ramp(from: written, frames: 4_800)); written += 4_800
        let r = try #require(reader.read(elapsed: 0.15))
        #expect(r.frames == MonoFeedReader.maxFrames)
        // Contiguous newest frames, skipping the stale stretch rather than replaying it.
        #expect(r.samples[0] > previousLast + 1)
        #expect(r.samples[r.frames - 1] == r.samples[0] + Float(r.frames - 1))
    }
}
