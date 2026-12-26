import LocalAuthentication
import PDFKit
import PencilKit
import SwiftUI
import Vision

enum FireError: LocalizedError {
    case pdfUnreadable, pdfLocked, inkUnreadable
    var errorDescription: String? {
        switch self {
        case .pdfUnreadable: return "PDF açılamadı; dosya bozuk olabilir."
        case .pdfLocked: return "PDF parola korumalı. Önce parolasını kaldır."
        case .inkUnreadable: return "Bu notun çizim dosyası okunamadı. Üzerine yazılmasın diye not salt okunur açıldı."
        }
    }
}

/// Notları Documents/Notlar altında saklar. Her not kendi klasöründedir:
/// note.json, ink.drawing, thumb.png, search.json ve ekler (PDF, resim, ses).
/// Documents, Dosyalar uygulamasında "Fire Check" adıyla görünür; yedekten geri yükleme klasörü oraya kopyalamaktır.
@MainActor
final class Store: ObservableObject {
    @Published private(set) var notes: [Note] = []
    @Published var folders: [Folder] = [] { didSet { if loaded { saveFolders() } } }
    @Published private(set) var damaged = 0
    /// Küçük resim değişince kartları yeniletmek için
    @Published private(set) var thumbVersion: [UUID: Int] = [:]
    @Published var error: String?

    private var search: [UUID: [UUID: PageText]] = [:]
    private var loaded = false
    let root: URL
    /// Tüm disk yazmaları sırayla buradan geçer
    private let io = DispatchQueue(label: "firecheck.io", qos: .userInitiated)
    /// Diske yazıldığı doğrulanmamış değişiklikler. Yazma başarısız olursa burada kalır ve yeniden denenir;
    /// not kapatılıp açılırsa çizim buradan tamamlanır.
    private struct Unsaved {
        var pages: [UUID: (ink: PKDrawing, at: Int)] = [:]
        var migrate = false
        var failed = false
        var last = 0
    }
    private var unsaved: [UUID: Unsaved] = [:]
    private var writes = 0
    private var retry: Task<Void, Never>?
    private let indexer = DispatchQueue(label: "firecheck.index", qos: .utility)

    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Notlar", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.root, withIntermediateDirectories: true)
        reload()
    }

    // MARK: Okuma

    func dir(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func inkPagesDir(_ id: UUID) -> URL { dir(id).appendingPathComponent("sayfalar", isDirectory: true) }
    private var foldersURL: URL { root.appendingPathComponent("folders.json") }

    func reload() {
        io.sync {} // bekleyen yazmalar bitsin
        loaded = false
        let dec = JSONDecoder()
        // Okunamayan listenin üstüne yazılmasın diye dosya kenara alınır
        func list<T: Decodable>(_ u: URL) -> T? {
            guard let d = try? Data(contentsOf: u) else { return nil }
            if let v = try? dec.decode(T.self, from: d) { return v }
            try? FileManager.default.moveItem(at: u, to: u.appendingPathExtension("bozuk-\(Int(Date().timeIntervalSince1970))"))
            return nil
        }
        if let f: [Folder] = list(foldersURL) { folders = f }
        if let k: [Deck] = list(root.appendingPathComponent("kartlar.json")) { decks = k }
        var found: [Note] = [], bad = 0
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for u in dirs where UUID(uuidString: u.lastPathComponent) != nil {
            guard let d = try? Data(contentsOf: u.appendingPathComponent("note.json")),
                  let n = try? dec.decode(Note.self, from: d),
                  n.id.uuidString == u.lastPathComponent, !n.pages.isEmpty
            else { bad += 1; continue }
            found.append(n)
            if let s = try? Data(contentsOf: u.appendingPathComponent("search.json")) {
                search[n.id] = try? dec.decode([UUID: PageText].self, from: s)
            }
        }
        // Diske yazılamamış not eski hâliyle değiştirilmez
        for id in unsaved.keys {
            guard let n = note(id) else { continue }
            if let i = found.firstIndex(where: { $0.id == id }) { found[i] = n } else { found.append(n) }
        }
        notes = found
        damaged = bad
        loaded = true
    }

    func loadInk(_ id: UUID) throws -> PKDrawing {
        io.sync {}
        if unsaved[id] != nil, let n = note(id) {
            let ink = try loadPageInks(n).pages
            return InkPages.join(n.pages.map { ink[$0.id] ?? PKDrawing() }, rects: n.pageRects)
        }
        let legacy = dir(id).appendingPathComponent("ink.drawing")
        if FileManager.default.fileExists(atPath: legacy.path) {
            guard let data = try? Data(contentsOf: legacy), let d = try? PKDrawing(data: data) else { throw FireError.inkUnreadable }
            return d
        }
        let pagesDir = inkPagesDir(id)
        guard FileManager.default.fileExists(atPath: pagesDir.path) else { return PKDrawing() }
        let noteURL = dir(id).appendingPathComponent("note.json")
        guard let n = note(id) ?? ((try? Data(contentsOf: noteURL)).flatMap { try? JSONDecoder().decode(Note.self, from: $0) }) else {
            return PKDrawing()
        }
        var out = PKDrawing()
        for (page, rect) in zip(n.pages, n.pageRects) {
            let file = pagesDir.appendingPathComponent("\(page.id.uuidString).drawing")
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            guard let data = try? Data(contentsOf: file), let d = try? PKDrawing(data: data) else { throw FireError.inkUnreadable }
            out.append(d.transformed(using: CGAffineTransform(translationX: 0, y: rect.minY)))
        }
        return out
    }

    /// Sayfa bazlı çizimleri yükler; eski tek `ink.drawing` dosyası varsa bellekte sayfalara böler.
    func loadPageInks(_ note: Note) throws -> (pages: [UUID: PKDrawing], usesPageStorage: Bool) {
        var r = try readPageInks(note)
        guard let u = unsaved[note.id] else { return r }
        for p in note.pages { if let d = u.pages[p.id]?.ink { r.pages[p.id] = d.strokes.isEmpty ? nil : d } }
        return (r.pages, r.usesPageStorage || u.migrate)
    }

    private func readPageInks(_ note: Note) throws -> (pages: [UUID: PKDrawing], usesPageStorage: Bool) {
        io.sync {}
        let legacy = dir(note.id).appendingPathComponent("ink.drawing")
        if FileManager.default.fileExists(atPath: legacy.path) {
            guard let data = try? Data(contentsOf: legacy), let d = try? PKDrawing(data: data) else { throw FireError.inkUnreadable }
            var map: [UUID: PKDrawing] = [:]
            let parts = InkPages.split(d, rects: note.pageRects)
            for (page, part) in zip(note.pages, parts) where !part.strokes.isEmpty { map[page.id] = part }
            return (map, false)
        }
        let pagesDir = inkPagesDir(note.id)
        guard FileManager.default.fileExists(atPath: pagesDir.path) else { return ([:], true) }
        var map: [UUID: PKDrawing] = [:]
        for page in note.pages {
            let file = pagesDir.appendingPathComponent("\(page.id.uuidString).drawing")
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            guard let data = try? Data(contentsOf: file), let d = try? PKDrawing(data: data) else { throw FireError.inkUnreadable }
            if !d.strokes.isEmpty { map[page.id] = d }
        }
        return (map, true)
    }

    // MARK: Yazma

    private func saveFolders() {
        let f = folders, url = foldersURL
        write { try JSONEncoder().encode(f).write(to: url, options: .atomic) }
    }

    private func write(quiet: Bool = false, _ work: @escaping () throws -> Void) {
        io.async { [weak self] in
            do { try work() } catch {
                let msg = "Kaydedilemedi: \(error.localizedDescription)"
                if !quiet { Task { @MainActor in self?.error = msg } }
            }
        }
    }

    /// Notu bellekte günceller ve diske yazar. drawing nil ise mürekkebe dokunulmaz (yazılamamış sayfa varsa o da yazılır).
    func save(_ note: Note, drawing: PKDrawing? = nil, touch: Bool = true) {
        guard let drawing else { savePages(note, dirty: [:], touch: touch); return }
        let n = keep(note, touch: touch), d = dir(n.id), pagesDir = inkPagesDir(n.id)
        unsaved[n.id] = nil
        write {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            // Önce mürekkep: yarıda kesilirse not hâlâ eski listesiyle açılır
            try drawing.dataRepresentation().write(to: d.appendingPathComponent("ink.drawing"), options: .atomic)
            if FileManager.default.fileExists(atPath: pagesDir.path) { try? FileManager.default.removeItem(at: pagesDir) }
            try JSONEncoder().encode(n).write(to: d.appendingPathComponent("note.json"), options: .atomic)
        }
    }

    private func keep(_ note: Note, touch: Bool) -> Note {
        var n = note
        if touch { n.modified = Date() }
        if let i = notes.firstIndex(where: { $0.id == n.id }) { notes[i] = n } else { notes.append(n) }
        return n
    }

    /// Yalnızca değişen sayfaların mürekkebini `sayfalar/<pageID>.drawing` altında kaydeder.
    /// `migrateAll` verilirse tüm sayfalar yeni düzene taşınır ve eski `ink.drawing` işlem bittikten sonra silinir.
    func savePages(_ note: Note, dirty: [UUID: PKDrawing], removed: Set<UUID> = [], migrateAll: [UUID: PKDrawing]? = nil, touch: Bool = true) {
        let n = keep(note, touch: touch)
        let d = dir(n.id), pagesDir = inkPagesDir(n.id), legacy = d.appendingPathComponent("ink.drawing")
        writes += 1
        let at = writes, new = migrateAll ?? dirty
        var u = unsaved[n.id] ?? Unsaved()
        for (id, ink) in new { u.pages[id] = (ink, at) }
        for id in removed { u.pages[id] = nil }
        if migrateAll != nil { u.migrate = true }
        u.last = at
        unsaved[n.id] = u
        // Önceki yazma başarısızsa kalan sayfalar da bu yazmaya katılır
        let batch = u.failed ? u.pages.mapValues(\.ink) : new, migrate = migrateAll != nil || u.failed && u.migrate
        io.async { [weak self] in
            var problem: String?
            do {
                let fm = FileManager.default
                try fm.createDirectory(at: batch.isEmpty && !migrate ? d : pagesDir, withIntermediateDirectories: true)
                for (pageID, pageDrawing) in batch {
                    let file = pagesDir.appendingPathComponent("\(pageID.uuidString).drawing")
                    if pageDrawing.strokes.isEmpty {
                        if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
                    } else {
                        try pageDrawing.dataRepresentation().write(to: file, options: .atomic)
                    }
                }
                for pageID in removed {
                    let file = pagesDir.appendingPathComponent("\(pageID.uuidString).drawing")
                    if fm.fileExists(atPath: file.path) { try? fm.removeItem(at: file) }
                }
                try JSONEncoder().encode(n).write(to: d.appendingPathComponent("note.json"), options: .atomic)
                // Eski dosya kalırsa açılışta yenilerin yerine o okunur; silinemezse yeniden denenir
                if migrate, fm.fileExists(atPath: legacy.path) { try fm.removeItem(at: legacy) }
            } catch { problem = error.localizedDescription }
            let pages = Set(batch.keys), result = problem
            Task { @MainActor in self?.settle(n.id, at: at, pages: pages, migrated: migrate, problem: result) }
        }
    }

    private func settle(_ id: UUID, at: Int, pages: Set<UUID>, migrated: Bool, problem: String?) {
        guard var u = unsaved[id] else { return }
        if let problem {
            if !u.failed { error = "Not kaydedilemedi: \(problem)\nYer açınca kendiliğinden yeniden denenir. O zamana kadar uygulamayı kapatma; son yazdıkların yalnızca bellekte." }
            u.failed = true
            unsaved[id] = u
            scheduleRetry()
            return
        }
        if migrated { u.migrate = false }
        // Eski tek dosya duruyorsa açılışta o okunur; taşıma bitene kadar hiçbir sayfa unutulmaz
        if !u.migrate { for p in pages { if let x = u.pages[p], x.at <= at { u.pages[p] = nil } } }
        unsaved[id] = u.last <= at && u.pages.isEmpty ? nil : u
    }

    private func scheduleRetry() {
        guard retry == nil else { return }
        retry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            self?.retry = nil
            self?.retryUnsaved()
        }
    }

    /// Yazılamamış notları yeniden yazar
    func retryUnsaved() {
        for (id, u) in unsaved where u.failed {
            if let n = note(id) { savePages(n, dirty: [:], touch: false) } else { unsaved[id] = nil }
        }
    }
    var hasUnsaved: Bool { unsaved.values.contains { $0.failed } }

    /// Notun diskteki hâli
    func savedNote(_ id: UUID) -> Note? {
        flush()
        return (try? Data(contentsOf: dir(id).appendingPathComponent("note.json"))).flatMap { try? JSONDecoder().decode(Note.self, from: $0) }
    }

    /// Uygulama arka plana geçerken yazmaların bittiğinden emin olur
    func flush() { io.sync {} }

    /// Arka plan indeksleme ve disk yazmalarının tamamını bekler (testler için)
    func flushAll() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            indexer.async { c.resume() }
        }
        await Task.yield()
        io.sync {}
    }

    func note(_ id: UUID) -> Note? { notes.first { $0.id == id } }

    func update(_ id: UUID, _ change: (inout Note) -> Void) {
        guard var n = note(id) else { return }
        change(&n)
        save(n, touch: false)
    }

    func createNote(title: String, folder: UUID?, style: PaperKind, color: PaperColor, hex: String? = nil, size: PageSize = .a4) -> Note {
        var n = Note(title: title, folderID: folder, paperColor: color, pages: [size.page(style)])
        if let hex { n.setPaper(hex: hex) }
        save(n)
        refreshThumb(n, drawing: PKDrawing())
        return n
    }

    func duplicate(_ note: Note) {
        flush()
        var n = note
        n.id = UUID()
        n.title += " kopyası"
        n.created = Date()
        do {
            try FileManager.default.copyItem(at: dir(note.id), to: dir(n.id))
            search[n.id] = search[note.id]
            save(n)
        } catch { self.error = "Kopyalanamadı: \(error.localizedDescription)" }
    }

    /// Kalıcı siler (yalnızca çöp kutusundan, onayla çağrılır)
    func deleteForever(_ ids: [UUID]) {
        flush()
        for id in ids {
            do {
                try FileManager.default.removeItem(at: dir(id))
                notes.removeAll { $0.id == id }
                unsaved[id] = nil
                search[id] = nil
            } catch { self.error = "Silinemedi: \(error.localizedDescription)" }
        }
    }

    func deleteFolder(_ f: Folder) {
        for n in notes where n.folderID == f.id { update(n.id) { $0.folderID = f.parentID } }
        // Alt klasörler bir üst düzeye çıkar
        var left = folders.filter { $0.id != f.id }
        for i in left.indices where left[i].parentID == f.id { left[i].parentID = f.parentID }
        folders = left
    }

    // MARK: Klasör ağacı ve kilit

    /// Girintili sırayla bütün klasörler
    var folderTree: [(folder: Folder, depth: Int)] {
        let ids = Set(folders.map(\.id))
        func below(_ p: UUID?, _ depth: Int) -> [(Folder, Int)] {
            guard depth < 7 else { return [] }
            return folders.filter { f in f.parentID.flatMap { ids.contains($0) ? $0 : nil } == p }.flatMap { [($0, depth)] + below($0.id, depth + 1) }
        }
        return below(nil, 0).map { (folder: $0.0, depth: $0.1) }
    }

    /// Klasörün kendisi ve altındakiler
    func family(_ id: UUID) -> Set<UUID> {
        var out: Set<UUID> = [id], more = true
        while more {
            let new = folders.filter { f in f.parentID.map(out.contains) == true && !out.contains(f.id) }.map(\.id)
            more = !new.isEmpty
            out.formUnion(new)
        }
        return out
    }

    @Published private(set) var unlocked: Set<UUID> = []
    /// Kendisi ya da bir üst klasörü kilitli ve bu oturumda açılmamış mı?
    func isLocked(_ folder: UUID?) -> Bool {
        var id = folder, steps = 0
        while let i = id, let f = folders.first(where: { $0.id == i }), steps < 10 {
            if f.locked == true, !unlocked.contains(i) { return true }
            id = f.parentID
            steps += 1
        }
        return false
    }
    func lockAll() { if !unlocked.isEmpty { unlocked = [] } }

    func unlock(_ id: UUID) async -> Bool {
        let c = LAContext()
        do {
            guard try await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Kilitli klasörü açmak için") else { return false }
        } catch let e as LAError where e.code == .userCancel || e.code == .systemCancel || e.code == .appCancel { return false } catch {
            self.error = "Kilit açılamadı: \(error.localizedDescription)"
            return false
        }
        for f in folders where family(f.id).contains(id) || f.id == id { unlocked.insert(f.id) }
        return true
    }

    // MARK: Sürüm geçmişi

    private func versionsDir(_ id: UUID) -> URL { dir(id).appendingPathComponent("surumler", isDirectory: true) }

    /// Kapanışta notun kopyasını saklar: en çok 10 dakikada bir, son 20 sürüm
    func saveVersion(_ note: Note, drawing: PKDrawing) {
        let base = versionsDir(note.id)
        write(quiet: true) {
            let fm = FileManager.default
            try fm.createDirectory(at: base, withIntermediateDirectories: true)
            var old = try fm.contentsOfDirectory(atPath: base.path).filter { Double($0) != nil }.sorted { Double($0)! < Double($1)! }
            // Önce yan klasöre yazılır; yer yoksa eski sürüm silinmemiş olur
            let d = base.appendingPathComponent("yeni")
            try? fm.removeItem(at: d)
            defer { try? fm.removeItem(at: d) }
            try fm.createDirectory(at: d, withIntermediateDirectories: true)
            try drawing.dataRepresentation().write(to: d.appendingPathComponent("ink.drawing"))
            try JSONEncoder().encode(note).write(to: d.appendingPathComponent("note.json"))
            if let l = old.last, let t = Double(l), Date().timeIntervalSince1970 - t < 600 {
                try fm.removeItem(at: base.appendingPathComponent(l))
                old.removeLast()
            }
            try fm.moveItem(at: d, to: base.appendingPathComponent(String(Int(Date().timeIntervalSince1970))))
            for o in old.dropLast(19) { try? fm.removeItem(at: base.appendingPathComponent(o)) }
        }
    }

    func versions(_ id: UUID) -> [(url: URL, date: Date)] {
        flush()
        let l = (try? FileManager.default.contentsOfDirectory(at: versionsDir(id), includingPropertiesForKeys: nil)) ?? []
        return l.compactMap { u in Double(u.lastPathComponent).map { (url: u, date: Date(timeIntervalSince1970: $0)) } }.sorted { $0.date > $1.date }
    }

    func loadVersion(_ u: URL) -> (Note, PKDrawing)? {
        guard let a = try? Data(contentsOf: u.appendingPathComponent("note.json")), let n = try? JSONDecoder().decode(Note.self, from: a), !n.pages.isEmpty,
              let b = try? Data(contentsOf: u.appendingPathComponent("ink.drawing")), let d = try? PKDrawing(data: b) else { return nil }
        return (n, d)
    }

    // MARK: Sayfa kopyalama

    /// Seçili sayfaları mürekkep, öğe ve ekleriyle başka bir notun sonuna kopyalar
    func copyPages(_ ids: Set<UUID>, from src: Note, drawing: PKDrawing, to target: UUID) throws {
        guard var n = note(target) else { return }
        let ink = InkPages.split(drawing, rects: src.pageRects), base = try loadInk(target)
        var parts = InkPages.split(base, rects: n.pageRects), files = Set<String>(), texts: [UUID: PageText] = [:]
        for (i, p) in src.pages.enumerated() where ids.contains(p.id) {
            var c = p
            c.id = UUID()
            c.bookmarked = nil
            n.pages.append(c)
            parts.append(ink[i])
            if let t = search[src.id]?[p.id] { texts[c.id] = t }
            if let f = p.pdf?.file { files.insert(f) }
            for var it in src.items where it.pageID == p.id { it.id = UUID(); it.pageID = c.id; n.items.append(it); if let f = it.image { files.insert(f) } }
            for var t in src.tapes ?? [] where t.pageID == p.id { t.id = UUID(); t.pageID = c.id; n.tapes = (n.tapes ?? []) + [t] }
        }
        for f in files {
            let to = dir(target).appendingPathComponent(f)
            if !FileManager.default.fileExists(atPath: to.path) { try FileManager.default.copyItem(at: dir(src.id).appendingPathComponent(f), to: to) }
        }
        if n.hasPDF { n.dropDarkPaper() }
        savePages(n, dirty: [:], migrateAll: Dictionary(uniqueKeysWithValues: zip(n.pages.map(\.id), parts)))
        mergeSearch(target) { $0.merge(texts) { $1 } }
    }

    // MARK: Çıkartmalar

    private var stickersDir: URL { root.appendingPathComponent("cikartmalar", isDirectory: true) }
    var stickers: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: stickersDir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    func addSticker(_ img: UIImage) {
        let u = stickersDir.appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000)).png"), d = stickersDir
        do {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            try img.pngData()?.write(to: u, options: .atomic)
        } catch { self.error = "Çıkartma kaydedilemedi: \(error.localizedDescription)" }
    }

    // MARK: Çalışma kartları

    @Published var decks: [Deck] = [] { didSet { if loaded { saveDecks() } } }
    private func saveDecks() {
        let d = decks, url = root.appendingPathComponent("kartlar.json")
        write { try JSONEncoder().encode(d).write(to: url, options: .atomic) }
    }

    // MARK: PDF ve resim ekleme

    /// PDF'i not klasörüne kopyalar, sayfalarını döndürür ve metnini arama için saklar.
    func attachPDF(_ data: Data, to id: UUID) throws -> [Page] {
        guard let doc = PDFDocument(data: data), doc.pageCount > 0 || doc.isLocked else { throw FireError.pdfUnreadable }
        if doc.isLocked { throw FireError.pdfLocked }
        let file = "\(UUID().uuidString).pdf"
        try FileManager.default.createDirectory(at: dir(id), withIntermediateDirectories: true)
        try data.write(to: dir(id).appendingPathComponent(file), options: .atomic)
        let pages = (0..<doc.pageCount).map { i -> Page in
            let s = doc.page(at: i).map(PaperRenderer.pdfSize) ?? CGSize(width: 210, height: 297)
            return Page(style: .blank, pdf: PDFRef(file: file, index: i), aspect: Double(s.height / max(1, s.width)))
        }
        indexer.async { [weak self] in
            guard let doc = PDFDocument(data: data) else { return }
            var texts: [UUID: String] = [:]
            for (i, p) in pages.enumerated() {
                if let t = doc.page(at: i)?.string, !t.isEmpty { texts[p.id] = t }
            }
            Task { @MainActor in self?.mergeSearch(id) { s in for (k, t) in texts { s[k, default: PageText()].pdf = t } } }
        }
        return pages
    }

    func importPDF(from url: URL, folder: UUID?) -> Note? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            var n = Note(title: url.deletingPathExtension().lastPathComponent, folderID: folder, pages: [])
            n.pages = try attachPDF(data, to: n.id)
            save(n)
            refreshThumb(n, drawing: PKDrawing())
            return n
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    // MARK: Küçük resim

    func thumb(_ id: UUID) -> UIImage? {
        // UIImage(contentsOfFile:) önbellek kullanmaz; güncel dosya okunur
        UIImage(contentsOfFile: dir(id).appendingPathComponent("thumb.png").path)
    }

    func refreshThumb(_ note: Note, drawing: PKDrawing) {
        guard !note.pages.isEmpty else { return }
        let d = dir(note.id)
        io.async { [weak self] in
            let img = PaperRenderer(note: note, dir: d).image(page: 0, drawing: drawing, width: 440)
            try? img.pngData()?.write(to: d.appendingPathComponent("thumb.png"), options: .atomic)
            Task { @MainActor in self?.thumbVersion[note.id, default: 0] += 1 }
        }
    }

    // MARK: Arama

    private func mergeSearch(_ id: UUID, _ change: (inout [UUID: PageText]) -> Void) {
        guard note(id) != nil else { return }
        var s = search[id] ?? [:]
        change(&s)
        search[id] = s
        let url = dir(id).appendingPathComponent("search.json")
        write { try JSONEncoder().encode(s).write(to: url, options: .atomic) }
        objectWillChange.send()
    }

    /// Değişen sayfalardaki el yazısını cihaz üzerinde tanır (internet gerekmez).
    func indexInk(_ note: Note, drawing: PKDrawing) {
        let old = search[note.id] ?? [:]
        let parts = InkPages.split(drawing, rects: note.pageRects)
        indexer.async { [weak self] in
            var out: [UUID: (String, String)] = [:]
            for (i, part) in parts.enumerated() {
                let page = note.pages[i], sig = InkPages.signature(part)
                if old[page.id]?.inkSignature ?? "" == sig { continue }
                var text = ""
                if !part.strokes.isEmpty {
                    autoreleasepool { text = Handwriting.recognize(part, width: page.w, height: page.height) }
                }
                out[page.id] = (sig, text)
            }
            guard !out.isEmpty else { return }
            let live = Set(note.pages.map(\.id))
            Task { @MainActor in
                self?.mergeSearch(note.id) { s in
                    s = s.filter { live.contains($0.key) }
                    for (k, v) in out { s[k, default: PageText()].inkSignature = v.0; s[k]?.ink = v.1 }
                }
            }
        }
    }

    func pageText(_ note: UUID, _ page: UUID) -> PageText? { search[note]?[page] }

    struct Hit { var pageID: UUID?; var snippet: String? }

    /// Başlıkta, metin kutularında, PDF metninde ve el yazısında arar. Eşleşme yoksa nil.
    func match(_ note: Note, _ query: String) -> Hit? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty || note.title.folded.contains(q.folded) { return Hit() }
        for i in note.items { if let t = i.text ?? i.comment, let s = t.snippet(q) { return Hit(pageID: i.pageID, snippet: s) } }
        for r in note.recordings { for l in r.transcript ?? [] { if let x = l.text.snippet(q) { return Hit(snippet: "🎙 " + x) } } }
        guard let s = search[note.id] else { return nil }
        for p in note.pages {
            if let t = s[p.id]?.ink, let x = t.snippet(q) { return Hit(pageID: p.id, snippet: x) }
            if let t = s[p.id]?.pdf, let x = t.snippet(q) { return Hit(pageID: p.id, snippet: x) }
        }
        return nil
    }

    /// Notun içindeki bütün eşleşmeler, sayfa sırasıyla
    func matches(_ note: Note, _ query: String) -> [(page: Int, snippet: String)] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return note.pages.enumerated().flatMap { i, p in
            (note.items.filter { $0.pageID == p.id }.map { $0.text ?? $0.comment } + [search[note.id]?[p.id]?.ink, search[note.id]?[p.id]?.pdf])
                .compactMap { $0?.snippet(q) }.map { (page: i, snippet: $0) }
        }
    }

    // MARK: Markdown / düz metin

    func importText(from url: URL, folder: UUID?) -> Note? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            var enc = String.Encoding.utf8
            let t = try String(contentsOf: url, usedEncoding: &enc)
            let n = Markdown.note(t, title: url.deletingPathExtension().lastPathComponent, folder: folder)
            save(n)
            refreshThumb(n, drawing: PKDrawing())
            return n
        } catch {
            self.error = "Dosya okunamadı: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: Yedek

    /// Değişen dosyaların tutarlı bir kopyası (yazma kuyruğunda alınır)
    func snapshot(known: [String: String]) async throws -> (dir: URL, stamps: [String: String], all: Set<String>) {
        let src = root
        return try await withCheckedThrowingContinuation { c in
            io.async { c.resume(with: Result { try Backup.clone(src, known: known) }) }
        }
    }

    /// Notlar klasörünün tamamını tek bir .zip yapar.
    func makeBackup() async throws -> URL {
        flush()
        let src = root
        return try await Task.detached(priority: .userInitiated) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd-HHmm"
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("FireCheck-\(f.string(from: Date())).zip")
            var coordError: NSError?, copyError: Error?
            NSFileCoordinator().coordinate(readingItemAt: src, options: .forUploading, error: &coordError) { zip in
                do {
                    try? FileManager.default.removeItem(at: out)
                    try FileManager.default.copyItem(at: zip, to: out)
                } catch { copyError = error }
            }
            if let e = coordError ?? copyError { throw e }
            return out
        }.value
    }
}

extension String {
    /// Büyük/küçük harf ve aksan duyarsız (İ/ı dahil) karşılaştırma için
    var folded: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "ı", with: "i")
    }

    func snippet(_ q: String) -> String? {
        let hay = folded
        guard let r = hay.range(of: q.folded) else { return nil }
        let a = hay.index(r.lowerBound, offsetBy: -24, limitedBy: hay.startIndex) ?? hay.startIndex
        let b = hay.index(r.upperBound, offsetBy: 40, limitedBy: hay.endIndex) ?? hay.endIndex
        // Katlama harf sayısını koruduğunda özgün metinden al
        let full = count == hay.count
        let lo = hay.distance(from: hay.startIndex, to: a), n = hay.distance(from: a, to: b)
        let part = full ? String(dropFirst(lo).prefix(n)) : String(hay[a..<b])
        return "…" + part.replacingOccurrences(of: "\n", with: " ") + "…"
    }
}

enum Handwriting {
    static func recognize(_ d: PKDrawing, width: CGFloat = Layout.pageWidth, height: CGFloat) -> String {
        recognize(d, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    static func recognize(_ d: PKDrawing, in area: CGRect) -> String {
        // Tahtada yalnızca dolu bölgeye bak; çözünürlük boşa gitmesin
        let rect = area.width > 1000 ? d.bounds.insetBy(dx: -20, dy: -20).intersection(area) : area
        guard !rect.isEmpty else { return "" }
        var ink = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { ink = d.image(from: rect, scale: min(2, 4000 / max(rect.width, rect.height))) }
        let f = UIGraphicsImageRendererFormat()
        f.scale = min(2, 4000 / max(rect.width, rect.height))
        f.opaque = true
        let flat = UIGraphicsImageRenderer(size: rect.size, format: f).image { c in
            UIColor.white.setFill()
            let r = CGRect(origin: .zero, size: rect.size)
            c.fill(r)
            ink.draw(in: r)
        }
        guard let cg = flat.cgImage else { return "" }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        let ok = (try? req.supportedRecognitionLanguages()) ?? []
        let want = ["tr-TR", "en-US"].filter(ok.contains)
        if !want.isEmpty { req.recognitionLanguages = want }
        try? VNImageRequestHandler(cgImage: cg).perform([req])
        return (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}

/// Markdown'ı sayfalara dizilmiş metin kutularına çevirir (başlık, liste, yapılacak, kod)
enum Markdown {
    static func note(_ text: String, title: String, folder: UUID?) -> Note {
        var pages = [Page(style: .blank)], items: [Item] = [], y = 60.0
        func put(_ t: String, _ size: Double, bold: Bool = false, code: Bool = false) {
            var i = Item(pageID: pages[pages.count - 1].id, x: 60, y: 0, width: 680, height: 0, text: t, fontSize: size)
            if bold { i.bold = true }
            if code { i.font = "mono"; i.backHex = "#1E1E2E"; i.colorHex = "#E6E6E6" }
            let h = (t as NSString).boundingRect(with: CGSize(width: 680 - 2 * PaperRenderer.textInset, height: .greatestFiniteMagnitude),
                                                 options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: PaperRenderer.attributes(i, .white), context: nil).height
            i.height = max(36, Double(h.rounded(.up)) + 2 * Double(PaperRenderer.textInset))
            if y + i.height > Double(pages[pages.count - 1].height) - 50, y > 60 {
                pages.append(Page(style: .blank))
                y = 60
                i.pageID = pages[pages.count - 1].id
            }
            i.y = y
            y += i.height + (bold ? 2 : 6)
            items.append(i)
        }
        func plain(_ s: String) -> String {
            var s = s
            for m in ["**", "__", "`"] { s = s.replacingOccurrences(of: m, with: "") }
            return s
        }
        var para: [String] = [], code: [String]?
        func flush() { if !para.isEmpty { put(para.joined(separator: "\n"), 18); para = [] } }
        for raw in text.components(separatedBy: .newlines) {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("```") {
                if let c = code { put(c.joined(separator: "\n"), 15, code: true); code = nil } else { flush(); code = [] }
            } else if code != nil { code?.append(raw) } else if l.isEmpty { flush() } else if l.hasPrefix("#") {
                flush()
                let n = l.prefix { $0 == "#" }.count
                put(plain(String(l.dropFirst(n)).trimmingCharacters(in: .whitespaces)), n == 1 ? 32 : n == 2 ? 26 : 21, bold: true)
            } else if let m = ["- [ ] ", "* [ ] "].first(where: l.hasPrefix) { para.append("☐ " + plain(String(l.dropFirst(m.count)))) } else if let m = ["- [x] ", "- [X] ", "* [x] "].first(where: l.hasPrefix) { para.append("☑ " + plain(String(l.dropFirst(m.count)))) } else if let m = ["- ", "* ", "+ "].first(where: l.hasPrefix) { para.append("• " + plain(String(l.dropFirst(m.count)))) } else {
                para.append(plain(l))
                // Çok uzun paragraflar tek kutuda sayfadan taşmasın
                if para.count >= 24 { flush() }
            }
        }
        if let c = code { put(c.joined(separator: "\n"), 15, code: true) }
        flush()
        return Note(title: title, folderID: folder, pages: pages, items: items)
    }
}
