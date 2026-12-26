import PDFKit
import SwiftUI

/// Sağdan açılan içerik yöneticisi: sayfalar, yer imleri, PDF içindekiler, yorumlar ve not içi arama
struct ContentPanel: View {
    @ObservedObject var model: EditorModel
    /// Yanda açık not: sayfa kopyalanamaz, açık hâli kaydedilince kopya kaybolur
    let other: UUID?
    @EnvironmentObject var store: Store
    let templates: () -> Void
    let share: (Set<UUID>) -> Void
    let close: () -> Void
    @State private var tab = Tab.pages
    @State private var confirm: Set<UUID> = []
    @State private var selecting = false
    @State private var chosen: Set<UUID> = []
    @State private var query = ""
    @State private var outline: [OutlineRow] = []
    @State private var picking = false

    private enum Tab: String, CaseIterable, Identifiable {
        case pages = "doc.on.doc", marks = "bookmark", outline = "list.bullet.indent", comments = "text.bubble", search = "magnifyingglass"
        var id: String { rawValue }
        var title: String { switch self { case .pages: return "Sayfalar"; case .marks: return "Yer imleri"; case .outline: return "İçindekiler"; case .comments: return "Yorumlar"; case .search: return "Notta ara" } }
    }

    private var shown: [(Int, Page)] {
        Array(model.note.pages.enumerated()).filter { tab == .pages || $0.element.bookmarked == true }.map { ($0.offset, $0.element) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tab.title).font(.system(size: 20, weight: .heavy))
                if tab == .pages { Text("\(model.note.pages.count)").foregroundStyle(.secondary) }
                Spacer()
                if tab == .pages || tab == .marks {
                    Button(selecting ? "Bitti" : "Seç") { selecting.toggle(); chosen = [] }.accessibilityIdentifier("selectPages")
                }
                Button(action: close) { Image(systemName: "xmark").frame(width: 40, height: 40).contentShape(Rectangle()) }
                    .tint(slate).accessibilityLabel("Kapat").accessibilityIdentifier("closePages")
            }
            .padding(.leading, 18).padding(.trailing, 8).padding(.top, 6)
            Picker("Bölüm", selection: $tab) { ForEach(Tab.allCases) { Image(systemName: $0.rawValue).accessibilityLabel($0.title).tag($0) } }
                .pickerStyle(.segmented).padding(.horizontal, 14).padding(.bottom, 6)
            switch tab {
            case .pages, .marks: pages
            case .outline: outlineList
            case .comments: comments
            case .search: search
            }
        }
        .background(Color(.systemBackground).shadow(color: .black.opacity(0.14), radius: 12).ignoresSafeArea())
        .alert(confirm.count > 1 ? "\(confirm.count) sayfa silinsin mi?" : "Sayfa silinsin mi?", isPresented: Binding(get: { !confirm.isEmpty }, set: { if !$0 { confirm = [] } })) {
            Button("Sil", role: .destructive) { [confirm] in model.deletePages(confirm); chosen = [] }
            Button("Vazgeç", role: .cancel) {}
        } message: { Text("Üzerindeki yazılarla birlikte silinir. Geri al düğmesiyle geri getirebilirsin.") }
        .sheet(isPresented: $picking) {
            NotePicker(title: "Hangi nota kopyalansın?", exclude: Set([model.note.id, other].compactMap { $0 })) { n in
                do { try store.copyPages(chosen, from: model.note, drawing: model.drawing, to: n.id); model.alert = "\(chosen.count) sayfa “\(n.title)” notunun sonuna kopyalandı." } catch { model.alert = "Kopyalanamadı: \(error.localizedDescription)" }
            }
        }
        .task { outline = OutlineRow.load(model.note, dir: model.dir) }
    }

    // MARK: Sayfalar

    @ViewBuilder private var pages: some View {
        List {
            ForEach(shown, id: \.1.id) { i, page in
                VStack(spacing: 6) {
                    PageThumb(model: model, index: i, page: page)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(accent, lineWidth: chosen.contains(page.id) || (!selecting && i == model.currentPage) ? 2.5 : 0))
                        .overlay(alignment: .topTrailing) {
                            if selecting { Image(systemName: chosen.contains(page.id) ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(accent).padding(6) } else if page.bookmarked == true {
                                Image(systemName: "bookmark.fill").foregroundStyle(.red).padding(.trailing, 10)
                            }
                        }
                    HStack(spacing: 4) {
                        Text("\(i + 1)").font(.footnote.weight(.semibold)).foregroundStyle(i == model.currentPage ? accent : slate)
                        if !model.readOnly, !selecting {
                            Menu {
                                Button { model.toggleBookmark(i) } label: { Label(page.bookmarked == true ? "Yer imini kaldır" : "Yer imi koy", systemImage: "bookmark") }
                                Button { model.duplicatePages([page.id]) } label: { Label("Çoğalt", systemImage: "plus.square.on.square") }
                                if !page.isBoard { Button { model.turnPages([page.id]) } label: { Label("Sağa döndür", systemImage: "rotate.right") } }
                                Button { share([page.id]) } label: { Label("Paylaş", systemImage: "square.and.arrow.up") }
                                if model.note.pages.count > 1 {
                                    Button(role: .destructive) { confirm = [page.id] } label: { Label("Sil", systemImage: "trash") }
                                }
                            } label: { Image(systemName: "ellipsis").frame(width: 34, height: 26).contentShape(Rectangle()) }
                                .tint(slate).accessibilityLabel("Sayfa \(i + 1) seçenekleri")
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    if selecting { if chosen.remove(page.id) == nil { chosen.insert(page.id) } } else { model.controller?.scroll(toPage: i) }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            .onMove(perform: model.readOnly || tab == .marks || selecting ? nil : { from, to in model.editPages { $0.move(fromOffsets: from, toOffset: to) } })
        }
        .listStyle(.plain)
        .overlay { if shown.isEmpty { empty("Sayfanın ⋯ menüsünden yer imi koyabilirsin.") } }
        if selecting {
            HStack(spacing: 0) {
                bulk("checklist", "Hepsi") { chosen = chosen.count == shown.count ? [] : Set(shown.map(\.1.id)) }
                bulk("plus.square.on.square", "Çoğalt") { model.duplicatePages(chosen); chosen = [] }.disabled(chosen.isEmpty || model.readOnly)
                if !model.note.isBoard { bulk("rotate.right", "Sağa döndür") { model.turnPages(chosen) }.disabled(chosen.isEmpty || model.readOnly) }
                bulk("arrow.right.doc.on.clipboard", "Nota kopyala") { picking = true }.disabled(chosen.isEmpty)
                bulk("square.and.arrow.up", "Paylaş") { share(chosen) }.disabled(chosen.isEmpty)
                bulk("trash", "Sil") { confirm = chosen }.disabled(chosen.isEmpty || model.readOnly)
            }
            .padding(10)
        } else if !model.readOnly, !model.note.isBoard {
            Menu {
                ForEach(PageSize.allCases.filter { $0 != .board }) { s in Button(s.title) { model.addPage(s) } }
                Section { Button(action: templates) { Label("Şablondan…", systemImage: "doc.text.image") } }
            } label: { Label("Sayfa ekle", systemImage: "plus").font(.headline).frame(maxWidth: .infinity) } primaryAction: { model.addPage() }
                .buttonStyle(.borderedProminent).controlSize(.large).padding(14)
        }
    }

    private func bulk(_ icon: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: 19)).frame(maxWidth: .infinity).frame(height: 44) }.accessibilityLabel(label)
    }
    private func empty(_ t: String) -> some View { Text(t).multilineTextAlignment(.center).foregroundStyle(.secondary).padding(30) }

    // MARK: Diğer sekmeler

    private var outlineList: some View {
        List(outline) { o in
            Button { model.controller?.scroll(toPage: o.page) } label: {
                HStack { Text(o.title).lineLimit(2).padding(.leading, CGFloat(o.depth) * 14); Spacer(); Text("\(o.page + 1)").foregroundStyle(.secondary) }
            }.buttonStyle(RowStyle())
        }
        .listStyle(.plain)
        .overlay { if outline.isEmpty { empty("Bu notta içindekiler tablosu olan bir PDF yok.") } }
    }

    private var comments: some View {
        let list = model.note.items.filter { $0.comment != nil }.sorted { (index($0), $0.y) < (index($1), $1.y) }
        return List(list) { c in
            Button { model.controller?.scroll(toPage: index(c)); model.editingComment = c.id } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.comment ?? "").strikethrough(c.resolved == true)
                    Text("Sayfa \(index(c) + 1)\(c.resolved == true ? " · çözüldü" : "")").font(.caption).foregroundStyle(.secondary)
                }
            }.buttonStyle(RowStyle())
        }
        .listStyle(.plain)
        .overlay { if list.isEmpty { empty("+ menüsünden sayfaya yorum iğnesi ekleyebilirsin.") } }
    }
    private func index(_ i: Item) -> Int { model.note.pages.firstIndex { $0.id == i.pageID } ?? 0 }

    @ViewBuilder private var search: some View {
        let hits = store.matches(model.note, query)
        TextField("Yazı, PDF ve metinlerde ara", text: $query).textFieldStyle(.roundedBorder).autocorrectionDisabled().padding(.horizontal, 14)
            .accessibilityIdentifier("noteSearch")
        List(Array(hits.enumerated()), id: \.offset) { _, h in
            Button { model.controller?.scroll(toPage: h.page) } label: {
                VStack(alignment: .leading, spacing: 3) { Text(h.snippet); Text("Sayfa \(h.page + 1)").font(.caption).foregroundStyle(.secondary) }
            }.buttonStyle(RowStyle())
        }
        .listStyle(.plain)
        .overlay { if hits.isEmpty { empty(query.isEmpty ? "El yazısı, not kapatılıp açıldıktan sonra aranabilir." : "Bulunamadı") } }
    }
}

struct OutlineRow: Identifiable {
    let id = UUID()
    let title: String
    let page: Int
    let depth: Int

    static func load(_ note: Note, dir: URL) -> [OutlineRow] {
        var out: [OutlineRow] = []
        var files: [String] = []
        for p in note.pages { if let f = p.pdf?.file, !files.contains(f) { files.append(f) } }
        for f in files {
            let map = Dictionary(note.pages.enumerated().filter { $0.element.pdf?.file == f }.map { ($0.element.pdf!.index, $0.offset) }) { a, _ in a }
            guard let first = map.keys.min() else { continue }
            PDFCache.withPage(dir.appendingPathComponent(f), first) { page in
                guard let doc = page.document, let root = doc.outlineRoot else { return }
                func walk(_ o: PDFOutline, _ d: Int) {
                    for i in 0..<o.numberOfChildren where out.count < 2000 {
                        guard let c = o.child(at: i) else { continue }
                        if let to = (c.destination ?? (c.action as? PDFActionGoTo)?.destination)?.page, let n = map[doc.index(for: to)], let l = c.label { out.append(OutlineRow(title: l, page: n, depth: d)) }
                        if d < 5 { walk(c, d + 1) }
                    }
                }
                walk(root, 0)
            }
        }
        return out
    }
}
