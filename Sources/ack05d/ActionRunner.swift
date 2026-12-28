import Foundation

/// Executes configured actions and owns the wheel-mode cursor. All shell work is
/// detached and non-blocking so a slow command never stalls the BLE run loop.
final class ActionRunner {
    private let config: Config
    private var wheelIndex = 0
    private let target: TargetApp?
    /// Buttons down right now that have a `hold` action, and the keys they hold.
    private var holding: Set<Button> = []
    private var heldKeys: [Button: KeyStroke] = [:]

    /// Supplies the current battery level for the `battery` action (set by main from
    /// the transport). Returns nil until a heartbeat has been seen.
    var batteryProvider: (() -> Int?)?

    init(config: Config) {
        self.config = config
        self.target = config.targetApp.map(TargetApp.init(name:))
    }

    var currentWheelMode: Config.WheelMode? {
        config.wheelModes.isEmpty ? nil : config.wheelModes[wheelIndex]
    }

    func handlePress(_ button: Button) {
        guard let action = config.buttons[button.rawValue] else { return }
        if action.type == .keystroke, action.hold == true, let spec = action.keystroke,
           let ks = KeyStroke(spec) {
            holding.insert(button)
            onTarget { [weak self] _ in
                // Let go before the app came to the front: nothing to hold any more.
                guard let self, self.holding.contains(button) else { return }
                self.heldKeys[button] = ks
                ks.press()
            }
            if let label = action.label { overlay(label) }
            return
        }
        run(action, defaultLabel: button.rawValue)
    }

    func handleRelease(_ button: Button) {
        holding.remove(button)
        heldKeys.removeValue(forKey: button)?.release()
    }

    /// Let go of everything, for when the release event can no longer arrive.
    func releaseAll() {
        holding.removeAll()
        heldKeys.values.forEach { $0.release() }
        heldKeys.removeAll()
    }

    /// Post keys one by one, giving the app a moment to act on each before the next.
    private func post(_ keys: ArraySlice<KeyStroke>) {
        guard let first = keys.first else { return }
        first.post()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.post(keys.dropFirst()) }
    }

    /// Press Return, after giving the app a moment to take the input before it.
    private func submit() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { KeyStroke("return")?.post() }
    }

    private func onTarget(_ action: @escaping (CGRect?) -> Void) {
        if let target { target.perform(action) } else { action(nil) }
    }

    func handleWheel(_ direction: WheelDirection) {
        guard let mode = currentWheelMode else { return }
        run(direction == .cw ? mode.cw : mode.ccw, defaultLabel: mode.name)
    }

    /// Show a standalone overlay message (connection status, etc.).
    func announce(_ label: String, _ seconds: Double = 0.8) {
        overlay(label, seconds)
    }

    private func run(_ action: Config.Action, defaultLabel: String) {
        switch action.type {
        case .none:
            break
        case .shell:
            if let cmd = action.command { shell(cmd) }
            if action.silent != true { overlay(action.label ?? defaultLabel) }
        case .mediaKey:
            // The media key raises macOS's own HUD, so ack05d stays silent by default
            // here — only overlay if the config gave an explicit label.
            if let name = action.key {
                if let mk = MediaKey(rawValue: name) { mk.post() }
                else { warn("unknown mediaKey \"\(name)\" — see README for valid keys") }
            }
            if let label = action.label { overlay(label) }
        case .keystroke:
            if let spec = action.keystroke {
                if let ks = KeyStroke(spec) {
                    onTarget { _ in
                        ks.post()
                        if action.submit == true { self.submit() }
                    }
                } else { warn("unknown keystroke \"\(spec)\" — unsupported key name") }
            }
            if let specs = action.sequence {
                let keys = specs.compactMap(KeyStroke.init)
                if keys.count == specs.count { onTarget { _ in self.post(keys[...]) } }
                else { warn("unknown key in sequence \(specs)") }
            }
            if let label = action.label { overlay(label) }
        case .text:
            if let text = action.text {
                onTarget { _ in
                    KeyStroke.type(text)
                    if action.submit == true { self.submit() }
                }
            } else { warn("text action without \"text\"") }
            if let label = action.label { overlay(label) }
        case .scroll:
            if let lines = action.lines {
                onTarget { Scroll.post(lines: lines, in: $0) }
            } else { warn("scroll action without \"lines\"") }
            if let label = action.label { overlay(label) }
        case .battery:
            let name = action.label ?? "battery"
            if let pct = batteryProvider?() { overlay("\(name)  ·  \(pct)%", 1.5) }
            else { overlay("\(name): unknown", 1.5) }
        case .wheelModeCycle:
            guard !config.wheelModes.isEmpty else { return }
            wheelIndex = (wheelIndex + 1) % config.wheelModes.count
            overlay(action.label ?? "wheel: \(config.wheelModes[wheelIndex].name)")
        }
    }

    private func overlay(_ label: String, _ seconds: Double = 0.8) {
        guard let cmd = config.overlayCommand else { return }
        shell("\(cmd) \(shellQuote(label)) \(seconds)")
    }

    private func warn(_ s: String) {
        FileHandle.standardError.write(Data("ack05d: \(s)\n".utf8))
    }

    private func shell(_ command: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command]
        do { try p.run() } catch { FileHandle.standardError.write(Data("ack05d: run failed: \(error)\n".utf8)) }
    }

    private func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
