import AppKit
import AVFoundation

final class CaptionsApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum State {
        case stopped, requesting, starting, listening, problem(String)

        var active: Bool {
            switch self {
            case .requesting, .starting, .listening: return true
            case .stopped, .problem: return false
            }
        }
    }

    private let overlay = Overlay()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var settingsWindow: CaptionSettingsWindow?
    private var historyWindow: CaptionHistoryWindow?
    private var history = CaptionHistory()
    private var source = CaptionInput.saved(in: .standard)
    private var direction = CaptionDirection.preset(UserDefaults.standard.string(forKey: "caption.direction"))
    private var directionCaptionCount = 0
    private var settingsPreview = false
    private var hideOverlayAfterSettings = false
    private var state: State = .stopped
    private var authorization = AVCaptureDevice.authorizationStatus(for: .audio)
    private var runID: UUID?
    private var worker: CaptionWorker?
    private var input: AudioInput?
    private var appAudio: ProcessAudioInput?
    private var appAudioWaiting = false
    private var deadline: DispatchWorkItem?
    private var pending = CaptionQueue()
    private var inFlight: CaptionAudio?
    private var skipped = false
    private var downgraded = false
    private var localEngineFallback = false
    private var consecutiveFailures = 0
    private var latest = ""
    private var preview: String?
    private var provider: TranslationProvider = .offline
    private var offlineEngine = UserDefaults.standard.string(forKey: "caption.offlineEngine")
        .flatMap(OfflineTranslationEngine.init(rawValue:)) ?? .m2m100
    private var key: String?
    private var fixture: FixtureInput?
    private var fixtureDone = false
    private var fixtureStartedAt = 0.0
    private var verifiedCaptions = 0
    private let reportPreviews = CommandLine.arguments.contains("--verify-live")
    private let verifyOpenSettings = CommandLine.arguments.contains("--verify-open-settings")

    private var verifyPath: String? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--verify-audio"), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    private var verificationDirection: CaptionDirection {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--verify-direction"), index + 1 < args.count else { return .standard }
        return CaptionDirection.preset(args[index + 1])
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.setAccessibilityLabel(tr("한/영"))
        if verifyPath != nil {
            direction = verificationDirection
            offlineEngine = CommandLine.arguments.contains("--verify-hy-mt2") ? .hyMT2 : .m2m100
        }
        let defaults = UserDefaults.standard
        let lastScreen = defaults.object(forKey: "display") as? NSNumber
        overlay.preferredScreenID = lastScreen?.uint32Value ?? Overlay.defaultScreen.flatMap(Overlay.id(for:))
        if let saved = defaults.data(forKey: "caption.appearance"),
           let appearance = try? JSONDecoder().decode(CaptionAppearance.self, from: saved) {
            overlay.appearance = appearance
        } else {
            overlay.largeText = defaults.bool(forKey: "largeText")
        }
        if let saved = defaults.data(forKey: "caption.position"),
           let position = try? JSONDecoder().decode(CaptionPosition.self, from: saved) {
            overlay.position = position
            overlay.preferredScreenID = position.screen
        }
        overlay.onPosition = { position in
            if let position, let data = try? JSONEncoder().encode(position) {
                defaults.set(data, forKey: "caption.position")
                defaults.set(NSNumber(value: position.screen), forKey: "display")
            } else {
                defaults.removeObject(forKey: "caption.position")
            }
        }
        overlay.window.contextMenu = { [weak self] event in
            guard let self, let view = self.overlay.window.contentView else { return }
            let context = NSMenu()
            self.menuNeedsUpdate(context)
            NSMenu.popUpContextMenu(context, with: event, for: view)
        }
        configureAppMenu()
        if verifyPath != nil && verifyOpenSettings {
            settingsPreview = true
            overlay.appearance.visibleCaptions = 2
        }
        if CommandLine.arguments.contains("--preview") {
            latest = "今日は InDesign で本文の段落スタイルを作り、行間を調整します。"
        }
        render()
        if verifyPath != nil {
            statusItem.isVisible = false
            start()
            return
        }
        if CaptionInterface.selectedLanguage == nil {
            DispatchQueue.main.async { [weak self] in self?.chooseInitialLanguage() }
        } else {
            overlay.window.orderFrontRegardless()
            if CommandLine.arguments.contains("--settings") { showSettings() }
        }
    }

    private func configureAppMenu() {
        let appMenu = NSMenu()
        let rootItem = NSMenuItem()
        let commands = NSMenu(title: tr("한/영"))
        let settingsCommand = item("설정…", #selector(showSettings))
        settingsCommand.keyEquivalent = ","
        commands.addItem(settingsCommand)
        let quitCommand = item("한/영 종료", #selector(quit))
        quitCommand.keyEquivalent = "q"
        commands.addItem(quitCommand)
        rootItem.submenu = commands
        appMenu.addItem(rootItem)
        let edit = NSMenu(title: tr("편집"))
        for (title, action, key) in [("잘라내기", #selector(NSText.cut(_:)), "x"),
                                     ("복사", #selector(NSText.copy(_:)), "c"),
                                     ("붙여넣기", #selector(NSText.paste(_:)), "v"),
                                     ("모두 선택", #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: tr(title), action: action, keyEquivalent: key)
        }
        let editItem = NSMenuItem()
        editItem.submenu = edit
        appMenu.addItem(editItem)
        NSApp.mainMenu = appMenu
    }

    private func chooseInitialLanguage() {
        guard CaptionInterface.selectedLanguage == nil else { return }
        let alert = NSAlert()
        alert.messageText = "앱 언어 · App Language · アプリの言語"
        let choices = CaptionInterface.choices
        for language in choices { alert.addButton(withTitle: language.nativeTitle) }
        let index = run(alert).rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        updateInterface(choices.indices.contains(index) ? choices[index] : .korean)
        overlay.window.orderFrontRegardless()
        showSettings()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if verifyPath == nil && CaptionInterface.selectedLanguage != nil { showSettings() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) { clearRun() }

    @objc private func toggle() {
        if state.active {
            clearRun()
            state = .stopped
            render()
        } else {
            start()
        }
    }

    private func start() {
        let id = UUID()
        runID = id
        latest = ""
        preview = nil
        skipped = false
        downgraded = false
        localEngineFallback = false
        consecutiveFailures = 0
        appAudioWaiting = source.isApp
        if verifyPath == nil { overlay.window.orderFrontRegardless() }
        if verifyPath != nil || source.isApp {
            startWorker(id: id)
            return
        }
        authorization = AVCaptureDevice.authorizationStatus(for: .audio)
        switch authorization {
        case .authorized:
            startWorker(id: id)
        case .notDetermined:
            state = .requesting
            render()
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self, self.runID == id else { return }
                    self.authorization = AVCaptureDevice.authorizationStatus(for: .audio)
                    if granted { self.startWorker(id: id) }
                    else { self.fail("시스템 설정에서 마이크를 허용하세요") }
                }
            }
        default:
            fail("시스템 설정에서 마이크를 허용하세요")
        }
    }

    private func startWorker(id: UUID) {
        state = .starting
        render()
        let worker = CaptionWorker()
        self.worker = worker
        do {
            try worker.start(provider: provider, key: key, direction: direction, offlineEngine: offlineEngine,
                             onEvent: { [weak self] event in
                guard let self, self.runID == id else { return }
                self.receive(event, id: id)
            }, onExit: { [weak self] in
                guard let self, self.runID == id else { return }
                self.fail("번역이 중단됐어요 · 마이크를 다시 켜세요")
            })
            // The optional model can take longer to load on its first launch.
            let readyTimeout: TimeInterval = offlineEngine == .hyMT2 && CaptionWorker.hyMT2Available ? 120 : 45
            armTimeout(readyTimeout, id: id, message: "엔진 준비에 실패했어요 · 마이크를 다시 켜세요")
        } catch {
            fail("오프라인 엔진을 설치한 뒤 다시 실행하세요")
        }
    }

    private func receive(_ event: CaptionWorker.Event, id: UUID) {
        switch event.event {
        case "ready":
            localEngineFallback = event.local_fallback == true
            deadline?.cancel()
            do {
                if let path = verifyPath {
                    let source = try FixtureInput(file: URL(fileURLWithPath: path))
                    fixture = source
                    fixtureStartedAt = ProcessInfo.processInfo.systemUptime
                    source.start(onSegment: { [weak self] in self?.enqueue($0, id: id) }, onEnd: { [weak self] in
                        guard let self else { return }
                        self.fixtureDone = true
                        self.finishVerificationWhenReady()
                    })
                } else if case .app(let bundleID, _) = source {
                    let audio = ProcessAudioInput(appID: bundleID)
                    appAudio = audio
                    audio.start(onSegment: { [weak self] segment in
                        DispatchQueue.main.async { self?.enqueue(segment, id: id) }
                    }, onState: { [weak self] connection in
                        guard let self, self.runID == id else { return }
                        let waiting = connection == .waiting
                        if waiting != self.appAudioWaiting {
                            self.appAudioWaiting = waiting
                            self.render()
                        }
                    }, onError: { [weak self] error in
                        guard let self, self.runID == id else { return }
                        self.fail(error.localizedDescription)
                    })
                } else {
                    let source = AudioInput()
                    input = source
                    try source.start(onSegment: { [weak self] segment in
                        DispatchQueue.main.async { self?.enqueue(segment, id: id) }
                    }, onDeviceChange: { [weak self] in
                        guard let self, self.runID == id else { return }
                        self.fail("마이크가 바뀌었어요 · 다시 켜세요")
                    })
                }
                state = .listening
                render()
            } catch {
                fail(source.isApp ? error.localizedDescription : "마이크 입력을 시작할 수 없어요")
            }
        case "caption":
            guard let completed = inFlight else { return }
            deadline?.cancel()
            inFlight = nil
            let text = event.translation ?? ""
            if completed.isFinal {
                consecutiveFailures = 0
                preview = nil
                if !text.isEmpty {
                    latest = text
                    history.append(text)
                    directionCaptionCount = min(history.capacity, directionCaptionCount + 1)
                    if historyWindow?.window?.isVisible == true { historyWindow?.update(history.text) }
                }
            } else if !text.isEmpty {
                preview = text
            }
            if event.fallback == true {
                downgraded = true
                provider = .offline
                key = nil
            }
            localEngineFallback = event.local_fallback == true
            render()
            if verifyPath != nil, !text.isEmpty {
                if completed.isFinal { verifiedCaptions += 1 }
                if completed.isFinal || reportPreviews {
                    var info: [String: Any] = ["source": event.source ?? "", "translation": text,
                        "asr_ms": event.asr_ms ?? 0, "mt_ms": event.mt_ms ?? 0,
                        "provider": event.provider ?? "", "translation_model": event.translation_model ?? ""]
                    if reportPreviews {
                        info["final"] = completed.isFinal
                        info["phrase"] = completed.phrase
                        info["elapsed_ms"] = Int((ProcessInfo.processInfo.systemUptime - fixtureStartedAt) * 1000)
                    }
                    if verifyOpenSettings { info["displayed_captions"] = overlay.lines }
                    if let data = try? JSONSerialization.data(withJSONObject: info, options: [.sortedKeys]) {
                        print(String(decoding: data, as: UTF8.self))
                    }
                }
            }
            dispatchNext(id: id)
            finishVerificationWhenReady()
        case "failed":
            guard let failed = inFlight else { return }
            deadline?.cancel()
            inFlight = nil
            if failed.isFinal {
                consecutiveFailures += 1
                if consecutiveFailures >= 3 {
                    fail("번역을 처리할 수 없어요 · 마이크를 다시 켜세요")
                    return
                }
                preview = nil
                skipped = true
                render()
            }
            dispatchNext(id: id)
            finishVerificationWhenReady()
        case "fatal":
            fail("오프라인 엔진을 준비할 수 없어요 · 설치를 확인하세요")
        default:
            break
        }
    }

    private func enqueue(_ segment: CaptionAudio, id: UUID) {
        guard runID == id else { return }
        if pending.append(segment) && !skipped {
            skipped = true
            render()
        }
        dispatchNext(id: id)
    }

    private func dispatchNext(id: UUID) {
        guard inFlight == nil, let worker, let segment = pending.next() else { return }
        inFlight = segment
        worker.transcribe(segment)
        armTimeout(18, id: id, message: "번역 응답이 늦어요 · 마이크를 다시 켜세요")
    }

    private func armTimeout(_ seconds: Double, id: UUID, message: String) {
        deadline?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.runID == id else { return }
            self.fail(message)
        }
        deadline = task
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: task)
    }

    private func clearRun() {
        runID = nil
        deadline?.cancel()
        deadline = nil
        fixture?.stop()
        fixture = nil
        input?.stop()
        input = nil
        appAudio?.stop()
        appAudio = nil
        worker?.stop()
        worker = nil
        pending = CaptionQueue()
        inFlight = nil
        preview = nil
    }

    private func finishVerificationWhenReady() {
        guard verifyPath != nil, fixtureDone, inFlight == nil, pending.isEmpty else { return }
        clearRun()
        exit(verifiedCaptions > 0 && !skipped ? 0 : 1)
    }

    private func fail(_ message: String) {
        clearRun()
        if verifyPath != nil {
            FileHandle.standardError.write(Data((tr(message) + "\n").utf8))
            exit(1)
        }
        state = .problem(message)
        render()
    }

    private func render() {
        var display = preview ?? (latest.isEmpty ? direction.target.placeholder : latest)
        let status: String
        switch state {
        case .stopped:
            let inputStatus = tr(source.isApp ? "앱 소리 꺼짐" : "마이크 꺼짐")
            status = provider == .offline ? inputStatus : "\(inputStatus) · Google"
        case .requesting:
            status = tr("마이크 권한 확인 중")
            display = status
        case .starting:
            status = tr("엔진 준비 중")
            display = status
        case .listening:
            if appAudioWaiting, case .app(_, let name) = source {
                status = tr("앱 소리 대기 중 · %@", name)
            }
            else if localEngineFallback && provider == .offline { status = tr("듣는 중 · M2M-100으로 전환") }
            else if downgraded { status = tr("듣는 중 · 오프라인으로 전환") }
            else if skipped { status = tr("듣는 중 · 일부 자막 건너뜀") }
            else if preview != nil { status = tr("듣는 중 · 중간 자막") }
            else { status = tr(provider == .offline ? "듣는 중" : "듣는 중 · Google") }
            if latest.isEmpty && preview == nil { display = appAudioWaiting ? status : direction.target.waiting }
        case .problem(let message):
            status = tr(message)
            display = status
        }
        let showingPreview = preview != nil || latest.isEmpty
        let maximum = min(overlay.appearance.visibleCaptions, directionCaptionCount + (showingPreview ? 1 : 0))
        let past = history.previous(maximum: maximum, showingPreview: showingPreview)
        var samples: [String] = []
        if settingsPreview, case .stopped = state {
            samples = direction.target.samples(count: overlay.appearance.visibleCaptions)
        }
        overlay.render(caption: display, previous: past, samples: samples)
        statusItem.button?.image = NSImage(systemSymbolName: "captions.bubble" + (state.active ? ".fill" : ""),
                                           accessibilityDescription: tr("한/영"))
        statusItem.button?.toolTip = status
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        let inputAction = source.isApp ? (state.active ? "앱 소리 끄기" : "앱 소리 켜기")
                                       : (state.active ? "마이크 끄기" : "마이크 켜기")
        menu.addItem(item(inputAction, #selector(toggle)))
        menu.addItem(item(overlay.window.isVisible ? "자막 창 숨기기" : "자막 창 표시", #selector(toggleWindow)))
        let preferences = item("설정…", #selector(showSettings))
        preferences.keyEquivalent = ","
        menu.addItem(preferences)
        menu.addItem(item("자막 기록…", #selector(showHistory)))
        let big = item("큰 자막", #selector(toggleSize))
        big.state = overlay.largeText ? .on : .off
        menu.addItem(big)
        if NSScreen.screens.count > 1 {
            let displays = NSMenu()
            for (index, screen) in NSScreen.screens.enumerated() {
                let choice = item("\(index + 1) · \(screen.localizedName)", #selector(moveOverlay(_:)))
                if let id = Overlay.id(for: screen) {
                    choice.representedObject = NSNumber(value: id)
                    choice.state = id == overlay.currentScreenID ? .on : .off
                } else {
                    choice.isEnabled = false
                }
                displays.addItem(choice)
            }
            let displayItem = NSMenuItem(title: tr("자막 화면"), action: nil, keyEquivalent: "")
            displayItem.submenu = displays
            menu.addItem(displayItem)
        }
        if authorization == .denied || authorization == .restricted {
            menu.addItem(item("마이크 설정 열기", #selector(openMicSettings)))
        }
        if source.isApp { menu.addItem(item("시스템 오디오 권한 열기", #selector(openAudioCaptureSettings))) }
        menu.addItem(.separator())

        let modes = NSMenu()
        modes.autoenablesItems = false
        let local = item("오프라인 · M2M-100", #selector(useOffline))
        let canUseHy = CaptionWorker.hyMT2Available
        let usingHy = canUseHy && offlineEngine == .hyMT2 && !localEngineFallback
        local.state = provider == .offline && !usingHy ? .on : .off
        modes.addItem(local)
        if canUseHy {
            let hy = item("오프라인 · Hy-MT2", #selector(useHyMT2))
            hy.state = provider == .offline && usingHy ? .on : .off
            hy.isEnabled = !state.active
            modes.addItem(hy)
        }
        modes.addItem(.separator())
        let gemini = item("Gemini API 키 연결…", #selector(useGeminiKey))
        let cloud = item("Cloud Translation 키 연결…", #selector(useCloudKey))
        gemini.state = provider == .gemini && !downgraded ? .on : .off
        cloud.state = provider == .googleCloud && !downgraded ? .on : .off
        for option in [local, gemini, cloud] { option.isEnabled = !state.active }
        [gemini, cloud].forEach(modes.addItem)
        let modeItem = NSMenuItem(title: tr("번역 엔진"), action: nil, keyEquivalent: "")
        modeItem.submenu = modes
        menu.addItem(modeItem)
        menu.addItem(.separator())
        menu.addItem(item("한/영 종료", #selector(quit)))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let menuItem = NSMenuItem(title: tr(title), action: action, keyEquivalent: "")
        menuItem.target = self
        return menuItem
    }

    @objc private func toggleWindow() {
        hideOverlayAfterSettings = false
        if overlay.window.isVisible { overlay.window.orderOut(nil) }
        else { overlay.window.orderFrontRegardless() }
    }

    @objc private func toggleSize() {
        overlay.largeText.toggle()
        saveAppearance(overlay.appearance)
        settingsWindow?.reflect(overlay.appearance)
        overlay.layout(resetScroll: true)
    }

    @objc private func moveOverlay(_ sender: NSMenuItem) {
        guard let screen = sender.representedObject as? NSNumber else { return }
        overlay.preferredScreenID = screen.uint32Value
        UserDefaults.standard.set(screen, forKey: "display")
        overlay.resetPosition()
        overlay.window.orderFrontRegardless()
    }

    private func makeSettings() -> CaptionSettingsWindow {
        let window = CaptionSettingsWindow()
        window.onAppearance = { [weak self] in self?.saveAppearance($0) }
        window.onInput = { [weak self] in self?.selectInput($0) }
        window.onDirection = { [weak self] in self?.selectDirection($0) }
        window.onInterfaceLanguage = { [weak self] in self?.updateInterface($0) }
        window.onClose = { [weak self] in
            guard let self else { return }
            self.settingsPreview = false
            if self.hideOverlayAfterSettings { self.overlay.window.orderOut(nil) }
            self.hideOverlayAfterSettings = false
            self.render()
        }
        window.onResetPosition = { [weak self] in self?.overlay.resetPosition() }
        window.onHistory = { [weak self] in self?.showHistory() }
        return window
    }

    private func updateInterface(_ language: CaptionLanguage) {
        guard CaptionInterface.selectedLanguage != language else { return }
        CaptionInterface.select(language)
        configureAppMenu()
        overlay.window.title = tr("한/영")
        statusItem.button?.setAccessibilityLabel(tr("한/영"))
        historyWindow?.refreshLanguage()
        if let previous = settingsWindow, let frame = previous.window?.frame, previous.window?.isVisible == true {
            previous.onClose = nil
            previous.close()
            settingsWindow = nil
            showSettings()
            settingsWindow?.window?.setFrameTopLeftPoint(NSPoint(x: frame.minX, y: frame.maxY))
        }
        render()
    }

    @objc private func showSettings() {
        let settings = settingsWindow ?? makeSettings()
        settingsWindow = settings
        if !settingsPreview { hideOverlayAfterSettings = !overlay.window.isVisible }
        settingsPreview = true
        render()
        overlay.window.orderFrontRegardless()
        settings.show(appearance: overlay.appearance, input: source, direction: direction)
    }

    @objc private func showHistory() {
        let historyWindow = self.historyWindow ?? CaptionHistoryWindow()
        self.historyWindow = historyWindow
        historyWindow.update(history.text)
        NSApp.activate(ignoringOtherApps: true)
        historyWindow.window?.makeKeyAndOrderFront(nil)
    }

    private func saveAppearance(_ appearance: CaptionAppearance) {
        overlay.appearance = appearance
        if let data = try? JSONEncoder().encode(appearance) {
            UserDefaults.standard.set(data, forKey: "caption.appearance")
        }
        render()
    }

    private func selectInput(_ input: CaptionInput) {
        guard source != input else { return }
        let wasListening = state.active
        clearRun()
        source = input
        input.save(in: .standard)
        state = .stopped
        if wasListening { start() }
        else { render() }
    }

    private func selectDirection(_ direction: CaptionDirection) {
        guard self.direction != direction else { return }
        let wasListening = state.active
        clearRun()
        self.direction = direction
        UserDefaults.standard.set(direction.identifier, forKey: "caption.direction")
        directionCaptionCount = 0
        latest = ""
        state = .stopped
        if wasListening { start() }
        else { render() }
    }

    @objc private func openMicSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openAudioCaptureSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func useOffline() { selectOfflineEngine(.m2m100) }

    @objc private func useHyMT2() { selectOfflineEngine(.hyMT2) }

    private func selectOfflineEngine(_ engine: OfflineTranslationEngine) {
        offlineEngine = engine
        UserDefaults.standard.set(engine.rawValue, forKey: "caption.offlineEngine")
        provider = .offline
        key = nil
        downgraded = false
        localEngineFallback = false
        render()
    }

    @objc private func useGeminiKey() { connect(.gemini, title: "Gemini API") }
    @objc private func useCloudKey() { connect(.googleCloud, title: "Cloud Translation") }

    private func connect(_ provider: TranslationProvider, title: String) {
        let alert = NSAlert()
        alert.messageText = tr("%@ 키 연결", title)
        let saved = GoogleKeys.saved(provider)
        alert.informativeText = tr("선택한 번역 방향으로 자막을 만들기 위해 확정된 문장을 Google에 보냅니다. 키는 이 Mac의 키체인에 저장됩니다.")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 278, height: 24))
        field.placeholderString = tr(saved == nil ? "API 키" : "비워두면 저장된 API 키 사용")
        field.setAccessibilityLabel(tr("API 키"))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: tr("연결"))
        alert.addButton(withTitle: tr("취소"))
        guard run(alert) == .alertFirstButtonReturn else { return }
        let entered = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.stringValue = ""
        if entered.isEmpty, let saved {
            use(provider, key: saved)
        } else if GoogleKeys.isValidFormat(entered), GoogleKeys.save(entered, for: provider) {
            use(provider, key: entered)
        } else {
            inform("키를 연결할 수 없어요", "키 형식과 이 Mac의 키체인 접근 권한을 확인하세요.")
        }
    }

    private func use(_ provider: TranslationProvider, key: String) {
        self.provider = provider
        self.key = key
        downgraded = false
        render()
    }

    private func inform(_ message: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = tr(message)
        alert.informativeText = tr(detail)
        alert.addButton(withTitle: tr("확인"))
        _ = run(alert)
    }

    private func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }
}

private final class FixtureInput {
    private let file: AVAudioFile
    private let converter: AudioInput.Converter
    private let buffer: AVAudioPCMBuffer
    private var silenceFrames = 0
    private var timer: Timer?

    init(file url: URL) throws {
        file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard let converter = AudioInput.Converter(from: format),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate * 0.04)) else {
            throw AudioInput.InputError.noDevice
        }
        self.converter = converter
        self.buffer = buffer
    }

    func start(onSegment: @escaping (CaptionAudio) -> Void, onEnd: @escaping () -> Void) {
        timer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.file.framePosition < self.file.length {
                do { try self.file.read(into: self.buffer) }
                catch { self.stop(); onEnd(); return }
            } else {
                self.silenceFrames += 1
                guard self.silenceFrames <= 18 else { self.stop(); onEnd(); return }
                self.buffer.frameLength = self.buffer.frameCapacity
                for buffer in UnsafeMutableAudioBufferListPointer(self.buffer.mutableAudioBufferList) {
                    if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
                }
            }
            for audio in self.converter.consume(self.buffer) { onSegment(audio) }
        }
    }

    func stop() { timer?.invalidate(); timer = nil }
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
app.setActivationPolicy(CommandLine.arguments.contains("--verify-audio") ? .accessory : .regular)
let delegate = CaptionsApp()
app.delegate = delegate
app.run()
