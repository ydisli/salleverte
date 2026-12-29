import SwiftUI
import VideoPokerCore
import CrapsCore
import MetalKit
import ImageIO
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import RouletteCore
import BlackjackCore

@main
struct SalleVerteApp: App {
    @State private var casino = CasinoModel()

    #if os(macOS)
    init() {
        if Review.on { NSApplication.shared.setActivationPolicy(.prohibited); return }
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("Salle Verte") {
            ContentView(casino: casino)
                .frame(minWidth: 1200, minHeight: 675)
                .ignoresSafeArea()
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in casino.goingAway() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1600, height: 900)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Sound…") { casino.card = casino.card == .sound ? nil : .sound }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .help) {
                Button("Rules and keys") { casino.toggleRules() }.keyboardShortcut("/")
            }
        }
    }
    #else
    var body: some Scene {
        WindowGroup { TabletFrame(casino: casino) }
    }
    #endif
}

/// A picture for review (ROULETTE_SNAP): silent, no window on screen, no Dock icon, quits by itself.
enum Review {
    static let on = ["ROULETTE_SNAP", "ROULETTE_EXPORT_ART", "ROULETTE_EXPORT_CHIPS"].contains { ProcessInfo.processInfo.environment[$0] != nil }
    /// No sound: asked for, a review picture, or the iPad simulator, which would play through the Mac.
    static let silent: Bool = {
        #if targetEnvironment(simulator)
        true
        #else
        on || ProcessInfo.processInfo.environment["ROULETTE_MUTE"] != nil
        #endif
    }()
    static let size = tablet ?? pair("ROULETTE_SIZE") ?? CGSize(width: 1600, height: 900)
    /// ROULETTE_SCALE=2: pixels per point of the review picture (store screenshots: 1440x900 or the iPad's 1376x1032 at 2).
    static let scale: Double? = ProcessInfo.processInfo.environment["ROULETTE_SCALE"].flatMap(Double.init)
    private static func pair(_ key: String) -> CGSize? {
        ProcessInfo.processInfo.environment[key].flatMap { s in
            let p = s.split(separator: "x").compactMap { Double($0) }
            return p.count == 2 ? CGSize(width: p[0], height: p[1]) : nil
        }
    }
    /// ROULETTE_TABLET=1376x1032: the iPad's layout at that size in points, for reviews on the Mac.
    static let tablet: CGSize? = ProcessInfo.processInfo.environment["ROULETTE_TABLET"].flatMap { s in
        let p = s.split(separator: "x").compactMap { Double($0) }
        return p.count == 2 ? CGSize(width: p[0], height: p[1]) : nil
    }
}

/// Colours shared by the HUD: warm ivory text and restrained brass hairlines.
enum Palette {
    static let ink = Color(red: 0.95, green: 0.91, blue: 0.84)
    static let brass = Color(red: 0.85, green: 0.70, blue: 0.45)
    static func chip(_ i: Int) -> (base: Color, spot: Color, ink: Color) {
        let l = Chips.looks[i]
        func c(_ t: (Double, Double, Double)) -> Color { Color(red: t.0, green: t.1, blue: t.2) }
        return (c(l.base), c(l.spot), c(l.ink))
    }
}

struct ContentView: View {
    let casino: CasinoModel
    /// On the iPad: the controls are laid out at `size` and drawn at `scale`, clear of the window's buttons at the top.
    var scale: CGFloat = 1
    var size: CGSize? = nil
    var top: CGFloat = 0
    var model: GameModel { casino.roulette }

    var body: some View {
        ZStack {
            MetalView(casino: casino).ignoresSafeArea()
            casino.overlay().padding(.top, top).id(casino.screen).transition(.opacity)
                .frame(width: size?.width, height: size?.height).scaleEffect(scale)
        }
        .animation(.easeInOut(duration: 0.5), value: casino.screen)
        .background(Color.black)
        .onReceive(NotificationCenter.default.publisher(for: .toggleRules)) { _ in casino.toggleRules() }
        .onReceive(NotificationCenter.default.publisher(for: .toLobby)) { _ in casino.leaveTable() }
        .onChange(of: casino.screen) { TouchMode.shared.takingOff = false }
        .onAppear {
            if let path = ProcessInfo.processInfo.environment["ROULETTE_HUD_SNAP"] {
                // the SwiftUI overlay composited over the Metal snapshot (ROULETTE_SNAP), for reviews
                let frame = ProcessInfo.processInfo.environment["ROULETTE_SNAP"].map { String($0.split(separator: "@")[0]) }
                func attempt(_ n: Int) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        guard let f = frame, let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: f) as CFURL, nil),
                              let bg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { if n < 60 { attempt(n + 1) }; return }
                        let w = Review.size.width, h = w * CGFloat(bg.height) / CGFloat(bg.width)
                        let r = ImageRenderer(content: casino.overlay().frame(width: w, height: h)
                            .background(Image(decorative: bg, scale: 1).resizable().frame(width: w, height: h)))
                        r.scale = Review.scale ?? 1.5
                        if let img = r.cgImage { SlotArt.save(img, path); print("HUD SNAPSHOT \(path)"); exit(0) }
                    }
                }
                attempt(0)
            }
            #if os(macOS)
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                if !e.modifierFlags.intersection([.command, .control]).isEmpty { return e }      // the menus' own shortcuts
                let named: [UInt16: String] = [53: CasinoModel.escape, 123: CasinoModel.left, 124: CasinoModel.right, 125: CasinoModel.down, 126: CasinoModel.up]
                return casino.pressed(named[e.keyCode] ?? e.charactersIgnoringModifiers?.lowercased() ?? "") ? nil : e
            }
            #endif
        }
    }
}

struct ChipButton: View {
    let index: Int
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    /// The chips on the tables, rendered by tools/chip_icons.py from the same mesh and print.
    static let images: [CGImage?] = (0..<6).map {
        CGImageSourceCreateWithURL(Assets.url("ui/chip_\($0).png") as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    var body: some View {
        Button { TouchMode.shared.takingOff = false; action() } label: {
            VStack(spacing: 3) {
                Group {
                    if let img = Self.images[min(index, Self.images.count - 1)] {
                        Image(decorative: img, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    } else {
                        Circle().fill(Palette.chip(index).base)
                    }
                }
                .frame(width: UI.touch ? 60 : 46, height: UI.touch ? 60 : 46)
                .shadow(color: .black.opacity(selected ? 0.6 : 0.45), radius: selected ? 4 : 2, y: selected ? 5 : 1)
                .opacity(selected || hovering ? 1 : 0.72)
                .offset(y: selected ? -5 : (hovering ? -2 : 0))
            }
            .animation(.spring(duration: 0.25), value: selected)
            .animation(.easeOut(duration: 0.12), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(Chips.values[min(index, Chips.values.count - 1)]) chip")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
