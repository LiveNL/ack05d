import CoreGraphics

/// Posts a scroll-wheel event. Positive lines scroll up, negative down. With a
/// `window` it is aimed at that window's middle, wherever the pointer is; without one it
/// goes to whatever is under the pointer. Needs Accessibility, like KeyStroke.
enum Scroll {
    static func post(lines: Int32, in window: CGRect? = nil) {
        guard let event = CGEvent(scrollWheelEvent2Source: CGEventSource(stateID: .hidSystemState),
                                  units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)
        else { return }
        if let window {
            event.location = CGPoint(x: window.midX, y: window.midY)
        }
        event.post(tap: .cghidEventTap)
    }
}
