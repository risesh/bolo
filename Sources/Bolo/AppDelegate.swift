import AppKit
import AVFoundation
import ServiceManagement
import BoloCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var config = Config.load()
    private let engine = Engine()
    private let recorder = Recorder()
    private let hotkey = HotkeyMonitor()
    private let watcher = EditWatcher()
    private let pill = Pill()
    private let window = WindowHolder()
    private var statusItem: NSStatusItem!
    private var recording = false
    private var startedAt = Date()
    private var fromMenu = false
    private var pending: Task<Void, Never>?
    private var lastText: String?
    private var hadAccessibility = false
    private var quittingWispr = false
    private let launchedAt = Date()

    // MARK: Launch

    func applicationDidFinishLaunching(_ n: Notification) {
        let firstRun = !FileManager.default.fileExists(atPath: Paths.config.path)
        if firstRun && WisprFlow.isInstalled { config.provider = .wispr }
        if !WisprFlow.isInstalled { config.provider = .bolo; config.returnToWisprAt = nil }
        saveConfig()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Bolo")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        NSApp.mainMenu = Self.editMenu()

        pill.model.choose = { [weak self] p in self?.choose(p) }
        recorder.onLevel = { [weak self] l in
            DispatchQueue.main.async {
                guard let self else { return }
                self.pill.model.level = l
                // Bluetooth mics send pure digital silence for a second or two while they wake up, so only
                // say "Listening" once real sound arrives. The limit covers mics that mute quiet rooms.
                if self.recording && self.pill.model.status == .starting,
                   l > 0 || Date().timeIntervalSince(self.startedAt) > 3 { self.pill.show(.listening) }
            }
        }
        watcher.onEdited = { [weak self] a, b in self?.learn(from: a, to: b) }
        hotkey.key = config.hotkey
        hotkey.onDown = { [weak self] in self?.keyDown() }
        hotkey.onUp = { [weak self] in self?.keyUp() }
        hotkey.onCancel = { [weak self] in self?.cancel() }
        hotkey.start()
        hadAccessibility = Setup.accessibilityGranted

        if config.provider == .bolo { engine.warmUp(config.language) }
        if !Setup.micGranted || !Setup.accessibilityGranted || !config.setupSeen || (WisprFlow.isInstalled && !config.providerChosen) { showSetup() }

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appLaunched(_:)), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        if config.provider == .bolo && !WisprFlow.running.isEmpty { switchTo(.bolo, announce: false) }
    }

    func applicationWillTerminate(_ n: Notification) {
        watcher.stop()
        recorder.discard()
        engine.shutdown()
    }

    private func tick() {
        // Key monitors only work if they were added after Accessibility was granted.
        let ok = Setup.accessibilityGranted
        if ok && !hadAccessibility { hotkey.start() }
        hadAccessibility = ok
        if let at = config.returnToWisprAt, Date() >= at, !recording, pending == nil {
            config.returnToWisprAt = nil
            saveConfig()
            if config.provider == .bolo && WisprFlow.isInstalled { switchTo(.wispr, announce: true) }
        }
    }

    private func saveConfig() {
        do { try config.save() } catch { pill.show(.message("Couldn't save settings"), hideAfter: 4) }
    }

    // MARK: Dictation

    private func refreshSwitch() {
        pill.model.provider = config.provider
        pill.model.showSwitch = WisprFlow.isInstalled
    }

    private func keyDown() {
        refreshSwitch()
        if config.provider == .wispr { pill.show(.idle); return }
        begin()
    }

    private func keyUp() {
        if config.provider == .wispr { pill.show(.idle, hideAfter: 4); return }
        end()
    }

    private func cancel() {
        guard recording else { pill.hide(); return }
        recording = false
        recorder.discard()
        pill.hide()
    }

    private func begin() {
        guard !recording else { return }
        guard Setup.micGranted else { showSetup(); return }
        watcher.settle()
        recording = true
        startedAt = Date()
        pill.model.level = 0
        pill.show(.starting)
        recorder.start { [weak self] why in
            DispatchQueue.main.async {
                self?.recording = false
                self?.pill.show(.message(why), hideAfter: 4)
            }
        }
    }

    private func end() {
        guard recording else { return }
        recording = false
        if Date().timeIntervalSince(startedAt) < 0.35 {
            recorder.discard()
            pill.show(.idle, hideAfter: 4)
            return
        }
        // With no target app (started from the menu), the text is only copied.
        let target = fromMenu ? nil : NSWorkspace.shared.frontmostApplication
        let copyOnly = fromMenu
        fromMenu = false
        pill.show(.working)
        let previous = pending
        let job = Task { [weak self] in
            guard let self else { return }
            let samples = await recorder.stop()
            await previous?.value
            await write(samples, target: target, copyOnly: copyOnly)
        }
        pending = job
        Task { await job.value; if pending == job { pending = nil } }
    }

    private func write(_ samples: [Float], target: NSRunningApplication?, copyOnly: Bool) async {
        guard Audio.hasSpeech(samples) else { finish(.message("Didn't hear anything"), 2); return }
        let dict = loadDictionary() ?? PersonalDictionary()
        do {
            let r = try await engine.transcribe(samples, mode: config.language, hints: dict.hints, englishConfidence: config.englishConfidence)
            var text = dict.apply(to: Cleanup.light(r.text))
            guard !text.isEmpty else { finish(.message("Didn't catch that"), 2); return }
            if config.aiRewrite, text.split(separator: " ").count > 3,
               let better = await Rewriter.polish(text, model: config.aiModel, words: dict.hints) { text = better }
            lastText = text
            if copyOnly {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                finish(.message("Copied. Press ⌘V to paste"), 4)
                return
            }
            let out = (FocusedField.current()?.needsLeadingSpace == true ? " " : "") + text
            switch Paster.paste(out, into: target) {
            case .pasted:
                finish(.idle, 3)
                if config.learnFromEdits { watcher.watch(text) }
            case .copied(let why): finish(.message(why), 5)
            case .blocked: finish(.message("Bolo doesn't type into password fields"), 4)
            }
        } catch { finish(.message(error.localizedDescription), 6) }
    }

    /// Shows a result unless a newer recording is already using the pill.
    private func finish(_ s: PillModel.Status, _ seconds: Double) {
        if !recording { pill.show(s, hideAfter: seconds) }
    }

    // MARK: Learning

    private func loadDictionary() -> PersonalDictionary? {
        do { return try PersonalDictionary.load() }
        catch { pill.show(.message("dictionary.json has a mistake in it"), hideAfter: 6); return nil }
    }

    private func isEveryday(_ word: String) -> Bool {
        if HinglishWords.common.contains(word) { return true }
        var n = 0
        let r = NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: &n)
        return r.location == NSNotFound
    }

    private func learn(from original: String, to edited: String) {
        let found = CorrectionMatcher.find(original: original, edited: edited)
        guard !found.isEmpty, var d = loadDictionary() else { return }
        let added = found.compactMap { d.record($0, isEverydayWord: isEveryday) }
        guard (try? d.save()) != nil else { return }
        guard !added.isEmpty, !recording else { return }
        pill.show(.message("Learned " + added.map(\.word).joined(separator: ", ")), hideAfter: 8) { [weak self] in
            guard let self, var d = loadDictionary() else { return }
            added.forEach { d.remove($0) }
            try? d.save()
            pill.show(.message("Removed"), hideAfter: 2)
        }
    }

    // MARK: Wispr Flow switch

    private func choose(_ p: Provider) { switchTo(p, announce: true) }

    private func switchTo(_ p: Provider, announce: Bool, untilReset: Bool = true) {
        guard p == .bolo || WisprFlow.isInstalled else { return }
        if p == .wispr && recording { cancel() }
        let changed = config.provider != p
        config.provider = p
        if p == .wispr || !untilReset { config.returnToWisprAt = nil }
        else if changed && WisprFlow.isInstalled { config.returnToWisprAt = WeeklyReset.next(after: Date()) }
        saveConfig()
        refreshSwitch()
        if p == .wispr {
            WisprFlow.open()
            if announce { pill.show(.message("Using Wispr Flow"), hideAfter: 4) }
            return
        }
        engine.warmUp(config.language)
        if announce { pill.show(.message("Using Bolo"), hideAfter: 4) }
        guard !WisprFlow.running.isEmpty, !quittingWispr else { return }
        quittingWispr = true
        Task {
            let gone = await WisprFlow.quit()
            quittingWispr = false
            if !gone && config.provider == .bolo { pill.show(.message("Please quit Wispr Flow so fn only triggers Bolo"), hideAfter: 8) }
        }
    }

    @objc private func appLaunched(_ n: Notification) {
        guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == WisprFlow.bundleID, config.provider == .bolo else { return }
        // Around login both apps start by themselves, so keep Bolo. Later, opening Wispr Flow means the user wants it.
        if Date().timeIntervalSince(launchedAt) < 120 { switchTo(.bolo, announce: false) }
        else { switchTo(.wispr, announce: true) }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, on: Bool = false, enabled: Bool = true, to m: NSMenu? = nil, _ run: @escaping () -> Void) {
            let i = ActionItem(title, run)
            i.state = on ? .on : .off
            i.isEnabled = enabled
            (m ?? menu).addItem(i)
        }
        func sub(_ title: String, _ build: (NSMenu) -> Void) {
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let m = NSMenu()
            m.autoenablesItems = false
            build(m)
            i.submenu = m
            menu.addItem(i)
        }
        menu.autoenablesItems = false

        if WisprFlow.isInstalled {
            add("Use Wispr Flow", on: config.provider == .wispr) { [self] in switchTo(.wispr, announce: true) }
            add("Use Bolo", on: config.provider == .bolo) { [self] in switchTo(.bolo, announce: true) }
            menu.addItem(.separator())
        }
        add(recording ? "Stop and Copy" : "Dictate to Clipboard") { [self] in
            if recording { end() } else { refreshSwitch(); begin(); fromMenu = recording }
        }
        add("Fix Last Dictation…", enabled: lastText != nil) { [self] in showFix() }
        menu.addItem(.separator())

        sub("Language") { m in
            for (l, t) in [(LanguageMode.auto, "Auto"), (.english, "English"), (.hinglish, "Hinglish")] {
                add(t, on: config.language == l, to: m) { [self] in config.language = l; saveConfig(); engine.warmUp(l) }
            }
        }
        sub("Key") { m in
            for (k, t) in [(Hotkey.fn, "fn"), (.rightOption, "Right Option")] {
                add(t, on: config.hotkey == k, to: m) { [self] in config.hotkey = k; hotkey.key = k; saveConfig() }
            }
        }
        sub("Dictionary") { m in
            add("Add Word…", to: m) { [self] in addWord() }
            add("Edit Dictionary File", to: m) { [self] in editDictionary() }
            add("Learn From My Edits", on: config.learnFromEdits, to: m) { [self] in
                config.learnFromEdits.toggle()
                if !config.learnFromEdits { watcher.stop() }
                saveConfig()
            }
        }
        add("AI Rewrite (needs Ollama)", on: config.aiRewrite) { [self] in toggleRewrite() }
        menu.addItem(.separator())
        let login = SMAppService.mainApp.status == .enabled
        add("Open at Login", on: login) { [self] in
            do { login ? try SMAppService.mainApp.unregister() : try SMAppService.mainApp.register() }
            catch { pill.show(.message("Couldn't change the login setting"), hideAfter: 4) }
        }
        add("Setup…") { [self] in showSetup() }
        add("Quit Bolo") { NSApp.terminate(nil) }
    }

    private func showSetup() {
        config.setupSeen = true
        saveConfig()
        let view = SetupView(
            usesFn: config.hotkey == .fn,
            provider: { [weak self] in self?.config.provider ?? .bolo },
            // Picking Bolo here is a standing choice, so it doesn't lapse at the weekly reset.
            choose: { [weak self] p in self?.markChosen(); self?.switchTo(p, announce: true, untilReset: false) },
            done: { [weak self] in self?.markChosen(); self?.window.close() })
        window.show("Bolo", view)
    }

    private func markChosen() {
        guard WisprFlow.isInstalled else { return }
        config.providerChosen = true
        saveConfig()
    }

    private func showFix() {
        guard let t = lastText else { return }
        window.show("Fix Last Dictation", FixView(original: t, save: { [weak self] fixed in
            guard let self else { return }
            // Avoid counting the same fix twice if the field was edited too.
            watcher.stop()
            window.close()
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(fixed, forType: .string)
            lastText = fixed
            pill.show(.message("Copied"), hideAfter: 2)
            learn(from: t, to: fixed)
        }, cancel: { [weak self] in self?.window.close() }))
    }

    private func addWord() {
        let a = NSAlert()
        a.messageText = "Add a word"
        a.informativeText = "A name, acronym or term Bolo should spell this way."
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        a.accessoryView = f
        a.addButton(withTitle: "Add")
        a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = f
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn, var d = loadDictionary() else { return }
        d.add(word: f.stringValue)
        do { try d.save() } catch { pill.show(.message("Couldn't save the word"), hideAfter: 4) }
    }

    private func editDictionary() {
        if !FileManager.default.fileExists(atPath: Paths.dictionary.path) { try? PersonalDictionary().save() }
        NSWorkspace.shared.open([Paths.dictionary], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }

    private func toggleRewrite() {
        if !config.aiRewrite && Engine.memoryGB < 12 {
            let a = NSAlert()
            a.messageText = "This Mac has limited memory"
            a.informativeText = "AI Rewrite runs another model alongside dictation and may slow everything down on an 8 GB Mac."
            a.addButton(withTitle: "Turn On Anyway")
            a.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        config.aiRewrite.toggle()
        saveConfig()
    }

    /// Menu bar apps have no visible menus, but text boxes still need these shortcuts.
    private static func editMenu() -> NSMenu {
        let main = NSMenu(), item = NSMenuItem(), edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        item.submenu = edit
        main.addItem(item)
        return main
    }
}

private final class ActionItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}
