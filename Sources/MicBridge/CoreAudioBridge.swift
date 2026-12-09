import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation
import MicBridgeCore
import os

enum CoreAudioError: LocalizedError {
    case componentNotFound
    case osStatus(String, OSStatus)
    case converterInitFailed

    var errorDescription: String? {
        switch self {
        case .componentNotFound:
            return "找不到 CoreAudio HALOutput 元件"
        case .osStatus(let step, let status):
            return "\(step) 失敗 (OSStatus \(status))"
        case .converterInitFailed:
            return "無法建立取樣率轉換器"
        }
    }
}

/// Captures mono audio directly from a specific CoreAudio input device (without changing system default)
/// and emits 48 kHz mono Float32 frames of `AudioPacket.frameSamples` (480 samples = 10 ms).
final class HALInputCapturer: @unchecked Sendable {
    private var audioUnit: AudioComponentInstance?
    private var converter: AVAudioConverter?
    private var sourceFormat: AVAudioFormat?
    private var targetFormat: AVAudioFormat
    private var scratchPCM: AVAudioPCMBuffer?
    private var accumulator: [Float] = []
    private let onFrame: ([Float]) -> Void

    init(onFrame: @escaping ([Float]) -> Void) {
        self.onFrame = onFrame
        self.targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: AudioPacket.targetSampleRate,
            channels: 1,
            interleaved: false
        )!
        self.accumulator.reserveCapacity(AudioPacket.frameSamples * 4)
    }

    deinit {
        stop()
    }

    func start(deviceID: AudioDeviceID) throws {
        stop()

        var desc = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_HALOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        guard let comp = AudioComponentFindNext(nil, &desc) else {
            throw CoreAudioError.componentNotFound
        }

        var unit: AudioComponentInstance?
        try check("AudioComponentInstanceNew", AudioComponentInstanceNew(comp, &unit))
        guard let unit else { throw CoreAudioError.componentNotFound }

        var enableIO: UInt32 = 1
        var disableIO: UInt32 = 0
        try check(
            "EnableInput",
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &enableIO, UInt32(MemoryLayout<UInt32>.size))
        )
        try check(
            "DisableOutput",
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &disableIO, UInt32(MemoryLayout<UInt32>.size))
        )

        var devID = deviceID
        try check(
            "SetInputDevice",
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &devID, UInt32(MemoryLayout<AudioDeviceID>.size))
        )

        // Read hardware input format on bus 1 input scope.
        var hwFormat = AudioStreamBasicDescription()
        var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try check(
            "GetHWInputFormat",
            AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1, &hwFormat, &formatSize)
        )

        let nativeRate = hwFormat.mSampleRate > 0 ? hwFormat.mSampleRate : AudioPacket.targetSampleRate
        var clientFormat = AudioStreamBasicDescription(
            mSampleRate: nativeRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        try check(
            "SetClientInputFormat",
            AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &clientFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size))
        )

        let srcFmt = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: nativeRate,
            channels: 1,
            interleaved: false
        )!
        self.sourceFormat = srcFmt
        self.scratchPCM = AVAudioPCMBuffer(pcmFormat: srcFmt, frameCapacity: 4096)

        if abs(nativeRate - AudioPacket.targetSampleRate) > 1.0 {
            guard let conv = AVAudioConverter(from: srcFmt, to: targetFormat) else {
                throw CoreAudioError.converterInitFailed
            }
            self.converter = conv
        } else {
            self.converter = nil
        }

        var callback = AURenderCallbackStruct(
            inputProc: HALInputCapturer.inputCallback,
            inputProcRefCon: Unmanaged.passUnretained(self).toOpaque()
        )
        try check(
            "SetInputCallback",
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size))
        )

        try check("AudioUnitInitialize(Input)", AudioUnitInitialize(unit))
        try check("AudioOutputUnitStart(Input)", AudioOutputUnitStart(unit))
        self.audioUnit = unit
    }

    func stop() {
        if let unit = audioUnit {
            AudioOutputUnitStop(unit)
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
            audioUnit = nil
        }
        accumulator.removeAll(keepingCapacity: true)
    }

    private static let inputCallback: AURenderCallback = { inRefCon, ioActionFlags, inTimeStamp, inBusNumber, inNumberFrames, _ in
        let capturer = Unmanaged<HALInputCapturer>.fromOpaque(inRefCon).takeUnretainedValue()
        return capturer.handleInput(
            ioActionFlags: ioActionFlags,
            inTimeStamp: inTimeStamp,
            inBusNumber: inBusNumber,
            inNumberFrames: inNumberFrames
        )
    }

    private func handleInput(
        ioActionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
        inTimeStamp: UnsafePointer<AudioTimeStamp>,
        inBusNumber: UInt32,
        inNumberFrames: UInt32
    ) -> OSStatus {
        guard let unit = audioUnit, let pcm = scratchPCM, inNumberFrames <= pcm.frameCapacity else {
            return noErr
        }

        pcm.frameLength = inNumberFrames
        let status = AudioUnitRender(unit, ioActionFlags, inTimeStamp, inBusNumber, inNumberFrames, pcm.mutableAudioBufferList)
        guard status == noErr else { return status }

        let convertedSamples: [Float]
        if let converter, let srcFmt = sourceFormat {
            let ratio = targetFormat.sampleRate / srcFmt.sampleRate
            let outCapacity = AVAudioFrameCount(ceil(Double(inNumberFrames) * ratio)) + 16
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else {
                return noErr
            }
            var provided = false
            var convError: NSError?
            converter.convert(to: outBuf, error: &convError) { _, outStatus in
                if provided {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                provided = true
                outStatus.pointee = .haveData
                return pcm
            }
            guard convError == nil, let ch = outBuf.floatChannelData?[0], outBuf.frameLength > 0 else {
                return noErr
            }
            convertedSamples = Array(UnsafeBufferPointer(start: ch, count: Int(outBuf.frameLength)))
        } else {
            guard let ch = pcm.floatChannelData?[0] else { return noErr }
            convertedSamples = Array(UnsafeBufferPointer(start: ch, count: Int(inNumberFrames)))
        }

        accumulator.append(contentsOf: convertedSamples)
        while accumulator.count >= AudioPacket.frameSamples {
            let chunk = Array(accumulator.prefix(AudioPacket.frameSamples))
            accumulator.removeFirst(AudioPacket.frameSamples)
            onFrame(chunk)
        }
        return noErr
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        guard status == noErr else {
            throw CoreAudioError.osStatus(step, status)
        }
    }
}

/// Plays 48 kHz mono Float32 samples from an `AudioRingBuffer` into a specific virtual output device
/// (e.g. BlackHole 2ch) without changing macOS system default output.
final class HALOutputPlayer: @unchecked Sendable {
    private var audioUnit: AudioComponentInstance?
    private let ringBuffer: AudioRingBuffer
    private let monoScratch: UnsafeMutablePointer<Float>
    private let scratchCapacity = 4096
    private let gateOpenLock = OSAllocatedUnfairLock<Bool>(initialState: true)

    init(ringBuffer: AudioRingBuffer) {
        self.ringBuffer = ringBuffer
        self.monoScratch = .allocate(capacity: scratchCapacity)
        self.monoScratch.initialize(repeating: 0, count: scratchCapacity)
    }

    func setOutputGateOpen(_ open: Bool) {
        gateOpenLock.withLock { $0 = open }
    }

    deinit {
        stop()
        monoScratch.deallocate()
    }

    func start(deviceID: AudioDeviceID) throws {
        stop()

        var desc = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_HALOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        guard let comp = AudioComponentFindNext(nil, &desc) else {
            throw CoreAudioError.componentNotFound
        }

        var unit: AudioComponentInstance?
        try check("AudioComponentInstanceNew(Out)", AudioComponentInstanceNew(comp, &unit))
        guard let unit else { throw CoreAudioError.componentNotFound }

        var enableIO: UInt32 = 1
        var disableIO: UInt32 = 0
        try check(
            "EnableOutput",
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &enableIO, UInt32(MemoryLayout<UInt32>.size))
        )
        try check(
            "DisableInput",
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &disableIO, UInt32(MemoryLayout<UInt32>.size))
        )

        var devID = deviceID
        try check(
            "SetOutputDevice",
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &devID, UInt32(MemoryLayout<AudioDeviceID>.size))
        )

        var clientFormat = AudioStreamBasicDescription(
            mSampleRate: AudioPacket.targetSampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 2,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        try check(
            "SetClientOutputFormat",
            AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &clientFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size))
        )

        var callback = AURenderCallbackStruct(
            inputProc: HALOutputPlayer.renderCallback,
            inputProcRefCon: Unmanaged.passUnretained(self).toOpaque()
        )
        try check(
            "SetRenderCallback",
            AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size))
        )

        try check("AudioUnitInitialize(Out)", AudioUnitInitialize(unit))
        try check("AudioOutputUnitStart(Out)", AudioOutputUnitStart(unit))
        self.audioUnit = unit
    }

    func stop() {
        if let unit = audioUnit {
            AudioOutputUnitStop(unit)
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
            audioUnit = nil
        }
        ringBuffer.reset()
    }

    private static let renderCallback: AURenderCallback = { inRefCon, _, _, _, inNumberFrames, ioData in
        guard let ioData else { return noErr }
        let player = Unmanaged<HALOutputPlayer>.fromOpaque(inRefCon).takeUnretainedValue()
        let count = min(Int(inNumberFrames), player.scratchCapacity)
        // Always drain ringBuffer so latency never builds up while muted.
        _ = player.ringBuffer.read(into: player.monoScratch, count: count)
        let gateOpen = player.gateOpenLock.withLock { $0 }

        let buffers = UnsafeMutableAudioBufferListPointer(ioData)
        for buf in buffers {
            guard let ptr = buf.mData?.assumingMemoryBound(to: Float.self) else { continue }
            if gateOpen {
                ptr.update(from: player.monoScratch, count: count)
                if count < Int(inNumberFrames) {
                    for i in count..<Int(inNumberFrames) {
                        ptr[i] = 0
                    }
                }
            } else {
                for i in 0..<Int(inNumberFrames) {
                    ptr[i] = 0
                }
            }
        }
        return noErr
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        guard status == noErr else {
            throw CoreAudioError.osStatus(step, status)
        }
    }
}

/// Observes CoreAudio device attach/detach events on macOS.
final class CoreAudioDeviceWatcher: @unchecked Sendable {
    private var listenerBlock: AudioObjectPropertyListenerBlock?
    private let queue = DispatchQueue(label: "me.kv.mic-bridge.device-watcher")

    func start(onChange: @escaping @Sendable () -> Void) {
        stop()
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            onChange()
        }
        self.listenerBlock = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, block)
    }

    func stop() {
        guard let block = listenerBlock else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, block)
        listenerBlock = nil
    }

    deinit {
        stop()
    }
}

/// Polls macOS CoreAudio Process Object List every 50 ms to detect whether an external recording app
/// (such as Typeless, Zoom, or Discord) is actively capturing microphone input.
final class CoreAudioInputActivityMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "me.kv.mic-bridge.input-monitor", qos: .utility)
    private var timer: DispatchSourceTimer?
    private let selfPID = ProcessInfo.processInfo.processIdentifier
    private var lastActiveAt: Date = .distantPast
    private var lastGateState: Bool?

    func start(onGateChange: @escaping @Sendable (Bool) -> Void) {
        stop()
        lastGateState = nil
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now(), repeating: .milliseconds(50), leeway: .milliseconds(10))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let now = Date()
            if self.hasActiveExternalRecorder() {
                self.lastActiveAt = now
            }
            // Keep gate open for 350 ms after recorder stops so final syllable is never clipped.
            let shouldOpen = now.timeIntervalSince(self.lastActiveAt) < 0.35
            if self.lastGateState != shouldOpen {
                self.lastGateState = shouldOpen
                onGateChange(shouldOpen)
            }
        }
        timer = source
        source.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        lastGateState = nil
    }

    deinit {
        stop()
    }

    private func hasActiveExternalRecorder() -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0
        else {
            return false
        }

        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else {
            return false
        }

        var inAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pidAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var bidAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        for id in ids {
            var isRunningInput: UInt32 = 0
            var uSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(id, &inAddr, 0, nil, &uSize, &isRunningInput) == noErr,
                  isRunningInput != 0
            else {
                continue
            }

            var pid: pid_t = 0
            var pSize = UInt32(MemoryLayout<pid_t>.size)
            _ = AudioObjectGetPropertyData(id, &pidAddr, 0, nil, &pSize, &pid)

            var cf: Unmanaged<CFString>?
            var bSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var bundleID = ""
            if AudioObjectGetPropertyData(id, &bidAddr, 0, nil, &bSize, &cf) == noErr,
               let unwrapped = cf?.takeRetainedValue() {
                bundleID = unwrapped as String
            }

            if InputActivityFilter.isExternalRecordingProcess(bundleID: bundleID, pid: pid, selfPID: selfPID) {
                return true
            }
        }
        return false
    }
}
