import SwiftUI
import Observation

/// "Take off" on the iPad: while it is on, a tap lifts a bet instead of placing one, as a right click does on the Mac.
@MainActor @Observable final class TouchMode {
    static let shared = TouchMode()
    var takingOff = false
}

#if os(iOS)
import GameController
import MetalKit

/// Fits the game to whatever window the iPad gives it. The picture never gets narrower than 5 : 4 (a taller window
/// shows black above and below), and in a small window the controls shrink together instead of colliding.
struct TabletFrame: View {
    let casino: CasinoModel
    @Environment(\.scenePhase) private var phase
    private static let least: CGFloat = 1100

    var body: some View {
        GeometryReader { geo in
            let full = CGSize(width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                              height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
            let h = min(full.height, full.width / 1.25), k = min(1, full.width / Self.least)
            ZStack {
                Color.black
                ContentView(casino: casino, scale: k, size: CGSize(width: full.width / k, height: h / k), top: h < full.height ? 0 : geo.safeAreaInsets.top / k)
                    .frame(width: full.width, height: h)
            }
            .frame(width: full.width, height: full.height)
            .ignoresSafeArea()
        }
        .background(Color.black)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .onChange(of: phase) {
            switch phase {
            case .active: casino.isBack(); casino.roulette.audio.wake(); casino.roulette.ambience.wake()
            case .background: casino.goingAway()
            default: break
            }
        }
        .onAppear {
            for s in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) { s.sizeRestrictions?.minimumSize = CGSize(width: 740, height: 560) }
        }
    }
}

/// The picture under the fingers. A finger down shows the bet it is on; it may slide to another; lifting it places
/// the chip there. A pointer from a trackpad hovers and right-clicks, and a keyboard works, as on the Mac.
final class TouchMTKView: MTKView {
    var onMouse: ((SIMD2<Float>) -> Void)?
    var onClick: ((SIMD2<Float>, Bool) -> Void)?
    var onKey: ((String) -> Bool)?
    /// The finger has moved down from this point: true when that pulled a lever.
    var onPull: ((SIMD2<Float>) -> Bool)?
    private var start = SIMD2<Float>.zero
    private(set) var shiftDown = false
    private weak var finger: UITouch?
    /// How finely the picture is drawn: lowered a step when the chip cannot keep up.
    private var quality: CGFloat = 1
    private var ticks = 0, since = 0.0

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        becomeFirstResponder()
        isMultipleTouchEnabled = false
        autoResizeDrawable = false
        MetalView.renderer?.pointing = false
        if gestureRecognizers?.isEmpty ?? true { addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover))) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
    }

    private func fit() {
        let k = (window?.screen.nativeScale ?? 2) * quality
        let s = CGSize(width: (bounds.width * k).rounded(), height: (bounds.height * k).rounded())
        if s.width > 0, s.height > 0, s != drawableSize { drawableSize = s }
    }

    /// Called for every picture. (Not an override of `draw`: with one, the system stops calling the renderer.)
    func tick() {
        // two seconds at a time: below about 50 pictures a second, draw a little less finely
        let t = CACurrentMediaTime()
        ticks += 1
        if t - since > 2 {
            let rate = Double(ticks) / (t - since)
            if since > 0, t - since < 2.5, rate < 50, quality > 0.55 { quality -= 0.15; fit() }
            ticks = 0; since = t
        }
    }

    private func ndc(_ p: CGPoint) -> SIMD2<Float> { SIMD2(Float(p.x / bounds.width) * 2 - 1, 1 - Float(p.y / bounds.height) * 2) }

    @objc private func hover(_ g: UIHoverGestureRecognizer) {
        let on = g.state == .began || g.state == .changed
        MetalView.renderer?.pointing = on
        if on { onMouse?(ndc(g.location(in: self))) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard finger == nil, let t = touches.first else { return }
        finger = t
        becomeFirstResponder()
        MetalView.renderer?.pointing = true
        start = ndc(t.location(in: self))
        onMouse?(start)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = finger, touches.contains(t) else { return }
        let p = ndc(t.location(in: self))
        if start.y - p.y > 0.15, onPull?(start) ?? false { finger = nil; MetalView.renderer?.pointing = false; return }
        onMouse?(p)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = finger, touches.contains(t) else { return }
        finger = nil
        let secondary = event?.buttonMask.contains(.secondary) ?? false
        if t.type != .indirectPointer { MetalView.renderer?.pointing = false }
        if bounds.contains(t.location(in: self)) { onClick?(ndc(t.location(in: self)), secondary || TouchMode.shared.takingOff) }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finger = nil
        MetalView.renderer?.pointing = false
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var used = false
        for p in presses {
            guard let key = p.key else { continue }
            shiftDown = key.modifierFlags.contains(.shift)
            if !key.modifierFlags.intersection([.command, .control]).isEmpty { continue }
            let named: [UIKeyboardHIDUsage: String] = [.keyboardEscape: CasinoModel.escape, .keyboardLeftArrow: CasinoModel.left, .keyboardRightArrow: CasinoModel.right,
                                                       .keyboardUpArrow: CasinoModel.up, .keyboardDownArrow: CasinoModel.down, .keyboardReturnOrEnter: "\r",
                                                       .keyboardDeleteOrBackspace: "\u{7f}"]
            if onKey?(named[key.keyCode] ?? key.characters.lowercased()) ?? false { used = true }
        }
        if !used { super.pressesBegan(presses, with: event) }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        shiftDown = false
        super.pressesEnded(presses, with: event)
    }
}
#endif
