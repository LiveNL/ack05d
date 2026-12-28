import AppKit

/// Sends synthesized input to one app: brings it to the front first when another app is
/// there. Window owner names and bounds need no permission.
final class TargetApp {
    private let name: String
    private var opening = false

    init(name: String) { self.name = name }

    /// Bounds of the app's window if that is the frontmost normal window on screen.
    private func frontWindow() -> CGRect? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        guard let front = windows.first(where: { $0[kCGWindowLayer as String] as? Int == 0 }),
              front[kCGWindowOwnerName as String] as? String == name,
              let bounds = front[kCGWindowBounds as String] as? NSDictionary
        else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }

    /// Run `action` with the app in front. Input arriving while it is still being brought
    /// forward is dropped, as is the action if the app doesn't show up within a second,
    /// so keys never land in another app.
    func perform(_ action: @escaping (CGRect) -> Void) {
        if let window = frontWindow() { return action(window) }
        guard !opening else { return }
        opening = true
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", name]
        do { try p.run() } catch { opening = false; return }
        waitForWindow(tries: 20, action)
    }

    private func waitForWindow(tries: Int, _ action: @escaping (CGRect) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            if frontWindow() != nil {
                // Raised first, focused a moment later: let keyboard focus settle.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in
                    opening = false
                    if let window = frontWindow() { action(window) }
                }
            } else if tries > 1 {
                waitForWindow(tries: tries - 1, action)
            } else {
                opening = false
            }
        }
    }
}
