//
//  Waveform.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import AVFoundation
import PlayerKit
import SwiftUI

/// Songs' waveforms for the player bar (Settings → Layout → Progress: Waveform). PlayerKit
/// streams songs without keeping them, so making one downloads the song's audio once more
/// and reads its loudness; the last few are kept in memory.
@MainActor @Observable
final class WaveformStore {
    static let shared = WaveformStore()

    /// 0–1 loudness in `binCount` steps, per song.
    private(set) var peaks: [String: [Float]] = [:]
    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored private var loading: Set<String> = []
    static let binCount = 90

    func load(_ videoId: String, streams: StreamCache) async {
        guard peaks[videoId] == nil, !loading.contains(videoId) else { return }
        loading.insert(videoId)
        defer { loading.remove(videoId) }
        guard let stream = try? await streams.stream(for: videoId),
              let made = await Self.read(url: stream.url, headers: stream.httpHeaders) else { return }
        peaks[videoId] = made
        order.append(videoId)
        if order.count > 12 { peaks[order.removeFirst()] = nil }
    }

    /// Downloads the audio to a temporary file and measures it in `binCount` steps.
    nonisolated private static func read(url: URL, headers: [String: String]) async -> [Float]? {
        var request = URLRequest(url: url)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        guard let (download, response) = try? await URLSession.shared.download(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let file = download.appendingPathExtension("m4a")
        try? FileManager.default.moveItem(at: download, to: file)
        defer {
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: download)
        }
        let asset = AVURLAsset(url: file)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        // Mono 16-bit at 8 kHz (the lowest the reader takes) is plenty to see loudness and quick to read.
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: 1, AVSampleRateKey: 8000,
        ])
        reader.add(output)
        guard reader.startReading() else { return nil }
        // Loudness (RMS) every 0.05 s.
        var levels: [Float] = []
        var sum: Float = 0, count = 0
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            var length = 0
            var pointer: UnsafeMutablePointer<CChar>?
            guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil,
                                              totalLengthOut: &length, dataPointerOut: &pointer) == noErr,
                  let pointer else { continue }
            pointer.withMemoryRebound(to: Int16.self, capacity: length / 2) { samples in
                for i in 0..<(length / 2) {
                    let v = Float(samples[i]) / Float(Int16.max)
                    sum += v * v
                    count += 1
                    if count == 400 {
                        levels.append((sum / 400).squareRoot())
                        sum = 0
                        count = 0
                    }
                }
            }
        }
        guard reader.status == .completed, levels.count >= binCount else { return nil }
        let step = Double(levels.count) / Double(binCount)
        var bins = (0..<binCount).map { i -> Float in
            let slice = levels[Int(Double(i) * step)..<min(Int(Double(i + 1) * step), levels.count)]
            return slice.max() ?? 0
        }
        let top = max(bins.max() ?? 1, 0.001)
        bins = bins.map { $0 / top }
        return bins
    }
}

/// The waveform as a seek bar: played bars bright, the rest dim. Click or drag to seek.
struct WaveformBar: View {
    let peaks: [Float]
    let fraction: Double
    /// While playing, the player's exact position (0–1), read every frame so the fill
    /// glides instead of stepping with the twice-a-second time updates.
    var live: (() -> Double)? = nil
    let onDrag: (Double) -> Void
    let onEnd: () -> Void

    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(paused: live == nil)) { _ in
                let played = live?() ?? fraction
                Canvas { context, size in
                    let gap: CGFloat = 1.5
                    let width = (size.width - gap * CGFloat(peaks.count - 1)) / CGFloat(peaks.count)
                    var bars = Path()
                    for (i, peak) in peaks.enumerated() {
                        let height = max(2, size.height * CGFloat(peak))
                        bars.addRoundedRect(in: CGRect(x: CGFloat(i) * (width + gap), y: (size.height - height) / 2,
                                                       width: width, height: height),
                                            cornerSize: CGSize(width: width / 2, height: width / 2))
                    }
                    context.fill(bars, with: .color(.primary.opacity(0.3)))
                    // The played part, cut at the exact position (bars fill partway).
                    context.clip(to: Path(CGRect(x: 0, y: 0, width: size.width * min(max(played, 0), 1), height: size.height)))
                    context.fill(bars, with: .color(.primary.opacity(0.92)))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    guard g.size.width > 0 else { return }
                    onDrag(min(max(v.location.x / g.size.width, 0), 1))
                }
                .onEnded { _ in onEnd() })
        }
        .frame(height: 12)
    }
}
