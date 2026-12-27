// Draws every page of the installer into picture files, without showing a window. For looking at the design.

import AppKit
import SwiftUI

@MainActor
func drawPages(into folder: URL, only: String?) {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard let shaders = Bundle.main.url(forResource: "Shaders", withExtension: "metal"), let r = Renderer(shaders: shaders) else { print("no renderer"); return }
    // The icon: the picture on the usual rounded square.
    if let (p, _) = r.still(SSInput(time: 1, dt: 1, mode: SS_ICON, modeTime: 0, progress: 0, mouseX: 0, mouseY: 0, hover: 0, w: 206, h: 206, calm: true), zoom: 4),
       let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
        let box = CGRect(x: 100, y: 100, width: 824, height: 824)
        c.addPath(CGPath(roundedRect: box, cornerWidth: 186, cornerHeight: 186, transform: nil)); c.clip()
        c.interpolationQuality = .none; c.draw(p, in: box)
        c.addPath(CGPath(roundedRect: box.insetBy(dx: 5, dy: 5), cornerWidth: 181, cornerHeight: 181, transform: nil)); c.setStrokeColor(CGColor(red: 0.62, green: 0.50, blue: 0.26, alpha: 1)); c.setLineWidth(10); c.strokePath()
        if let i = c.makeImage(), let d = CGImageDestinationCreateWithURL(folder.appendingPathComponent("icon.png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d) }
    }
    let home = URL(fileURLWithPath: "/Users/you")
    let game = GameCopy(folder: home.appendingPathComponent("Games/Cruelty Squad"), pack: home, size: 535_176_000, known: true)
    let app = URL(fileURLWithPath: "/Applications/Cruelty Squad.app")
    let pages: [(String, Model.Phase, Double, Float, [URL])] = [
        ("1 feed", .feed, 4, 0, []), ("1 feed, found in Steam", .feed, 4.4, 0, [home]), ("1 feed, dragging", .feed, 8, 1, []), ("2 tasting", .tasting(0.6), 12.1, 0, []), ("3 ready", .ready(game), 16, 0, []),
        ("4 building", .building(.convert, 0.72), 27, 0, []), ("4 building, late", .building(.sign, 0.3), 31.5, 0, []),
        ("5 done", .done(Finished(app: app, seconds: 15, saveExisted: true, saveUnchanged: true, trashed: true)), 40.2, 0, []),
        ("6 failed", .failed(GameFinder.macAppProblem, nil), 50, 0, []),
        ("6 failed, long", .failed(Problem(title: "The old copy is in the way", detail: "macOS did not let the installer move the existing Cruelty Squad to the Trash. Allow it in System Settings, Privacy & Security, App Management, or move the old app away yourself.", log: "x"), game), 53, 0, []),
    ]
    for (name, phase, time, hover, found) in pages where only != "icon" || name == "1 feed" {
        let model = Model(phase: phase, destination: URL(fileURLWithPath: "/Applications"), found: found)
        var picture: CGImage?
        for i in 0..<70 { // run up to the moment, so that what eases into place has got there
            let k = Double(i - 69) / 30
            picture = r.still(SSInput(time: time + k, dt: 1.0 / 30, mode: model.mode, modeTime: max(0, 3 + k), progress: Float(model.overall), mouseX: 0.25, mouseY: -0.15, hover: hover, w: 640, h: 432, calm: false), zoom: 3)?.0
        }
        guard let picture else { continue }
        if name == "1 feed", let d = CGImageDestinationCreateWithURL(folder.appendingPathComponent("still.png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, picture, nil); CGImageDestinationFinalize(d) }
        let host = NSHostingView(rootView: Root(model: model) { Image(decorative: picture, scale: 2).interpolation(.none) })
        host.frame = CGRect(origin: .zero, size: Look.size)
        let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false) // never shown
        w.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(Look.size.width) * 2, pixelsHigh: Int(Look.size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
        rep.size = Look.size
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        print(name)
    }
}

/// Two pages as seamless loops, frame by frame, for the README: --loops <folder> <frames> <seconds>
@MainActor
func filmLoops(into folder: URL, frames: Int, seconds: Double) {
    guard let shaders = Bundle.main.url(forResource: "Shaders", withExtension: "metal"), let r = Renderer(shaders: shaders) else { print("no renderer"); return }
    ss_loop = seconds
    for (name, phase) in [("installer-feed", Model.Phase.feed), ("installer-build", .building(.convert, 0.72))] {
        let model = Model(phase: phase, destination: URL(fileURLWithPath: "/Applications"), found: [])
        let w = NSWindow(contentRect: CGRect(origin: .zero, size: Look.size), styleMask: [.borderless], backing: .buffered, defer: false) // never shown
        for i in -2 * frames..<frames { // two rounds first, so that what eases into place is in step
            autoreleasepool {
                let turn = Double(i) / Double(frames), a = 2 * Double.pi * turn
                let hover = name == "installer-feed" ? Float(pow(max(0, 0.5 - 0.5 * cos(a)), 1.4)) : 0 // the mouth opens for a folder, and closes again
                let input = SSInput(time: (20 + turn) * seconds, dt: seconds / Double(frames), mode: model.mode, modeTime: 5, progress: Float(model.overall),
                                    mouseX: Float(-0.1 + 0.55 * cos(a)), mouseY: Float(-0.05 + 0.3 * sin(a)), hover: hover, w: 640, h: 432, calm: false)
                guard let picture = r.still(input, zoom: 2)?.0, i >= 0 else { return }
                let host = NSHostingView(rootView: Root(model: model) { Image(decorative: picture, scale: 4.0 / 3).interpolation(.none) })
                host.frame = CGRect(origin: .zero, size: Look.size)
                w.contentView = host
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1280, pixelsHigh: 864, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
                rep.size = Look.size
                host.cacheDisplay(in: host.bounds, to: rep)
                let to = folder.appendingPathComponent(String(format: "%@/%03d", name, i))
                try? FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
                try? rep.representation(using: .png, properties: [:])?.write(to: to.appendingPathComponent(name + ".png"))
            }
        }
    }
}
