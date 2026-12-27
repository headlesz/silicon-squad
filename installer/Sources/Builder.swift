// Turns the player's Windows copy of the game into the Mac app. No interface in here.
//
// The player's folder is only ever read. Everything is made in a temporary folder on the disk the
// app goes to, checked, signed, and moved into place in one step at the very end.

import AppKit
import CryptoKit
import Foundation

struct Problem: LocalizedError {
    var title: String
    var detail: String
    var log = ""
    var errorDescription: String? { title + ". " + detail }
}

// MARK: - What the installer carries

struct Manifest: Decodable {
    struct Pack: Decodable { var sha256: String; var size: UInt64 }
    struct Patch: Decodable { var path, before, after, delta: String }
    var gamePack: Pack
    var finishedPack: Pack
    var convertedCount: Int
    var unconvertible: Int // broken in the original already
    var addOns: [String]
    var patches: [Patch]
}

struct Payload {
    let folder: URL // Resources/Payload
    let engine: URL // Helpers/squad-engine
    let libraries: [URL]
    let manifest: Manifest

    init(bundle: Bundle = .main) throws {
        let contents = bundle.bundleURL.appendingPathComponent("Contents")
        folder = contents.appendingPathComponent("Resources/Payload")
        engine = contents.appendingPathComponent("Helpers/squad-engine")
        libraries = ["libgodotsteam.dylib", "libsteam_api.dylib"].map { contents.appendingPathComponent("Frameworks/\($0)") }
        manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: folder.appendingPathComponent("manifest.json")))
        for f in [engine] + libraries where !FileManager.default.fileExists(atPath: f.path) {
            throw Problem(title: "The installer is damaged", detail: "\(f.lastPathComponent) is missing from it. Download it again.")
        }
    }
}

// MARK: - Godot packs

struct Pack {
    struct Entry { var path: String; var offset: Int; var size: Int; var md5: Data }
    let data: Data // mapped, not read into memory
    let entries: [Entry]

    init(_ url: URL) throws {
        data = try Data(contentsOf: url, options: .alwaysMapped)
        var at = 0
        let d = data
        func u32() throws -> Int {
            guard at + 4 <= d.count else { throw Self.damaged }
            defer { at += 4 }
            return Int(d[at]) | Int(d[at + 1]) << 8 | Int(d[at + 2]) << 16 | Int(d[at + 3]) << 24
        }
        func u64() throws -> Int { let lo = try u32(), hi = try u32(); return lo | hi << 32 }
        guard try u32() == 0x4350_4447, try u32() == 1 else {
            throw Problem(title: "That isn't the game's pack", detail: "crueltysquad.pck is not a file this installer knows how to read.")
        }
        at += 12 + 64
        let count = try u32()
        var list: [Entry] = []
        list.reserveCapacity(min(count, 100_000))
        for _ in 0..<count {
            let n = try u32()
            guard at + n <= d.count else { throw Self.damaged }
            let path = String(decoding: d[at..<at + n].prefix { $0 != 0 }, as: UTF8.self)
            at += n
            let offset = try u64(), size = try u64()
            guard at + 16 <= d.count else { throw Self.damaged }
            let md5 = Data(d[at..<at + 16])
            at += 16
            guard offset >= 0, size >= 0, offset + size <= d.count, path.hasPrefix("res://"), !path.contains("/../") else {
                throw Self.damaged
            }
            list.append(Entry(path: path, offset: offset, size: size, md5: md5))
        }
        entries = list
    }

    static let damaged = Problem(title: "That copy is damaged", detail: "Some of the game's files are not what they should be. In Steam, use Verify integrity of game files, then try again.")

    func bytes(_ e: Entry) -> Data { data[e.offset..<e.offset + e.size] }

    /// Every file against the checksum the pack has for it.
    func isIntact() -> Bool {
        let lock = NSLock()
        nonisolated(unsafe) var good = true
        DispatchQueue.concurrentPerform(iterations: entries.count) { i in
            let e = entries[i]
            if e.md5 != Data(count: 16), Data(Insecure.MD5.hash(data: bytes(e))) != e.md5 { lock.withLock { good = false } }
        }
        return good
    }
}

/// Files of a pack in the order the port's own packer writes them: a folder's files first, then its folders.
private func packOrder(_ a: [Substring.UTF8View], _ b: [Substring.UTF8View]) -> Bool {
    for i in 0..<min(a.count, b.count) {
        let lastA = i == a.count - 1, lastB = i == b.count - 1
        if a[i].elementsEqual(b[i]) { if lastA != lastB { return lastA } else { continue } }
        if lastA != lastB { return lastA }
        return a[i].lexicographicallyPrecedes(b[i])
    }
    return a.count < b.count
}

func hexString<D: Sequence>(_ d: D) -> String where D.Element == UInt8 { d.map { String(format: "%02x", $0) }.joined() }

// MARK: - The player's save

/// Looks at the save folder before and after, to be able to say that nothing in it changed.
struct SaveWatch {
    static var folder: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/Godot/app_userdata/Cruelty Squad")
    }
    let before: [String: String]?

    init() { before = Self.look() }
    var exists: Bool { before?.isEmpty == false }
    var unchanged: Bool { Self.look() == before }

    private static func look() -> [String: String]? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        var r: [String: String] = [:]
        for n in names where n != "logs" && !n.hasPrefix(".") {
            if let d = try? Data(contentsOf: folder.appendingPathComponent(n)) { r[n] = hexString(SHA256.hash(data: d)) }
        }
        return r
    }
}

// MARK: - Finding and checking the game

struct GameCopy: Equatable {
    var folder: URL
    var pack: URL
    var size: UInt64
    /// The very version the port was made and tested with. Other versions work only if every file the port changes is the same.
    var known: Bool
}

enum GameFinder {
    static let packName = "crueltysquad.pck"

    /// Where Steam puts the Windows version on a Mac that has it (plain Steam, or Steam inside CrossOver).
    static func likelyFolders() -> [URL] {
        let fm = FileManager.default
        let support = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        var r = [support.appendingPathComponent("Steam/steamapps/common/Cruelty Squad")]
        let bottles = support.appendingPathComponent("CrossOver/Bottles")
        for b in (try? fm.contentsOfDirectory(atPath: bottles.path)) ?? [] {
            r.append(bottles.appendingPathComponent("\(b)/drive_c/Program Files (x86)/Steam/steamapps/common/Cruelty Squad"))
        }
        return r.filter { fm.fileExists(atPath: $0.appendingPathComponent(packName).path) }
    }

    /// The pack in what the player pointed at: the folder itself, a folder around it, or a file in it.
    static func pack(in url: URL) throws -> URL {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { throw Problem(title: "It's gone", detail: "\(url.lastPathComponent) can't be found any more.") }
        var folder = url
        if !isDir.boolValue {
            if url.lastPathComponent.lowercased() == packName { return url }
            folder = url.deletingLastPathComponent()
        }
        if folder.pathExtension.lowercased() == "app" { throw macAppProblem }
        var level = [folder]
        var sawMacApp = false
        for _ in 0..<4 {
            var next: [URL] = []
            for f in level {
                let items: [URL]
                do { items = try fm.contentsOfDirectory(at: f, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) } catch {
                    if f == folder { throw Problem(title: "macOS won't let me in", detail: "The installer may not read that folder. Allow it in System Settings, Privacy & Security, Files & Folders, or move the folder somewhere else.") }
                    continue
                }
                if let p = items.first(where: { $0.lastPathComponent.lowercased() == packName }) { return p }
                for i in items where (try? i.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    if i.pathExtension.lowercased() == "app" { sawMacApp = sawMacApp || i.lastPathComponent == "Cruelty Squad.app" } else { next.append(i) }
                }
            }
            level = Array(next.prefix(400))
        }
        if sawMacApp { throw macAppProblem }
        throw Problem(title: "No game in there", detail: "“\(url.lastPathComponent)” has no crueltysquad.pck in it. That file sits next to crueltysquad.exe in the Windows version.")
    }

    static let macAppProblem = Problem(title: "That's a finished Mac app", detail: "The installer needs the Windows version: the folder with crueltysquad.exe and crueltysquad.pck in it.")

    static func check(_ url: URL, payload: Payload, progress: @escaping (Double) -> Void) throws -> GameCopy {
        let p = try pack(in: url)
        let size = (try FileManager.default.attributesOfItem(atPath: p.path)[.size] as? NSNumber)?.uint64Value ?? 0
        let pack = try Pack(p)
        var h = SHA256()
        let step = 1 << 24
        var at = 0
        while at < pack.data.count {
            try Task.checkCancellation()
            let end = min(at + step, pack.data.count)
            pack.data[at..<end].withUnsafeBytes { h.update(bufferPointer: $0) }
            at = end
            progress(Double(at) / Double(pack.data.count))
        }
        let known = hexString(h.finalize()) == payload.manifest.gamePack.sha256
        if !known {
            guard pack.isIntact() else { throw Pack.damaged }
            let byPath = Dictionary(pack.entries.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
            for q in payload.manifest.patches {
                guard let e = byPath[q.path], hexString(SHA256.hash(data: pack.bytes(e))) == q.before else {
                    throw Problem(title: "Wrong version of the game", detail: "This copy is a different version from the one the port was made for, or somebody modified it. In Steam, use Verify integrity of game files, then try again.")
                }
            }
        }
        return GameCopy(folder: p.deletingLastPathComponent(), pack: p, size: size, known: known)
    }
}

// MARK: - Building

enum Stage: Int, CaseIterable {
    case prepare, convert, patch, pack, sign, install
    /// Share of the whole, from measured runs.
    var weight: Double { [0.01, 0.85, 0.01, 0.05, 0.07, 0.01][rawValue] }
}

struct Finished { var app: URL; var seconds: Double; var saveExisted: Bool; var saveUnchanged: Bool; var trashed: Bool }

final class Builder: @unchecked Sendable {
    static let appName = "Cruelty Squad.app"
    static let gameID = "local.crueltysquad.macnative"

    private let payload: Payload
    private let game: GameCopy
    private let destination: URL
    private let report: (Stage, Double) -> Void
    private let lock = NSLock()
    private var child: Process?
    private var cancelled = false
    private let fm = FileManager.default

    init(payload: Payload, game: GameCopy, destination: URL, report: @escaping (Stage, Double) -> Void) {
        self.payload = payload; self.game = game; self.destination = destination; self.report = report
    }

    func cancel() { lock.withLock { cancelled = true; child?.terminate() } }
    private func checkpoint() throws { if lock.withLock({ cancelled }) { throw CancellationError() } }

    static func isGameRunning() -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: gameID).isEmpty }

    func run() throws -> Finished {
        let start = Date()
        let save = SaveWatch()
        report(.prepare, 0)
        try prepareDestination()
        let work = try temporaryFolder()
        defer { try? fm.removeItem(at: work) }

        let pack = try Pack(game.pack)
        report(.prepare, 1)
        let converted = try convert(pack, work)
        let changed = try patch(pack)
        let app = work.appendingPathComponent(Self.appName)
        try writeApp(app, pack, converted, changed)
        try sign(app)
        let trashed = try install(app)
        return Finished(app: destination.appendingPathComponent(Self.appName), seconds: Date().timeIntervalSince(start),
                        saveExisted: save.exists, saveUnchanged: save.unchanged, trashed: trashed)
    }

    private func prepareDestination() throws {
        do { try fm.createDirectory(at: destination, withIntermediateDirectories: true) } catch {
            throw Problem(title: "Can't install there", detail: "The folder \(destination.path) can't be created. Pick another one.")
        }
        guard fm.isWritableFile(atPath: destination.path) else {
            throw Problem(title: "Can't install there", detail: "This account may not write to \(destination.path). Pick another folder, for example Applications in your home folder.")
        }
        if Self.isGameRunning() { throw Problem(title: "The game is running", detail: "Quit Cruelty Squad, then try again.") }
        if let p = diskProblem(need: Int64(payload.manifest.finishedPack.size) + 400_000_000) { throw p }
    }

    private func diskProblem(need: Int64) -> Problem? {
        // What macOS could free up counts too, but it only says so for some disks.
        let v = try? URL(fileURLWithPath: destination.path).resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        let free = max(v?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(v?.volumeAvailableCapacity ?? Int.max))
        guard free < need else { return nil }
        let f = ByteCountFormatter.string(fromByteCount: free, countStyle: .file), n = ByteCountFormatter.string(fromByteCount: need, countStyle: .file)
        return Problem(title: "The disk is full", detail: "Building needs \(n) and only \(f) is free there. Make some room, or pick another place, then try again.")
    }

    private func temporaryFolder() throws -> URL {
        // On the disk the app goes to, so that the last step is a rename.
        if let u = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true) { return u }
        let u = fm.temporaryDirectory.appendingPathComponent("SiliconSquad-" + UUID().uuidString)
        try fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    // The game's own engine loads each text scene and saves it as binary. Loading scenes starts parts of
    // the game, and those write save files, so the engine gets a home folder of its own to do that in, and
    // a sandbox in which it can't write anywhere else.
    private func convert(_ pack: Pack, _ work: URL) throws -> [(String, URL)] {
        report(.convert, 0)
        let out = work.appendingPathComponent("converted"), home = work.appendingPathComponent("home")
        try fm.createDirectory(at: out, withIntermediateDirectories: true)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        let texts = pack.entries.map(\.path).filter { ($0.hasSuffix(".tscn") || $0.hasSuffix(".tres")) && !$0.hasPrefix("res://.import/") }
            .sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
        let list = work.appendingPathComponent("list.txt")
        try texts.joined(separator: "\n").write(to: list, atomically: false, encoding: .utf8)

        func quoted(_ p: String) -> String { p.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        let real = quoted(work.resolvingSymlinksInPath().path)
        let profile = """
        (version 1)(allow default)(deny network*)(deny file-write*)
        (allow file-write* (subpath "\(real)") (subpath "/private/var/folders") (subpath "/dev"))
        (deny file-write* (subpath "\(quoted(SaveWatch.folder.path))"))
        """
        let p = Process()
        let args = ["--main-pack", game.pack.path, "-s", payload.folder.appendingPathComponent("convert.gd").path, "--no-window", "--audio-driver", "Dummy"]
        let sandbox = "/usr/bin/sandbox-exec"
        if fm.isExecutableFile(atPath: sandbox) {
            p.executableURL = URL(fileURLWithPath: sandbox)
            p.arguments = ["-p", profile, payload.engine.path] + args
        } else {
            p.executableURL = payload.engine
            p.arguments = args
        }
        p.currentDirectoryURL = work
        p.environment = [
            "HOME": home.path, "XDG_DATA_HOME": home.path + "/data", "XDG_CONFIG_HOME": home.path + "/config", "XDG_CACHE_HOME": home.path + "/cache",
            "TMPDIR": NSTemporaryDirectory(), "PATH": "/usr/bin:/bin", "SS_LIST": list.path, "SS_OUT": out.path,
        ]
        let pipe = Pipe()
        p.standardError = pipe
        p.standardOutput = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice

        var count = 0, failed = 0, finished = false, log = Data(), last = Date()
        let guardLock = NSLock()
        try checkpoint()
        do { try p.run() } catch { throw Problem(title: "The engine won't start", detail: "macOS refused to run the converter inside the installer. Move the installer to another folder and open it again.", log: "\(error)") }
        lock.withLock { child = p }
        // Something is wrong if the converter says nothing for a long time.
        let watchdog = DispatchSource.makeTimerSource(queue: .global())
        watchdog.schedule(deadline: .now() + 5, repeating: 5)
        watchdog.setEventHandler { if guardLock.withLock({ Date().timeIntervalSince(last) > 90 }) { p.terminate() } }
        watchdog.resume()
        defer { watchdog.cancel() }
        var rest = ""
        while true {
            let d = pipe.fileHandleForReading.availableData
            if d.isEmpty { break }
            guardLock.withLock { last = Date() }
            if log.count < 200_000 { log.append(d) }
            rest += String(decoding: d, as: UTF8.self)
            var lines = rest.components(separatedBy: "\n")
            rest = lines.removeLast()
            for l in lines {
                if l.contains("SS done") { finished = true } else if l.contains("SS ") { count += 1; if l.contains("SS fail") { failed += 1 } }
            }
            report(.convert, min(1, Double(count) / Double(max(1, texts.count))))
        }
        p.waitUntilExit()
        lock.withLock { child = nil }
        try checkpoint()

        var r: [(String, URL)] = []
        for t in texts {
            let name = String(t.dropFirst(6)) + ".converted." + (t.hasSuffix(".tscn") ? "scn" : "res")
            let u = out.appendingPathComponent(name)
            if fm.fileExists(atPath: u.path) { r.append(("res://" + name, u)); r.append((t + ".remap", u)) }
        }
        if finished, failed > payload.manifest.unconvertible {
            throw Problem(title: "Not everything converted", detail: "The engine could not load \(failed) of the game's scenes, so this copy is damaged or modified. Nothing was installed. In Steam, use Verify integrity of game files, then try again.", log: String(decoding: log, as: UTF8.self))
        }
        guard finished, !game.known || r.count / 2 == payload.manifest.convertedCount else {
            if let p = diskProblem(need: 60_000_000) { throw p }
            throw Problem(title: "The conversion stopped halfway", detail: "\(r.count / 2) of \(payload.manifest.convertedCount) files were converted. Nothing was installed. Trying again usually helps.", log: String(decoding: log, as: UTF8.self))
        }
        report(.convert, 1)
        return r
    }

    private func patch(_ pack: Pack) throws -> [String: Data] {
        report(.patch, 0)
        let byPath = Dictionary(pack.entries.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        var r: [String: Data] = [:]
        for (i, q) in payload.manifest.patches.enumerated() {
            try checkpoint()
            guard let e = byPath[q.path] else { throw Problem(title: "Wrong version of the game", detail: "A file the port changes is missing from this copy.") }
            let old = Data(pack.bytes(e)), delta = try Data(contentsOf: payload.folder.appendingPathComponent("patches/\(q.delta)"))
            guard let new = Self.apply(delta, to: old), hexString(SHA256.hash(data: new)) == q.after else {
                throw Problem(title: "A patch didn't take", detail: "The game's files are not what the port expects. Nothing was installed.")
            }
            r[q.path] = new
            report(.patch, Double(i + 1) / Double(payload.manifest.patches.count))
        }
        return r
    }

    static func apply(_ delta: Data, to old: Data) -> Data? {
        var out = Data(), i = 0
        let d = [UInt8](delta), o = [UInt8](old)
        func u32(_ at: Int) -> Int { Int(d[at]) | Int(d[at + 1]) << 8 | Int(d[at + 2]) << 16 | Int(d[at + 3]) << 24 }
        while i < d.count {
            if d[i] == 0 {
                guard i + 9 <= d.count else { return nil }
                let a = u32(i + 1), n = u32(i + 5)
                guard a + n <= o.count else { return nil }
                out.append(contentsOf: o[a..<a + n]); i += 9
            } else {
                guard i + 5 <= d.count else { return nil }
                let n = u32(i + 1)
                guard i + 5 + n <= d.count else { return nil }
                out.append(contentsOf: d[i + 5..<i + 5 + n]); i += 5 + n
            }
        }
        return out
    }

    private func writeApp(_ app: URL, _ pack: Pack, _ converted: [(String, URL)], _ changed: [String: Data]) throws {
        report(.pack, 0)
        let contents = app.appendingPathComponent("Contents")
        for d in ["MacOS", "Resources", "Frameworks"] { try fm.createDirectory(at: contents.appendingPathComponent(d), withIntermediateDirectories: true) }
        let binary = contents.appendingPathComponent("MacOS/Cruelty Squad")
        try fm.copyItem(at: payload.engine, to: binary)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        for l in payload.libraries { try fm.copyItem(at: l, to: contents.appendingPathComponent("Frameworks/\(l.lastPathComponent)")) }
        try fm.copyItem(at: payload.folder.appendingPathComponent("Game-Info.plist"), to: contents.appendingPathComponent("Info.plist"))
        try Data("APPL????".utf8).write(to: contents.appendingPathComponent("PkgInfo"))
        if let ico = pack.entries.first(where: { $0.path == "res://windowsicon.ico" }), let icns = GameIcon.icns(fromICO: Data(pack.bytes(ico))) {
            try icns.write(to: contents.appendingPathComponent("Resources/icon.icns"))
        }

        // Every file of the finished pack and where it comes from.
        enum Source { case original(Pack.Entry), data(Data) }
        var files: [(path: String, source: Source)] = pack.entries.map { e in (e.path, changed[e.path].map { .data($0) } ?? .original(e)) }
        let existing = Set(pack.entries.map(\.path))
        for (path, url) in converted {
            if path.hasSuffix(".remap") {
                let text = String(path.dropLast(6)), target = text + ".converted." + (text.hasSuffix(".tscn") ? "scn" : "res")
                files.append((path, .data(Data("[remap]\n\npath=\"\(target)\"\n".utf8))))
            } else { files.append((path, .data(try Data(contentsOf: url, options: .alwaysMapped)))) }
        }
        for a in payload.manifest.addOns { files.append((a, .data(try Data(contentsOf: payload.folder.appendingPathComponent(String(a.dropFirst(6))))))) }
        guard files.count == existing.count + converted.count + payload.manifest.addOns.count else { throw Problem(title: "The pack is inconsistent", detail: "Nothing was installed.") }
        let keyed = files.map { ($0, $0.path.dropFirst(6).split(separator: "/").map(\.utf8)) }.sorted { packOrder($0.1, $1.1) }.map(\.0)
        func bytes(_ s: Source) -> Data { switch s { case .original(let e): return pack.bytes(e); case .data(let d): return d } }

        var sums = [Data](repeating: Data(), count: keyed.count)
        sums.withUnsafeMutableBufferPointer { b in
            nonisolated(unsafe) let b = b
            DispatchQueue.concurrentPerform(iterations: keyed.count) { i in b[i] = Data(Insecure.MD5.hash(data: bytes(keyed[i].source))) }
        }
        try checkpoint()
        report(.pack, 0.15)

        func le32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }
        func le64(_ v: Int) -> Data { withUnsafeBytes(of: UInt64(v).littleEndian) { Data($0) } }
        func aligned(_ v: Int) -> Int { (v + 15) & ~15 }
        let names = keyed.map { f -> Data in var d = Data(f.path.utf8); while d.count % 4 != 0 { d.append(0) }; return d }
        let headerSize = 4 + 16 + 64 + 4 + names.reduce(0) { $0 + 4 + $1.count + 32 }
        var at = aligned(headerSize)
        var header = Data("GDPC".utf8) + le32(1) + le32(3) + le32(5) + le32(2) + Data(count: 64) + le32(keyed.count)
        for i in keyed.indices {
            let n = bytes(keyed[i].source).count
            header += le32(names[i].count) + names[i] + le64(at) + le64(n) + sums[i]
            at = aligned(at + n)
        }
        header += Data(count: aligned(headerSize) - headerSize)
        let total = at

        let url = contents.appendingPathComponent("Resources/Cruelty Squad.pck")
        guard fm.createFile(atPath: url.path, contents: nil) else { throw Problem(title: "Can't write to the disk", detail: "Nothing was installed.") }
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        var sha = SHA256(), buffer = header, written = 0
        buffer.reserveCapacity(1 << 24)
        func flush() throws { try h.write(contentsOf: buffer); sha.update(data: buffer); written += buffer.count; buffer.removeAll(keepingCapacity: true); report(.pack, 0.15 + 0.85 * Double(written) / Double(total)) }
        for f in keyed {
            let b = bytes(f.source)
            buffer.append(b)
            buffer.append(Data(count: aligned(b.count) - b.count))
            if buffer.count > 1 << 23 { try checkpoint(); try flush() }
        }
        try flush()
        if game.known, hexString(sha.finalize()) != payload.manifest.finishedPack.sha256 {
            throw Problem(title: "The result isn't right", detail: "The finished pack differs from the tested one, so it was thrown away. Nothing was installed. Trying again usually helps.")
        }
    }

    private func tool(_ path: String, _ args: [String]) throws -> (Int32, String) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.standardOutput = pipe; p.standardError = pipe
        try p.run()
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: d, as: UTF8.self))
    }

    // The game is signed on this Mac, for this Mac ("sign to run locally").
    private func sign(_ app: URL) throws {
        report(.sign, 0)
        let steps = [["--force", "-s", "-", app.appendingPathComponent("Contents/Frameworks/libgodotsteam.dylib").path], ["--force", "-s", "-", app.path], ["--verify", "--deep", "--strict", app.path]]
        for (i, a) in steps.enumerated() {
            try checkpoint()
            let (rc, out) = try tool("/usr/bin/codesign", a)
            guard rc == 0 else { throw Problem(title: "Signing failed", detail: "macOS could not sign the finished game. Nothing was installed.", log: out) }
            report(.sign, Double(i + 1) / Double(steps.count))
        }
    }

    private func install(_ app: URL) throws -> Bool {
        report(.install, 0)
        try checkpoint()
        if Self.isGameRunning() { throw Problem(title: "The game is running", detail: "Quit Cruelty Squad, then try again.") }
        let target = destination.appendingPathComponent(Self.appName)
        var inTrash: NSURL?
        if fm.fileExists(atPath: target.path) {
            do { try fm.trashItem(at: target, resultingItemURL: &inTrash) } catch {
                throw Problem(title: "The old copy is in the way", detail: "macOS did not let the installer move the existing Cruelty Squad to the Trash. Allow it in System Settings, Privacy & Security, App Management, or move the old app away yourself.", log: "\(error)")
            }
        }
        do { try fm.moveItem(at: app, to: target) } catch {
            if let t = inTrash as URL? { try? fm.moveItem(at: t, to: target) } // put the old one back
            throw Problem(title: "Can't install there", detail: "The finished game could not be moved to \(destination.path).", log: "\(error)")
        }
        report(.install, 1)
        return inTrash != nil
    }
}

// MARK: - The game's icon, from the player's copy

enum GameIcon {
    static func image(fromICO d: Data) -> CGImage? {
        let b = [UInt8](d)
        guard b.count > 6 else { return nil }
        let n = Int(b[4]) | Int(b[5]) << 8
        for i in 0..<n where 6 + 16 * i + 16 <= b.count { // the one picture stored as PNG is the large one
            let e = 6 + 16 * i
            let size = (0..<4).reduce(0) { $0 | Int(b[e + 8 + $1]) << (8 * $1) }, at = (0..<4).reduce(0) { $0 | Int(b[e + 12 + $1]) << (8 * $1) }
            guard at + size <= b.count, size > 8, b[at] == 0x89 else { continue }
            if let s = CGImageSourceCreateWithData(Data(b[at..<at + size]) as CFData, nil) { return CGImageSourceCreateImageAtIndex(s, 0, nil) }
        }
        return nil
    }

    static func draw(_ im: CGImage, _ px: Int) -> Data? {
        guard let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let s = CGFloat(px), r = CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 100 / 1024, dy: s * 100 / 1024)
        c.addPath(CGPath(roundedRect: r, cornerWidth: r.width * 0.225, cornerHeight: r.width * 0.225, transform: nil))
        c.clip()
        c.interpolationQuality = px >= 256 ? .none : .high
        c.draw(im, in: r)
        guard let out = c.makeImage() else { return nil }
        let d = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(d, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dst, out, nil)
        return CGImageDestinationFinalize(dst) ? d as Data : nil
    }

    static func icns(fromICO d: Data) -> Data? {
        guard let im = image(fromICO: d) else { return nil }
        var body = Data()
        func be(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).bigEndian) { Data($0) } }
        for (type, px) in [("icp4", 16), ("icp5", 32), ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024), ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512)] {
            guard let png = draw(im, px) else { return nil }
            body += Data(type.utf8) + be(png.count + 8) + png
        }
        return Data("icns".utf8) + be(body.count + 8) + body
    }
}
