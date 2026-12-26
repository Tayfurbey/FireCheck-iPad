import SwiftUI
import UniformTypeIdentifiers

enum Shelf: Hashable {
    case notes, folder(UUID), trash
}

enum NoteTab: String, CaseIterable, Identifiable {
    case all, recent, favorites, unfiled
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: return "Tüm notlar"
        case .recent: return "Son kullanılan"
        case .favorites: return "Favoriler"
        case .unfiled: return "Klasörsüz"
        }
    }
}

struct OpenNote: Identifiable {
    let note: Note
    var page: UUID?
    var id: UUID { note.id }
}

enum SortMode: String, CaseIterable, Identifiable {
    case modified, created, title
    var id: String { rawValue }
    var label: String { self == .modified ? "Değiştirme tarihi" : self == .created ? "Oluşturma tarihi" : "Ad" }
}

struct LibraryView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var phase
    @State private var shelf: Shelf? = .notes
    @State private var tab: NoteTab = .all
    @State private var open: OpenNote?
    @State private var query = ""
    @State private var importing = false
    @State private var settings = false
    @State private var decks = false
    @State private var selecting = false
    @State private var chosen: Set<UUID> = []
    @State private var newParent: UUID?
    @AppStorage("theme") private var theme = 0
    @State private var drawer = false
    @State private var rename: Note?
    @State private var folderEdit: Folder?
    @State private var folderDelete: Folder?
    @State private var newFolder = false
    @State private var text = ""
    @State private var purge: [UUID] = []
    @State private var wasInBackground = false
    @AppStorage("sort") private var sort: SortMode = .modified
    @AppStorage("asList") private var asList = false
    @AppStorage("paper") private var paper: PaperKind = .lined
    @AppStorage("paperColor") private var paperColor: PaperColor = .white
    @AppStorage("paperHex") private var paperHex = ""
    @State private var templates = false
    @State private var picked: PaperGallery.Pick?

    static let folderColors = ["#1F6FEB", "#12A06E", "#C2185B", "#E8552B", "#7A3FF2", "#C98A04", "#0F766E", "#4B5563"]

    var body: some View {
        GeometryReader { g in
            // Yatayda kenar çubuğu sabit, dikeyde düğmeyle açılır
            let wide = g.size.width > 900
            HStack(spacing: 0) {
                if wide { sidebar.frame(width: 300) }
                content(wide: wide)
            }
            .overlay(alignment: .leading) {
                if drawer, !wide {
                    ZStack(alignment: .leading) {
                        Color.black.opacity(0.2).ignoresSafeArea().onTapGesture { drawer = false }
                        sidebar.frame(width: 300).compositingGroup().shadow(radius: 14).transition(.move(edge: .leading))
                    }
                }
            }
            .animation(.easeOut(duration: 0.2), value: drawer)
        }
        .tint(accent)
        .fullScreenCover(item: $open) { o in
            EditorHost(first: o) { open = nil }.environmentObject(store)
        }
        .sheet(isPresented: $decks) { DecksView().environmentObject(store) }
        .preferredColorScheme(theme == 1 ? .light : theme == 2 ? .dark : nil)
        // Not, pencere kapandıktan sonra açılır; ikisi aynı anda sunulamaz
        .sheet(isPresented: $templates, onDismiss: { if let p = picked { picked = nil; create(p.size, p) } }) {
            PaperGallery(scopes: [.create], kind: paper, hex: paperHex.isEmpty ? paperColor.background.hex : paperHex, sizing: true) { picked = $0 }
        }
        .sheet(isPresented: $settings) { SettingsView().environmentObject(store) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .plainText, UTType(filenameExtension: "md") ?? .plainText], allowsMultipleSelection: true) { r in
            guard case let .success(urls) = r else { return }
            let notes = urls.compactMap { u in u.pathExtension.lowercased() == "pdf" ? store.importPDF(from: u, folder: currentFolder) : store.importText(from: u, folder: currentFolder) }
            if notes.count == 1, urls.count == 1 { open = OpenNote(note: notes[0]) }
        }
        .onOpenURL { url in
            guard open == nil else { store.error = "Önce açık notu kapat, sonra PDF'i yeniden gönder."; return }
            if let n = store.importPDF(from: url, folder: nil) { open = OpenNote(note: n) }
        }
        .onChange(of: phase) { p in
            // Dosyalar uygulamasından geri yüklenen notlar görünsün
            if p == .background { wasInBackground = true; store.lockAll() }
            if p == .active { Task { try? await Task.sleep(nanoseconds: 3_000_000_000); await AutoBackup.shared.run(store) } }
            if p == .active, UserDefaults.standard.bool(forKey: "intentNewNote") {
                UserDefaults.standard.set(false, forKey: "intentNewNote")
                if open == nil { create() }
            }
            if p == .active, wasInBackground, open == nil { store.reload(); wasInBackground = false }
        }
        .onChange(of: shelf) { _ in drawer = false; selecting = false; chosen = [] }
        .modifier(Dialogs(rename: $rename, folderEdit: $folderEdit, folderDelete: $folderDelete, newFolder: $newFolder, parent: $newParent,
                          text: $text, purge: $purge, shelf: $shelf))
        .alert("Fire Check", isPresented: Binding(get: { store.error != nil && open == nil && !settings }, set: { if !$0 { store.error = nil } })) {
            Button("Tamam", role: .cancel) {}
        } message: { Text(store.error ?? "") }
    }

    private var currentFolder: UUID? { if case let .folder(id) = shelf { return id } else { return nil } }

    // MARK: Kenar çubuğu

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Button { settings = true } label: { Image(systemName: "gearshape").font(.system(size: 21)).frame(width: 40, height: 40) }
                    .tint(slate).accessibilityLabel("Ayarlar").accessibilityIdentifier("settings")
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(slate)
                    TextField("Ara", text: $query).autocorrectionDisabled().accessibilityIdentifier("search")
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.accessibilityLabel("Aramayı temizle")
                    }
                }
                .padding(.horizontal, 12).frame(height: 42)
                .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color(.systemGray4)))
                .padding(.bottom, 14)

                place(.notes, "Notlar", "book.closed", count: store.notes.filter { $0.trashedAt == nil }.count)
                Button { decks = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "rectangle.on.rectangle.angled").frame(width: 24)
                        Text("Çalışma kartları")
                        Spacer()
                        let n = store.decks.reduce(0) { $0 + $1.due.count }
                        if n > 0 { Text("\(n)").font(.system(size: 14, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 2).background(accent, in: Capsule()) }
                    }
                    .font(.system(size: 18)).foregroundStyle(slate).padding(.horizontal, 10).frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("decks")
                place(.trash, "Son silinenler", "trash", count: store.notes.filter { $0.trashedAt != nil }.count)

                HStack {
                    Text("Klasörler").font(.system(size: 16, weight: .bold)).foregroundStyle(slate.opacity(0.8))
                    Spacer()
                    Button { text = ""; newParent = nil; newFolder = true } label: { Image(systemName: "plus").frame(width: 40, height: 40).contentShape(Rectangle()) }
                        .tint(slate).accessibilityLabel("Yeni klasör").accessibilityIdentifier("newFolder")
                }
                .padding(.leading, 8).padding(.top, 14)
                ForEach(store.folderTree, id: \.folder.id) { f in folderRow(f.folder).padding(.leading, CGFloat(f.depth) * 18) }
            }
            .padding(14)
        }
        .background(Color(.systemGray6).ignoresSafeArea())
    }

    private func place(_ s: Shelf, _ t: String, _ icon: String, count: Int) -> some View {
        Button { shelf = s } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 24)
                Text(t)
                Spacer()
                if count > 0 { Text("\(count)").font(.system(size: 16, weight: .semibold)) }
            }
            .font(.system(size: 18, weight: shelf == s ? .bold : .regular))
            .foregroundStyle(shelf == s ? Color.primary : slate)
            .padding(.horizontal, 10).frame(height: 44)
            .background(shelf == s ? Color(.systemGray4).opacity(0.55) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(shelf == s ? .isSelected : [])
    }

    private func folderRow(_ f: Folder) -> some View {
        let c = Color(UIColor(hex: f.colorHex)), on = shelf == .folder(f.id)
        let locked = store.isLocked(f.id), family = store.family(f.id)
        return Button {
            if locked { Task { if await store.unlock(f.id) { shelf = .folder(f.id) } } } else { shelf = .folder(f.id) }
        } label: {
            HStack(spacing: 13) {
                if f.locked == true { Image(systemName: locked ? "lock.fill" : "lock.open").foregroundStyle(c).frame(width: 16) } else { Circle().fill(c).frame(width: 16, height: 16) }
                Text(f.name).lineLimit(1)
                Spacer()
                Text(locked ? "" : "\(store.notes.filter { n in n.trashedAt == nil && n.folderID.map(family.contains) == true }.count)").foregroundStyle(.secondary)
            }
            .font(.system(size: 17, weight: on ? .bold : .regular))
            .padding(.horizontal, 14).frame(height: 44)
            .background(c.opacity(on ? 0.42 : 0.22), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { text = f.name; folderEdit = f } label: { Label("Yeniden adlandır", systemImage: "pencil") }
            Button { text = ""; newParent = f.id; newFolder = true } label: { Label("Alt klasör ekle", systemImage: "folder.badge.plus") }
            Menu {
                if f.parentID != nil { Button("En üst düzey") { setFolder(f) { $0.parentID = nil } } }
                ForEach(store.folders.filter { !family.contains($0.id) && $0.id != f.parentID }) { p in Button(p.name) { setFolder(f) { $0.parentID = p.id } } }
            } label: { Label("Klasörü taşı", systemImage: "folder") }
            if !locked {
                Button {
                    // Kilidi kaldırmak da kimlik ister
                    if f.locked == true { Task { store.lockAll(); if await store.unlock(f.id) { setFolder(f) { $0.locked = nil } } } } else { setFolder(f) { $0.locked = true }; if shelf == .folder(f.id) { shelf = .notes } }
                } label: { Label(f.locked == true ? "Kilidi kaldır" : "Face ID ile kilitle", systemImage: f.locked == true ? "lock.open" : "lock") }
            }
            Button { recolor(f) } label: { Label("Rengi değiştir", systemImage: "paintpalette") }
            if let i = store.folders.firstIndex(of: f), let j = store.folders[..<i].lastIndex(where: { $0.parentID == f.parentID }) {
                Button { store.folders.swapAt(i, j) } label: { Label("Yukarı taşı", systemImage: "arrow.up") }
            }
            if !locked { Button(role: .destructive) { folderDelete = f } label: { Label("Klasörü sil", systemImage: "trash") } }
        }
    }

    private func setFolder(_ f: Folder, _ change: (inout Folder) -> Void) {
        if let i = store.folders.firstIndex(where: { $0.id == f.id }) { change(&store.folders[i]) }
    }

    private func recolor(_ f: Folder) {
        guard let i = store.folders.firstIndex(of: f) else { return }
        let c = Self.folderColors, k = c.firstIndex(of: f.colorHex) ?? -1
        store.folders[i].colorHex = c[(k + 1) % c.count]
    }

    // MARK: Notlar

    private var rows: [(note: Note, hit: Store.Hit)] {
        var family: Set<UUID> = []
        if case let .folder(id) = shelf { family = store.family(id) }
        return store.notes.filter { n in
            if store.isLocked(n.folderID) { return false }
            switch shelf ?? .notes {
            case .folder: return n.trashedAt == nil && n.folderID.map(family.contains) == true
            case .trash: return n.trashedAt != nil
            case .notes:
                guard n.trashedAt == nil else { return false }
                switch tab {
                case .all: return true
                case .recent: return max(n.modified, n.opened ?? .distantPast) > Date().addingTimeInterval(-7 * 86400)
                case .favorites: return n.favorite
                case .unfiled: return n.folderID == nil
                }
            }
        }
        .sorted {
            if shelf == .notes, tab == .recent { return max($0.modified, $0.opened ?? .distantPast) > max($1.modified, $1.opened ?? .distantPast) }
            switch sort {
            case .modified: return $0.modified > $1.modified
            case .created: return $0.created > $1.created
            case .title: return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
        }
        .compactMap { n in store.match(n, query).map { (n, $0) } }
    }

    private var heading: String {
        switch shelf ?? .notes {
        case .notes: return tab.label
        case let .folder(id): return store.folders.first { $0.id == id }?.name ?? "Klasör"
        case .trash: return "Son silinenler"
        }
    }

    private func content(wide: Bool) -> some View {
        let list = rows
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if !wide {
                    Button { drawer = true } label: { Image(systemName: "sidebar.left").font(.system(size: 20)).frame(width: 40, height: 40) }
                        .tint(slate).accessibilityLabel("Kenar çubuğu").accessibilityIdentifier("drawer")
                }
                Spacer()
                if selecting {
                    bulkBar(list.map(\.note.id))
                } else if shelf == .trash {
                    Button("Tümünü sil", role: .destructive) { purge = list.map(\.note.id) }.disabled(list.isEmpty)
                } else {
                    Menu {
                        Picker("Görünüm", selection: $asList) {
                            Label("Izgara", systemImage: "square.grid.2x2").tag(false)
                            Label("Liste", systemImage: "list.bullet").tag(true)
                        }
                        Picker("Sırala", selection: $sort) { ForEach(SortMode.allCases) { Text($0.label).tag($0) } }
                        Button { importing = true } label: { Label("PDF, metin ya da Markdown aç", systemImage: "square.and.arrow.down") }
                        Button { selecting = true } label: { Label("Birden çok not seç", systemImage: "checkmark.circle") }.disabled(list.isEmpty)
                    } label: { Image(systemName: "ellipsis.circle").font(.system(size: 22)).frame(width: 40, height: 40) }
                        .tint(slate).accessibilityLabel("Görünüm ve sıralama").accessibilityIdentifier("libraryMenu")
                    Menu {
                        Button { templates = true } label: { Label("Şablondan…", systemImage: "doc.text.image") }.accessibilityIdentifier("newFromTemplate")
                        ForEach(PageSize.allCases) { s in Button { create(s) } label: { Label(s.title, systemImage: s == .board ? "rectangle.dashed" : s == .square ? "square" : s.aspect > 1 ? "rectangle.portrait" : "rectangle") } }
                    } label: { Image(systemName: "chevron.down").font(.system(size: 14, weight: .bold)).frame(width: 34, height: 40) }
                        .tint(slate).accessibilityLabel("Yeni not türü").accessibilityIdentifier("newKind")
                    Button { create() } label: {
                        Label("Yeni", systemImage: "plus").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 18).frame(height: 40)
                            .background(accent, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("newNote").keyboardShortcut("n", modifiers: .command)
                }
            }
            .padding(.horizontal, 22).padding(.top, 8)
            Text(heading).font(.system(size: 34, weight: .black)).lineLimit(1).padding(.horizontal, 26).padding(.top, 4)
            if shelf == .notes { tabs.padding(.horizontal, 26).padding(.top, 8) }
            ScrollView {
                if list.isEmpty { empty } else if asList {
                    LazyVStack(spacing: 10) { ForEach(list, id: \.note.id) { row in entry(row) } }.padding(26)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 280), spacing: 24, alignment: .top)], spacing: 24) {
                        ForEach(list, id: \.note.id) { row in entry(row) }
                    }
                    .padding(26)
                }
            }
        }
        .background(Color(UIColor { $0.userInterfaceStyle == .dark ? .black : UIColor(hex: "#FBFBFC") }).ignoresSafeArea())
    }

    private func entry(_ row: (note: Note, hit: Store.Hit)) -> some View {
        Button {
            if selecting { if chosen.remove(row.note.id) == nil { chosen.insert(row.note.id) } } else if row.note.trashedAt == nil { open = OpenNote(note: row.note, page: row.hit.pageID) }
        } label: { NoteCard(note: row.note, snippet: row.hit.snippet, folder: store.folders.first { $0.id == row.note.folderID }, asList: asList) }
            .buttonStyle(.plain)
            .overlay(alignment: .topLeading) {
                if selecting { Image(systemName: chosen.contains(row.note.id) ? "checkmark.circle.fill" : "circle").font(.title).foregroundStyle(accent).background(Circle().fill(.white)).padding(8).allowsHitTesting(false) }
            }
            .contextMenu { menu(row.note) }
            .accessibilityIdentifier("note")
    }

    private var tabs: some View {
        HStack(spacing: 22) {
            ForEach(NoteTab.allCases) { t in
                Button { tab = t } label: {
                    Text(t.label).font(.system(size: 16, weight: .bold))
                        .foregroundStyle(tab == t ? Color.primary : slate.opacity(0.6))
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) { if tab == t { Capsule().fill(accent).frame(height: 3) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == t ? .isSelected : [])
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: query.isEmpty ? "square.and.pencil" : "magnifyingglass").font(.system(size: 42)).foregroundStyle(slate.opacity(0.5))
            Text(!query.isEmpty ? "“\(query)” bulunamadı" : shelf == .trash ? "Silinmiş not yok" : "Burada henüz not yok")
                .font(.title3.weight(.semibold))
            if query.isEmpty, shelf != .trash { Text("Başlamak için Yeni'ye dokun.").foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity).padding(.top, 150)
    }

    @ViewBuilder private func bulkBar(_ all: [UUID]) -> some View {
        Text("\(chosen.count) seçili").foregroundStyle(.secondary)
        Button("Hepsi") { chosen = chosen.count == all.count ? [] : Set(all) }
        Menu {
            Button("Klasörsüz") { bulk { $0.folderID = nil } }
            ForEach(store.folderTree, id: \.folder.id) { f in Button(f.folder.name) { bulk { $0.folderID = f.folder.id } } }
        } label: { Image(systemName: "folder").frame(width: 40, height: 40) }.disabled(chosen.isEmpty).accessibilityLabel("Seçilenleri taşı")
        Button { bulk { $0.favorite = true } } label: { Image(systemName: "star").frame(width: 40, height: 40) }.disabled(chosen.isEmpty).accessibilityLabel("Seçilenleri favorilere ekle")
        Button { bulk { $0.trashedAt = Date() } } label: { Image(systemName: "trash").frame(width: 40, height: 40) }.disabled(chosen.isEmpty).accessibilityLabel("Seçilenleri sil")
        Button("Bitti") { selecting = false; chosen = [] }.bold()
    }

    private func bulk(_ change: (inout Note) -> Void) {
        for id in chosen { store.update(id, change) }
        chosen = []
        selecting = false
    }

    private func create(_ size: PageSize = .a4, _ pick: PaperGallery.Pick? = nil) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM HH.mm"
        open = OpenNote(note: store.createNote(title: "Not \(f.string(from: Date()))", folder: currentFolder, style: pick?.kind ?? (size == .board ? .dotted : paper), color: paperColor, hex: pick?.hex ?? (paperHex.isEmpty ? nil : paperHex), size: size))
    }

    @ViewBuilder private func menu(_ n: Note) -> some View {
        if n.trashedAt != nil {
            Button { store.update(n.id) { $0.trashedAt = nil } } label: { Label("Geri yükle", systemImage: "arrow.uturn.backward") }
            Button(role: .destructive) { purge = [n.id] } label: { Label("Kalıcı sil", systemImage: "trash") }
        } else {
            Button { store.update(n.id) { $0.favorite.toggle() } } label: {
                Label(n.favorite ? "Favoriden çıkar" : "Favorilere ekle", systemImage: n.favorite ? "star.slash" : "star")
            }
            Button { text = n.title; rename = n } label: { Label("Yeniden adlandır", systemImage: "pencil") }
            Menu {
                Button("Klasörsüz") { store.update(n.id) { $0.folderID = nil } }
                ForEach(store.folderTree, id: \.folder.id) { f in Button(String(repeating: "   ", count: f.depth) + f.folder.name) { store.update(n.id) { $0.folderID = f.folder.id } } }
            } label: { Label("Taşı", systemImage: "folder") }
            Menu {
                Button("İlk sayfa") { store.update(n.id) { $0.cover = nil } }
                ForEach(Array(Self.folderColors.enumerated()), id: \.offset) { i, h in
                    Button { store.update(n.id) { $0.cover = h } } label: { Label { Text("Renk \(i + 1)") } icon: { Image(uiImage: UIImage(systemName: "book.closed.fill")!.withTintColor(UIColor(hex: h), renderingMode: .alwaysOriginal)) } }
                }
            } label: { Label("Kapak", systemImage: "book.closed") }
            Button { store.duplicate(n) } label: { Label("Çoğalt", systemImage: "plus.square.on.square") }
            Button(role: .destructive) { store.update(n.id) { $0.trashedAt = Date() } } label: { Label("Sil", systemImage: "trash") }
        }
    }
}

// MARK: Ayarlar

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("paper") private var paper: PaperKind = .lined
    @AppStorage("paperColor") private var paperColor: PaperColor = .white
    @AppStorage("paperHex") private var paperHex = ""
    @State private var templates = false
    @AppStorage("theme") private var theme = 0
    @State private var tools = ToolSettings.load()
    @State private var share: ShareFile?

    var body: some View {
        NavigationStack {
            Form {
                Section("Yeni notlar") {
                    Button { templates = true } label: {
                        HStack(spacing: 12) {
                            Text("Kâğıt").foregroundStyle(Color.primary)
                            Spacer()
                            Text(paper.title).foregroundStyle(.secondary)
                            PaperPreview(kind: paper, hex: standardHex, aspect: Layout.a4Aspect).frame(width: 34)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.2)))
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("defaultPaper")
                }
                Section("Görünüm") {
                    Picker("Tema", selection: $theme) { Text("Sistem").tag(0); Text("Açık").tag(1); Text("Koyu").tag(2) }
                    NavigationLink("Araç kutusunu düzenle") { ToolbarEditor(tools: $tools) }
                }
                Section("Hareketler") {
                    LabeledContent("İki parmakla dokun", value: "Geri al")
                    LabeledContent("Üç parmakla dokun", value: "İleri al")
                    LabeledContent("Dört parmakla dokun", value: "Odak modu")
                    LabeledContent("Kaleme iki kez dokun", value: "Silgi")
                    LabeledContent("Pencil Pro'yu sık", value: "Geri al")
                }
                Section("El yazısı ve çizim") {
                    Toggle("Parmakla çiz", isOn: $tools.fingerDraws)
                    Toggle("Kalem bekleyince şekli düzelt", isOn: $tools.snapShapes)
                    if tools.snapShapes { Picker("Bekleme süresi", selection: $tools.holdTime) { Text("Kısa").tag(0.3); Text("Normal").tag(0.45); Text("Uzun").tag(0.8) } }
                    Toggle("Karalayarak sil", isOn: $tools.scribbleErase)
                    Toggle("Taşırken hizala", isOn: $tools.guides)
                    Picker("Yazıyı yumuşat", selection: $tools.smoothing) { Text("Kapalı").tag(0); Text("Orta").tag(1); Text("Yüksek").tag(2) }
                }
                Section {
                    NavigationLink { BackupView(share: $share) } label: {
                        LabeledContent("Yedek ve geri yükleme") { Text(AutoBackup.shared.failure != nil ? "Sorun var" : AutoBackup.shared.isOn ? "Günlük" : "Kapalı") }
                    }.accessibilityIdentifier("backup")
                }
                Section("İstatistik") {
                    let live = store.notes.filter { $0.trashedAt == nil }
                    LabeledContent("Not", value: "\(live.count)")
                    LabeledContent("Sayfa", value: "\(live.reduce(0) { $0 + $1.pages.count })")
                    LabeledContent("Ses kaydı", value: clock(live.flatMap(\.recordings).reduce(0) { $0 + $1.duration }))
                    LabeledContent("Sayaçla çalışma", value: "\(Int(StudyTimer.total)) dakika")
                }
                Section("Hakkında") {
                    if let s = Signing.summary { Text(s).foregroundStyle(Signing.warning == nil ? Color.primary : .red) }
                    if store.damaged > 0 { Text("\(store.damaged) not klasörü okunamadı; dosyalarına dokunulmadı.") }
                    LabeledContent("Sürüm", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                }
            }
            .navigationTitle("Ayarlar").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } } }
            .onChange(of: tools) { $0.store() }
            .sheet(item: $share) { ShareSheet(urls: $0.urls) }
            .sheet(isPresented: $templates) {
                PaperGallery(scopes: [.standard], kind: paper, hex: standardHex) { p in
                    paper = p.kind
                    paperHex = p.hex
                }
            }
        }
        .tint(accent)
    }

    private var standardHex: String { paperHex.isEmpty ? paperColor.background.hex : paperHex }
}

/// Ad sorma ve silme onayı pencereleri
private struct Dialogs: ViewModifier {
    @EnvironmentObject var store: Store
    @Binding var rename: Note?
    @Binding var folderEdit: Folder?
    @Binding var folderDelete: Folder?
    @Binding var newFolder: Bool
    @Binding var parent: UUID?
    @Binding var text: String
    @Binding var purge: [UUID]
    @Binding var shelf: Shelf?

    private func on<T>(_ b: Binding<T?>) -> Binding<Bool> {
        Binding(get: { b.wrappedValue != nil }, set: { if !$0 { b.wrappedValue = nil } })
    }
    private var name: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    func body(content: Content) -> some View {
        content
            .alert("Notu yeniden adlandır", isPresented: on($rename)) {
                TextField("Başlık", text: $text)
                Button("Kaydet") { [rename] in if let r = rename, !name.isEmpty { store.update(r.id) { $0.title = name } } }
                Button("Vazgeç", role: .cancel) {}
            }
            .alert("Yeni klasör", isPresented: $newFolder) {
                TextField("Klasör adı", text: $text)
                Button("Oluştur") {
                    guard !name.isEmpty else { return }
                    let c = LibraryView.folderColors
                    let f = Folder(name: name, colorHex: c[store.folders.count % c.count], parentID: parent)
                    store.folders.append(f)
                    shelf = .folder(f.id)
                }
                Button("Vazgeç", role: .cancel) {}
            }
            .alert("Klasörü yeniden adlandır", isPresented: on($folderEdit)) {
                TextField("Klasör adı", text: $text)
                Button("Kaydet") { [folderEdit] in
                    if let f = folderEdit, !name.isEmpty, let i = store.folders.firstIndex(where: { $0.id == f.id }) { store.folders[i].name = name }
                }
                Button("Vazgeç", role: .cancel) {}
            }
            .alert("Klasör silinsin mi?", isPresented: on($folderDelete)) {
                Button("Klasörü sil", role: .destructive) { [folderDelete] in
                    if let f = folderDelete { if shelf == .folder(f.id) { shelf = .notes }; store.deleteFolder(f) }
                }
                Button("Vazgeç", role: .cancel) {}
            } message: { Text("İçindeki notlar silinmez, Tüm notlar'da kalır.") }
            .alert("Kalıcı olarak silinsin mi?", isPresented: Binding(get: { !purge.isEmpty }, set: { if !$0 { purge = [] } })) {
                Button("Sil", role: .destructive) { [purge] in store.deleteForever(purge) }
                Button("Vazgeç", role: .cancel) {}
            } message: { Text("\(purge.count) not, ses kayıtları ve PDF'leriyle birlikte silinir. Bu işlem geri alınamaz.") }
    }
}

struct NoteCard: View {
    @EnvironmentObject var store: Store
    let note: Note
    let snippet: String?
    let folder: Folder?
    let asList: Bool
    @State private var image: UIImage?

    var body: some View {
        Group { if asList { listRow } else { gridCard } }
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(.secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.13), radius: 6, y: 2))
            .contentShape(Rectangle())
            .task(id: store.thumbVersion[note.id] ?? 0) { image = store.thumb(note.id) }
    }

    private var preview: some View {
        Color(note.pages.first.map { note.pageBackground(for: $0) } ?? note.paper.background)
            .overlay(alignment: .top) { if let image { Image(uiImage: image).resizable().scaledToFill() } }
    }

    private var gridCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let c = note.cover {
                    LinearGradient(colors: [Color(UIColor(hex: c)), Color(UIColor(hex: c)).opacity(0.78)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay(alignment: .leading) { Color.black.opacity(0.16).frame(width: 14) }
                        .overlay { Text(note.title).font(.system(size: 20, weight: .heavy)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(4).padding(.leading, 26).padding(.trailing, 12) }
                } else { preview }
            }
            .aspectRatio(1.02, contentMode: .fit).clipped()
                .overlay(alignment: .topTrailing) { if note.favorite { star.padding(8) } }
            Divider()
            VStack(alignment: .leading, spacing: 5) {
                Text(note.title).font(.system(size: 17, weight: .bold)).lineLimit(1)
                if let snippet { Text(snippet).font(.caption).foregroundStyle(accent).lineLimit(2) }
                HStack { date; Spacer(minLength: 4); chip }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
        }
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var listRow: some View {
        HStack(spacing: 14) {
            preview.frame(width: 54, height: 66).clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.primary.opacity(0.12)))
            VStack(alignment: .leading, spacing: 4) {
                Text(note.title).font(.system(size: 17, weight: .bold)).lineLimit(1)
                if let snippet { Text(snippet).font(.caption).foregroundStyle(accent).lineLimit(1) }
                date
            }
            Spacer()
            chip
            if note.favorite { star }
        }
        .padding(10)
    }

    private var star: some View {
        Image(systemName: "star.fill").font(.system(size: 15)).foregroundStyle(.orange).frame(width: 30, height: 30)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(.orange, lineWidth: 1.5))
    }

    private var date: some View {
        HStack(spacing: 5) {
            Text(note.modified, format: .dateTime.day().month().hour().minute())
            if !note.recordings.isEmpty { Image(systemName: "waveform") }
        }
        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }

    @ViewBuilder private var chip: some View {
        if let folder {
            let c = Color(UIColor(hex: folder.colorHex))
            Text(folder.name).font(.caption.weight(.semibold)).lineLimit(1)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(c.opacity(0.22), in: Capsule()).overlay(Capsule().stroke(c.opacity(0.7)))
        }
    }
}
