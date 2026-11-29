import AVFoundation
import Foundation

struct CaptionAudio {
    let phrase: Int
    let audio: Data
    let isFinal: Bool
}

struct CaptionQueue {
    private var finished: [CaptionAudio] = []
    private var preview: CaptionAudio?

    var isEmpty: Bool { finished.isEmpty && preview == nil }

    // Returns true only when a finished phrase was dropped under load.
    mutating func append(_ item: CaptionAudio) -> Bool {
        if !item.isFinal {
            preview = item
            return false
        }

        if let preview, preview.phrase <= item.phrase { self.preview = nil }
        let dropped = finished.count >= 3
        if dropped { finished.removeFirst() }
        finished.append(item)
        return dropped
    }

    mutating func next() -> CaptionAudio? {
        if !finished.isEmpty { return finished.removeFirst() }
        let item = preview
        preview = nil
        return item
    }
}

struct SpeechSegments {
    static let sampleRate = 16_000
    private let samplesPerFrame = 320
    private let minimumSpeechRMS: Float = 0.0012
    private let preRollFrames = 10
    private let overlapFrames = 8
    private let durationLimit = 330
    private let firstPreview = 55
    private let previewInterval = 62
    private var leftover: [Int16] = []
    private var preRoll: [[Int16]] = []
    private var utterance: [Int16] = []
    private var noiseFloor: Float = 0.0004
    private var onset = 0
    private var voiced = 0
    private var silent = 0
    private var continuing = false
    private var phrase = 1
    private var lastPreview = 0

    mutating func append(_ samples: [Int16]) -> [CaptionAudio] {
        leftover.append(contentsOf: samples)
        let wholeFrames = leftover.count / samplesPerFrame
        var completed: [CaptionAudio] = []
        for index in 0..<wholeFrames {
            let start = index * samplesPerFrame
            let frame = Array(leftover[start..<(start + samplesPerFrame)])
            if let segment = appendFrame(frame) { completed.append(segment) }
        }
        leftover.removeFirst(wholeFrames * samplesPerFrame)
        return completed
    }

    private mutating func appendFrame(_ frame: [Int16]) -> CaptionAudio? {
        let energy = frame.reduce(Float.zero) { sum, sample in
            let scaled = Float(sample) / 32768
            return sum + scaled * scaled
        }
        let rms = sqrt(energy / Float(samplesPerFrame))
        let isSpeech = rms > max(minimumSpeechRMS, noiseFloor * (utterance.isEmpty ? 3.0 : 1.8))

        if utterance.isEmpty {
            if !isSpeech { noiseFloor = 0.98 * noiseFloor + 0.02 * rms }
            preRoll.append(frame)
            if preRoll.count > preRollFrames { preRoll.removeFirst() }
            onset = isSpeech ? onset + 1 : 0
            if onset >= 3 {
                utterance = preRoll.flatMap { $0 }
                preRoll.removeAll(keepingCapacity: true)
                voiced = onset
            }
            return nil
        }

        utterance.append(contentsOf: frame)
        if isSpeech { voiced += 1 }
        silent = isSpeech ? 0 : silent + 1
        let duration = utterance.count / samplesPerFrame
        let pause = duration >= 210 ? 14 : 24
        let atLimit = duration >= durationLimit
        let endedAtPause = silent >= pause || (atLimit && silent >= overlapFrames)
        guard endedAtPause || atLimit else {
            let nextPreview = lastPreview == 0 ? firstPreview : lastPreview + previewInterval
            guard duration >= nextPreview, voiced >= 26, isSpeech else { return nil }
            lastPreview = duration
            return CaptionAudio(phrase: phrase, audio: utterance.withUnsafeBytes { Data($0) }, isFinal: false)
        }

        // Retain a little trailing audio for the consonant at the end of a phrase.
        let trimmedFrames = max(0, silent - overlapFrames)
        let segment = utterance.prefix(utterance.count - trimmedFrames * samplesPerFrame)
        // A short response such as “はい” can have fewer than 200 ms of voiced frames.
        let finished = voiced >= (continuing ? 7 : 8)
            ? CaptionAudio(phrase: phrase, audio: segment.withUnsafeBytes { Data($0) }, isFinal: true)
            : nil
        if atLimit && !endedAtPause {
            // Carry the cut syllable into the next segment without making speech trigger a new onset.
            utterance = Array(utterance.suffix(overlapFrames * samplesPerFrame))
            continuing = true
        } else {
            utterance.removeAll(keepingCapacity: true)
            silent = 0
            continuing = false
        }
        onset = 0
        voiced = 0
        phrase += 1
        lastPreview = 0
        return finished
    }
}

final class AudioInput {
    enum InputError: Error { case noDevice }

    final class Converter {
        private let converter: AVAudioConverter
        private let format: AVAudioFormat
        private var segments = SpeechSegments()

        init?(from source: AVAudioFormat) {
            guard source.channelCount > 0, source.sampleRate > 0,
                  let pcm = AVAudioFormat(commonFormat: .pcmFormatInt16,
                                         sampleRate: Double(SpeechSegments.sampleRate),
                                         channels: 1, interleaved: true),
                  let converter = AVAudioConverter(from: source, to: pcm) else { return nil }
            converter.downmix = source.channelCount > 1
            self.format = pcm
            self.converter = converter
        }

        func consume(_ input: AVAudioPCMBuffer) -> [CaptionAudio] {
            let ratio = format.sampleRate / input.format.sampleRate
            let capacity = AVAudioFrameCount(ceil(Double(input.frameLength) * ratio)) + 32
            guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return [] }
            var delivered = false
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, state in
                guard !delivered else {
                    state.pointee = .noDataNow
                    return nil
                }
                delivered = true
                state.pointee = .haveData
                return input
            }
            guard status != .error, output.frameLength > 0, let pcm = output.int16ChannelData?[0] else { return [] }
            return segments.append(Array(UnsafeBufferPointer(start: pcm, count: Int(output.frameLength))))
        }
    }

    private let engine = AVAudioEngine()
    private var hasTap = false
    private var observer: NSObjectProtocol?

    func start(onSegment: @escaping (CaptionAudio) -> Void, onDeviceChange: @escaping () -> Void) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard let converter = Converter(from: format) else { throw InputError.noDevice }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            for audio in converter.consume(buffer) { onSegment(audio) }
        }
        hasTap = true
        do {
            try engine.start()
        } catch {
            stop()
            throw error
        }
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            guard let self, !self.engine.isRunning else { return }
            onDeviceChange()
        }
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.stop()
        if hasTap { engine.inputNode.removeTap(onBus: 0) }
        hasTap = false
    }
}
