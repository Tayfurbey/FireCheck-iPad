import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum BackupError: LocalizedError {
    case notBackup, badZip, tooBig, unsafePath, noFolder
    var errorDescription: String? {
        switch self {
        case .notBackup: return "Burada Fire Check yedeği bulunamadı."
        case .badZip: return "Zip dosyası bozuk ya da desteklenmeyen biçimde."
        case .tooBig: return "Zip 4 GB'tan büyük. Dosyalar uygulamasında açıp içindeki klasörü seç."
        case .unsafePath: return "Zip içinde geçersiz bir dosya yolu var; geri yüklenmedi."
        case .noFolder: return "Yedek klasörüne ulaşılamıyor. Ayarlar'dan yeniden seç."
        }
    }
}

/// Yalnızca okuyan küçük zip açıcı; iOS'ta zip açmak için hazır bir araç yok. Boyutlar merkezi dizinden alınır.
struct ZipReader {
    struct Entry { let path: String; let method: Int; let packed: Int; let size: Int; let offset: Int }
    private let data: Data
    let entries: [Entry]

    init(_ url: URL) throws {
        let d = try Data(contentsOf: url, options: .alwaysMapped)
        func n16(_ i: Int) throws -> Int {
            guard i >= 0, i + 2 <= d.count else { throw BackupError.badZip }
            return Int(d[i]) | Int(d[i + 1]) << 8
        }
        func n32(_ i: Int) throws -> Int { try n16(i) | n16(i + 2) << 16 }
        var end = d.count - 22
        let stop = max(0, end - 65_536)
        while end >= stop, try n32(end) != 0x0605_4b50 { end -= 1 }
        guard end >= stop else { throw BackupError.badZip }
        let count = try n16(end + 10), dirAt = try n32(end + 16)
        if count == 0xFFFF || dirAt == 0xFFFF_FFFF { throw BackupError.tooBig }
        var list: [Entry] = [], p = dirAt
        for _ in 0..<count {
            guard try n32(p) == 0x0201_4b50 else { throw BackupError.badZip }
            let packed = try n32(p + 20), size = try n32(p + 24), name = try n16(p + 28), offset = try n32(p + 42)
            if packed == 0xFFFF_FFFF || size == 0xFFFF_FFFF || offset == 0xFFFF_FFFF { throw BackupError.tooBig }
            guard p + 46 + name <= d.count else { throw BackupError.badZip }
            let path = String(decoding: d[(p + 46)..<(p + 46 + name)], as: UTF8.self)
            if !path.hasSuffix("/") { list.append(Entry(path: path, method: try n16(p + 10), packed: packed, size: size, offset: offset)) }
            p += 46 + name + (try n16(p + 30)) + (try n16(p + 32))
        }
        data = d
        entries = list
    }

    func read(_ e: Entry) throws -> Data {
        guard e.offset + 30 <= data.count else { throw BackupError.badZip }
        let o = e.offset
        let start = o + 30 + (Int(data[o + 26]) | Int(data[o + 27]) << 8) + (Int(data[o + 28]) | Int(data[o + 29]) << 8)
        guard start + e.packed <= data.count else { throw BackupError.badZip }
        if e.size == 0 { return Data() }
        let raw = data.subdata(in: start..<(start + e.packed)), out: Data
        switch e.method {
        case 0: out = raw
        case 8: out = try (raw as NSData).decompressed(using: .zlib) as Data
        default: throw BackupError.badZip
        }
        guard out.count == e.size else { throw BackupError.badZip }
        return out
    }
}

/// Yedek klasörünün kendisi: `Fire Check Yedeği/<not>/…`. Yalnızca değişen dosyalar kopyalanır, yedekteki notlar hiç silinmez.
enum Backup {
    typealias Files = [String: () throws -> Data]
    static let folderName = "Fire Check Yedeği"

    struct Report {
        var added = 0, copies = 0, present = 0, bad = 0
        var folders: [Folder] = []
        var decks: [Deck] = []
        var text: String {
            var t = ["\(added) not geri yüklendi."]
            if copies > 0 { t.append("\(copies) notun yedeği daha yeniydi; “(yedekten)” adıyla ayrı eklendi.") }
            if present > 0 { t.append("\(present) not zaten vardı, dokunulmadı.") }
            if bad > 0 { t.append("\(bad) not okunamadı.") }
            return t.joined(separator: "\n")
        }
    }

    // MARK: Okuma

    static func files(at url: URL) throws -> Files {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { throw BackupError.notBackup }
        return try strip(isDir.boolValue ? folderFiles(url) : zipFiles(url))
    }

    private static func zipFiles(_ url: URL) throws -> Files {
        let z = try ZipReader(url)
        var out: Files = [:]
        for e in z.entries where !e.path.hasPrefix("__MACOSX") {
            let parts = e.path.split(separator: "/", omittingEmptySubsequences: false)
            guard !parts.contains(".."), !parts.contains(""), !e.path.contains("\\") else { throw BackupError.unsafePath }
            out[e.path] = { try z.read(e) }
        }
        return out
    }

    private static func folderFiles(_ url: URL) -> Files {
        let own = url.appendingPathComponent(folderName, isDirectory: true)
        let base = FileManager.default.fileExists(atPath: own.path) ? own : url
        var out: Files = [:]
        guard let en = FileManager.default.enumerator(atPath: base.path) else { return out }
        while let rel = en.nextObject() as? String {
            guard en.fileAttributes?[.type] as? FileAttributeType == .typeRegular else { continue }
            let path = realName(rel), f = base.appendingPathComponent(path)
            out[path] = { try coordinatedRead(f) }
        }
        return out
    }

    /// iCloud'un cihazdan indirdiği dosyalar ".ad.icloud" görünür
    static func realName(_ rel: String) -> String {
        var p = rel.split(separator: "/").map(String.init)
        guard let l = p.last, l.hasPrefix("."), l.hasSuffix(".icloud") else { return rel }
        p[p.count - 1] = String(l.dropFirst().dropLast(7))
        return p.joined(separator: "/")
    }

    private static func coordinatedRead(_ u: URL) throws -> Data {
        var err: NSError?, out: Result<Data, Error> = .failure(BackupError.notBackup)
        NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &err) { r in
            out = Result { try Data(contentsOf: r, options: .mappedIfSafe) }
        }
        if let err { throw err }
        return try out.get()
    }

    /// Kullanıcı üst klasörü de seçse not klasörleri başa gelsin
    private static func strip(_ f: Files) throws -> Files {
        for k in f.keys {
            let p = k.split(separator: "/")
            guard p.count >= 2, p.last == "note.json", UUID(uuidString: String(p[p.count - 2])) != nil else { continue }
            let prefix = p.dropLast(2).joined(separator: "/")
            if prefix.isEmpty { return f }
            var out: Files = [:]
            for (k, v) in f where k.hasPrefix(prefix + "/") { out[String(k.dropFirst(prefix.count + 1))] = v }
            return out
        }
        throw BackupError.notBackup
    }

    // MARK: Geri yükleme

    /// Eksik notları ekler. Var olan hiçbir nota yazmaz.
    static func merge(_ files: Files, into root: URL, existing: [UUID: Note]) throws -> Report {
        let fm = FileManager.default, dec = JSONDecoder()
        var rep = Report(), groups: [UUID: Files] = [:]
        for (k, v) in files {
            let p = k.split(separator: "/", maxSplits: 1).map(String.init)
            if p.count == 2, let id = UUID(uuidString: p[0]) { groups[id, default: [:]][p[1]] = v }
        }
        for (id, group) in groups {
            guard let raw = try? group["note.json"]?(), var n = try? dec.decode(Note.self, from: raw), n.id == id, !n.pages.isEmpty else { rep.bad += 1; continue }
            var copy = false
            if let have = existing[id] {
                // Bir saniyeden küçük fark kayıt yuvarlamasıdır
                guard n.modified.timeIntervalSince(have.modified) > 1 else { rep.present += 1; continue }
                copy = true
            } else if fm.fileExists(atPath: root.appendingPathComponent(id.uuidString).path) { copy = true } // buradaki bozuk
            if copy {
                n.title += " (yedekten)"
                if existing.values.contains(where: { $0.title == n.title && abs($0.modified.timeIntervalSince(n.modified)) < 1 }) { rep.present += 1; continue }
                n.id = UUID()
            }
            // Önce geçici klasörde tamamlanır; yarım kalan not kütüphaneye girmez
            let tmp = fm.temporaryDirectory.appendingPathComponent("geri-\(UUID().uuidString)", isDirectory: true)
            do {
                // 2.1 yedeğinin üstüne 2.2 yazdıysa eski tek dosya da durur; yenisi sayfalardadır
                let paged = group.keys.contains { $0.hasPrefix("sayfalar/") }
                try autoreleasepool {
                    for (rel, read) in group where !(paged && rel == "ink.drawing") {
                        let to = tmp.appendingPathComponent(rel)
                        try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try (rel == "note.json" ? JSONEncoder().encode(n) : read()).write(to: to)
                    }
                }
                try fm.moveItem(at: tmp, to: root.appendingPathComponent(n.id.uuidString))
                if copy { rep.copies += 1 } else { rep.added += 1 }
            } catch {
                try? fm.removeItem(at: tmp)
                rep.bad += 1
            }
        }
        if let d = try? files["folders.json"]?() { rep.folders = (try? dec.decode([Folder].self, from: d)) ?? [] }
        if let d = try? files["kartlar.json"]?() { rep.decks = (try? dec.decode([Deck].self, from: d)) ?? [] }
        for (k, v) in files where k.hasPrefix("cikartmalar/") && k.hasSuffix(".png") {
            let to = root.appendingPathComponent(k)
            guard !fm.fileExists(atPath: to.path), let d = try? v() else { continue }
            try? fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: to)
        }
        return rep
    }

    /// Bu yedekte olup cihazda olmayan not sayısı
    static func missing(at url: URL, existing: Set<UUID>) -> Int {
        guard let f = try? files(at: url) else { return 0 }
        return Set(f.keys.compactMap { k -> UUID? in
            let p = k.split(separator: "/")
            return p.count == 2 && p[1] == "note.json" ? UUID(uuidString: String(p[0])) : nil
        }).subtracting(existing).count
    }

    // MARK: Yazma

    /// Değişen dosyaların anlık kopyası. Yazma kuyruğunda çağrılır ki not ile çizimi aynı andan olsun; APFS'te kopya anında biter.
    static func clone(_ src: URL, known: [String: String]) throws -> (dir: URL, stamps: [String: String], all: Set<String>) {
        let fm = FileManager.default, tmp = fm.temporaryDirectory.appendingPathComponent("yedek-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        var stamps: [String: String] = [:], all = Set<String>()
        guard let en = fm.enumerator(atPath: src.path) else { return (tmp, stamps, all) }
        while let rel = en.nextObject() as? String {
            guard let a = en.fileAttributes, a[.type] as? FileAttributeType == .typeRegular else { continue }
            all.insert(rel)
            let s = "\(a[.size] as? Int ?? 0)-\((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
            guard known[rel] != s else { continue }
            let to = tmp.appendingPathComponent(rel)
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: src.appendingPathComponent(rel), to: to)
            stamps[rel] = s
        }
        return (tmp, stamps, all)
    }

    static func exists(_ base: URL, _ rel: String) -> Bool {
        let u = base.appendingPathComponent(rel), fm = FileManager.default
        return fm.fileExists(atPath: u.path) || fm.fileExists(atPath: u.deletingLastPathComponent().appendingPathComponent("." + u.lastPathComponent + ".icloud").path)
    }

    /// Kopyayı yedek klasörüne aktarır; her başarılı dosya deftere işlenir, yarıda kalırsa kaldığı yerden sürer.
    static func send(_ snap: (dir: URL, stamps: [String: String], all: Set<String>), to base: URL, manifest: inout [String: String], save: ([String: String]) -> Void = { _ in }) throws {
        var n = 0
        let fm = FileManager.default
        // Çizim ve ekler önce, note.json en son: yarım not yedekte yeni görünmesin
        for (rel, stamp) in snap.stamps.sorted(by: { ($0.key.hasSuffix("note.json") ? 1 : 0, $0.key) < ($1.key.hasSuffix("note.json") ? 1 : 0, $1.key) }) {
            try autoreleasepool {
                let to = base.appendingPathComponent(rel)
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                if !rel.contains("/"), exists(base, rel) { try keepOld(rel, base) }
                let d = try Data(contentsOf: snap.dir.appendingPathComponent(rel), options: .mappedIfSafe)
                var err: NSError?, fail: Error?
                NSFileCoordinator().coordinate(writingItemAt: to, options: .forReplacing, error: &err) { u in
                    do { try d.write(to: u, options: .atomic) } catch { fail = error }
                }
                if let e = err ?? fail { throw e }
                manifest[rel] = stamp
                n += 1
                if n % 100 == 0 { save(manifest) }
            }
        }
        // Yalnızca bizim yazdığımız, cihazda da süresi dolmuş eski sürümler ayıklanır
        for rel in manifest.keys where !snap.all.contains(rel) {
            let p = rel.split(separator: "/").map(String.init)
            guard p.count == 4, p[1] == "surumler", Int(p[2]) != nil, snap.all.contains(p[0] + "/note.json") else { continue }
            try? fm.removeItem(at: base.appendingPathComponent(p[0..<3].joined(separator: "/")))
            manifest[rel] = nil
        }
        // Cihazda artık olmayan mürekkep dosyası geri yüklemede yenisinin yerine geçmesin; silinmez, "eski" klasörüne taşınır
        for rel in manifest.keys where !snap.all.contains(rel) {
            let p = rel.split(separator: "/").map(String.init)
            guard (p.count == 2 && p[1] == "ink.drawing") || (p.count == 3 && p[1] == "sayfalar"), snap.all.contains(p[0] + "/note.json") else { continue }
            let to = base.appendingPathComponent("eski/" + rel)
            do {
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
                try fm.moveItem(at: base.appendingPathComponent(rel), to: to)
                manifest[rel] = nil
            } catch { continue }
        }
    }

    /// Klasör ve kart listelerinin üstüne yazmadan önce o günün ilk hâli saklanır (boş uygulama dolu yedeği ezmesin)
    private static func keepOld(_ rel: String, _ base: URL) throws {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let dir = base.appendingPathComponent("eski", isDirectory: true), to = dir.appendingPathComponent(f.string(from: Date()) + "-" + rel)
        guard !FileManager.default.fileExists(atPath: to.path) else { return }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try coordinatedRead(base.appendingPathComponent(rel)).write(to: to)
    }
}

/// Seçilen klasöre günde bir kez kendiliğinden yedek alır
@MainActor
final class AutoBackup: ObservableObject {
    static let shared = AutoBackup()
    @Published private(set) var running = false
    @Published private(set) var last = UserDefaults.standard.object(forKey: "backupLast") as? Date
    @Published private(set) var name = UserDefaults.standard.string(forKey: "backupName")
    @Published private(set) var failure: String?
    var isOn: Bool { name != nil }

    private static var manifestURL: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("yedek-defteri.json")
    }

    func choose(_ url: URL) throws {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        UserDefaults.standard.set(try url.bookmarkData(), forKey: "backupFolder")
        try? FileManager.default.removeItem(at: Self.manifestURL)
        name = url.lastPathComponent
        UserDefaults.standard.set(name, forKey: "backupName")
        setLast(nil)
        failure = nil
    }

    /// Yedek klasörüne dokunmaz, yalnızca kendiliğinden yedeği kapatır
    func turnOff() {
        for k in ["backupFolder", "backupName"] { UserDefaults.standard.removeObject(forKey: k) }
        name = nil
        failure = nil
        setLast(nil)
    }

    private func setLast(_ d: Date?) { last = d; UserDefaults.standard.set(d, forKey: "backupLast") }

    func run(_ store: Store, force: Bool = false) async {
        guard !running, let mark = UserDefaults.standard.data(forKey: "backupFolder") else { return }
        if !force, let last, Date().timeIntervalSince(last) < 20 * 3600 { return }
        running = true
        defer { running = false }
        let task = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(task) }
        do {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: mark, bookmarkDataIsStale: &stale) else { throw BackupError.noFolder }
            try await Self.copy(store, to: url, manifestURL: Self.manifestURL)
            if stale {
                let ok = url.startAccessingSecurityScopedResource()
                if let b = try? url.bookmarkData() { UserDefaults.standard.set(b, forKey: "backupFolder") }
                if ok { url.stopAccessingSecurityScopedResource() }
            }
            setLast(Date())
            failure = nil
        } catch {
            failure = error.localizedDescription
            // Sessizce yedeksiz kalınmasın; günde en çok bir uyarı
            let warned = UserDefaults.standard.object(forKey: "backupWarned") as? Date ?? .distantPast
            if force || Date().timeIntervalSince(warned) > 86_400 {
                UserDefaults.standard.set(Date(), forKey: "backupWarned")
                store.error = "Yedek alınamadı: \(error.localizedDescription)"
            }
        }
    }

    static func copy(_ store: Store, to url: URL, manifestURL: URL) async throws {
        let known = await Task.detached(priority: .utility) { () -> [String: String] in
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            let base = url.appendingPathComponent(Backup.folderName, isDirectory: true)
            let m = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: manifestURL))) ?? [:]
            return m.filter { Backup.exists(base, $0.key) }
        }.value
        let snap = try await store.snapshot(known: known)
        try await Task.detached(priority: .utility) {
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            defer { try? FileManager.default.removeItem(at: snap.dir) }
            guard FileManager.default.fileExists(atPath: url.path) else { throw BackupError.noFolder }
            var m = known
            let save = { (m: [String: String]) in _ = try? JSONEncoder().encode(m).write(to: manifestURL, options: .atomic) }
            defer { save(m) }
            try Backup.send(snap, to: url.appendingPathComponent(Backup.folderName, isDirectory: true), manifest: &m, save: save)
        }.value
    }
}

extension Store {
    func restoreBackup(from url: URL) async throws -> Backup.Report {
        flush()
        let have = Dictionary(notes.map { ($0.id, $0) }) { a, _ in a }, dst = root
        let r = try await Task.detached(priority: .userInitiated) { () -> Backup.Report in
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            return try Backup.merge(try Backup.files(at: url), into: dst, existing: have)
        }.value
        let f = Set(folders.map(\.id)), d = Set(decks.map(\.id))
        folders += r.folders.filter { !f.contains($0.id) }
        decks += r.decks.filter { !d.contains($0.id) }
        reload()
        return r
    }
}

/// Ayarlar → Yedek
struct BackupView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var auto = AutoBackup.shared
    @Binding var share: ShareFile?
    @State private var busy = false
    @State private var picking = false
    @State private var picker = Pick.folder
    @State private var offer: Offer?
    @State private var result: String?

    private enum Pick { case folder, restore, zip }
    private struct Offer { let url: URL; let count: Int }

    var body: some View {
        Form { Section {
            if let name = auto.name {
                LabeledContent("Günlük yedek", value: name)
                LabeledContent("Son yedek") {
                    if auto.running { ProgressView() } else if let l = auto.last { Text(l, format: .dateTime.day().month().hour().minute()) } else { Text("Henüz yok") }
                }
                if let f = auto.failure { Label(f, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                Button("Şimdi yedekle") { Task { await auto.run(store, force: true) } }.disabled(auto.running)
                Button("Başka klasör seç") { pick(.folder) }
                Button("Günlük yedeği kapat", role: .destructive) { auto.turnOff() }
            } else {
                Button("Günlük yedek için klasör seç") { pick(.folder) }.accessibilityIdentifier("backupFolder")
            }
            Button("Yedek klasöründen geri yükle") { pick(.restore) }.accessibilityIdentifier("restore")
            Button("Zip yedeğinden geri yükle") { pick(.zip) }
            Button(busy ? "Hazırlanıyor…" : "Tek dosya yedek al (.zip)") {
                work { share = ShareFile(url: try await store.makeBackup()) }
            }.accessibilityIdentifier("backupZip")
        } footer: {
            Text("Uygulama silinirse notlar da silinir; iCloud Drive'da bir klasör seçersen yedek orada kalır. Günde bir kez, uygulamayı açtığında yalnızca değişenler kopyalanır. Geri yükleme var olan notlara dokunmaz.")
        } }
        .navigationTitle("Yedek")
        .disabled(busy)
        .fileImporter(isPresented: $picking, allowedContentTypes: picker == .zip ? [.zip] : [.folder]) { r in
            guard case let .success(url) = r else { return }
            if picker != .folder { restore(url); return }
            work {
                try auto.choose(url)
                let ids = Set(store.notes.map(\.id))
                let n = await Task.detached { () -> Int in
                    let ok = url.startAccessingSecurityScopedResource()
                    defer { if ok { url.stopAccessingSecurityScopedResource() } }
                    return Backup.missing(at: url, existing: ids)
                }.value
                if n > 0 { offer = Offer(url: url, count: n) } else { await auto.run(store, force: true) }
            }
        }
        .alert("Bu klasörde yedek var", isPresented: Binding(get: { offer != nil }, set: { if !$0 { offer = nil } })) {
            Button("Geri yükle") { [offer] in if let o = offer { restore(o.url) } }
            Button("Şimdi değil", role: .cancel) {}
        } message: { Text("\(offer?.count ?? 0) not bu iPad'de yok.") }
        .alert("Yedek", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) { Button("Tamam", role: .cancel) {} } message: { Text(result ?? "") }
    }

    private func pick(_ p: Pick) { picker = p; picking = true }
    private func restore(_ url: URL) { work { result = try await store.restoreBackup(from: url).text } }

    private func work(_ job: @escaping () async throws -> Void) {
        busy = true
        Task {
            do { try await job() } catch { result = error.localizedDescription }
            busy = false
        }
    }
}
