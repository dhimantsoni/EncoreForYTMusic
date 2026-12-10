//
//  Sound.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/11/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

/// A named set of equalizer gains (Settings → Sound).
struct EQPreset: Codable, Hashable, Identifiable {
    var name: String
    var gains: [Float]
    var id: String { name }

    static let builtIn: [EQPreset] = [
        EQPreset(name: "Flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EQPreset(name: "Bass boost", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        EQPreset(name: "Treble boost", gains: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
        EQPreset(name: "Vocal", gains: [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1]),
        EQPreset(name: "Acoustic", gains: [3, 3, 2, 1, 1, 1, 2, 3, 2, 1]),
        EQPreset(name: "Electronic", gains: [4, 3, 1, 0, -2, 1, 1, 2, 4, 5]),
        EQPreset(name: "Late night", gains: [-3, -1, 0, 1, 2, 2, 1, 0, -2, -4]),
        EQPreset(name: "Loudness", gains: [5, 3, 0, 0, -1, 0, -1, 0, 4, 2]),
    ]
}

/// Stops playback after a while, at the end of the song, or at the end of your own
/// songs in the queue (before autoplay's). Not saved: a new launch starts with it off.
@MainActor @Observable
public final class SleepTimer {
    public enum Choice: Hashable {
        case off, minutes(Int), endOfSong, endOfList
    }

    private(set) var choice: Choice = .off
    private(set) var endsAt: Date?
    /// Seconds left, refreshed twice a second while it runs; nil when unknown.
    private(set) var remaining: TimeInterval?

    @ObservationIgnored private let engine: PlayerEngine
    @ObservationIgnored private let fadesOut: () -> Bool
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var savedVolume: Float?
    /// The song playing when "End of song" was chosen.
    @ObservationIgnored private var songEntry: UUID?

    init(engine: PlayerEngine, fadesOut: @escaping () -> Bool) {
        self.engine = engine
        self.fadesOut = fadesOut
    }

    var isOn: Bool { choice != .off }
    private var isTimed: Bool { if case .minutes = choice { true } else { false } }

    func set(_ new: Choice) {
        restoreVolume()
        task?.cancel()
        task = nil
        choice = new
        endsAt = nil
        remaining = nil
        songEntry = engine.currentEntry?.id
        switch new {
        case .off: return
        case .minutes(let m): endsAt = .now + TimeInterval(m * 60)
        case .endOfSong, .endOfList: break
        }
        task = Task { [weak self] in
            while !Task.isCancelled, let self {
                tick()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// Called on every song change.
    func songChanged() {
        switch choice {
        case .endOfSong:
            if engine.currentEntry?.id != songEntry { finish() }
        case .endOfList:
            if engine.currentEntry == nil || engine.currentEntry?.isAutoplay == true { finish() }
        default: break
        }
    }

    private func tick() {
        switch choice {
        case .off: return
        case .minutes: remaining = endsAt.map { max(0, $0.timeIntervalSinceNow) }
        case .endOfSong: remaining = songLeft
        case .endOfList:
            // Only the last of your own songs counts down.
            let next = engine.upNext.first
            remaining = next == nil ? songLeft : nil
        }
        // The queue ran out before the song or list timer fired.
        if engine.state == .idle, !isTimed { finish(); return }
        guard let remaining else { return }
        if case .minutes = choice, remaining <= 0 { finish(); return }
        // Fade over the last minute.
        if fadesOut(), remaining <= 60, engine.isPlaying {
            if savedVolume == nil { savedVolume = engine.volume }
            engine.volume = (savedVolume ?? 1) * Float(max(0.05, remaining / 60))
        }
    }

    private var songLeft: TimeInterval? {
        guard let d = engine.duration, d > 0 else { return nil }
        return max(0, (d - engine.currentTime) / Double(max(0.5, engine.playbackRate)))
    }

    private func finish() {
        engine.pause()
        set(.off)
    }

    private func restoreVolume() {
        if let savedVolume { engine.volume = savedVolume }
        savedVolume = nil
    }

    /// For the player bar: "12:34" or "End of song".
    var shortLabel: String {
        switch choice {
        case .off: ""
        case .minutes:
            remaining.map { r in
                let s = Int(r.rounded(.up))
                return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
            } ?? ""
        case .endOfSong: "End of song"
        case .endOfList: "End of list"
        }
    }
}

/// The Sleep timer submenu, for the Controls menu and the player's ⋯ menu.
struct SleepTimerMenu: View {
    let timer: SleepTimer

    var body: some View {
        Menu(timer.isOn ? "Sleep timer: \(timer.shortLabel)" : "Sleep timer") {
            Picker(selection: Binding(get: { timer.choice }, set: { timer.set($0) })) {
                Text("Off").tag(SleepTimer.Choice.off)
                Divider()
                Text("15 minutes").tag(SleepTimer.Choice.minutes(15))
                Text("30 minutes").tag(SleepTimer.Choice.minutes(30))
                Text("45 minutes").tag(SleepTimer.Choice.minutes(45))
                Text("1 hour").tag(SleepTimer.Choice.minutes(60))
                Text("2 hours").tag(SleepTimer.Choice.minutes(120))
                Divider()
                Text("End of song").tag(SleepTimer.Choice.endOfSong)
                Text("End of album or playlist").tag(SleepTimer.Choice.endOfList)
            } label: {
                EmptyView()
            }
            .pickerStyle(.inline)
        }
    }
}

/// A moon and the time left, shown in the player while the sleep timer runs.
/// Click it to turn the timer off.
struct SleepTimerBadge: View {
    let timer: SleepTimer
    var size: CGFloat = 12
    var showsText = true

    var body: some View {
        if timer.isOn {
            Button { timer.set(.off) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "moon.fill").font(.system(size: size))
                    if showsText {
                        Text(timer.shortLabel).font(.system(size: size - 1).monospacedDigit())
                    }
                }
            }
            .buttonStyle(.plain)
            .help("Sleep timer: \(timer.shortLabel). Click to turn it off.")
        }
    }
}

// MARK: - Settings → Sound

struct SoundSettings: View {
    @Bindable var settings: AppSettings
    let timer: SleepTimer
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        Form {
            Section("Equalizer") {
                Toggle("Equalizer", isOn: $settings.equalizer.isOn)
                Group {
                    HStack {
                        Picker("Preset", selection: Binding(get: { settings.eqPresetName }, set: { settings.applyPreset(named: $0) })) {
                            ForEach(EQPreset.builtIn) { Text($0.name).tag($0.name) }
                            if !settings.eqCustomPresets.isEmpty {
                                Divider()
                                ForEach(settings.eqCustomPresets) { Text($0.name).tag($0.name) }
                            }
                            if settings.eqPresetName == "Custom" {
                                Divider()
                                Text("Custom").tag("Custom")
                            }
                        }
                        if settings.eqPresetName == "Custom" {
                            Button("Save as preset…") { newName = ""; naming = true }
                        } else if settings.eqCustomPresets.contains(where: { $0.name == settings.eqPresetName }) {
                            Button("Delete preset") { settings.deletePreset(named: settings.eqPresetName) }
                        }
                    }
                    EQBands(gains: $settings.equalizer.gains)
                    LabeledContent {
                        HStack(spacing: 12) {
                            // Whole dB without a step, so macOS draws no row of tick marks.
                            Slider(value: Binding(get: { settings.equalizer.preamp },
                                                  set: { settings.equalizer.preamp = $0.rounded() }),
                                   in: Equalizer.range) {
                                EmptyView()
                            } minimumValueLabel: {
                                Text("−12").font(.caption).foregroundStyle(.secondary)
                            } maximumValueLabel: {
                                Text("+12").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(width: 200)
                            Text(dB(settings.equalizer.preamp))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .fixedSize()
                                .frame(minWidth: 52, alignment: .trailing)
                        }
                    } label: {
                        SettingLabel("Preamp", "Lower it if boosted bands distort.")
                    }
                }
                .disabled(!settings.equalizer.isOn)
            }
            Section("Playback speed") {
                Picker("Speed", selection: $settings.playbackSpeed) {
                    ForEach([0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { s in
                        Text(s == 1 ? "1×" : "\(s.formatted(.number.precision(.fractionLength(0...2))))×").tag(s)
                    }
                }
                .pickerStyle(.segmented)
                Toggle(isOn: $settings.speedOnlyForPodcasts) {
                    SettingLabel("Only for podcasts", "Songs always play at 1×.")
                }
                Toggle(isOn: $settings.keepsPitch) {
                    SettingLabel("Keep the pitch", "Voices don't go higher or lower when sped up.")
                }
            }
            Section("Sleep timer") {
                Picker("Stop playing after", selection: Binding(get: { timer.choice }, set: { timer.set($0) })) {
                    Text("Off").tag(SleepTimer.Choice.off)
                    Text("15 minutes").tag(SleepTimer.Choice.minutes(15))
                    Text("30 minutes").tag(SleepTimer.Choice.minutes(30))
                    Text("45 minutes").tag(SleepTimer.Choice.minutes(45))
                    Text("1 hour").tag(SleepTimer.Choice.minutes(60))
                    Text("2 hours").tag(SleepTimer.Choice.minutes(120))
                    Text("End of song").tag(SleepTimer.Choice.endOfSong)
                    Text("End of album or playlist").tag(SleepTimer.Choice.endOfList)
                }
                if timer.isOn, !timer.shortLabel.isEmpty, case .minutes = timer.choice {
                    LabeledContent("Time left", value: timer.shortLabel).monospacedDigit()
                }
                Toggle(isOn: $settings.sleepFadesOut) {
                    SettingLabel("Fade out over the last minute", "Also in Controls → Sleep timer and the player's ⋯ menu.")
                }
            }
            CrossfadeSection(settings: settings)
        }
        .formStyle(.grouped)
        .settingsPage()
        .alert("Save preset", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") { settings.savePreset(named: newName) }
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the current bands under a name.")
        }
    }

    private func dB(_ v: Float) -> String { v == 0 ? "0 dB" : String(format: "%+.0f dB", v) }
}

/// Ten vertical sliders, one per band, with the gain above and the frequency below.
private struct EQBands: View {
    @Binding var gains: [Float]
    private let labels = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    /// What each band shapes, under its frequency.
    private let names = ["Rumble", "Sub-bass", "Bass", "Warmth", "Body", "Mids", "Presence", "Clarity", "Sparkle", "Air"]
    private let details = [
        "Deep rumble you feel more than hear.",
        "Sub-bass: the bottom of kick drums and synth bass.",
        "Bass: bass guitar and the punch of drums.",
        "Warmth; too much sounds muddy.",
        "Body of instruments and voices; too much sounds boxy.",
        "The core of most instruments and voices.",
        "Presence: voices and guitars come forward.",
        "Clarity of consonants; too much sounds harsh.",
        "Sparkle: cymbals and detail.",
        "Air: breath and shimmer at the very top.",
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<10, id: \.self) { i in
                VStack(spacing: 6) {
                    Text(gains[i] == 0 ? "0" : String(format: "%+.0f", gains[i]))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    VerticalGainSlider(value: $gains[i], label: labels[i])
                    VStack(spacing: 1) {
                        Text(labels[i]).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Text(names[i]).font(.caption2).foregroundStyle(.tertiary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .frame(maxWidth: .infinity)
                .help("\(labels[i]) Hz · \(details[i])")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Equalizer bands")
    }
}

/// A vertical slider for one band, -12…+12 dB in whole steps. The fill runs from 0 dB
/// to the value; double-click resets to 0. Arrow keys adjust it with VoiceOver.
private struct VerticalGainSlider: View {
    @Binding var value: Float
    let label: String
    @Environment(\.isEnabled) private var isEnabled
    private let height: CGFloat = 120, thumb: CGFloat = 16

    var body: some View {
        let range = Equalizer.range
        let span = CGFloat(range.upperBound - range.lowerBound)
        let track = height - thumb
        // y of a value, from the top.
        func y(_ v: Float) -> CGFloat { thumb / 2 + track * (1 - CGFloat(v - range.lowerBound) / span) }
        let tint = isEnabled ? Color.accentColor : Color.secondary
        return ZStack(alignment: .top) {
            Capsule().fill(Color.primary.opacity(0.15))
                .frame(width: 4, height: track)
                .offset(y: thumb / 2)
            Rectangle().fill(tint)
                .frame(width: 4, height: abs(y(value) - y(0)))
                .offset(y: min(y(value), y(0)))
            Rectangle().fill(Color.primary.opacity(0.3))
                .frame(width: 10, height: 1)
                .offset(y: y(0))
            Circle().fill(.white)
                .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
                .frame(width: thumb, height: thumb)
                .offset(y: y(value) - thumb / 2)
        }
        .frame(width: 28, height: height, alignment: .top)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in
            let fraction = 1 - (g.location.y - thumb / 2) / track
            let v = range.lowerBound + Float(fraction) * Float(span)
            value = min(range.upperBound, max(range.lowerBound, v.rounded()))
        })
        .onTapGesture(count: 2) { value = 0 }
        .accessibilityElement()
        .accessibilityLabel("\(label) hertz")
        .accessibilityValue("\(Int(value)) decibels")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(range.upperBound, value + 1)
            case .decrement: value = max(range.lowerBound, value - 1)
            @unknown default: break
            }
        }
        .help("\(label) Hz: drag to change, double-click for 0 dB")
    }
}
