import AppKit

@main
struct OverlayTests {
    static let short = "Photoshop を開いて、レイヤーパネルから三番目の画像を選択してください。"
    static let lecture = "本文の段落スタイルを作成したら、名前を「本文」に変更してください。文字サイズと行間を確認し、左側のツールバーからテキストツールを選択します。本文フレームの内側にカーソルを置いて変更を適用し、ページを拡大して日本語の約物の位置とそろっているかを目で確かめます。作業が終わったらPDFを書き出してください。"
    static let long = lecture + " すべてのページを確認して、最後にファイル名へ今日の日付を入れてください。"
    static let overflow = String(repeating: long + " ", count: 8) + "最後の指示まで確認しました。"

    static func height(_ body: String, width: CGFloat, large: Bool) -> CGFloat {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = large ? 5 : 3
        let text = NSAttributedString(string: body, attributes: [
            .font: NSFont.systemFont(ofSize: large ? 33 : 26, weight: .medium),
            .paragraphStyle: paragraph
        ])
        return ceil(text.boundingRect(with: NSSize(width: width - 4, height: 10_000),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading]).height) + 6
    }

    static func testPlacement() {
        let screens = [NSRect(x: 0, y: 0, width: 2048, height: 1122),
                       NSRect(x: -1280, y: 80, width: 1280, height: 720),
                       NSRect(x: 0, y: -600, width: 1024, height: 600)]
        for visible in screens {
            for large in [false, true] {
                for text in [short, lecture, long, overflow] {
                    let layout = CaptionLayout(visible: visible, largeText: large) {
                        height(text, width: $0, large: large)
                    }
                    precondition(visible.contains(layout.panel), "Caption window must stay on its display")
                    precondition(visible.maxX - layout.panel.maxX == 20)
                    precondition(visible.maxY - layout.panel.maxY == 18)
                    precondition(layout.overflows == (text == overflow), "Only oversized text needs scrolling")
                    if text == short { precondition(layout.panel.width == (large ? 578 : 464)) }
                }
            }
        }
    }

    static func testDisplaySelection() {
        var selection = CaptionDisplaySelection(preferredID: 11)
        precondition(selection.resolve(connected: [11, 22], defaultID: 22) == 11)
        precondition(selection.resolve(connected: [22, 33], defaultID: 22) == 22)
        precondition(selection.resolve(connected: [22, 33], defaultID: 33) == 22, "Pointer movement must not move the panel")
        precondition(selection.resolve(connected: [11, 22, 33], defaultID: 33) == 11)
        selection.preferredID = 33
        precondition(selection.resolve(connected: [11, 22, 33], defaultID: 11) == 33)
        precondition(selection.resolve(connected: [], defaultID: nil) == nil)
    }

    static func testPreferencesAndHistory() {
        let display = NSRect(x: -1280, y: 80, width: 1280, height: 720)
        let first = NSRect(x: -1150, y: 500, width: 330, height: 140)
        let saved = CaptionPosition(screen: 12, frame: first, visible: display)
        let taller = saved.apply(to: NSRect(x: 0, y: 0, width: 330, height: 230), within: display)
        precondition(taller.minX == first.minX && taller.maxY == first.maxY)
        let edge = CaptionPosition(screen: 12, frame: NSRect(x: -60, y: 260, width: 330, height: 140), visible: display)
        let clamped = edge.apply(to: first, within: display)
        precondition(display.contains(clamped) && clamped.maxX == display.maxX)
        let legacy = Data(#"{"style":"bubble","opacity":0.7,"fontFamily":"","fontSize":19,"lineSpacing":5,"visibleCaptions":4}"#.utf8)
        let migrated = try! JSONDecoder().decode(CaptionAppearance.self, from: legacy)
        precondition(migrated.style == .text && migrated.fontSize == 19 && migrated.visibleCaptions == 4)
        let previousHighlight = Data(#"{"style":"text","opacity":0.7,"fontFamily":"","fontSize":19,"lineSpacing":5,"visibleCaptions":4,"textBackground":{"red":0.9,"green":0.9,"blue":0.9}}"#.utf8)
        let highlighted = try! JSONDecoder().decode(CaptionAppearance.self, from: previousHighlight)
        precondition(highlighted.style == .background && highlighted.textBackground != nil)
        let encoded = try! JSONEncoder().encode(highlighted)
        precondition(try! JSONDecoder().decode(CaptionAppearance.self, from: encoded) == highlighted)
        var history = CaptionHistory(capacity: 3)
        for value in ["最初", "次", "第三", "最後"] { history.append(value) }
        precondition(history.entries == ["次", "第三", "最後"])
        precondition(history.previous(maximum: 3, showingPreview: false) == ["次", "第三"])
        precondition(history.previous(maximum: 3, showingPreview: true) == ["第三", "最後"])
    }

    static func testWindowDrag() {
        for style in CaptionAppearance.Style.allCases {
            let overlay = Overlay()
            overlay.appearance.style = style
            overlay.render(caption: short)
            let window = overlay.window
            let origin = window.frame.origin
            let scroll = descendants(window.contentView!).compactMap { $0 as? NSScrollView }.first!
            precondition(!descendants(window.contentView!).contains(where: { $0 is NSButton }))
            let textPoint = NSPoint(x: scroll.frame.midX, y: scroll.frame.midY)
            func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                   clickCount: 1, pressure: 1)!
            }
            var openedContextMenu = false
            window.contextMenu = { _ in openedContextMenu = true }
            window.sendEvent(event(.rightMouseDown, textPoint))
            precondition(openedContextMenu, "Buttonless captions must still open the capture menu")
            window.sendEvent(event(.leftMouseDown, textPoint))
            window.sendEvent(event(.leftMouseDragged, NSPoint(x: textPoint.x - 80, y: textPoint.y - 32)))
            window.sendEvent(event(.leftMouseUp, textPoint))
            precondition(window.frame.origin == NSPoint(x: origin.x - 80, y: origin.y - 32))
            precondition(overlay.position != nil, "Drag must persist for every style")
        }
    }

    static func descendants(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(descendants(_:))
    }

    static func testRenderedCaption() {
        let overlay = Overlay()
        overlay.largeText = true
        overlay.render(caption: long)
        guard let content = overlay.window.contentView,
              let scroll = descendants(content).compactMap({ $0 as? NSScrollView }).first,
              let label = scroll.documentView as? NSTextField else { preconditionFailure("Missing caption view") }
        precondition(label.stringValue == long)
        precondition((label.attributedStringValue.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize == 33)
        if let visible = Overlay.defaultScreen?.visibleFrame, visible.height >= 600 {
            precondition(!scroll.hasVerticalScroller, "The 188-character caption fits the expanded panel")
        }
        overlay.render(caption: overflow)
        precondition(label.stringValue.hasSuffix("最後の指示まで確認しました。"))
        precondition(scroll.hasVerticalScroller && label.frame.height > scroll.contentView.bounds.height)
        precondition(scroll.frame.width - label.frame.width >= 19, "The scrollbar must not cover caption text")
        let clip = scroll.contentView
        let lowerEdge = clip.isFlipped ? label.frame.height - clip.bounds.height : 0
        clip.scroll(to: NSPoint(x: 0, y: lowerEdge))
        let previousPosition = clip.bounds.origin
        overlay.render(caption: overflow)
        precondition(clip.bounds.origin == previousPosition, "A status update must keep the reader's position")
        overlay.render(caption: short)
        precondition(!scroll.hasVerticalScroller && label.stringValue == short && clip.bounds.origin == .zero)

        precondition(CaptionAppearance().style == .text && CaptionAppearance().lineBackground == nil)
        precondition(CaptionDirection.presets.count == 6 && CaptionDirection.preset(nil) == .standard)
        precondition(CaptionDirection.standard.selectingSource(.english).identifier == "en-ja")
        precondition(CaptionDirection.standard.selectingSource(.japanese).identifier == "ja-ko")
        precondition(CaptionDirection.standard.selectingTarget(.english).identifier == "ko-en")
        precondition(CaptionDirection.standard.selectingTarget(.korean).identifier == "ja-ko")
        for direction in CaptionDirection.presets {
            precondition(CaptionDirection.preset(direction.identifier) == direction)
            for count in 1...8 {
                overlay.render(caption: short, samples: direction.target.samples(count: count))
                precondition(label.stringValue.components(separatedBy: "\n").count == count)
            }
        }
        overlay.render(caption: short)
        precondition(label.stringValue == short)
    }

    static func testLineBackground() {
        let overlay = Overlay()
        overlay.appearance.style = .background
        let warmYellow = NSColor(srgbRed: 1, green: 0.83, blue: 0.18, alpha: 1)
        overlay.appearance.textBackground = CaptionColor(warmYellow)
        overlay.render(caption: "Short",
                       previous: ["A longer highlighted first line"])
        let label = descendants(overlay.window.contentView!).compactMap { ($0 as? NSScrollView)?.documentView as? NSTextField }.first!
        let ink = label.attributedStringValue.attribute(.foregroundColor, at: label.stringValue.utf16.count - 2,
                                                        effectiveRange: nil) as? NSColor
        precondition(ink == NSColor.black, "Light caption highlights need dark text")
        let rep = label.bitmapImageRepForCachingDisplay(in: label.bounds)!
        label.cacheDisplay(in: label.bounds, to: rep)
        let highlightWidths = (0..<rep.pixelsHigh).map { y in
            (0..<rep.pixelsWide).filter { x in
                guard let pixel = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                return pixel.alphaComponent > 0.9 && pixel.redComponent > 0.8 && pixel.greenComponent > 0.6 && pixel.blueComponent < 0.55
            }.count
        }
        precondition(highlightWidths.contains(where: { $0 > rep.pixelsWide / 3 }))
        precondition(highlightWidths.contains(where: { $0 > 10 && $0 < rep.pixelsWide / 3 }))
        precondition(highlightWidths.allSatisfy { $0 < rep.pixelsWide })
        overlay.appearance.style = .text
        precondition(overlay.appearance.lineBackground == nil && overlay.appearance.textBackground == CaptionColor(warmYellow))
    }

    static func testWrappingAndAlignment() {
        let overlay = Overlay()
        let mixed = "first second well-known final 디자인 크리에이티브 프로그램"
        for alignment in CaptionAppearance.Alignment.allCases {
            overlay.appearance.alignment = alignment
            overlay.render(caption: mixed)
            let label = descendants(overlay.window.contentView!).compactMap { ($0 as? NSScrollView)?.documentView as? NSTextField }.first!
            let text = label.attributedStringValue
            let paragraph = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as! NSParagraphStyle
            precondition(paragraph.alignment == alignment.textAlignment && paragraph.hyphenationFactor == 0)

            let storage = NSTextStorage(attributedString: text)
            let layout = NSLayoutManager()
            let width = ceil(("first second well-" as NSString).size(withAttributes: [.font: overlay.appearance.font]).width)
            let container = NSTextContainer(size: NSSize(width: width + 1, height: 1000))
            container.lineFragmentPadding = 0
            storage.addLayoutManager(layout)
            layout.addTextContainer(container)
            var lines: [String] = []
            layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, _, _, range, _ in
                let characters = layout.characterRange(forGlyphRange: range, actualGlyphRange: nil)
                lines.append((mixed as NSString).substring(with: characters).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            precondition(lines.first == "first second well-", "An existing hyphen should remain a wrapping point: \(lines)")
            precondition(lines.contains(where: { $0.contains("크리에이티브") }), "Keep Hangul words whole")
        }
    }

    static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        testPlacement()
        testDisplaySelection()
        testPreferencesAndHistory()
        testWindowDrag()
        testRenderedCaption()
        testLineBackground()
        testWrappingAndAlignment()
        print("Caption layout, overflow and display selection tests passed.")
    }
}
