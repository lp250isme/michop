import CoreAudio
import Foundation

public struct AudioDeviceInfo: Equatable, Identifiable, Sendable {
    public let id: AudioDeviceID
    public let uid: String
    public let name: String
    public let inputChannels: Int
    public let outputChannels: Int
    public let sampleRate: Double

    public init(
        id: AudioDeviceID,
        uid: String,
        name: String,
        inputChannels: Int,
        outputChannels: Int,
        sampleRate: Double
    ) {
        self.id = id
        self.uid = uid
        self.name = name
        self.inputChannels = inputChannels
        self.outputChannels = outputChannels
        self.sampleRate = sampleRate
    }
}

public enum BridgeRole: String, Equatable, Sendable {
    case sender
    case receiver
    case standby
    case paused
    case missingVirtualDevice
}

public enum AudioDeviceMatcher {
    /// Finds the physical input microphone matching `keyword` (strictly requires `inputChannels > 0`,
    /// avoiding output-only sub-devices such as BOYA CastMic G30's headphone monitoring output).
    public static func findSourceMic(in devices: [AudioDeviceInfo], keyword: String) -> AudioDeviceInfo? {
        let needle = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        return devices.first { device in
            device.inputChannels > 0 && device.name.localizedCaseInsensitiveContains(needle)
        }
    }

    /// Finds the virtual loopback device (e.g. BlackHole 2ch) that accepts audio output.
    public static func findVirtualOutput(in devices: [AudioDeviceInfo], keyword: String) -> AudioDeviceInfo? {
        let needle = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        return devices.first { device in
            device.outputChannels > 0 && device.name.localizedCaseInsensitiveContains(needle)
        }
    }

    /// Determines the active role of this Mac based on attached hardware and peer state.
    public static func resolveRole(
        enabled: Bool,
        sourceMic: AudioDeviceInfo?,
        virtualOutput: AudioDeviceInfo?,
        receivingFromPeer: Bool
    ) -> BridgeRole {
        guard enabled else { return .paused }
        if sourceMic != nil {
            return .sender
        }
        guard virtualOutput != nil else {
            return .missingVirtualDevice
        }
        return receivingFromPeer ? .receiver : .standby
    }
}

public enum InputActivityFilter {
    /// Background audio routers, system panels, and remote-desktop tools that keep an input handle
    /// open continuously and should NOT trigger on-demand BlackHole output.
    private static let ignoredBundleIDs: Set<String> = [
        "me.kv.michop",
        "me.kv.mic-bridge", // pre-rename bundle ID, in case an old copy is still running
        "com.finetuneapp.FineTune",
        "com.rogueamoeba.SoundSource",
        "com.apple.Sound-Settings.extension",
        "com.apple.replayd",
        "app.yosei.mac",
    ]

    public static func isExternalRecordingProcess(bundleID: String, pid: pid_t, selfPID: pid_t) -> Bool {
        guard pid != selfPID else { return false }
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            // Electron audio helper sub-processes may report an empty bundle ID; treat as real recorder.
            return true
        }
        return !ignoredBundleIDs.contains(trimmed)
    }
}

public enum CoreAudioDeviceEnumerator {
    public static func listDevices() -> [AudioDeviceInfo] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize) == noErr,
              dataSize > 0
        else {
            return []
        }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &deviceIDs) == noErr else {
            return []
        }

        return deviceIDs.compactMap { id -> AudioDeviceInfo? in
            guard let name = stringProperty(deviceID: id, selector: kAudioObjectPropertyName) else {
                return nil
            }
            let uid = stringProperty(deviceID: id, selector: kAudioDevicePropertyDeviceUID) ?? "\(id)"
            let inputs = channelCount(deviceID: id, scope: kAudioDevicePropertyScopeInput)
            let outputs = channelCount(deviceID: id, scope: kAudioDevicePropertyScopeOutput)
            let rate = sampleRate(deviceID: id)
            return AudioDeviceInfo(
                id: id,
                uid: uid,
                name: name,
                inputChannels: inputs,
                outputChannels: outputs,
                sampleRate: rate
            )
        }
    }

    private static func stringProperty(deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &cfStr)
        guard status == noErr, let unwrapped = cfStr?.takeRetainedValue() else { return nil }
        return unwrapped as String
    }

    private static func channelCount(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else {
            return 0
        }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, raw) == noErr else {
            return 0
        }
        let abl = raw.assumingMemoryBound(to: AudioBufferList.self)
        let buffers = UnsafeMutableAudioBufferListPointer(abl)
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func sampleRate(deviceID: AudioDeviceID) -> Double {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var rate: Float64 = 48_000
        var size = UInt32(MemoryLayout<Float64>.size)
        _ = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &rate)
        return rate
    }
}
