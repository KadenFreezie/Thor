import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Tells a swipe on the remote from a press on its ring, which tvOS otherwise reports as the same move.
@MainActor
final class RemoteTouch: NSObject, UIGestureRecognizerDelegate {
    /// Whether a sideways swipe is wanted right now.
    var wants: () -> Bool = { false }
    /// Points moved since the last call, and points per second.
    var moved: (Double, Double) -> Void = { _, _ in }
    var ended: () -> Void = {}

    private var pressed: (type: UIPress.PressType, at: Date)?
    private var lastSwipe = Date.distantPast
    private var last = 0.0
    private var sideways: Bool?
    private var started = false
    private var installed: [UIGestureRecognizer] = []

    func pressedJustNow(_ type: UIPress.PressType) -> Bool { pressed.map { $0.type == type && Date().timeIntervalSince($0.at) < 0.5 } ?? false }
    var swipedJustNow: Bool { Date().timeIntervalSince(lastSwipe) < 0.4 }

    /// Lets go of whoever was listening.
    func rest() {
        install(on: nil)
        wants = { false }
        moved = { _, _ in }
        ended = {}
    }

    fileprivate func install(on window: UIWindow?) {
        for old in installed { old.view?.removeGestureRecognizer(old) }
        installed = []
        guard let window else { return }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        let ring = Ring()
        ring.saw = { [weak self] type in self?.pressed = (type, Date()) }
        for one in [pan, ring] as [UIGestureRecognizer] {
            one.cancelsTouchesInView = false
            one.delegate = self
            window.addGestureRecognizer(one)
            installed.append(one)
        }
    }

    @objc private func pan(_ pan: UIPanGestureRecognizer) {
        let way = pan.translation(in: pan.view)
        switch pan.state {
        case .began:
            sideways = nil
            started = false
            last = 0
        case .changed:
            break
        default:
            if started { lastSwipe = Date(); ended() }
            started = false
            return
        }
        // A finger that is about to press also slides a little.
        if sideways == nil, hypot(way.x, way.y) > 50 {
            sideways = abs(way.x) > abs(way.y) * 1.3 && wants()
            last = way.x
        }
        guard sideways == true else { return }
        started = true
        lastSwipe = Date()
        moved(way.x - last, pan.velocity(in: pan.view).x)
        last = way.x
    }

    nonisolated func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    /// Only watches. It never claims a press for itself.
    private final class Ring: UIGestureRecognizer {
        var saw: (UIPress.PressType) -> Void = { _ in }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
            for press in presses { saw(press.type) }
        }
        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) { state = .failed }
        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) { state = .failed }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { for touch in touches { ignore(touch, for: event) } }
    }
}

/// Puts a RemoteTouch to work for as long as it is on screen.
struct RemoteTouchArea: UIViewRepresentable {
    let touch: RemoteTouch

    func makeUIView(context: Context) -> UIView {
        let view = Finder()
        view.isUserInteractionEnabled = false
        view.touch = touch
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {}

    private final class Finder: UIView {
        var touch: RemoteTouch?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            touch?.install(on: window)
        }
    }
}
