// The application: one window, a short menu, and the clock that drives the picture.

import AppKit
import SwiftUI

/// The live picture. Its pixels are deliberately large; Metal draws them, this view only says when.
struct LivePicture: NSViewRepresentable {
    let model: Model, renderer: Renderer
    func makeNSView(context: Context) -> PictureView { PictureView(model, renderer) }
    func updateNSView(_ v: PictureView, context: Context) {}
}

final class PictureView: NSView {
    private let model: Model, renderer: Renderer, metal = CAMetalLayer()
    private var link: CADisplayLink?
    private let start = CACurrentMediaTime()
    private var last = CACurrentMediaTime(), hover: Float = 0
    static var drawn = 0

    init(_ m: Model, _ r: Renderer) {
        model = m; renderer = r
        super.init(frame: CGRect(origin: .zero, size: Look.size))
        metal.device = r.device; metal.pixelFormat = .bgra8Unorm; metal.framebufferOnly = true; metal.isOpaque = true
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB); metal.magnificationFilter = .nearest
        layer = metal; wantsLayer = true
    }
    required init?(coder: NSCoder) { nil }
    override var mouseDownCanMoveWindow: Bool { true }

    override func viewDidMoveToWindow() {
        link?.invalidate(); link = nil
        guard window != nil else { return }
        let l = displayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        l.add(to: .main, forMode: .common)
        link = l
    }

    @objc private func tick() {
        guard let w = window, w.occlusionState.contains(.visible) || w.alphaValue < 1 || Self.drawn < 3 else { last = CACurrentMediaTime(); return }
        let scale = w.backingScaleFactor, px = Renderer.pixelSize(scale), now = CACurrentMediaTime()
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        if metal.drawableSize != size { metal.contentsScale = scale; metal.drawableSize = size }
        let dt = now - last; last = now
        hover += ((model.dragging ? 1 : 0) - hover) * Float(min(1, dt * 9))
        let p = convert(w.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        let mx = Float(max(-1.4, min(1.4, p.x / bounds.width * 2 - 1))), my = Float(max(-1.4, min(1.4, (isFlipped ? 1 - p.y / bounds.height : p.y / bounds.height) * 2 - 1)))
        let i = SSInput(time: now - start, dt: dt, mode: model.mode, modeTime: Date().timeIntervalSince(model.since), progress: Float(model.overall), mouseX: mx, mouseY: my, hover: hover,
                        w: UInt32(size.width) / UInt32(px), h: UInt32(size.height) / UInt32(px), calm: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if renderer.draw(i, to: metal) { Self.drawn += 1 }
    }
}

/// For a Mac (or a virtual one) that can't ray trace.
struct StillPicture: View {
    var body: some View {
        if let u = Bundle.main.url(forResource: "still", withExtension: "png"), let i = NSImage(contentsOf: u) { Image(nsImage: i).resizable().interpolation(.none) } else { Color.black }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model: Model
    private let rehearsal: (game: URL, into: URL)?
    private var window: NSWindow!

    init(rehearsal r: (URL, URL)?) {
        rehearsal = r
        model = Model(destination: r?.1, found: r == nil ? nil : [])
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.mainMenu = menu()
        let w = NSWindow(contentRect: CGRect(origin: .zero, size: Look.size), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "Silicon Squad Installer"
        w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true; w.backgroundColor = .black; w.appearance = NSAppearance(named: .darkAqua)
        w.isReleasedWhenClosed = false; w.delegate = self
        let picture = Bundle.main.url(forResource: "Shaders", withExtension: "metal").flatMap { Renderer(shaders: $0) }
        let host = NSHostingView(rootView: Root(model: model) { if let picture { LivePicture(model: self.model, renderer: picture) } else { StillPicture() } })
        host.sizingOptions = []
        host.safeAreaRegions = [] // the picture goes under the title bar
        w.contentView = host
        w.setContentSize(Look.size)
        w.center()
        window = w
        if let r = rehearsal { rehearse(model, w, game: r.game); return }
        w.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationSupportsSecureRestorableState(_ a: NSApplication) -> Bool { true }
    func application(_ a: NSApplication, open urls: [URL]) { if let u = urls.first { model.taste(u) } } // dropped on the icon
    func windowShouldClose(_ w: NSWindow) -> Bool { NSApp.terminate(nil); return false }

    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        guard model.busy else { return .terminateNow }
        let q = NSAlert()
        q.messageText = "Stop building the game?"
        q.informativeText = "Nothing has been installed yet. The half-made files are removed."
        q.addButton(withTitle: "Keep Building"); q.addButton(withTitle: "Stop and Quit")
        guard q.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        Task { await model.cancelAndWait(); NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    private func menu() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) { let m = NSMenu(title: title), i = NSMenuItem(); items.forEach(m.addItem); i.submenu = m; bar.addItem(i) }
        add("", [NSMenuItem(title: "About Silicon Squad Installer", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""), .separator(),
                 NSMenuItem(title: "Hide", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"), NSMenuItem(title: "Quit Silicon Squad Installer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")])
        let open = NSMenuItem(title: "Pick Game Folder…", action: #selector(pick), keyEquivalent: "o"); open.target = self
        add("File", [open, NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")])
        add("Edit", [NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")])
        add("Window", [NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")])
        return bar
    }
    @objc private func pick() { if model.acceptsFolder { model.pickFolder() } }
}
