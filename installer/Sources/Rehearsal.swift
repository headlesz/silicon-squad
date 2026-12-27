// The installer tests itself: --rehearse <folder with the game> <folder to install into>
//
// Everything a player does, without the player and without being seen: the folder is dropped on the window
// through the same calls macOS makes, and Install is pressed with the Return key. The window is there and
// draws, but it is transparent, behind the desktop, and takes no clicks.

import AppKit

private final class FakeDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    weak var draggingDestinationWindow: NSWindow?
    let draggingLocation = NSPoint(x: 250, y: 300)
    init(_ url: URL, _ w: NSWindow) { super.init(); draggingDestinationWindow = w; draggingPasteboard.clearContents(); draggingPasteboard.writeObjects([url as NSURL]) }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}

@MainActor
func rehearse(_ model: Model, _ window: NSWindow, game: URL) {
    window.alphaValue = 0.004; window.ignoresMouseEvents = true; window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 1)
    window.orderFront(nil)
    func views(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(views) }
    let t0 = Date(), drag = FakeDrag(game, window)
    var told = "", mouth: NSView?, dropped = false, pressed = false, measured = false
    func say(_ s: String) { print(String(format: "%6.1f s  %@  (%d pictures drawn)", Date().timeIntervalSince(t0), s, PictureView.drawn)); fflush(stdout) }
    Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
        MainActor.assumeIsolated {
            let t = Date().timeIntervalSince(t0)
            if !measured, t > 1, let p = views(window.contentView!).first(where: { $0 is PictureView }) {
                measured = true
                let r = p.convert(p.bounds, to: nil), fills = r == CGRect(origin: .zero, size: window.frame.size) && r.size == Look.size
                say("picture fills the window: \(fills)")
                if !fills { print("       picture \(r), window \(window.frame.size)"); exit(5) }
            }
            var now = "\(model.phase)".components(separatedBy: "(")[0], stop: Int32?
            switch model.phase {
            case .feed:
                if t > 2, mouth == nil {
                    mouth = views(window.contentView!).first { !$0.registeredDraggedTypes.isEmpty }
                    guard let m = mouth else { say("nothing accepts a drop"); exit(4) }
                    say("dragging over the window: \(m.draggingEntered(drag) == .copy ? "accepted" : "refused")")
                } else if t > 2.5, t < 2.9 { _ = mouth?.draggingUpdated(drag) }
                else if t > 3, !dropped, let m = mouth {
                    dropped = true
                    say("mouth open: \(model.dragging)")
                    say("drop: \(m.prepareForDragOperation(drag) && m.performDragOperation(drag) ? "taken" : "refused")")
                } else if t > 8 { say("the drop had no effect"); exit(4) }
            case .ready:
                if !pressed, Date().timeIntervalSince(model.since) > 1 {
                    pressed = true
                    let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
                    say("Return key: \(window.performKeyEquivalent(with: key) ? "taken" : "ignored")")
                } else if Date().timeIntervalSince(model.since) > 6 { say("Install did not start"); exit(4) }
            case .building(let s, _): now += " \(s)"
            case .done(let f):
                now += ", save there: \(f.saveExisted), unchanged: \(f.saveUnchanged)"
                if Date().timeIntervalSince(model.since) > 2 { stop = 0 }
            case .failed(let p, _): now += ": \(p.title)"; if Date().timeIntervalSince(model.since) > 1 { stop = 1 }
            default: break
            }
            if now != told { told = now; say(now) }
            if let stop { exit(stop) }
        }
    }
}
