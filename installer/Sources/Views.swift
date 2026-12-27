// The window: the live picture, and a panel on top of it.

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Look

enum Look {
    static let size = CGSize(width: 960, height: 648)
    static let red = Color(red: 1, green: 0.17, blue: 0.10)
    static let bone = Color(red: 0.93, green: 0.94, blue: 0.80)
    static let dim = Color(red: 0.70, green: 0.70, blue: 0.58)
    static let acid = Color(red: 0.80, green: 1, blue: 0.27)
    static let gold = Color(red: 0.62, green: 0.50, blue: 0.26)
    static let pit = Color(red: 0.05, green: 0.015, blue: 0.03)
    static func scrawl(_ size: CGFloat) -> Font { .custom("Herculanum", fixedSize: size) }
    static func picture(_ name: String, _ zoom: Int32, _ brightness: Float) -> Image { Image(decorative: ss_image(name, zoom, brightness), scale: 2).interpolation(.none) }
    static let micro = picture("micro", 4, 0.8)
    static let rust = picture("rust", 3, 1.15)
    static let slime = picture("slime", 3, 0.95)
}

/// A frame that is lit from above, or from below when it is sunk in.
struct Bevel: View {
    var sunk = false, width: CGFloat = 2
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, a = sunk ? Color.black.opacity(0.75) : Color.white.opacity(0.42), b = sunk ? Color.white.opacity(0.28) : Color.black.opacity(0.65)
            Path { p in p.addLines([.zero, .init(x: w, y: 0), .init(x: w - width, y: width), .init(x: width, y: width), .init(x: width, y: h - width), .init(x: 0, y: h)]) }.fill(a)
            Path { p in p.addLines([.init(x: w, y: h), .init(x: 0, y: h), .init(x: width, y: h - width), .init(x: w - width, y: h - width), .init(x: w - width, y: width), .init(x: w, y: 0)]) }.fill(b)
        }.allowsHitTesting(false)
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(.horizontal, 24).padding(.vertical, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Look.pit.opacity(0.86))
            .overlay(Bevel(sunk: true))
            .padding(9)
            .background(Look.micro.resizable(resizingMode: .tile))
            .overlay(Bevel())
            .overlay(Rectangle().strokeBorder(Look.gold.opacity(0.9), lineWidth: 1))
            .background(Color.black.opacity(0.5).offset(x: 8, y: 8))
    }
}

struct Heading: View {
    var text: String
    init(_ t: String) { text = t }
    var body: some View {
        Text(text).font(Look.scrawl(33)).foregroundStyle(Look.red).shadow(color: .black, radius: 0, x: 2, y: 2)
            .lineLimit(2).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}
struct Words: View {
    var text: String, color = Look.bone, size: CGFloat = 16.5
    init(_ t: String, _ c: Color = Look.bone, size s: CGFloat = 16.5) { text = t; color = c; size = s }
    var body: some View { Text(text).font(Look.scrawl(size)).foregroundStyle(color).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }
}

/// The large button: a slab of something, pressed into the panel when clicked.
struct Slab: ButtonStyle {
    var picture = Look.rust, small = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View { Face(c: c, style: self, enabled: enabled) }
    private struct Face: View {
        let c: Configuration, style: Slab, enabled: Bool
        @State private var over = false
        var body: some View {
            c.label
                .font(Look.scrawl(style.small ? 17 : 24)).foregroundStyle(.white)
                .shadow(color: .black, radius: 0, x: 1.5, y: 1.5).shadow(color: .black.opacity(0.8), radius: 2)
                .padding(.horizontal, style.small ? 14 : 22).frame(minHeight: style.small ? 34 : 50)
                .background(style.picture.resizable(resizingMode: .tile).brightness(over ? 0.10 : -0.04).overlay(Color.black.opacity(0.18)))
                .overlay(Bevel(sunk: c.isPressed, width: 3))
                .overlay(Rectangle().strokeBorder(.black, lineWidth: 1))
                .offset(x: c.isPressed ? 2 : 0, y: c.isPressed ? 2 : 0)
                .background(Color.black.opacity(0.7).offset(x: 4, y: 4))
                .contentShape(Rectangle()).opacity(enabled ? 1 : 0.45)
                .onHover { over = $0 }
        }
    }
}
/// A quiet one: just words.
struct Quiet: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { Face(c: c) }
    private struct Face: View {
        let c: Configuration
        @State private var over = false
        var body: some View {
            c.label.font(Look.scrawl(16)).foregroundStyle(c.isPressed ? Look.red : over ? Look.acid : Look.dim).underline(over)
                .padding(.vertical, 4).contentShape(Rectangle()).onHover { over = $0 }
        }
    }
}

struct Row: View {
    var name: String, value: String, mono = true
    var action: (String, () -> Void)?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(Look.scrawl(15)).foregroundStyle(Look.red)
                Spacer()
                if let a = action { Button(a.0, action: a.1).buttonStyle(Quiet()) }
            }
            Text(value).font(mono ? .system(size: 12, design: .monospaced) : Look.scrawl(15)).foregroundStyle(Look.bone).lineLimit(mono ? 1 : 3).truncationMode(.middle).help(value)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct Tick: View {
    var on: Bool, now: Bool, text: String
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Rectangle().fill(Color(white: 0.09)).overlay(Bevel(sunk: true, width: 1.5)).frame(width: 17, height: 17)
                if on { Path { p in p.move(to: .init(x: 4, y: 9)); p.addLine(to: .init(x: 7.5, y: 12.5)); p.addLine(to: .init(x: 13.5, y: 4.5)) }.stroke(.white, lineWidth: 2.2).frame(width: 17, height: 17) }
                if now { Rectangle().fill(Look.acid).frame(width: 7, height: 7) }
            }
            Text(text).font(Look.scrawl(17)).foregroundStyle(now ? Look.acid : on ? Look.bone : Look.dim.opacity(0.75))
        }.accessibilityElement(children: .ignore).accessibilityLabel("\(text), \(on ? "done" : now ? "in progress" : "not started")")
    }
}

/// Like the sliders of the game's settings, but it moves by itself.
struct Meter: View {
    var value: Double
    var body: some View {
        GeometryReader { g in
            let x = 7 + (g.size.width - 14) * value
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(white: 0.07)).overlay(Bevel(sunk: true, width: 1.5)).frame(height: 13)
                Look.slime.resizable(resizingMode: .tile).frame(width: max(0, x - 2), height: 9).clipped().offset(x: 2)
                Rectangle().fill(Color(white: 0.82)).overlay(Bevel()).frame(width: 12, height: 25).offset(x: x - 6)
            }.frame(maxHeight: .infinity)
        }.frame(height: 26).accessibilityElement().accessibilityLabel("Progress").accessibilityValue("\(Int(value * 100)) percent")
    }
}

// MARK: - The panel's pages

struct Pages: View {
    @ObservedObject var model: Model
    @State private var help = false

    var body: some View {
        Panel {
            switch model.phase {
            case .feed: feed
            case .tasting(let p): tasting(p)
            case .ready(let g): ready(g)
            case .building(let s, let p): building(s, p)
            case .done(let f): done(f)
            case .failed(let p, let g): failed(p, g)
            }
        }
    }

    private var feed: some View {
        VStack(alignment: .leading, spacing: 0) {
            Heading("Feed me your game")
            Words("Drop your Cruelty Squad folder on the monitor. It turns the Windows version you own into a native Mac app.").padding(.top, 10)
            if let f = model.found.first {
                Button { model.taste(f) } label: { Text("Use the one in Steam").frame(maxWidth: .infinity) }.buttonStyle(Slab()).padding(.top, 20).keyboardShortcut(.defaultAction).help(f.path)
                Button("Pick another folder") { model.pickFolder() }.buttonStyle(Quiet()).padding(.top, 10)
            } else {
                Button { model.pickFolder() } label: { Text("Pick the folder").frame(maxWidth: .infinity) }.buttonStyle(Slab()).padding(.top, 20).keyboardShortcut(.defaultAction)
            }
            Spacer(minLength: 8)
            Button("Where do I get that folder?") { help = true }.buttonStyle(Quiet())
                .popover(isPresented: $help, arrowEdge: .leading) { HelpText() }
        }
    }

    private func tasting(_ p: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Heading("Tasting it")
            Words("Checking that every byte is where it should be.").padding(.top, 10)
            Meter(value: p).padding(.top, 24)
            Spacer()
        }
    }

    private func ready(_ g: GameCopy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Heading("Delicious")
            Words(g.known ? "That's the right version." : "Not the exact copy this was tested with, but every file that matters is the same.", Look.dim).padding(.top, 4)
            VStack(alignment: .leading, spacing: 11) {
                Row(name: "Your game", value: short(g.folder), action: ("Change", { model.startOver() }))
                Row(name: "Goes into", value: short(model.destination), action: ("Change", { model.pickDestination() }))
                if model.targetExists { Row(name: "Already there", value: "The Cruelty Squad in that folder goes to the Trash.", mono: false) }
                if model.saveExists { Row(name: "Your save", value: "Found it. It stays exactly as it is.", mono: false) }
            }.padding(.top, 14)
            Spacer(minLength: 8)
            Button { model.install(g) } label: { Text("Install").frame(maxWidth: .infinity) }.buttonStyle(Slab()).keyboardShortcut(.defaultAction)
        }
    }

    private static let steps: [(Stage, String)] = [(.convert, "Chew the scenes"), (.patch, "Patch the scripts"), (.pack, "Pack it all up"), (.sign, "Sign it for this Mac"), (.install, "Put it in its place")]
    private func building(_ s: Stage, _ p: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Heading("Building")
                Spacer()
                Text("\(Int(model.overall * 100))%").font(Look.scrawl(33)).monospacedDigit().foregroundStyle(Look.acid).shadow(color: .black, radius: 0, x: 2, y: 2)
            }
            Meter(value: model.overall).padding(.top, 14)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Self.steps, id: \.1) { step in Tick(on: s.rawValue > step.0.rawValue, now: s == step.0 || (s == .prepare && step.0 == .convert), text: step.1) }
            }.padding(.top, 24)
            Spacer()
            Button("Stop") { model.cancel() }.buttonStyle(Quiet()).keyboardShortcut(.cancelAction)
        }
    }

    private func done(_ f: Finished) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Heading("It's alive")
            Words("Cruelty Squad is in your \(f.app.deletingLastPathComponent().lastPathComponent) folder. It took \(Int(f.seconds.rounded())) seconds.").padding(.top, 10)
            if f.saveExisted { Words(f.saveUnchanged ? "Your save was checked before and after. Not a byte of it changed." : "Your save changed while this ran. The installer can't write to it, so something else did, perhaps the game.", Look.dim).padding(.top, 10) }
            if f.trashed { Words("The old copy is in the Trash.", Look.dim).padding(.top, 10) }
            Spacer(minLength: 8)
            Button { model.play(f) } label: { Text("Play").frame(maxWidth: .infinity) }.buttonStyle(Slab()).keyboardShortcut(.defaultAction)
            Button("Show it in the Finder") { model.reveal(f) }.buttonStyle(Quiet()).padding(.top, 10)
        }
    }

    private func failed(_ p: Problem, _ g: GameCopy?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Heading(p.title)
            ScrollView { Words(p.detail).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.scrollBounceBehavior(.basedOnSize).padding(.top, 10)
            Spacer(minLength: 8)
            if let g { Button { model.retry(g) } label: { Text("Try again").frame(maxWidth: .infinity) }.buttonStyle(Slab()).keyboardShortcut(.defaultAction) }
            else if (try? model.payload.get()) != nil { Button { model.pickFolder() } label: { Text("Pick another folder").frame(maxWidth: .infinity) }.buttonStyle(Slab()).keyboardShortcut(.defaultAction) }
            if !p.log.isEmpty {
                Button("Copy the details") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString("\(p.title). \(p.detail)\n\n\(p.log)", forType: .string) }.buttonStyle(Quiet()).padding(.top, 10)
            }
        }
    }

    private func short(_ u: URL) -> String { (u.path as NSString).abbreviatingWithTildeInPath }
}

struct HelpText: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Words("You need the Windows version of Cruelty Squad, bought on Steam. The folder holds crueltysquad.exe and crueltysquad.pck.")
            Words("On a PC", Look.red, size: 18)
            Words("In Steam, right-click the game, then Manage, then Browse local files. Copy that folder to this Mac.")
            Words("With CrossOver on this Mac", Look.red, size: 18)
            Words("Install the game in the Steam inside CrossOver. This installer finds it there by itself.")
        }.padding(20).frame(width: 340).background(Look.pit)
    }
}

// MARK: - The window's content

struct Root<Scene: View>: View {
    @ObservedObject var model: Model
    @ViewBuilder var scene: Scene
    var body: some View {
        ZStack(alignment: .topLeading) {
            scene.frame(width: Look.size.width, height: Look.size.height).accessibilityHidden(true)
            Pages(model: model).frame(width: 372, height: 384).offset(x: 564, y: 236)
            Words("Unofficial. Version 2.1", Look.dim, size: 13).padding(.horizontal, 10).padding(.vertical, 5).background(Look.pit.opacity(0.86)).overlay(Bevel(sunk: true, width: 1)).offset(x: 24, y: Look.size.height - 48)
        }
        .frame(width: Look.size.width, height: Look.size.height).background(.black).environment(\.colorScheme, .dark)
        .onDrop(of: [.fileURL], delegate: Mouth(model: model))
    }
}

/// Anything dropped anywhere on the window goes into the monitor's mouth.
struct Mouth: DropDelegate {
    let model: Model
    func validateDrop(info: DropInfo) -> Bool { MainActor.assumeIsolated { model.acceptsFolder } && info.hasItemsConforming(to: [.fileURL]) }
    func dropEntered(info: DropInfo) { MainActor.assumeIsolated { model.dragging = true } }
    func dropExited(info: DropInfo) { MainActor.assumeIsolated { model.dragging = false } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }
    func performDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated { model.dragging = false }
        guard let p = info.itemProviders(for: [.fileURL]).first else { return false }
        _ = p.loadObject(ofClass: URL.self) { u, _ in if let u { Task { @MainActor in model.taste(u) } } }
        return true
    }
}
