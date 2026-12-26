import PencilKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

let accent = Color(UIColor(hex: "#3D6BF2"))
let slate = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#D5DAE3") : UIColor(hex: "#4B5563") })

/// Kâğıdın üstünde yüzen beyaz kart
struct Floating: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.16), radius: 9, y: 2))
    }
}

/// Bir ya da yan yana iki notu ve sekmeleri barındırır. Biri kapanınca öteki, modeli ve kaydedilmemiş yazısıyla açık kalır.
struct EditorHost: View {
    @EnvironmentObject var store: Store
    @State private var notes: [OpenNote]
    @State private var tabs: [UUID]
    @State private var goTo: OpenNote?
    @State private var closing: UUID?
    @State private var adding = false
    @State private var focus = false
    let onClose: () -> Void

    /// Kitaplığa dönünce sekmeler ve kalınan sayfalar uygulama kapanana dek durur
    private static var session: [UUID] = []
    private static var places: [UUID: UUID] = [:]
    private static let limit = 8

    init(first: OpenNote, onClose: @escaping () -> Void) {
        let old = Self.session
        var first = first
        if old.contains(first.id), first.page == nil { first.page = Self.places[first.id] }
        _notes = State(initialValue: [first])
        _tabs = State(initialValue: old.contains(first.id) ? old : Array(old.suffix(Self.limit - 1)) + [first.id])
        self.onClose = onClose
    }

    /// Silinen ya da kilitlenen notun sekmesi görünmez
    private var visible: [Note] {
        tabs.compactMap { id in store.note(id).flatMap { n in shown(id) || (n.trashedAt == nil && !store.isLocked(n.folderID)) ? n : nil } }
    }
    private func shown(_ id: UUID) -> Bool { notes.contains { $0.id == id } }

    var body: some View {
        VStack(spacing: 0) {
            if visible.count > 1, !focus { strip }
            HStack(spacing: 0) {
                ForEach(notes) { o in
                    EditorView(note: o.note, page: o.page, store: store, other: notes.first { $0.id != o.id }?.id, goTo: o.id == notes.first?.id ? goTo : nil) {
                        if notes.count > 1 {
                            notes.removeAll { $0.id == o.id }
                            if let n = notes.first, !tabs.contains(n.id) { tabs.append(n.id) }
                        } else {
                            Self.session = visible.count > 1 ? tabs : []
                            onClose()
                        }
                    } onOpen: { n, side, page in
                        // Diskteki en yeni hâliyle aç
                        guard let fresh = store.note(n), !shown(n) else { return }
                        if side { notes.append(OpenNote(note: fresh, page: page)); return }
                        guard let i = notes.firstIndex(where: { $0.id == o.id }) else { return }
                        notes[i] = OpenNote(note: fresh, page: page ?? Self.places[n])
                        if !tabs.contains(n) { tabs.insert(n, at: (tabs.firstIndex(of: o.id) ?? tabs.count - 1) + 1) }
                        if let closing { tabs.removeAll { $0 == closing } }
                        if tabs.count > Self.limit, let old = tabs.firstIndex(where: { !shown($0) }) { tabs.remove(at: old) }
                        closing = nil
                        goTo = nil
                    } onLeave: { Self.places[o.id] = $0 }
                    .overlay(alignment: .leading) {
                        if o.id != notes.first?.id { Rectangle().fill(Color(.separator)).frame(width: 1).ignoresSafeArea() }
                    }
                }
            }
        }
        .onPreferenceChange(FocusKey.self) { focus = $0 }
        .sheet(isPresented: $adding) {
            NotePicker(title: "Yeni sekme", exclude: Set(notes.map(\.id))) { show($0.id) }.environmentObject(store)
        }
    }

    private var strip: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { ForEach(visible) { tab($0) } }
            }
            Button { adding = true } label: { Image(systemName: "plus").frame(width: 44, height: 40).contentShape(Rectangle()) }
                .accessibilityLabel("Yeni sekme").accessibilityIdentifier("newTab")
        }
        .buttonStyle(.plain)
        .foregroundStyle(slate)
        .padding(.leading, 12)
        .frame(height: 44)
        .background(Color(.systemGray6).ignoresSafeArea(edges: .top))
    }

    private func tab(_ n: Note) -> some View {
        let on = shown(n.id)
        return HStack(spacing: 0) {
            Button { show(n.id) } label: {
                Text(n.title).font(.subheadline.weight(on ? .semibold : .regular)).lineLimit(1).frame(maxWidth: 180).padding(.leading, 12).frame(height: 36).contentShape(Rectangle())
            }
            .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("tab")
            // Yandaki not kendi geri okuyla kapanır
            if n.id == notes.first?.id || !on {
                Button { close(n.id) } label: { Image(systemName: "xmark").font(.caption2.bold()).frame(width: 36, height: 36).contentShape(Rectangle()) }
                    .accessibilityLabel(n.title + " sekmesini kapat").accessibilityIdentifier("closeTab")
            } else { Color.clear.frame(width: 12, height: 1) }
        }
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color(.systemBackground) : Color(.systemGray5)))
    }

    private func show(_ id: UUID) {
        guard !shown(id), let n = store.note(id) else { return }
        goTo = OpenNote(note: n, page: Self.places[id])
    }

    private func close(_ id: UUID) {
        guard id == notes.first?.id else { tabs.removeAll { $0 == id }; return }
        // Açık sekme kapanınca komşusuna geçilir
        let list = visible.map(\.id), i = list.firstIndex(of: id) ?? 0
        guard let next = (list[(i + 1)...] + list[..<i].reversed()).first(where: { !shown($0) }) else {
            // Geriye yalnızca yandaki not kaldı: o tek başına kalır
            if notes.count > 1 { notes.removeAll { $0.id == id }; tabs.removeAll { $0 == id } }
            return
        }
        closing = id
        show(next)
    }
}

/// Odak modunda sekme çubuğu da gizlenir
private struct FocusKey: PreferenceKey {
    static var defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Aynı notun başka bir sayfası, yalnızca okumak için. Asıl taraftaki yazılar kısa bir gecikmeyle burada da görünür.
private struct ReferencePane: View {
    @StateObject private var model: EditorModel
    private let main: EditorModel
    let onGo: (Int) -> Void
    let onClose: () -> Void

    init(main: EditorModel, onGo: @escaping (Int) -> Void, onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: EditorModel(mirroring: main))
        self.main = main
        self.onGo = onGo
        self.onClose = onClose
    }

    var body: some View {
        ZStack(alignment: .top) {
            CanvasHost(model: model).ignoresSafeArea(.container)
            Color.clear.frame(height: 0).background(Color(.systemGray6).opacity(0.94).ignoresSafeArea(edges: .top))
            HStack(spacing: 0) {
                Button(action: onClose) { Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("Yandaki sayfayı kapat").accessibilityIdentifier("closeRef")
                Text("\(model.currentPage + 1) / \(model.note.pages.count) · salt okunur").font(.footnote.monospacedDigit()).lineLimit(1).accessibilityIdentifier("refPage")
                Button { onGo(model.currentPage) } label: { Image(systemName: "pencil.line").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("Bu sayfaya yaz").accessibilityIdentifier("goRef")
            }
            .buttonStyle(.plain).foregroundStyle(slate)
            .modifier(Floating())
            .padding(.top, 4)
        }
        // Bağlantı, yorum ve sözlük pencerelerini asıl taraf açar
        .onChange(of: model.openNote) { id in
            guard let id else { return }
            main.openPage = model.openPage
            main.openNote = id
            model.openNote = nil
            model.openPage = nil
        }
        .onChange(of: model.editingComment) { id in if let id { main.editingComment = id; model.editingComment = nil } }
        .onChange(of: model.lookup) { r in if let r { main.lookup = r; model.lookup = nil } }
    }
}

struct EditorView: View {
    @StateObject private var model: EditorModel
    @ObservedObject private var timer = StudyTimer.shared
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var phase
    @State private var showPages = false
    @State private var importer: Importer?
    @State private var showPhotos = false
    @State private var showScan = false
    @State private var showRename = false
    @State private var newTitle = ""
    @State private var comment = ""
    @State private var photo: PhotosPickerItem?
    @State private var share: ShareFile?
    @State private var sheet: EditorSheet?
    @State private var exporting = false
    @State private var showRef = false
    let other: UUID?
    /// Sekmeden istenen not
    let goTo: OpenNote?
    let onClose: () -> Void
    let onOpen: (UUID, Bool, UUID?) -> Void
    /// Not kapanırken kalınan sayfa
    let onLeave: (UUID) -> Void

    private enum Importer { case pdf, audio }

    init(note: Note, page: UUID?, store: Store, other: UUID?, goTo: OpenNote?, onClose: @escaping () -> Void, onOpen: @escaping (UUID, Bool, UUID?) -> Void, onLeave: @escaping (UUID) -> Void) {
        _model = StateObject(wrappedValue: EditorModel(note: note, startPage: page, store: store))
        self.other = other
        self.goTo = goTo
        self.onLeave = onLeave
        self.onClose = onClose
        self.onOpen = onOpen
    }

    var body: some View {
        HStack(spacing: 0) {
            editor
            if showRef {
                Rectangle().fill(Color(.separator)).frame(width: 1).ignoresSafeArea()
                ReferencePane(main: model) { model.controller?.scroll(toPage: $0) } onClose: { showRef = false }
            }
        }
        .preference(key: FocusKey.self, value: model.focus)
        .onChange(of: goTo?.id) { id in
            if let id { open(id, beside: false, page: goTo?.page) }
        }
    }

    private var editor: some View {
        GeometryReader { g in
            ZStack(alignment: .top) {
                CanvasHost(model: model).ignoresSafeArea(.container)
                if model.focus {
                    Button { model.focus = false } label: { barIcon("arrow.down.right.and.arrow.up.left") }.opacity(0.35).tint(slate)
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 12)
                        .accessibilityLabel("Odaktan çık").accessibilityIdentifier("exitFocus")
                } else {
                    // Durum çubuğunun arkası
                    Color.clear.frame(height: 0).background(Color(.systemGray6).opacity(0.94).ignoresSafeArea(edges: .top))
                    bars(g.size.width).padding(.horizontal, 12).padding(.top, 4)
                }
                VStack {
                    Spacer()
                    if model.isFresh, !model.zoomPanel { starter.padding(.bottom, 44) }
                }
                .ignoresSafeArea(.keyboard)
                if showPages {
                    Color.black.opacity(0.08).ignoresSafeArea().onTapGesture { showPages = false }
                    ContentPanel(model: model, other: other, templates: { sheet = .paper([.new]) }) { ids in
                        let pages = model.note.pages.indices.filter { ids.contains(model.note.pages[$0].id) }
                        export(0, PaperRenderer.Options(pages: pages))
                    } close: { showPages = false }
                        .frame(width: min(330, g.size.width - 40))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .transition(.move(edge: .trailing))
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: showPages)
        .animation(.easeOut(duration: 0.2), value: model.focus)
        .tint(accent)
        .onAppear { store.update(model.note.id) { $0.opened = Date() }; model.note.opened = Date() }
        .onChange(of: phase) { p in
            if p != .active { model.controller?.pullInk(); model.saveNow(); model.store.flush() }
        }
        .onChange(of: model.openNote) { id in
            guard let id else { return }
            let page = model.openPage
            model.openNote = nil
            model.openPage = nil
            // Kaynak zaten yanda açıksa o not sayfaya gider
            if id == other, let page { NotificationCenter.default.post(name: .showPage, object: id.uuidString + "/" + page.uuidString) } else { open(id, beside: false, page: page) }
        }
        .modifier(EditorAlerts(model: model, showRename: $showRename, title: $newTitle, comment: $comment))
        .sheet(item: $share) { ShareSheet(urls: $0.urls) }
        .sheet(item: $sheet) { s in sheetView(s).environmentObject(store) }
        .sheet(item: $model.lookup) { req in
            LookupSheet(request: req) { text in model.addStickyNote(text, on: req.pageID, at: req.point) }
        }
        .fileImporter(isPresented: Binding(get: { importer != nil }, set: { if !$0 { importer = nil } }), allowedContentTypes: importer == .audio ? [.audio] : [.pdf]) { [importer] r in
            guard case let .success(url) = r else { return }
            if importer == .audio { model.importAudio(url); return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            do { model.insertPDF(try Data(contentsOf: url)) } catch { model.alert = error.localizedDescription }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photo, matching: .images)
        .onChange(of: photo) { p in
            guard let p else { return }
            photo = nil
            Task {
                if let d = try? await p.loadTransferable(type: Data.self) { model.addImage(d) } else { model.alert = "Resim alınamadı." }
            }
        }
        .fullScreenCover(isPresented: $showScan) {
            DocScanner { data in
                showScan = false
                if let data { model.insertPDF(data) }
            }
            .ignoresSafeArea()
        }
    }

    private func open(_ id: UUID, beside: Bool, page: UUID? = nil) {
        guard id != model.note.id, id != other else { return }
        if !beside { leave() }
        onOpen(id, beside, page)
    }

    private func leave() {
        model.close()
        if model.note.pages.indices.contains(model.currentPage) { onLeave(model.note.pages[model.currentPage].id) }
    }

    // MARK: Pencereler

    @ViewBuilder private func sheetView(_ s: EditorSheet) -> some View {
        switch s {
        case let .graph(id):
            GraphEditor(start: model.item(id)?.graph ?? GraphSpec()) { g in
                if let id { model.edit(id) { $0.graph = g } } else {
                    var i = model.place(420, 320)
                    i.graph = g
                    model.add(i)
                }
            }
        case .web: WebClip { img, url in if let d = img.pngData() { model.addImage(d, width: 560, link: url) } }
        case .stickers: StickerSheet { model.addImage($0, width: $1) }
        case let .crop(id): if let i = model.item(id).flatMap(model.picture) { CropSheet(image: i) { model.replaceImage(id, with: $0, crop: $1) } }
        case .export: ExportSheet(count: model.note.pages.count, current: model.currentPage) { export($0, $1) }
        case .versions: VersionsSheet(list: store.versions(model.note.id)) { model.restoreVersion($0) }
        case .recordings: RecordingsSheet(model: model)
        case .cards: CardsFromNote(model: model)
        case let .paper(scopes): paperSheet(scopes)
        case let .notePicker(why):
            NotePicker(title: why == .link ? "Bağlanacak not" : why == .beside ? "Yanda aç" : "Yeni sekme", exclude: Set([model.note.id, other].compactMap { $0 })) { n in
                if why == .link { model.edit(model.selectedItem) { $0.link = "note:\(n.id.uuidString)" } } else { open(n.id, beside: why == .beside) }
            }
        }
    }

    // MARK: Yüzen çubuklar

    @ViewBuilder private func bars(_ w: CGFloat) -> some View {
        // Dar pencerede (bölünmüş ekran) araç kutusu alt satıra iner
        if w >= 780 {
            ZStack(alignment: .top) {
                HStack(alignment: .top) { backCard; Spacer(); sideCard }
                toolbox(min(560, w - 396))
            }
        } else {
            VStack(spacing: 8) {
                HStack(alignment: .top) { backCard; Spacer(); sideCard }
                toolbox(max(300, min(464, w - 24)))
            }
        }
    }

    private func toolbox(_ w: CGFloat) -> some View {
        Toolbox(model: model, audio: model.audio, sheet: $sheet, width: w) {
            Button { showPhotos = true } label: { Label("Fotoğraf", systemImage: "photo") }
            Button { importer = .pdf } label: { Label("PDF", systemImage: "doc.richtext") }
            if VNDocumentCameraViewController.isSupported {
                Button { showScan = true } label: { Label("Belge tara", systemImage: "doc.viewfinder") }
            }
            if !model.note.isBoard { Button { model.addPage() } label: { Label("Boş sayfa", systemImage: "doc.badge.plus") } }
            Section {
                Button { sheet = .graph(nil) } label: { Label("Grafik", systemImage: "function") }
                Button { sheet = .stickers } label: { Label("Çıkartma", systemImage: "face.smiling") }
                Button { sheet = .web } label: { Label("Web'den kırp", systemImage: "globe") }
                Button(action: addComment) { Label("Yorum", systemImage: "text.bubble") }
                Button { importer = .audio } label: { Label("Ses dosyası", systemImage: "waveform") }
                Button { model.paste() } label: { Label("Yapıştır", systemImage: "doc.on.clipboard") }
            }
        }
    }

    private func addComment() {
        var i = model.place(30, 30)
        i.comment = ""
        model.add(i)
        comment = ""
        model.editingComment = i.id
    }

    private var backCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { leave(); onClose() } label: { barIcon("arrow.left") }
                .accessibilityLabel("Notlara dön").accessibilityIdentifier("back")
                .tint(slate)
                .modifier(Floating())
            if timer.end != nil {
                Button { timer.stop() } label: {
                    Label(clock(timer.left), systemImage: timer.isBreak ? "cup.and.saucer.fill" : "timer").font(.footnote.bold().monospacedDigit())
                        .foregroundStyle(timer.isBreak ? .green : accent).padding(.horizontal, 10).frame(height: 32)
                }
                .buttonStyle(.plain).modifier(Floating()).accessibilityLabel("Sayacı durdur")
            }
        }
    }

    private func barIcon(_ n: String) -> some View {
        Image(systemName: n).font(.system(size: 18)).frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private var sideCard: some View {
        HStack(spacing: 0) {
            Button { model.undo() } label: { barIcon("arrow.uturn.backward") }
                .disabled(!model.canUndo).accessibilityLabel("Geri al").accessibilityIdentifier("undo").keyboardShortcut("z", modifiers: .command)
            Button { model.redo() } label: { barIcon("arrow.uturn.forward") }
                .disabled(!model.canRedo).accessibilityLabel("İleri al").accessibilityIdentifier("redo").keyboardShortcut("z", modifiers: [.command, .shift])
            if exporting { ProgressView().frame(width: 44, height: 44) } else { optionsMenu }
            Button { model.controller?.pullInk(); showPages.toggle() } label: { barIcon("doc.on.doc") }
                .accessibilityLabel("Sayfalar").accessibilityIdentifier("pages").keyboardShortcut("k", modifiers: .command)
        }
        .tint(slate)
        .modifier(Floating())
    }

    private var optionsMenu: some View {
        Menu {
            Section(model.note.title) {
                Button { newTitle = model.note.title; showRename = true } label: { Label("Yeniden adlandır", systemImage: "pencil") }
                Button { sheet = .export } label: { Label("Dışa aktar", systemImage: "square.and.arrow.up") }
                Button { model.note.favorite.toggle(); model.changed() } label: {
                    Label(model.note.favorite ? "Favoriden çıkar" : "Favorilere ekle", systemImage: model.note.favorite ? "star.slash" : "star")
                }
                Button { model.toggleBookmark(model.currentPage) } label: {
                    let on = model.note.pages.indices.contains(model.currentPage) && model.note.pages[model.currentPage].bookmarked == true
                    Label(on ? "Bu sayfanın yer imini kaldır" : "Bu sayfaya yer imi", systemImage: on ? "bookmark.slash" : "bookmark")
                }
            }
            Button { sheet = .paper(paperScopes) } label: { Label("Kâğıt ve renk", systemImage: "doc.plaintext") }
            if model.note.hasPDF, model.note.pages.indices.contains(model.currentPage) {
                Picker(selection: Binding(get: { model.note.effectivePDFTheme }, set: { model.setPDFTheme($0) })) {
                    ForEach(PDFTheme.allCases) { Text($0.title).tag($0) }
                } label: { Label("PDF görünümü", systemImage: "moon.stars") }
                    .pickerStyle(.menu)
                let all = Set(model.note.pages.map(\.id)), here: Set<UUID> = [model.note.pages[model.currentPage].id]
                Menu {
                    Button("Bütün sayfalarda aç") { model.setMargin(0.4, pages: all) }
                    Button("Yalnızca bu sayfada aç") { model.setMargin(0.4, pages: here) }.disabled(model.note.pages[model.currentPage].pdf == nil)
                    Button("Geniş aç") { model.setMargin(0.8, pages: all) }
                    if model.note.pages.contains(where: { $0.margin != nil }) { Button("Kaldır") { model.setMargin(0, pages: all) } }
                } label: { Label("PDF kenarında yazı alanı", systemImage: "rectangle.righthalf.inset.filled") }
            }
            Menu {
                Button { model.controller?.fitWidth() } label: { Label("Genişliğe sığdır", systemImage: "arrow.left.and.right") }
                Toggle("Sayfa sayfa kaydır", isOn: Binding(get: { model.note.snapPages == true }, set: { model.note.snapPages = $0 ? true : nil; model.changed() }))
                if !model.note.isBoard, model.note.pages.indices.contains(model.currentPage) {
                    Button { model.turnPages([model.note.pages[model.currentPage].id]) } label: { Label("Bu sayfayı sağa döndür", systemImage: "rotate.right") }
                }
                Button { model.focus = true } label: { Label("Odak modu", systemImage: "arrow.up.left.and.arrow.down.right") }
            } label: { Label("Görünüm", systemImage: "eye") }
            Menu {
                Button { sheet = .notePicker(.switchTo) } label: { Label("Yeni sekmede not aç", systemImage: "plus.rectangle.on.rectangle") }
                if other == nil, !showRef {
                    Button { model.controller?.pullInk(); showRef = true } label: { Label("Bu notu yanda da aç", systemImage: "doc.on.doc") }
                }
                if other == nil, !showRef { Button { sheet = .notePicker(.beside) } label: { Label("Yanda ikinci not aç", systemImage: "rectangle.split.2x1") } }
            } label: { Label("Notlar", systemImage: "rectangle.stack") }
            Menu {
                Button { sheet = .cards } label: { Label("Kart hazırla", systemImage: "rectangle.on.rectangle.angled") }
                Button { Speaker.shared.toggle(model.pageText(model.currentPage)) } label: { Label("Sayfayı sesli oku / durdur", systemImage: "speaker.wave.2") }
                Menu("Çalışma sayacı") {
                    ForEach([15.0, 25, 45, 60], id: \.self) { m in Button("\(Int(m)) dakika") { timer.start(minutes: m) } }
                    if timer.end != nil { Button("Durdur", role: .destructive) { timer.stop() } }
                }
            } label: { Label("Çalışma", systemImage: "graduationcap") }
            Button { sheet = .recordings } label: { Label("Ses kayıtları ve döküm", systemImage: "waveform") }
            Button { model.controller?.pullInk(); model.saveNow(); sheet = .versions } label: { Label("Sürüm geçmişi", systemImage: "clock.arrow.circlepath") }
        } label: { barIcon("ellipsis.circle") }
            .accessibilityLabel("Not seçenekleri").accessibilityIdentifier("more")
    }

    private func paperSheet(_ scopes: [PaperGallery.Scope]) -> some View {
        let page = model.note.pages[min(model.currentPage, model.note.pages.count - 1)], whole = scopes.first == .note
        let kind = page.pdf == nil ? page.kind : PaperKind.lined
        return PaperGallery(scopes: scopes, kind: kind, hex: whole ? model.note.paper.hex : model.note.paper(for: page, themed: false).hex,
                            size: PageSize.allCases.first { $0 != .board && abs($0.aspect - page.aspect) < 0.01 } ?? .a4,
                            board: model.note.isBoard, dark: model.note.paper.isDark, hasPDF: model.note.hasPDF, sizing: model.isFresh || scopes == [.new]) { p in
            switch p.scope {
            case .page: model.setPaper(style: p.kind, hex: p.hex, only: model.currentPage)
            case .new: model.addPage(scopes == [.new] ? p.size : nil, style: p.kind, hex: p.hex == model.note.paper.hex ? nil : p.hex)
            default: model.setPaper(style: p.kind, hex: p.hex, size: model.isFresh ? p.size : nil)
            }
        }
    }

    /// Açık notta kâğıdın uygulanabileceği yerler; PDF sayfasının kâğıdı değişmez
    private var paperScopes: [PaperGallery.Scope] {
        if model.note.isBoard { return [.note] }
        guard model.note.pages.indices.contains(model.currentPage) else { return [.note] }
        if model.note.pages[model.currentPage].pdf != nil { return [.new, .note] }
        return model.isFresh ? [.note] : [.page, .note, .new]
    }

    /// Boş notun altındaki hızlı başlangıç satırı
    private var starter: some View {
        HStack(spacing: 24) {
            start("Çizgili", "text.justify") { model.setPaper(style: .lined) }
            start("Kareli", "squareshape.split.3x3") { model.setPaper(style: .grid) }
            start("Noktalı", "circle.grid.3x3") { model.setPaper(style: .dotted) }
            Divider().frame(height: 26)
            start("İçe aktar", "square.and.arrow.down") { importer = .pdf }
            if VNDocumentCameraViewController.isSupported { start("Tara", "doc.viewfinder") { showScan = true } }
            start("Şablonlar", "doc.text.image") { sheet = .paper([.note]) }.accessibilityIdentifier("templates")
        }
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(slate)
        .tint(slate)
        .lineLimit(1)
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Color(model.note.paper.background).opacity(0.9), in: Capsule())
        .environment(\.colorScheme, model.note.paper.isDark ? .dark : .light)
    }

    private func start(_ t: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Label(t, systemImage: icon) }.buttonStyle(.plain)
    }

    private func export(_ kind: Int, _ o: PaperRenderer.Options) {
        model.controller?.pullInk()
        exporting = true
        let r = PaperRenderer(note: model.note, dir: model.dir), ink = model.drawing
        Task {
            do {
                switch kind {
                case 0: share = ShareFile(url: try await Task.detached { try r.exportPDF(drawing: ink, options: o) }.value)
                case 1: share = ShareFile(urls: try await Task.detached { try r.exportImages(drawing: ink, options: o) }.value)
                default:
                    let t = (o.pages ?? r.exportPages(drawing: ink)).map { model.pageText($0) }.joined(separator: "\n\n---\n\n")
                    let u = try r.exportFile("txt")
                    try t.write(to: u, atomically: true, encoding: .utf8)
                    share = ShareFile(url: u)
                }
            } catch { model.alert = "Dışa aktarılamadı: \(error.localizedDescription)" }
            exporting = false
        }
    }
}

private struct EditorAlerts: ViewModifier {
    @ObservedObject var model: EditorModel
    @Binding var showRename: Bool
    @Binding var title: String
    @Binding var comment: String

    func body(content: Content) -> some View {
        content
            .alert("Notu yeniden adlandır", isPresented: $showRename) {
                TextField("Başlık", text: $title)
                Button("Kaydet") {
                    let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { model.note.title = t; model.changed() }
                }
                Button("Vazgeç", role: .cancel) {}
            }
            .alert("Yorum", isPresented: Binding(get: { model.editingComment != nil }, set: { if !$0 { model.editingComment = nil } })) {
                TextField("Yorum yaz", text: $comment)
                let id = model.editingComment
                let old = model.item(id)
                if model.readOnly == false {
                    Button("Kaydet") { if comment.isEmpty { if let id { model.deleteItem(id) } } else { model.edit(id) { $0.comment = comment } } }
                    if old?.comment?.isEmpty == false {
                        Button(old?.resolved == true ? "Yeniden aç" : "Çözüldü") { model.edit(id) { $0.resolved = $0.resolved == true ? nil : true; $0.comment = comment } }
                        Button("Sil", role: .destructive) { if let id { model.deleteItem(id) } }
                    }
                }
                Button("Vazgeç", role: .cancel) { if old?.comment?.isEmpty == true, let id { model.deleteItem(id) } }
            }
            .onChange(of: model.editingComment) { id in if let id { comment = model.item(id)?.comment ?? "" } }
            // Kaydetme sorunu not açıkken de görünmeli
            .onReceive(model.store.$error) { e in
                guard let e, !model.isMirror else { return }
                DispatchQueue.main.async { model.alert = e; model.store.error = nil }
            }
            .alert("Fire Check", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {
                Button("Tamam", role: .cancel) {}
            } message: { Text(model.alert ?? "") }
            // Yandaki notta bir alıntının kaynağına dokunuldu
            .onReceive(NotificationCenter.default.publisher(for: .showPage)) { (n: Notification) in
                let target = n.object as? String ?? "", me = model.note.id.uuidString
                if let i = model.note.pages.firstIndex(where: { target == me + "/" + $0.id.uuidString }) { model.controller?.scroll(toPage: i) }
            }
    }
}

/// Kalem ucunu gösteren dalga
struct Squiggle: Shape {
    var thick: Bool
    func path(in r: CGRect) -> Path {
        let n = 40
        func pt(_ i: Int, _ s: CGFloat) -> CGPoint {
            let t = CGFloat(i) / CGFloat(n)
            let w = thick ? 0.6 + 2.6 * sin(t * .pi) : 1
            return CGPoint(x: r.minX + r.width * t, y: r.midY - sin(t * 2 * .pi) * r.height * 0.32 + s * w)
        }
        var p = Path()
        p.move(to: pt(0, -1))
        for i in 1...n { p.addLine(to: pt(i, -1)) }
        for i in (0...n).reversed() { p.addLine(to: pt(i, 1)) }
        p.closeSubpath()
        return p
    }
}

struct ColorPanel: UIViewControllerRepresentable {
    let hex: String
    let onPick: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let c = UIColorPickerViewController()
        c.supportsAlpha = false
        c.selectedColor = UIColor(hex: hex)
        c.delegate = context.coordinator
        context.coordinator.onPick = onPick
        return c
    }
    func updateUIViewController(_ c: UIColorPickerViewController, context: Context) { context.coordinator.onPick = onPick }

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        var onPick: (String) -> Void = { _ in }
        func colorPickerViewController(_ c: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
            if !continuously { onPick(color.hex) }
        }
    }
}

struct PageThumb: View {
    @ObservedObject var model: EditorModel
    let index: Int
    let page: Page
    @State private var image: UIImage?

    private var key: String {
        let itemCount = model.note.items.filter { $0.pageID == page.id }.count
        return "\(page.id)-\(page.margin ?? 0)-\(page.turn ?? 0)-\(model.pageInkVersion[page.id, default: 0])-\(itemCount)-\(model.note.effectivePDFTheme.rawValue)-\(model.note.paper(for: page).hex)-\(page.kind.rawValue)-\(page.aspect)"
    }

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable() } else { Color(.tertiarySystemFill) }
        }
        .frame(width: 170, height: min(260, 170 * page.aspect))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.primary.opacity(0.15)))
        .task(id: key) {
            let note = model.note, dir = model.dir
            guard let i = model.pageIndex(for: page.id) else { return }
            let localInk = model.pageDrawing(at: i, local: true)
            image = await Task.detached { PaperRenderer(note: note, dir: dir).image(page: i, drawing: PKDrawing(), width: 340, localInk: localInk) }.value
        }
    }
}

// MARK: Sistem sayfaları

struct ShareFile: Identifiable { let id = UUID(); let urls: [URL]; init(url: URL) { urls = [url] }; init(urls: [URL]) { self.urls = urls } }

struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

/// Kamerayla belge tarar, sonucu PDF olarak verir (iptalde nil)
struct DocScanner: UIViewControllerRepresentable {
    let done: (Data?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let c = VNDocumentCameraViewController()
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: (Data?) -> Void
        init(done: @escaping (Data?) -> Void) { self.done = done }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done(nil) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { done(nil) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            done(UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in
                for i in 0..<scan.pageCount {
                    autoreleasepool {
                        let img = scan.imageOfPage(at: i)
                        let r = CGRect(x: 0, y: 0, width: 595, height: 595 * img.size.height / max(1, img.size.width))
                        // JPEG'e çevirmek PDF'i kat kat küçültür
                        let small = img.jpegData(compressionQuality: 0.7).flatMap(UIImage.init(data:)) ?? img
                        c.beginPage(withBounds: r, pageInfo: [:])
                        small.draw(in: r)
                    }
                }
            })
        }
    }
}
