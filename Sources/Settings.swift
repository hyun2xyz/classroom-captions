import AppKit

private final class CaptionPopup: NSPopUpButton {
    private var selectedWidth: CGFloat {
        let title = titleOfSelectedItem ?? ""
        let attributes: [NSAttributedString.Key: Any] = [.font: font ?? NSFont.systemFont(ofSize: 13)]
        return ceil((title as NSString).size(withAttributes: attributes).width) + 21
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: min(181, selectedWidth), height: super.intrinsicContentSize.height)
    }

    func fitSelectedItem() {
        toolTip = selectedWidth > 181 ? titleOfSelectedItem : nil
        invalidateIntrinsicContentSize()
    }
}

private final class CaptionNumberField: NSView, NSTextFieldDelegate {
    var onChange: (() -> Void)?
    private(set) var value: Double = 0
    private let input = NSTextField()
    private let stepper = NSStepper()
    private let formatter = NumberFormatter()
    private let limits: ClosedRange<Double>
    private let suffix: String

    init(_ title: String, initial: Double, limits: ClosedRange<Double>, unit: String) {
        self.limits = limits
        suffix = unit
        super.init(frame: .zero)

        input.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        input.alignment = .right
        input.controlSize = .small
        input.bezelStyle = .squareBezel
        input.delegate = self
        input.target = self
        input.action = #selector(applyText)
        input.setAccessibilityLabel(tr(title))

        stepper.controlSize = .small
        stepper.minValue = limits.lowerBound
        stepper.maxValue = limits.upperBound
        stepper.increment = 1
        stepper.valueWraps = false
        stepper.target = self
        stepper.action = #selector(applyStep)
        stepper.setAccessibilityLabel(tr("%@ 단계 조절", tr(title)))

        let unitLabel = NSTextField(labelWithString: unit)
        unitLabel.font = .systemFont(ofSize: 12)
        unitLabel.textColor = .secondaryLabelColor
        unitLabel.setAccessibilityElement(false)
        let controls = NSStackView(views: [input, stepper, unitLabel])
        controls.orientation = .horizontal
        controls.alignment = .centerY
        controls.spacing = 4
        controls.translatesAutoresizingMaskIntoConstraints = false
        addSubview(controls)
        NSLayoutConstraint.activate([
            input.widthAnchor.constraint(equalToConstant: 54),
            controls.leadingAnchor.constraint(equalTo: leadingAnchor),
            controls.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            controls.topAnchor.constraint(equalTo: topAnchor),
            controls.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: CaptionInterface.language.rawValue)
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 1
        setValue(initial)
    }

    required init?(coder: NSCoder) { nil }

    func setValue(_ value: Double) {
        self.value = (min(limits.upperBound, max(limits.lowerBound, value)) * 10).rounded() / 10
        stepper.doubleValue = self.value
        input.stringValue = formatter.string(from: NSNumber(value: self.value)) ?? String(self.value)
    }

    func setEnabled(_ enabled: Bool) {
        input.isEnabled = enabled
        stepper.isEnabled = enabled
    }

    private func number(in text: String) -> Double? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasSuffix(suffix) {
            trimmed = trimmed.dropLast(suffix.count).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let amount = Double(trimmed.replacingOccurrences(of: ",", with: ".")), amount.isFinite else { return nil }
        return amount
    }

    private func commit(_ amount: Double?) {
        let previous = value
        setValue(amount ?? previous)
        if let editor = input.currentEditor() {
            editor.string = input.stringValue
            editor.selectedRange = NSRange(location: 0, length: (input.stringValue as NSString).length)
        }
        if value != previous { onChange?() }
    }

    @objc private func applyText() { commit(number(in: input.currentEditor()?.string ?? input.stringValue)) }

    @objc private func applyStep() {
        let adjustment = stepper.doubleValue - value
        let start = input.currentEditor().flatMap { number(in: $0.string) } ?? value
        commit(start + adjustment)
    }

    func controlTextDidEndEditing(_ notification: Notification) { commit(number(in: input.stringValue)) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        let delta: Double
        switch command {
        case #selector(NSResponder.moveUp(_:)): delta = stepper.increment
        case #selector(NSResponder.moveDown(_:)): delta = -stepper.increment
        default: return false
        }
        commit((number(in: textView.string) ?? value) + delta)
        return true
    }
}

final class CaptionSettingsWindow: NSWindowController, NSWindowDelegate {
    var onAppearance: ((CaptionAppearance) -> Void)?
    var onInput: ((CaptionInput) -> Void)?
    var onDirection: ((CaptionDirection) -> Void)?
    var onInterfaceLanguage: ((CaptionLanguage) -> Void)?
    var onClose: (() -> Void)?
    var onResetPosition: (() -> Void)?
    var onHistory: (() -> Void)?

    private var appearance = CaptionAppearance()
    private var source = CaptionInput.microphone
    private var direction = CaptionDirection.standard
    private let interfaceMenu = CaptionPopup()
    private let inputMenu = CaptionPopup()
    private let sourceMenu = CaptionPopup()
    private let targetMenu = CaptionPopup()
    private let styleMenu = NSSegmentedControl(labels: CaptionAppearance.Style.allCases.map(\.title),
                                               trackingMode: .selectOne, target: nil, action: nil)
    private let alignmentMenu = NSSegmentedControl()
    private let fontMenu = CaptionPopup()
    private let backgroundPicker = NSColorWell()
    private let resetBackgroundButton = NSButton()
    private let opacity = CaptionNumberField("배경 불투명도", initial: 100, limits: 0...100, unit: "%")
    private let size = CaptionNumberField("글자 크기", initial: 26, limits: 14...52, unit: "pt")
    private let spacing = CaptionNumberField("행간", initial: 3, limits: 0...20, unit: "pt")
    private let count = CaptionPopup()
    private var appObserver: NSKeyValueObservation?

    init() {
        let width: CGFloat = CaptionInterface.language == .english ? 310 : 293
        let horizontalPadding: CGFloat = 13
        let verticalPadding: CGFloat = 17
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 274),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init(window: window)
        window.title = tr("수업 자막 설정")
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(srgbRed: 0.94, green: 0.94, blue: 0.93, alpha: 1)
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        inputMenu.target = self
        inputMenu.action = #selector(changeInput)
        for language in CaptionInterface.choices {
            interfaceMenu.addItem(withTitle: language.nativeTitle)
            interfaceMenu.lastItem?.representedObject = language.rawValue
        }
        interfaceMenu.selectItem(withTitle: CaptionInterface.language.nativeTitle)
        interfaceMenu.target = self
        interfaceMenu.action = #selector(changeInterfaceLanguage)
        for menu in [sourceMenu, targetMenu] {
            for language in CaptionLanguage.allCases {
                menu.addItem(withTitle: language.title)
                menu.lastItem?.representedObject = language.rawValue
            }
            menu.target = self
            menu.action = #selector(changeDirection(_:))
        }
        sourceMenu.setAccessibilityLabel(tr("입력 언어"))
        targetMenu.setAccessibilityLabel(tr("자막 언어"))
        styleMenu.target = self
        styleMenu.action = #selector(changeStyle)
        styleMenu.segmentStyle = .capsule
        styleMenu.selectedSegmentBezelColor = NSColor(srgbRed: 0.69, green: 0.82, blue: 0.74, alpha: 1)
        alignmentMenu.segmentCount = CaptionAppearance.Alignment.allCases.count
        alignmentMenu.trackingMode = .selectOne
        alignmentMenu.segmentStyle = .capsule
        alignmentMenu.target = self
        alignmentMenu.action = #selector(changeAppearance)
        for (index, (symbol, name)) in [("text.alignleft", "왼쪽 정렬"), ("text.aligncenter", "가운데 정렬"),
                                         ("text.alignright", "오른쪽 정렬")].enumerated() {
            alignmentMenu.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: tr(name)), forSegment: index)
            alignmentMenu.setToolTip(tr(name), forSegment: index)
            alignmentMenu.setWidth(28, forSegment: index)
        }
        fontMenu.addItem(withTitle: tr("기본 시스템 서체"))
        fontMenu.lastItem?.representedObject = ""
        for family in NSFontManager.shared.availableFontFamilies.sorted() {
            fontMenu.addItem(withTitle: family)
            fontMenu.lastItem?.representedObject = family
        }
        fontMenu.target = self
        fontMenu.action = #selector(changeAppearance)
        for menu in [interfaceMenu, inputMenu, sourceMenu, targetMenu, fontMenu, count] {
            menu.isBordered = false
            menu.font = .systemFont(ofSize: 13, weight: .medium)
            menu.cell?.lineBreakMode = .byTruncatingTail
        }
        backgroundPicker.colorWellStyle = .minimal
        backgroundPicker.controlSize = .small
        backgroundPicker.supportsAlpha = false
        backgroundPicker.target = self
        backgroundPicker.action = #selector(changeBackground)
        backgroundPicker.setAccessibilityLabel(tr("배경색"))
        backgroundPicker.widthAnchor.constraint(equalToConstant: 18).isActive = true
        backgroundPicker.heightAnchor.constraint(equalToConstant: 18).isActive = true
        let resetLabel = tr("배경색 초기화")
        resetBackgroundButton.image = NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: resetLabel)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        resetBackgroundButton.imagePosition = .imageOnly
        resetBackgroundButton.isBordered = false
        resetBackgroundButton.setAccessibilityLabel(resetLabel)
        resetBackgroundButton.target = self
        resetBackgroundButton.action = #selector(resetBackground)
        let backgroundControls = NSStackView(views: [backgroundPicker, resetBackgroundButton])
        backgroundControls.alignment = .centerY
        backgroundControls.spacing = 6
        for field in [opacity, size, spacing] {
            field.onChange = { [weak self] in self?.changeAppearance() }
        }
        for n in 1...8 { count.addItem(withTitle: tr("최근 %d개", n)) }
        count.target = self
        count.action = #selector(changeAppearance)

        let arrow = NSTextField(labelWithString: "→")
        arrow.alignment = .center
        arrow.textColor = .secondaryLabelColor
        arrow.setAccessibilityElement(false)
        let languages = NSStackView(views: [sourceMenu, arrow, targetMenu])
        languages.alignment = .centerY
        languages.spacing = 5
        arrow.widthAnchor.constraint(equalToConstant: 16).isActive = true
        let inputs = grid([row("앱 언어", interfaceMenu, compact: true), row("오디오 입력", inputMenu, compact: true),
                           row("번역 방향", languages, compact: true)])
        let appearanceControls = grid([
            row("표시 방식", styleMenu, compact: true),
            row("정렬", alignmentMenu, compact: true),
            row("배경색", backgroundControls),
            row("배경 불투명도", opacity),
            row("서체", fontMenu, compact: true),
            row("글자 크기", size),
            row("행간", spacing),
            row("자막 표시 개수", count, compact: true)
        ])
        let buttons = NSStackView(views: [NSButton(title: tr("위치 초기화"), target: self, action: #selector(resetPosition)),
                                          NSButton(title: tr("자막 기록 열기…"), target: self, action: #selector(showHistory))])
        for case let button as NSButton in buttons.arrangedSubviews { button.bezelStyle = .recessed }
        buttons.spacing = 8
        let divider = NSBox.horizontalDivider()
        let layout = NSStackView(views: [inputs, divider, appearanceControls, buttons])
        layout.orientation = .vertical
        layout.alignment = .leading
        layout.spacing = 10
        layout.translatesAutoresizingMaskIntoConstraints = false
        if let content = window.contentView {
            content.addSubview(layout)
            NSLayoutConstraint.activate([
                layout.topAnchor.constraint(equalTo: content.topAnchor, constant: verticalPadding),
                layout.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: horizontalPadding),
                layout.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -horizontalPadding),
                inputs.widthAnchor.constraint(equalTo: layout.widthAnchor),
                divider.widthAnchor.constraint(equalTo: layout.widthAnchor),
                appearanceControls.widthAnchor.constraint(equalTo: layout.widthAnchor)
            ])
            content.layoutSubtreeIfNeeded()
            window.setContentSize(NSSize(width: width, height: ceil(layout.fittingSize.height) + 2 * verticalPadding))
            window.center()
        }
        appObserver = NSWorkspace.shared.observe(\.runningApplications, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, self.window?.isVisible == true else { return }
                self.refreshInputs()
            }
        }
    }

    required init?(coder: NSCoder) { nil }

    private func row(_ title: String, _ control: NSView, compact: Bool = false) -> [NSView] {
        let label = tr(title)
        control.setAccessibilityLabel(label)
        guard compact else { return [NSTextField(labelWithString: label), control] }
        let wrapper = NSView()
        control.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(control)
        NSLayoutConstraint.activate([
            control.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            control.trailingAnchor.constraint(lessThanOrEqualTo: wrapper.trailingAnchor),
            control.topAnchor.constraint(equalTo: wrapper.topAnchor),
            control.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor)
        ])
        return [NSTextField(labelWithString: label), wrapper]
    }

    private func grid(_ rows: [[NSView]]) -> NSGridView {
        let grid = NSGridView(views: rows)
        grid.columnSpacing = 9
        grid.rowSpacing = 6
        grid.column(at: 0).width = 83
        grid.column(at: 0).xPlacement = .leading
        grid.column(at: 1).xPlacement = .fill
        grid.yPlacement = .center
        return grid
    }

    func show(appearance: CaptionAppearance, input: CaptionInput, direction: CaptionDirection) {
        self.appearance = appearance
        source = input
        self.direction = direction
        refreshDirection()
        refresh()
        refreshInputs()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(nil)
    }

    func windowWillClose(_ notification: Notification) { onClose?() }

    func reflect(_ appearance: CaptionAppearance) {
        self.appearance = appearance
        refresh()
    }

    private func refreshInputs() {
        inputMenu.removeAllItems()
        inputMenu.addItem(withTitle: tr("마이크 · 시스템 기본 입력"))
        let apps = CapturableApp.running
        for app in apps {
            inputMenu.addItem(withTitle: app.name)
            inputMenu.lastItem?.representedObject = app
        }
        switch source {
        case .microphone:
            inputMenu.selectItem(at: 0)
        case .app(let bundleID, let name):
            if let app = inputMenu.itemArray.first(where: { ($0.representedObject as? CapturableApp)?.bundleID == bundleID }) {
                inputMenu.select(app)
            } else {
                inputMenu.addItem(withTitle: tr("%@ · 앱이 꺼져 있음", name))
                inputMenu.lastItem?.representedObject = CapturableApp(bundleID: bundleID, name: name)
                inputMenu.select(inputMenu.lastItem)
            }
        }
        inputMenu.fitSelectedItem()
    }

    private func refresh() {
        styleMenu.selectedSegment = CaptionAppearance.Style.allCases.firstIndex(of: appearance.style) ?? 0
        alignmentMenu.selectedSegment = CaptionAppearance.Alignment.allCases.firstIndex(of: appearance.alignment) ?? 0
        let item = fontMenu.itemArray.first { ($0.representedObject as? String) == appearance.fontFamily }
        fontMenu.select(item ?? fontMenu.item(at: 0))
        refreshBackground()
        size.setValue(appearance.fontSize)
        spacing.setValue(appearance.lineSpacing)
        count.selectItem(at: min(7, max(0, appearance.visibleCaptions - 1)))
        fontMenu.fitSelectedItem()
        count.fitSelectedItem()
    }

    private func refreshBackground() {
        let hasBackground = appearance.style == .background
        backgroundPicker.color = (appearance.textBackground ?? CaptionAppearance.defaultBackground).color
        backgroundPicker.isEnabled = hasBackground
        resetBackgroundButton.toolTip = tr("기본색으로 되돌리기")
        resetBackgroundButton.isEnabled = hasBackground && appearance.textBackground != nil
        opacity.setValue(hasBackground ? appearance.opacity * 100 : 0)
        opacity.setEnabled(hasBackground)
    }

    @objc private func changeBackground() {
        guard let color = CaptionColor(backgroundPicker.color) else { return }
        appearance.textBackground = color
        refreshBackground()
        onAppearance?(appearance)
    }

    @objc private func resetBackground() {
        appearance.textBackground = nil
        refreshBackground()
        onAppearance?(appearance)
    }

    @objc private func changeInput() {
        if let app = inputMenu.selectedItem?.representedObject as? CapturableApp {
            source = .app(bundleID: app.bundleID, name: app.name)
        } else {
            source = .microphone
        }
        inputMenu.fitSelectedItem()
        onInput?(source)
    }

    @objc private func changeStyle() {
        guard CaptionAppearance.Style.allCases.indices.contains(styleMenu.selectedSegment) else { return }
        appearance.style = CaptionAppearance.Style.allCases[styleMenu.selectedSegment]
        refresh()
        onAppearance?(appearance)
    }

    private func refreshDirection() {
        sourceMenu.selectItem(withTitle: direction.source.title)
        targetMenu.selectItem(withTitle: direction.target.title)
        sourceMenu.fitSelectedItem()
        targetMenu.fitSelectedItem()
    }

    @objc private func changeDirection(_ menu: NSPopUpButton) {
        guard let value = menu.selectedItem?.representedObject as? String,
              let language = CaptionLanguage(rawValue: value) else { return }
        direction = menu === sourceMenu ? direction.selectingSource(language) : direction.selectingTarget(language)
        refreshDirection()
        onDirection?(direction)
    }

    @objc private func changeInterfaceLanguage() {
        guard let value = interfaceMenu.selectedItem?.representedObject as? String,
              let language = CaptionLanguage(rawValue: value) else { return }
        onInterfaceLanguage?(language)
    }

    @objc private func changeAppearance() {
        appearance.fontFamily = fontMenu.selectedItem?.representedObject as? String ?? ""
        if appearance.style == .background { appearance.opacity = opacity.value / 100 }
        if CaptionAppearance.Alignment.allCases.indices.contains(alignmentMenu.selectedSegment) {
            appearance.alignment = CaptionAppearance.Alignment.allCases[alignmentMenu.selectedSegment]
        }
        appearance.fontSize = size.value
        appearance.lineSpacing = spacing.value
        appearance.visibleCaptions = max(1, count.indexOfSelectedItem + 1)
        fontMenu.fitSelectedItem()
        count.fitSelectedItem()
        onAppearance?(appearance)
    }

    @objc private func resetPosition() { onResetPosition?() }
    @objc private func showHistory() { onHistory?() }
}

final class CaptionHistoryWindow: NSWindowController {
    private let textView = NSTextView()
    private lazy var copyButton = NSButton(title: tr("전체 복사"), target: self, action: #selector(copyText))
    private lazy var saveButton = NSButton(title: tr("텍스트로 저장…"), target: self, action: #selector(saveText))
    private var content = ""

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 505, height: 360),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        super.init(window: window)
        window.title = tr("자막 기록")
        window.contentMinSize = NSSize(width: 330, height: 200)
        window.isReleasedWhenClosed = false
        window.center()
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        textView.isEditable = false
        textView.font = .systemFont(ofSize: 15)
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView
        let buttons = NSStackView(views: [copyButton, saveButton])
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.spacing = 8
        if let view = window.contentView {
            view.addSubview(scroll)
            view.addSubview(buttons)
            NSLayoutConstraint.activate([
                scroll.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
                scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
                scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
                scroll.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -12),
                buttons.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
                buttons.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16)
            ])
        }
    }

    required init?(coder: NSCoder) { nil }

    func update(_ content: String) {
        guard self.content != content || textView.string.isEmpty else { return }
        self.content = content
        textView.string = content.isEmpty ? tr("아직 확정된 자막이 없습니다.") : content
        copyButton.isEnabled = !content.isEmpty
        saveButton.isEnabled = !content.isEmpty
    }

    func refreshLanguage() {
        window?.title = tr("자막 기록")
        copyButton.title = tr("전체 복사")
        saveButton.title = tr("텍스트로 저장…")
        if content.isEmpty { textView.string = tr("아직 확정된 자막이 없습니다.") }
    }

    @objc private func copyText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content, forType: .string)
    }

    @objc private func saveText() {
        guard let window, !content.isEmpty else { return }
        let text = content
        let panel = NSSavePanel()
        panel.nameFieldStringValue = tr("수업 자막") + ".txt"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try text.write(to: url, atomically: true, encoding: .utf8) }
            catch { NSApp.presentError(error) }
        }
    }
}

private extension NSBox {
    static func horizontalDivider() -> NSBox {
        // NSBox lays out a titled content view before its type is set to separator.
        let box = NSBox(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        box.boxType = .separator
        return box
    }
}
