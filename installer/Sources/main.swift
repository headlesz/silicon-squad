// The installer normally opens its window. For tests it can also do its work without one:
//   "Silicon Squad Installer" --build <folder with the game> <folder to install into>

import AppKit

let arguments = CommandLine.arguments
if arguments.count >= 4, arguments[1] == "--build" {
    do {
        let payload = try Payload()
        let t0 = Date()
        let game = try GameFinder.check(URL(fileURLWithPath: arguments[2]), payload: payload) { _ in }
        print(String(format: "checked in %.1f s, known version: %@", Date().timeIntervalSince(t0), "\(game.known)"))
        var marks: [Stage: Date] = [:]
        let lock = NSLock()
        let b = Builder(payload: payload, game: game, destination: URL(fileURLWithPath: arguments[3])) { s, p in
            lock.withLock { if marks[s] == nil { marks[s] = Date(); print(String(format: "%6.1f s  %@", Date().timeIntervalSince(t0), "\(s)")) } }
        }
        if arguments.count >= 6, arguments[4] == "--cancel-after" {
            DispatchQueue.global().asyncAfter(deadline: .now() + Double(arguments[5])!) { b.cancel() }
        }
        let r = try b.run()
        print(String(format: "%6.1f s  installed %@ (save there: %@, unchanged: %@, old copy in Trash: %@)", Date().timeIntervalSince(t0), r.app.path, "\(r.saveExisted)", "\(r.saveUnchanged)", "\(r.trashed)"))
        exit(0)
    } catch let p as Problem {
        print("PROBLEM: \(p.title) | \(p.detail)\n\(p.log.suffix(1500))")
        exit(2)
    } catch {
        print("STOPPED: \(error)")
        exit(3)
    }
}

// Pictures of every page, drawn without a window: "Silicon Squad Installer" --pictures <folder>
if arguments.count >= 3, arguments[1] == "--pictures" {
    MainActor.assumeIsolated { drawPages(into: URL(fileURLWithPath: arguments[2]), only: arguments.count > 3 ? arguments[3] : nil) }
    exit(0)
}

if arguments.count >= 5, arguments[1] == "--loops" {
    MainActor.assumeIsolated { filmLoops(into: URL(fileURLWithPath: arguments[2]), frames: Int(arguments[3])!, seconds: Double(arguments[4])!) }
    exit(0)
}

// The real thing from start to finish, in a window that can't be seen: see Rehearsal.swift
let rehearsal = arguments.count >= 4 && arguments[1] == "--rehearse"

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate(rehearsal: rehearsal ? (URL(fileURLWithPath: arguments[2]), URL(fileURLWithPath: arguments[3])) : nil) }
app.delegate = delegate
app.setActivationPolicy(rehearsal ? .accessory : .regular)
app.run()
