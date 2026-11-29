import AppKit

enum CaptionLanguage: String, Codable, CaseIterable {
    case korean = "ko", japanese = "ja", english = "en"

    var title: String {
        switch self {
        case .korean: return tr("한국어")
        case .japanese: return tr("일본어")
        case .english: return tr("영어")
        }
    }

    var nativeTitle: String {
        switch self {
        case .korean: return "한국어"
        case .japanese: return "日本語"
        case .english: return "English"
        }
    }

    var placeholder: String {
        switch self {
        case .korean: return "한국어 자막"
        case .japanese: return "日本語字幕"
        case .english: return "English captions"
        }
    }

    var waiting: String {
        switch self {
        case .korean: return "번역을 기다리는 중…"
        case .japanese: return "翻訳を待っています…"
        case .english: return "Waiting for translation…"
        }
    }

    func samples(count: Int) -> [String] {
        let examples: [String]
        switch self {
        case .korean:
            examples = ["이것은 예시 자막입니다.", "글자 크기를 조절해 보세요.", "줄 사이 간격을 확인하세요.",
                        "알맞은 서체를 선택하세요.", "자막 위치를 옮길 수 있어요.", "배경색을 바꿀 수 있어요.",
                        "원하는 방향으로 정렬하세요.", "표시할 자막 개수를 고르세요."]
        case .japanese:
            examples = ["これはサンプル字幕です。", "文字サイズを調整できます。", "行間を確認できます。",
                        "書体を選べます。", "字幕の位置を移動できます。", "背景色を変更できます。",
                        "文字の揃え方を選べます。", "表示する字幕の件数を選べます。"]
        case .english:
            examples = ["This is sample text.", "Adjust the text size.", "Check the line spacing.",
                        "Choose a font.", "Move the caption window.", "Change the background color.",
                        "Set the text alignment.", "Choose how many captions to show."]
        }
        return Array(examples.prefix(max(0, count)))
    }
}

struct CaptionDirection: Codable, Equatable {
    let source: CaptionLanguage
    let target: CaptionLanguage

    static let presets = CaptionLanguage.allCases.flatMap { source in
        CaptionLanguage.allCases.filter { $0 != source }.map { CaptionDirection(source: source, target: $0) }
    }
    static let standard = CaptionDirection(source: .korean, target: .japanese)
    var identifier: String { "\(source.rawValue)-\(target.rawValue)" }

    static func preset(_ identifier: String?) -> Self {
        presets.first { $0.identifier == identifier } ?? standard
    }

    func selectingSource(_ language: CaptionLanguage) -> Self {
        Self(source: language, target: language == target ? source : target)
    }

    func selectingTarget(_ language: CaptionLanguage) -> Self {
        Self(source: language == source ? target : source, target: language)
    }
}

struct CaptionColor: Codable, Equatable {
    let red: Double
    let green: Double
    let blue: Double

    init?(_ color: NSColor) {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        red = srgb.redComponent
        green = srgb.greenComponent
        blue = srgb.blueComponent
    }

    var color: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    var prefersDarkText: Bool {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue) > 0.179
    }
}

struct CaptionAppearance: Codable, Equatable {
    enum Style: String, Codable, CaseIterable {
        case text = "text-only", background = "line-background"

        var title: String {
            switch self {
            case .text: return tr("텍스트만")
            case .background: return tr("배경")
            }
        }
    }

    enum Alignment: String, Codable, CaseIterable {
        case left, center, right

        var textAlignment: NSTextAlignment {
            switch self {
            case .left: return .left
            case .center: return .center
            case .right: return .right
            }
        }
    }

    var style: Style = .text
    var alignment: Alignment = .left
    var opacity: Double = 1
    var fontFamily = ""
    var fontSize: Double = 26
    var lineSpacing: Double = 3
    var visibleCaptions = 1
    var textBackground: CaptionColor?

    private enum CodingKeys: String, CodingKey {
        case style, alignment, opacity, fontFamily, fontSize, lineSpacing, visibleCaptions, textBackground
    }

    private enum LegacyKey: String, CodingKey { case panelBackground }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try decoder.container(keyedBy: LegacyKey.self)
        let rawStyle = try values.decode(String.self, forKey: .style)
        let lineColor = try values.decodeIfPresent(CaptionColor.self, forKey: .textBackground)
        style = Style(rawValue: rawStyle) ?? (rawStyle == "text" && lineColor != nil ? .background : .text)
        alignment = try values.decodeIfPresent(Alignment.self, forKey: .alignment) ?? .left
        opacity = try values.decode(Double.self, forKey: .opacity)
        fontFamily = try values.decode(String.self, forKey: .fontFamily)
        fontSize = try values.decode(Double.self, forKey: .fontSize)
        lineSpacing = try values.decode(Double.self, forKey: .lineSpacing)
        visibleCaptions = try values.decode(Int.self, forKey: .visibleCaptions)
        textBackground = try lineColor ?? legacy.decodeIfPresent(CaptionColor.self, forKey: .panelBackground)
    }

    static let defaultBackground = CaptionColor(.white)!
    var lineBackground: NSColor? {
        guard style == .background, opacity > 0 else { return nil }
        return (textBackground ?? Self.defaultBackground).color.withAlphaComponent(opacity)
    }
    var foreground: NSColor {
        if style == .background, opacity >= 0.55, (textBackground ?? Self.defaultBackground).prefersDarkText {
            return .black
        }
        return .white
    }

    var width: CGFloat { fontSize >= 32 ? 578 : 464 }
    var maximumWidth: CGFloat { fontSize >= 32 ? 700 : 580 }

    var font: NSFont {
        let fallback = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        guard !fontFamily.isEmpty else { return fallback }
        return NSFontManager.shared.font(withFamily: fontFamily, traits: [], weight: 5, size: fontSize) ?? fallback
    }
}

enum CaptionInput: Equatable {
    case microphone
    case app(bundleID: String, name: String)

    var isApp: Bool { self != .microphone }

    static func saved(in defaults: UserDefaults) -> CaptionInput {
        guard let bundleID = defaults.string(forKey: "caption.input.bundle") else { return .microphone }
        return .app(bundleID: bundleID, name: defaults.string(forKey: "caption.input.name") ?? bundleID)
    }

    func save(in defaults: UserDefaults) {
        switch self {
        case .microphone:
            defaults.removeObject(forKey: "caption.input.bundle")
            defaults.removeObject(forKey: "caption.input.name")
        case .app(let bundleID, let name):
            defaults.set(bundleID, forKey: "caption.input.bundle")
            defaults.set(name, forKey: "caption.input.name")
        }
    }
}

struct CaptionPosition: Codable, Equatable {
    let screen: UInt32
    let left: Double
    let top: Double

    init(screen: UInt32, frame: NSRect, visible: NSRect) {
        self.screen = screen
        left = frame.minX - visible.minX
        top = visible.maxY - frame.maxY
    }

    func apply(to frame: NSRect, within visible: NSRect) -> NSRect {
        let x = min(max(visible.minX, visible.minX + left), max(visible.minX, visible.maxX - frame.width))
        let y = min(max(visible.minY, visible.maxY - top - frame.height), max(visible.minY, visible.maxY - frame.height))
        return NSRect(origin: NSPoint(x: x, y: y), size: frame.size)
    }
}

struct CaptionHistory {
    private(set) var entries: [String] = []
    let capacity: Int

    init(capacity: Int = 200) { self.capacity = max(1, capacity) }

    mutating func append(_ text: String) {
        guard !text.isEmpty else { return }
        if entries.count == capacity { entries.removeFirst() }
        entries.append(text)
    }

    func previous(maximum: Int, showingPreview: Bool) -> [String] {
        let past = showingPreview ? entries[...] : entries.dropLast()
        return Array(past.suffix(max(0, maximum - 1)))
    }

    var text: String { entries.joined(separator: "\n\n") }
}
