import Foundation
import AVFoundation

@main
struct SpeechSegmentsTests {
    static func samples(frames: Int, value: Int16) -> [Int16] {
        Array(repeating: value, count: frames * 320)
    }

    static func values(_ segment: Data) -> [Int16] {
        segment.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    }

    static func main() {
        let stereo = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 2, interleaved: false)!
        let converter = AudioInput.Converter(from: stereo)!
        let buffer = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: 320)!
        buffer.frameLength = 320
        let channels = buffer.floatChannelData!
        var rightChannelUpdates = [CaptionAudio]()
        for frame in 0..<105 {
            for index in 0..<320 {
                channels[0][index] = 0
                channels[1][index] = frame < 75 ? 0.12 : 0
            }
            rightChannelUpdates.append(contentsOf: converter.consume(buffer))
        }
        precondition(rightChannelUpdates.contains(where: \.isFinal), "Stereo speech on the right must reach the recognizer")

        var speaking = SpeechSegments()
        precondition(speaking.append(samples(frames: 60, value: 0)).isEmpty, "Silence must not emit a preview")
        let firstPreview = speaking.append(samples(frames: 55, value: 1200))
        precondition(firstPreview.count == 1 && !firstPreview[0].isFinal, "Show a draft before a pause")
        let laterPreview = speaking.append(samples(frames: 62, value: 1300))
        precondition(laterPreview.count == 1 && !laterPreview[0].isFinal)
        precondition(laterPreview[0].phrase == firstPreview[0].phrase)
        precondition(laterPreview[0].audio.count > firstPreview[0].audio.count)
        let settled = speaking.append(samples(frames: 24, value: 0))
        precondition(settled.count == 1 && settled[0].isFinal && settled[0].phrase == firstPreview[0].phrase)

        var quiet = SpeechSegments()
        precondition(quiet.append(samples(frames: 75, value: 13)).isEmpty)
        let quietUpdates = quiet.append(samples(frames: 65, value: 80) + samples(frames: 24, value: 13))
        precondition(quietUpdates.contains(where: { !$0.isFinal }) && quietUpdates.contains(where: \.isFinal),
                     "Quiet speech above the room noise needs both a draft and a final caption")

        var short = SpeechSegments()
        let brief = short.append(samples(frames: 8, value: 900) + samples(frames: 24, value: 0))
        precondition(brief.count == 1 && brief[0].isFinal, "Keep short spoken responses")
        let click = short.append(samples(frames: 3, value: 900) + samples(frames: 24, value: 0))
        precondition(click.isEmpty, "Discard very short transients")

        var beforePause = SpeechSegments()
        let untilPause = samples(frames: 269, value: 1200) + samples(frames: 15, value: 0)
        let first = beforePause.append(untilPause).filter(\.isFinal)
        precondition(first.count == 1 && values(first[0].audio).contains(1200), "A late 300-ms pause should release the first phrase")
        let second = beforePause.append(samples(frames: 80, value: 2400) + samples(frames: 24, value: 0)).filter(\.isFinal)
        precondition(second.count == 1 && values(second[0].audio).contains(2400) && !values(second[0].audio).contains(1200),
                     "A phrase after a natural pause should have its own onset")

        var withoutPause = SpeechSegments()
        let firstVoice = (0..<330).flatMap { samples(frames: 1, value: 1200 + Int16($0)) }
        let forced = withoutPause.append(firstVoice).filter(\.isFinal)
        precondition(forced.count == 1 && forced[0].audio.count == 330 * 320 * 2, "The hard cap is 6.6 seconds")
        let tail = withoutPause.append(samples(frames: 9, value: 2600) + samples(frames: 24, value: 0)).filter(\.isFinal)
        precondition(tail.count == 1, "A short continuation must survive a hard cut")
        let tailValues = values(tail[0].audio)
        precondition(tailValues.prefix(8 * 320).elementsEqual(firstVoice.suffix(8 * 320)), "Keep the cut audio as context")
        precondition(tailValues.dropFirst(8 * 320).prefix(9 * 320).allSatisfy { $0 == 2600 }, "Do not skip the continuation")
        var queue = CaptionQueue()
        precondition(!queue.append(firstPreview[0]))
        precondition(!queue.append(laterPreview[0]))
        precondition(queue.next()?.audio == laterPreview[0].audio, "Keep only the newest waiting draft")
        precondition(!queue.append(firstPreview[0]))
        precondition(!queue.append(settled[0]))
        precondition(queue.next()?.isFinal == true && queue.isEmpty, "A final caption supersedes its waiting draft")
        let laterPhrase = CaptionAudio(phrase: settled[0].phrase + 1, audio: laterPreview[0].audio, isFinal: false)
        precondition(!queue.append(laterPhrase))
        precondition(!queue.append(settled[0]))
        precondition(queue.next()?.isFinal == true && queue.next()?.phrase == laterPhrase.phrase)
        print("Speech segment and live queue tests passed.")
    }
}
