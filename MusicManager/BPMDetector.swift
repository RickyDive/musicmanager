import Foundation
import AVFoundation
import Accelerate

/// Local tempo estimation: no network, no account.
/// 1) Reads ~60 s from the middle of the file as mono 22.05 kHz float samples (AVAssetReader: mp3/m4a/aac/...).
/// 2) Builds an onset-strength envelope (log-magnitude spectral flux, up to 5 kHz) with a vDSP FFT.
/// 3) Scans 55...200 BPM with a comb on the envelope (beat, 2x and 4x lag), with a mild prior around 115 BPM
///    to reduce half/double-tempo mistakes (the UI also offers ÷2 and ×2).
enum BPMDetector {
    struct Result: Sendable, Equatable {
        var bpm: Int
        /// Peak score over the mean score of the scan: higher = clearer pulse.
        var confidence: Double
        /// Raw comb score at half the proposed tempo over the score at the proposed tempo (diagnostic for doubled tempos).
        var halfRatio: Double = 0
        /// Calibrated on a first set of test tracks (correct: 7.4, 7.9; octave errors: 5.8, 3.1). Revisit with more data.
        var level: Level { confidence >= 6.5 ? .high : (confidence >= 3.5 ? .medium : .low) }

        enum Level: String, Sendable { case high, medium, low }
    }

    private static let sampleRate = 22050.0
    private static let frameSize = 1024
    private static let hop = 512

    static func detect(url: URL) async -> Result? {
        guard let samples = await readSamples(url: url) else { return nil }
        return await Task.detached(priority: .utility) { analyze(samples) }.value
    }

    // MARK: Audio

    private static func readSamples(url: URL) async -> [Float]? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 12,
              let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }

        let length = min(60, duration - 2)
        let start = max(0, min(duration * 0.3, duration - length - 1))

        return await Task.detached(priority: .utility) { () -> [Float]? in
            guard let reader = try? AVAssetReader(asset: asset) else { return nil }
            reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                           duration: CMTime(seconds: length, preferredTimescale: 600))
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ]
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
            guard reader.canAdd(output) else { return nil }
            reader.add(output)
            guard reader.startReading() else { return nil }

            var samples = [Float]()
            samples.reserveCapacity(Int(length * sampleRate))
            while let buffer = output.copyNextSampleBuffer() {
                guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
                let bytes = CMBlockBufferGetDataLength(block)
                let floatCount = bytes / MemoryLayout<Float>.size
                let byteCount = floatCount * MemoryLayout<Float>.size
                guard floatCount > 0 else { continue }
                var chunk = [Float](repeating: 0, count: floatCount)
                let status = chunk.withUnsafeMutableBytes {
                    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: byteCount,
                                               destination: $0.baseAddress!)
                }
                if status == kCMBlockBufferNoErr { samples.append(contentsOf: chunk) }
            }
            return samples.count > Int(sampleRate * 8) ? samples : nil
        }.value
    }

    // MARK: Analysis

    private static func analyze(_ x: [Float]) -> Result? {
        let n = frameSize, half = n / 2
        let frames = (x.count - n) / hop + 1
        guard frames > 200 else { return nil }

        let log2n = vDSP_Length(log2(Double(n)))
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return nil }
        defer { vDSP_destroy_fftsetup(setup) }

        var window = [Float](repeating: 0, count: n)
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))

        var buf = [Float](repeating: 0, count: n)
        var re = [Float](repeating: 0, count: half)
        var im = [Float](repeating: 0, count: half)
        var mag = [Float](repeating: 0, count: half)
        var prev = [Float](repeating: 0, count: half)
        var flux = [Float](repeating: 0, count: frames)
        let maxBin = min(half, Int(5000 / (sampleRate / Double(n))))

        for f in 0..<frames {
            let offset = f * hop
            x.withUnsafeBufferPointer { p in
                vDSP_vmul(p.baseAddress! + offset, 1, window, 1, &buf, 1, vDSP_Length(n))
            }
            re.withUnsafeMutableBufferPointer { rp in
                im.withUnsafeMutableBufferPointer { ip in
                    var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                    buf.withUnsafeBufferPointer { b in
                        b.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                            vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvabs(&split, 1, &mag, 1, vDSP_Length(half))
                }
            }
            var sum: Float = 0
            for k in 1..<maxBin {
                let v = log1p(mag[k] * 10)
                let d = v - prev[k]
                if d > 0 { sum += d }
                prev[k] = v
            }
            flux[f] = sum
        }

        // Remove the slow trend (moving average ~0.5 s), keep positive part, normalise.
        let w = 21
        var prefix = [Double](repeating: 0, count: frames + 1)
        for i in 0..<frames { prefix[i + 1] = prefix[i] + Double(flux[i]) }
        var env = [Float](repeating: 0, count: frames)
        for i in 0..<frames {
            let lo = max(0, i - w), hi = min(frames, i + w + 1)
            let mean = (prefix[hi] - prefix[lo]) / Double(hi - lo)
            env[i] = max(0, flux[i] - Float(mean))
        }
        var mean: Float = 0, std: Float = 0
        vDSP_normalize(env, 1, nil, 1, &mean, &std, vDSP_Length(frames))
        guard std > 1e-6 else { return nil }
        for i in 0..<frames { env[i] = max(0, (env[i] - mean) / std) }

        let fps = sampleRate / Double(hop)
        func autocorr(_ lag: Double) -> Double {
            let li = Int(lag)
            let frac = Float(lag - Double(li))
            let m = frames - li - 2
            guard m > 50 else { return 0 }
            var s: Float = 0
            for t in 0..<m { s += env[t] * (env[t + li] * (1 - frac) + env[t + li + 1] * frac) }
            return Double(s) / Double(m)
        }

        func raw(_ bpm: Double) -> Double {
            let lag = fps * 60 / bpm
            return autocorr(lag) + 0.5 * autocorr(lag * 2) + 0.25 * autocorr(lag * 4)
        }

        var best = 0.0, bestBPM = 0.0, total = 0.0, count = 0.0
        var bpm = 55.0
        while bpm <= 200 {
            let prior = exp(-0.5 * pow(log2(bpm / 115) / 1.2, 2))
            let score = raw(bpm) * prior
            if score > 0 { total += score; count += 1 }
            if score > best { best = score; bestBPM = bpm }
            bpm += 0.5
        }
        guard bestBPM > 0, count > 0, total > 0 else { return nil }
        let confidence = best / (total / count)
        let halfRatio = bestBPM / 2 >= 30 ? raw(bestBPM / 2) / max(raw(bestBPM), 1e-9) : 0
        return Result(bpm: Int(bestBPM.rounded()), confidence: confidence, halfRatio: halfRatio)
    }
}
