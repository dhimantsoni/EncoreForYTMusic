//
//  SystemVolume.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/6/26.
//

import AudioToolbox
import CoreAudio
import Foundation
import PlayerKit

/// The Mac's output volume (the one the volume keys and Control Center change), so Encore's
/// volume controls and the system's always agree. Follows changes made elsewhere and a
/// change of output device. Devices without a volume control (some HDMI and USB outputs)
/// fall back to Encore's own volume.
@MainActor @Observable
final class SystemVolume {
    static let shared = SystemVolume()

    /// 0–1. Set to change the Mac's volume.
    private(set) var level: Float = 1
    /// Whether the current output device has a volume Encore can set.
    private(set) var isAvailable = false

    @ObservationIgnored private var device = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var deviceListener: AudioObjectPropertyListenerBlock?

    private static var defaultOutput = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private static var mainVolume = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    private init() {
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutput, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.followDefaultDevice() }
        }
        followDefaultDevice()
    }

    func set(_ value: Float) {
        var v = min(max(value, 0), 1)
        guard isAvailable else { return }
        let size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectSetPropertyData(device, &Self.mainVolume, 0, nil, size, &v) == noErr { level = v }
    }

    private func followDefaultDevice() {
        if let deviceListener, device != kAudioObjectUnknown {
            AudioObjectRemovePropertyListenerBlock(device, &Self.mainVolume, .main, deviceListener)
        }
        deviceListener = nil
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutput, 0, nil, &size, &id) == noErr else {
            isAvailable = false
            return
        }
        device = id
        var settable: DarwinBoolean = false
        isAvailable = AudioObjectHasProperty(id, &Self.mainVolume)
            && AudioObjectIsPropertySettable(id, &Self.mainVolume, &settable) == noErr && settable.boolValue
        guard isAvailable else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.read() }
        }
        AudioObjectAddPropertyListenerBlock(id, &Self.mainVolume, .main, listener)
        deviceListener = listener
        read()
    }

    private func read() {
        var v: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectGetPropertyData(device, &Self.mainVolume, 0, nil, &size, &v) == noErr { level = v }
    }
}

/// Encore's volume controls: the Mac's volume, or Encore's own when the output device has none.
@MainActor
struct VolumeControl {
    let engine: PlayerEngine
    private var system: SystemVolume { .shared }

    var value: Float {
        get { system.isAvailable ? system.level : engine.volume }
        nonmutating set {
            if system.isAvailable {
                system.set(newValue)
                if engine.volume != 1 { engine.volume = 1 }
            } else {
                engine.volume = newValue
            }
        }
    }
}
