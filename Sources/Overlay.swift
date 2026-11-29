import AppKit

final class CaptionWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    var canDrag: ((NSPoint) -> Bool)?
    var didDrag: ((Bool) -> Void)?
    var contextMenu: ((NSEvent) -> Void)?
    private var dragStart: (pointer: NSPoint, origin: NSPoint)?
    private var moved = false
    var isDraggingCaption: Bool { dragStart != nil }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown where canDrag?(event.locationInWindow) == true:
            dragStart = (convertPoint(toScreen: event.locationInWindow), frame.origin)
            moved = false
        case .leftMouseDragged where dragStart != nil:
            if let start = dragStart {
                let pointer = convertPoint(toScreen: event.locationInWindow)
                let position = NSPoint(x: start.origin.x + pointer.x - start.pointer.x,
                                       y: start.origin.y + pointer.y - start.pointer.y)
                moved = moved || position != start.origin
                setFrameOrigin(position)
            }
        case .leftMouseUp where dragStart != nil:
            dragStart = nil
            didDrag?(moved)
        case .rightMouseDown where contextMenu != nil:
            contextMenu?(event)
        default:
            super.sendEvent(event)
        }
    }
}

private final class CaptionSurface: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class CaptionLabel: NSTextField {
    var lineBackground: NSColor?
    private let textInset = NSPoint(x: 4, y: 3)
    private lazy var lineLayout: (storage: NSTextStorage, manager: NSLayoutManager, container: NSTextContainer) = {
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer()
        container.lineFragmentPadding = 0
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        return (storage, manager, container)
    }()

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func measureText(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
        let (storage, manager, container) = lineLayout
        storage.setAttributedString(text)
        container.containerSize = NSSize(width: max(1, width - 2 * textInset.x), height: .greatestFiniteMagnitude)
        manager.ensureLayout(for: container)
        needsDisplay = true
        return ceil(manager.usedRect(for: container).height) + 2 * textInset.y
    }

    override func draw(_ dirtyRect: NSRect) {
        let (_, manager, container) = lineLayout
        let glyphs = manager.glyphRange(for: container)
        if let lineBackground {
            lineBackground.setFill()
            manager.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
                guard used.width > 0 else { return }
                let stripe = used.offsetBy(dx: self.textInset.x, dy: self.textInset.y).insetBy(dx: -4, dy: -1)
                let rect = stripe.intersection(self.bounds)
                if rect.intersects(dirtyRect) { NSBezierPath(rect: rect).fill() }
            }
        }
        manager.drawGlyphs(forGlyphRange: glyphs, at: textInset)
    }
}

struct CaptionLayout {
    let panel: NSRect
    let viewport: NSRect
    let documentWidth: CGFloat
    let documentHeight: CGFloat

    var overflows: Bool { documentHeight > viewport.height }

    init(visible: NSRect, largeText: Bool, measure: (CGFloat) -> CGFloat) {
        var appearance = CaptionAppearance()
        if largeText { appearance.fontSize = 33 }
        self.init(visible: visible, appearance: appearance, measure: measure)
    }

    init(visible: NSRect, appearance: CaptionAppearance, measure: (CGFloat) -> CGFloat) {
        let inset: CGFloat = 20
        let topMargin: CGFloat = 18
        let verticalInsets: CGFloat = 25
        let reservedWidth = 2 * inset
        let availableWidth = max(1, visible.width - 2 * inset)
        var width = min(appearance.width, availableWidth)
        var needed = measure(max(1, width - reservedWidth))
        let wide = min(appearance.maximumWidth, availableWidth)
        if needed > visible.height * 0.42 && wide > width {
            width = wide
            needed = measure(max(1, width - reservedWidth))
        }
        let viewportWidth = max(1, width - reservedWidth)
        let maxBodyHeight = max(1, floor(visible.height - 2 * topMargin - verticalInsets))
        if needed > maxBodyHeight {
            // Reserve space for the scrollbar so it cannot cover Japanese line endings.
            documentWidth = max(1, viewportWidth - 19)
            documentHeight = measure(documentWidth)
        } else {
            documentWidth = viewportWidth
            documentHeight = needed
        }
        let bodyHeight = min(documentHeight, maxBodyHeight)
        let height = bodyHeight + verticalInsets
        panel = NSRect(x: visible.maxX - width - inset, y: visible.maxY - height - topMargin,
                       width: width, height: height)
        viewport = NSRect(x: inset, y: 11, width: viewportWidth, height: bodyHeight)
    }
}

struct CaptionDisplaySelection {
    var preferredID: UInt32?
    private(set) var currentID: UInt32?

    mutating func resolve(connected: [UInt32], defaultID: UInt32?) -> UInt32? {
        if let preferredID, connected.contains(preferredID) {
            currentID = preferredID
        } else if let currentID, connected.contains(currentID) {
            return currentID
        } else {
            currentID = defaultID.flatMap { connected.contains($0) ? $0 : nil } ?? connected.first
        }
        return currentID
    }
}

final class Overlay: NSObject {
    let window = CaptionWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: true)
    var onPosition: ((CaptionPosition?) -> Void)?
    var position: CaptionPosition?
    var preferredScreenID: UInt32? {
        get { display.preferredID }
        set { display.preferredID = newValue }
    }
    var currentScreenID: UInt32? { display.currentID }
    var appearance = CaptionAppearance() {
        didSet { updateSurface() }
    }
    var largeText: Bool {
        get { appearance.fontSize >= 32 }
        set { appearance.fontSize = newValue ? 33 : 26 }
    }

    private var display = CaptionDisplaySelection()
    private let root = NSView()
    private let surface = CaptionSurface()
    private let dragSurface = CaptionSurface()
    private let caption = CaptionLabel(wrappingLabelWithString: "")
    private let scroll = NSScrollView()
    private var placementObserver: NSObjectProtocol?
    private(set) var lines: [String] = []
    private var previewing = false

    override init() {
        super.init()
        window.title = tr("수업 자막")
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isFloatingPanel = true
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.isMovable = false
        window.appearance = NSAppearance(named: .darkAqua)

        window.contentView = root
        surface.autoresizingMask = [.width, .height]
        root.addSubview(surface)
        dragSurface.wantsLayer = true
        // A fully clear WindowServer region passes mouse events to the app underneath.
        dragSurface.layer?.backgroundColor = NSColor(white: 0, alpha: 0.01).cgColor
        surface.addSubview(dragSurface)

        caption.textColor = .white
        caption.isSelectable = false
        caption.lineBreakMode = .byWordWrapping
        caption.maximumNumberOfLines = 0
        caption.cell?.truncatesLastVisibleLine = false
        scroll.documentView = caption
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .none
        surface.addSubview(scroll)
        window.canDrag = { [weak self] point in
            guard let self else { return false }
            if self.scroll.hasVerticalScroller, self.scroll.frame.contains(point),
               point.x >= self.scroll.frame.maxX - 19 { return false }
            return self.surface.bounds.contains(point)
        }
        window.didDrag = { [weak self] moved in
            if moved { self?.recordPosition() }
            else { self?.layout() }
        }
        updateSurface()
        placementObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.layout() }
    }

    private func updateSurface() {
        caption.lineBackground = appearance.lineBackground
    }

    func resetPosition() {
        position = nil
        onPosition?(nil)
        layout()
    }

    private func recordPosition() {
        if let screen = window.screen ?? Self.defaultScreen, let id = Self.id(for: screen) {
            preferredScreenID = id
            position = CaptionPosition(screen: id, frame: window.frame, visible: screen.visibleFrame)
            onPosition?(position)
        }
        layout()
    }

    static func id(for screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static var defaultScreen: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    func render(caption translation: String, previous: [String] = [], samples: [String] = []) {
        previewing = !samples.isEmpty
        let latest = previewing ? samples : previous + [translation]
        let newCaption = lines != latest
        lines = latest
        layout(resetScroll: newCaption)
    }

    func layout(resetScroll: Bool = false) {
        guard !window.isDraggingCaption else { return }
        let screens = NSScreen.screens
        let defaultScreen = Self.defaultScreen
        let selected = display.resolve(connected: screens.compactMap(Self.id(for:)),
                                       defaultID: defaultScreen.flatMap(Self.id(for:)))
        let screen = screens.first { Self.id(for: $0) == selected } ?? defaultScreen
        guard let visible = screen?.visibleFrame else { return }
        let font = appearance.font
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = appearance.lineSpacing
        paragraph.paragraphSpacing = max(6, appearance.lineSpacing + 5)
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineBreakStrategy = .hangulWordPriority
        paragraph.hyphenationFactor = 0
        paragraph.alignment = appearance.alignment.textAlignment
        let foreground = appearance.foreground
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: foreground, .paragraphStyle: paragraph]
        if caption.lineBackground == nil || appearance.opacity < 0.55 {
            let shadow = NSShadow()
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 4
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.86)
            attributes[.shadow] = shadow
        }
        func attributedCaption(width: CGFloat) -> NSAttributedString {
            let result = NSMutableAttributedString(string: "")
            for (index, line) in lines.enumerated() {
                attributes[.foregroundColor] = foreground.withAlphaComponent(index == lines.count - 1 ? 1 : 0.70)
                var displayed = line
                if previewing, !line.isEmpty, (line as NSString).size(withAttributes: [.font: font]).width > width - 8 {
                    var prefix = line
                    repeat {
                        prefix.removeLast()
                        displayed = prefix + "…"
                    } while !prefix.isEmpty && (displayed as NSString).size(withAttributes: [.font: font]).width > width - 8
                }
                result.append(NSAttributedString(string: (index == 0 ? "" : "\n") + displayed, attributes: attributes))
            }
            return result
        }
        let layout = CaptionLayout(visible: visible, appearance: appearance) { textWidth in
            let attributed = attributedCaption(width: textWidth)
            caption.attributedStringValue = attributed
            return max(ceil(font.ascender - font.descender) + 5, caption.measureText(attributed, width: textWidth))
        }

        let previousOrigin = scroll.contentView.bounds.origin.y
        let frame = position.flatMap { $0.screen == selected ? $0.apply(to: layout.panel, within: visible) : nil } ?? layout.panel
        window.setFrame(frame, display: true)
        surface.frame = root.bounds
        scroll.frame = layout.viewport
        dragSurface.frame = layout.viewport
        scroll.hasVerticalScroller = layout.overflows
        caption.frame = NSRect(x: 0, y: 0, width: layout.documentWidth, height: layout.documentHeight)
        let clip = scroll.contentView
        let maxY = max(0, layout.documentHeight - clip.bounds.height)
        let start = clip.isFlipped == (lines.count > 1) ? maxY : 0
        let y = resetScroll ? start : min(max(0, previousOrigin), maxY)
        clip.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(clip)
        if resetScroll && layout.overflows && window.isVisible { scroll.flashScrollers() }
    }

    deinit {
        if let placementObserver { NotificationCenter.default.removeObserver(placementObserver) }
    }
}
