// What the installer is doing right now, and what the buttons do.

import AppKit
import SwiftUI

@MainActor
final class Model: ObservableObject {
    enum Phase {
        case feed // waiting for the game's folder
        case tasting(Double) // checking it
        case ready(GameCopy)
        case building(Stage, Double)
        case done(Finished)
        case failed(Problem, GameCopy?)
    }

    @Published private(set) var phase: Phase = .feed { didSet { if mode != shown { shown = mode; since = Date() } } }
    @Published var destination: URL
    @Published private(set) var found: [URL] = []
    @Published var dragging = false
    private(set) var since = Date()
    private var shown = SS_FEED
    private var builder: Builder?
    private var work: Task<Void, Never>?
    let payload: Result<Payload, Error>

    init(phase: Phase = .feed, destination: URL? = nil, found: [URL]? = nil) {
        payload = Result { try Payload() }
        let apps = URL(fileURLWithPath: "/Applications")
        self.destination = destination ?? (FileManager.default.isWritableFile(atPath: apps.path) ? apps : URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications"))
        self.found = found ?? GameFinder.likelyFolders()
        self.phase = phase
        shown = mode
        if case .failure(let e) = payload { self.phase = .failed(e as? Problem ?? Problem(title: "The installer is damaged", detail: "Download it again.", log: "\(e)"), nil) }
    }

    var busy: Bool { if case .building = phase { return true } else { return false } }
    var acceptsFolder: Bool { switch phase { case .feed, .ready, .failed: return (try? payload.get()) != nil; default: return false } }
    var target: URL { destination.appendingPathComponent(Builder.appName) }
    var targetExists: Bool { FileManager.default.fileExists(atPath: target.path) }
    var saveExists: Bool { FileManager.default.fileExists(atPath: SaveWatch.folder.appendingPathComponent("savegame.save").path) }

    /// How far along the whole job is.
    var overall: Double {
        guard case .building(let s, let p) = phase else { return 0 }
        return Stage.allCases.prefix(s.rawValue).reduce(0) { $0 + $1.weight } + s.weight * p
    }

    var mode: SSMode {
        switch phase {
        case .feed: return SS_FEED
        case .tasting: return SS_TASTE
        case .ready: return SS_READY
        case .building: return SS_BUILD
        case .done: return SS_DONE
        case .failed: return SS_FAIL
        }
    }

    // MARK: Steps

    func pickFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = true; p.allowsMultipleSelection = false
        p.message = "Pick your Cruelty Squad folder, the one with crueltysquad.pck in it"
        p.prompt = "Feed It"
        if p.runModal() == .OK, let u = p.url { taste(u) }
    }

    func pickDestination() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.directoryURL = destination
        p.message = "Pick the folder the game goes into"
        p.prompt = "Install Here"
        if p.runModal() == .OK, let u = p.url { destination = u }
    }

    func taste(_ url: URL) {
        guard acceptsFolder, let payload = try? payload.get() else { return }
        phase = .tasting(0)
        let begun = Date()
        work = Task.detached { [weak self] in
            let result = Result { try GameFinder.check(url, payload: payload) { p in Task { @MainActor in if let self, case .tasting = self.phase { self.phase = .tasting(p) } } } }
            // It's over in a blink on a fast disk. Leave time for a bite.
            try? await Task.sleep(for: .seconds(max(0, 1.4 - Date().timeIntervalSince(begun))))
            await MainActor.run { [weak self] in
                guard let self, case .tasting = self.phase else { return }
                switch result {
                case .success(let g): self.phase = .ready(g)
                case .failure(let e): self.phase = .failed(e as? Problem ?? Problem(title: "I can't read that", detail: e.localizedDescription), nil)
                }
            }
        }
    }

    func install(_ game: GameCopy) {
        guard let payload = try? payload.get() else { return }
        phase = .building(.prepare, 0)
        let gate = Throttle()
        let b = Builder(payload: payload, game: game, destination: destination) { s, p in
            guard gate.pass(s, p) else { return }
            Task { @MainActor [weak self] in
                guard let self, case .building(let now, let was) = self.phase, (s.rawValue, p) >= (now.rawValue, was) else { return }
                self.phase = .building(s, p)
            }
        }
        builder = b
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Building Cruelty Squad")
        work = Task.detached { [weak self] in
            let result = Result { try b.run() }
            ProcessInfo.processInfo.endActivity(awake)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.builder = nil
                switch result {
                case .success(let f):
                    self.phase = .done(f)
                    NSApp.requestUserAttention(.informationalRequest)
                case .failure(is CancellationError): self.phase = .ready(game)
                case .failure(let e): self.phase = .failed(e as? Problem ?? Problem(title: "Something went wrong", detail: e.localizedDescription + " Nothing was installed.", log: "\(e)"), game)
                }
            }
        }
    }

    func cancel() { builder?.cancel() }
    /// For quitting: waits until the half-made files are gone.
    func cancelAndWait() async { builder?.cancel(); await work?.value }
    func startOver() { phase = .feed; found = GameFinder.likelyFolders() }
    func retry(_ game: GameCopy) { phase = .ready(game) }
    func play(_ f: Finished) {
        NSWorkspace.shared.openApplication(at: f.app, configuration: .init()) { app, _ in
            if app != nil { DispatchQueue.main.async { NSApp.terminate(nil) } }
        }
    }
    func reveal(_ f: Finished) { NSWorkspace.shared.activateFileViewerSelecting([f.app]) }
}

/// Lets a progress report through 30 times a second at most, and always the first and last of a stage.
private final class Throttle: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date.distantPast, stage: Stage?
    func pass(_ s: Stage, _ p: Double) -> Bool {
        lock.withLock {
            guard s != stage || p >= 1 || Date().timeIntervalSince(last) > 1.0 / 30 else { return false }
            stage = s; last = Date(); return true
        }
    }
}
