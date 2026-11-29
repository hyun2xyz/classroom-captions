import AppKit
import AVFoundation
import CoreAudio

struct CapturableApp: Equatable {
    let bundleID: String
    let name: String

    static var running: [CapturableApp] {
        let ownID = Bundle.main.bundleIdentifier
        var seen: Set<String> = []
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, !app.isTerminated, let id = app.bundleIdentifier,
                  id != ownID, seen.insert(id).inserted else { return nil }
            return CapturableApp(bundleID: id, name: app.localizedName ?? id)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

final class ProcessAudioInput {
    enum State { case waiting, capturing }

    struct CaptureError: LocalizedError {
        let stage: String
        let status: OSStatus

        var errorDescription: String? {
            tr("앱 소리를 시작할 수 없어요. 시스템 오디오 녹음 권한을 확인하세요. (%@ %d)", stage, status)
        }
    }

    private let appID: String
    private let controlQueue = DispatchQueue(label: "classroom-captions.app-audio-control", qos: .userInitiated)
    private let audioQueue = DispatchQueue(label: "classroom-captions.app-audio", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private var activeProcesses: [AudioObjectID] = []
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var callback: AudioDeviceIOProcID?
    private var started = false

    init(appID: String) { self.appID = appID }

    func start(onSegment: @escaping (CaptionAudio) -> Void, onState: @escaping (State) -> Void,
               onError: @escaping (Error) -> Void) {
        controlQueue.async { [self] in
            // Core Audio can wait for a system permission prompt or an audio device.
            let timer = DispatchSource.makeTimerSource(queue: controlQueue)
            timer.schedule(deadline: .now(), repeating: .seconds(1))
            timer.setEventHandler { [weak self] in
                guard let self else { return }
                do {
                    try self.refresh(onSegment: onSegment) { state in
                        DispatchQueue.main.async { onState(state) }
                    }
                } catch {
                    self.close()
                    DispatchQueue.main.async { onError(error) }
                }
            }
            self.timer = timer
            timer.resume()
        }
    }

    private func refresh(onSegment: @escaping (CaptionAudio) -> Void, onState: (State) -> Void) throws {
        let processes = try matchingProcesses()
        guard processes != activeProcesses else {
            if processes.isEmpty { onState(.waiting) }
            return
        }
        closeTap()
        if processes.isEmpty {
            onState(.waiting)
        } else {
            do { try openTap(processes: processes, onSegment: onSegment) }
            catch { closeTap(); throw error }
            activeProcesses = processes
            onState(.capturing)
        }
    }

    // Matching is restricted to the chosen running bundle and executables inside that same bundle.
    private func matchingProcesses() throws -> [AudioObjectID] {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: appID).filter { !$0.isTerminated }
        if apps.isEmpty { return [] }
        let pids = Set(apps.map(\.processIdentifier))
        let paths = apps.compactMap { $0.bundleURL?.resolvingSymlinksInPath().path }.map { $0 + "/" }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = Self.address(kAudioHardwarePropertyProcessObjectList)
        var length: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(system, &address, 0, nil, &length), "processes")
        if length == 0 { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(length) / MemoryLayout<AudioObjectID>.size)
        // Processes may exit or appear between getting the size and reading the list. Retry on the next tick.
        let status = objects.withUnsafeMutableBytes { bytes in
            AudioObjectGetPropertyData(system, &address, 0, nil, &length, bytes.baseAddress!)
        }
        if status == kAudioHardwareBadPropertySizeError { return activeProcesses }
        try check(status, "processes")
        return objects.prefix(Int(length) / MemoryLayout<AudioObjectID>.size).filter { object in
            var address = Self.address(kAudioProcessPropertyPID)
            var pid: pid_t = 0
            var size = UInt32(MemoryLayout<pid_t>.size)
            guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &pid) == noErr,
                  pid > 0, pid != ProcessInfo.processInfo.processIdentifier else { return false }
            if pids.contains(pid) { return true }
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return false }
            let executable = URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath().path
            return paths.contains { executable.hasPrefix($0) }
        }.sorted()
    }

    private func openTap(processes: [AudioObjectID], onSegment: @escaping (CaptionAudio) -> Void) throws {
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "han young App Audio"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(description, &tap), "tap")

        var formatAddress = Self.address(kAudioTapPropertyFormat)
        var stream = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try check(AudioObjectGetPropertyData(tap, &formatAddress, 0, nil, &size, &stream), "format")
        guard let format = AVAudioFormat(streamDescription: &stream), let converter = AudioInput.Converter(from: format) else {
            throw CaptureError(stage: "format", status: kAudioHardwareUnsupportedOperationError)
        }
        let composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: "han young App Audio",
            kAudioAggregateDeviceUIDKey: "io.github.hyun2xyz.classroom-captions.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true
            ]]
        ]
        try check(AudioHardwareCreateAggregateDevice(composition as CFDictionary, &device), "device")

        // Initialize the aggregate device format before Core Audio requests its IO context.
        var rateAddress = Self.address(kAudioDevicePropertyNominalSampleRate)
        var rate = format.sampleRate
        try check(AudioObjectSetPropertyData(device, &rateAddress, 0, nil,
                                             UInt32(MemoryLayout<Float64>.size), &rate), "sample rate")
        var framesAddress = Self.address(kAudioDevicePropertyBufferFrameSize)
        var frames = UInt32((rate / 100).rounded())
        try check(AudioObjectSetPropertyData(device, &framesAddress, 0, nil,
                                             UInt32(MemoryLayout<UInt32>.size), &frames), "buffer size")

        try check(AudioDeviceCreateIOProcIDWithBlock(&callback, device, audioQueue) { _, input, _, _, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil) else { return }
            for segment in converter.consume(buffer) { onSegment(segment) }
        }, "callback")
        try check(AudioDeviceStart(device, callback), "start")
        started = true
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private func check(_ status: OSStatus, _ stage: String) throws {
        if status != noErr { throw CaptureError(stage: stage, status: status) }
    }

    private func closeTap() {
        if started { _ = AudioDeviceStop(device, callback) }
        started = false
        if let callback { _ = AudioDeviceDestroyIOProcID(device, callback) }
        callback = nil
        if device != kAudioObjectUnknown { _ = AudioHardwareDestroyAggregateDevice(device) }
        device = AudioObjectID(kAudioObjectUnknown)
        if tap != kAudioObjectUnknown { _ = AudioHardwareDestroyProcessTap(tap) }
        tap = AudioObjectID(kAudioObjectUnknown)
        activeProcesses = []
    }

    private func close() {
        timer?.cancel()
        timer = nil
        closeTap()
    }

    func stop() { controlQueue.async { [self] in close() } }

    deinit { close() }
}
