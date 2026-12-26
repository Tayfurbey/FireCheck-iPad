import CoreImage
import SwiftUI
#if canImport(Translation)
import Translation
#endif
import Vision
import WebKit

/// Düzenleyiciden açılan pencereler
enum EditorSheet: Identifiable {
    case graph(UUID?), web, stickers, crop(UUID), export, versions, recordings, notePicker(NotePick), cards, paper([PaperGallery.Scope])
    enum NotePick: Hashable { case switchTo, beside, link }
    var id: String { "\(self)" }
}

/// Kapat ve onay düğmeli ortak kabuk
struct SheetShell<C: View>: View {
    let title: String
    var ok: String?
    var enabled = true
    var act: () -> Void = {}
    @ViewBuilder let content: () -> C
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            content().navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(ok == nil ? "Kapat" : "Vazgeç") { dismiss() }.accessibilityIdentifier("sheetClose") }
                    if let ok { ToolbarItem(placement: .confirmationAction) { Button(ok) { act(); dismiss() }.disabled(!enabled).accessibilityIdentifier("sheetOK") } }
                }
        }
        .tint(accent)
    }
}

// MARK: Grafik

struct GraphEditor: View {
    let start: GraphSpec
    let done: (GraphSpec) -> Void
    @State private var g = GraphSpec()
    @State private var range = ["-6", "6", "", ""]

    private func num(_ i: Int) -> Double? {
        let t = range[i].replacingOccurrences(of: ",", with: ".")
        return Double(t) ?? Formula(t)?.eval(0)
    }
    private var spec: GraphSpec {
        var s = g
        s.xMin = num(0) ?? -6; s.xMax = num(1) ?? 6
        s.yMin = num(2); s.yMax = num(3)
        s.f = g.f.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return s
    }

    var body: some View {
        SheetShell(title: "Grafik", ok: "Ekle", enabled: spec.valid, act: { done(spec) }) {
            Form {
                Section {
                    GraphPreview(spec: spec).frame(height: 260).frame(maxWidth: .infinity)
                }
                Section {
                    ForEach(0..<2, id: \.self) { i in
                        HStack {
                            Circle().fill(Color(UIColor(hex: GraphSpec.colors[i]))).frame(width: 12)
                            Text("y =")
                            TextField(i == 0 ? "x^2 - 3" : "isteğe bağlı", text: Binding(get: { g.f.indices.contains(i) ? g.f[i] : "" }, set: { v in
                                while g.f.count <= i { g.f.append("") }
                                g.f[i] = v
                            }))
                            .autocorrectionDisabled().textInputAutocapitalization(.never).font(.title3.monospaced()).accessibilityIdentifier("formula-\(i)")
                        }
                    }
                } footer: { Text("Örnek: sin(2x), e^(-x^2), √x, 1/x, ln(x), |x| yerine abs(x)") }
                Section("Aralık") {
                    HStack { Text("x"); TextField("en az", text: $range[0]); Text("…"); TextField("en çok", text: $range[1]) }
                    HStack { Text("y"); TextField("otomatik", text: $range[2]); Text("…"); TextField("otomatik", text: $range[3]) }
                    Toggle("Eksenler ve ızgara", isOn: $g.axes)
                    Toggle("Yatay ekseni π ile böl", isOn: $g.piUnits)
                }
            }
        }
        .onAppear {
            g = start
            func t(_ v: Double?) -> String { v.map { String(format: "%g", $0) } ?? "" }
            range = [t(start.xMin), t(start.xMax), t(start.yMin), t(start.yMax)]
        }
    }
}

private struct GraphPreview: View {
    let spec: GraphSpec
    var body: some View {
        Canvas { c, size in
            guard spec.valid else { return }
            c.withCGContext { cg in
                UIGraphicsPushContext(cg)
                spec.draw(in: CGRect(origin: .zero, size: size), ink: .label, ctx: cg)
                UIGraphicsPopContext()
            }
        }
        .overlay { if !spec.valid { Text("Formül ya da aralık anlaşılamadı").foregroundStyle(.secondary) } }
    }
}

// MARK: Web kırpma

struct WebClip: View {
    let done: (UIImage, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @StateObject private var page = WebPage()

    var body: some View {
        SheetShell(title: "Web'den kırp") {
            VStack(spacing: 0) {
                HStack {
                    Button { page.view.goBack() } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Geri")
                    TextField("Adres ya da arama", text: $address).textFieldStyle(.roundedBorder).keyboardType(.webSearch)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).onSubmit { page.go(address) }
                    Button("Yakala") {
                        page.view.takeSnapshot(with: nil) { img, _ in
                            if let img { done(img, page.view.url?.absoluteString ?? ""); dismiss() }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(10)
                page.representable
            }
        }
    }
}

final class WebPage: ObservableObject {
    let view = WKWebView()
    struct Rep: UIViewRepresentable {
        let view: WKWebView
        func makeUIView(context: Context) -> WKWebView { view }
        func updateUIView(_ v: WKWebView, context: Context) {}
    }
    var representable: Rep { Rep(view: view) }

    func go(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        var u: URL?
        if t.contains("."), !t.contains(" ") { u = URL(string: t.contains("://") ? t : "https://" + t) } else {
            var c = URLComponents(string: "https://duckduckgo.com/")
            c?.queryItems = [URLQueryItem(name: "q", value: t)]
            u = c?.url
        }
        if let u { view.load(URLRequest(url: u)) }
    }
}

// MARK: Çıkartmalar

struct StickerSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let done: (Data, Double) -> Void
    @State private var mine: [URL] = []
    @State private var tint = "#E5342B"
    private let builtIn = ["star.fill", "heart.fill", "checkmark.circle.fill", "xmark.circle.fill", "exclamationmark.triangle.fill", "questionmark.circle.fill",
                           "lightbulb.fill", "flag.fill", "bookmark.fill", "pin.fill", "bell.fill", "clock.fill", "calendar", "flame.fill", "bolt.fill", "drop.fill",
                           "snowflake", "sun.max.fill", "moon.fill", "leaf.fill", "gearshape.fill", "wrench.and.screwdriver.fill", "function", "sum",
                           "arrow.right", "arrow.turn.down.right", "hand.thumbsup.fill", "face.smiling", "trophy.fill", "graduationcap.fill", "atom", "thermometer.medium"]

    var body: some View {
        SheetShell(title: "Çıkartmalar") {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !mine.isEmpty {
                        Text("Benimkiler").font(.headline)
                        grid { ForEach(mine, id: \.self) { u in
                            Button { if let d = try? Data(contentsOf: u) { done(d, 220); dismiss() } } label: {
                                Image(uiImage: UIImage(contentsOfFile: u.path) ?? UIImage()).resizable().scaledToFit().frame(width: 76, height: 76)
                            }
                            .contextMenu { Button(role: .destructive) { try? FileManager.default.removeItem(at: u); mine = store.stickers } label: { Label("Sil", systemImage: "trash") } }
                        } }
                    }
                    HStack {
                        Text("Hazır").font(.headline)
                        Spacer()
                        ForEach(["#E5342B", "#F59E0B", "#12805C", "#1769FF", "#8B12C9", "#1C1C1E"], id: \.self) { h in
                            Circle().fill(Color(UIColor(hex: h))).frame(width: 26, height: 26).overlay(Circle().stroke(accent, lineWidth: tint == h ? 3 : 0)).onTapGesture { tint = h }
                        }
                    }
                    grid { ForEach(builtIn.filter { UIImage(systemName: $0) != nil }, id: \.self) { n in
                        Button { if let d = render(n) { done(d, 90); dismiss() } } label: {
                            Image(systemName: n).font(.system(size: 38)).foregroundStyle(Color(UIColor(hex: tint))).frame(width: 76, height: 76)
                        }
                        .accessibilityLabel(n)
                    } }
                    Text("Kendi çıkartman için: kementle bir çizim seç, ⋯ → Çıkartma yap.").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(20)
            }
        }
        .onAppear { mine = store.stickers }
    }

    private func grid<V: View>(@ViewBuilder _ c: () -> V) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))], spacing: 12, content: c)
    }
    private func render(_ n: String) -> Data? {
        let c = UIImage.SymbolConfiguration(pointSize: 200)
        guard let i = UIImage(systemName: n, withConfiguration: c)?.withTintColor(UIColor(hex: tint), renderingMode: .alwaysOriginal) else { return nil }
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: i.size, format: f).pngData { _ in i.draw(at: .zero) }
    }
}

// MARK: Resim

struct CropSheet: View {
    let image: UIImage
    let done: (UIImage, CGRect) -> Void
    /// 0...1 aralığında
    @State private var r = CGRect(x: 0, y: 0, width: 1, height: 1)
    @State private var start: CGRect?

    var body: some View {
        SheetShell(title: "Kırp", ok: "Kırp", act: { if let i = cropped { done(i, r) } }) {
            GeometryReader { g in
                let k = min((g.size.width - 60) / image.size.width, (g.size.height - 60) / image.size.height)
                let w = image.size.width * k, h = image.size.height * k
                ZStack(alignment: .topLeading) {
                    Image(uiImage: image).resizable().frame(width: w, height: h)
                    Path { p in
                        p.addRect(CGRect(x: 0, y: 0, width: w, height: h))
                        p.addRect(CGRect(x: r.minX * w, y: r.minY * h, width: r.width * w, height: r.height * h))
                    }
                    .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
                    ForEach(0..<4, id: \.self) { i in
                        Circle().fill(accent).overlay(Circle().stroke(.white, lineWidth: 2)).frame(width: 26, height: 26).padding(12).contentShape(Rectangle())
                            .position(x: (i % 2 == 0 ? r.minX : r.maxX) * w, y: (i < 2 ? r.minY : r.maxY) * h)
                            .gesture(DragGesture().onChanged { d in
                                let s = start ?? r
                                start = s
                                let dx = d.translation.width / w, dy = d.translation.height / h
                                let x0 = i % 2 == 0 ? min(max(0, s.minX + dx), s.maxX - 0.05) : s.minX
                                let x1 = i % 2 == 1 ? max(min(1, s.maxX + dx), s.minX + 0.05) : s.maxX
                                let y0 = i < 2 ? min(max(0, s.minY + dy), s.maxY - 0.05) : s.minY
                                let y1 = i >= 2 ? max(min(1, s.maxY + dy), s.minY + 0.05) : s.maxY
                                r = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
                            }.onEnded { _ in start = nil })
                    }
                }
                .frame(width: w, height: h).position(x: g.size.width / 2, y: g.size.height / 2)
            }
        }
    }
    private var cropped: UIImage? {
        guard let c = image.cgImage else { return nil }
        let W = CGFloat(c.width), H = CGFloat(c.height)
        return c.cropping(to: CGRect(x: r.minX * W, y: r.minY * H, width: r.width * W, height: r.height * H)).map { UIImage(cgImage: $0) }
    }
}

enum Cutout {
    static var available: Bool { if #available(iOS 17, *) { return true } else { return false } }
    /// Öndeki nesneyi ayırır (cihaz üzerinde)
    static func run(_ img: UIImage) async -> UIImage? {
        guard #available(iOS 17, *), let cg = img.cgImage else { return nil }
        return await Task.detached {
            let req = VNGenerateForegroundInstanceMaskRequest(), h = VNImageRequestHandler(cgImage: cg)
            guard (try? h.perform([req])) != nil, let o = req.results?.first,
                  let buf = try? o.generateMaskedImage(ofInstances: o.allInstances, from: h, croppedToInstancesExtent: false) else { return nil }
            let ci = CIImage(cvPixelBuffer: buf)
            return CIContext().createCGImage(ci, from: ci.extent).map { UIImage(cgImage: $0) }
        }.value
    }
}

// MARK: Dışa aktarma

struct ExportSheet: View {
    let count: Int
    let current: Int
    /// 0 PDF, 1 PNG, 2 metin
    let done: (Int, PaperRenderer.Options) -> Void
    @State private var kind = 0
    @State private var which = 0
    @State private var range = ""
    @State private var quality = 3.0
    @State private var paper = true
    @State private var tapes = true

    /// "1-3, 5" → [0,1,2,4]
    static func pages(_ s: String, count: Int) -> [Int]? {
        var out: [Int] = []
        for p in s.replacingOccurrences(of: " ", with: "").split(separator: ",") {
            let e = p.split(separator: "-").map { Int($0) }
            guard (1...2).contains(e.count), let a = e.first ?? nil, let b = e.last ?? nil, a >= 1, b >= a, b <= count else { return nil }
            out += (a...b).map { $0 - 1 }
        }
        return out.isEmpty ? nil : out
    }
    private var options: PaperRenderer.Options? {
        var o = PaperRenderer.Options(inkScale: quality, paper: paper, tapes: tapes)
        if which == 1 { o.pages = [current] }
        if which == 2 { guard let p = Self.pages(range, count: count) else { return nil }; o.pages = p }
        return o
    }

    var body: some View {
        SheetShell(title: "Dışa aktar", ok: "Paylaş", enabled: options != nil, act: { if let o = options { done(kind, o) } }) {
            Form {
                Picker("Biçim", selection: $kind) { Text("PDF").tag(0); Text("PNG").tag(1); Text("Metin").tag(2) }.pickerStyle(.segmented)
                Section("Sayfalar") {
                    Picker("Sayfalar", selection: $which) { Text("Tümü").tag(0); Text("Bu sayfa").tag(1); Text("Aralık").tag(2) }.pickerStyle(.segmented)
                    if which == 2 { TextField("Örnek: 1-3, 5 (toplam \(count))", text: $range).keyboardType(.numbersAndPunctuation) }
                }
                if kind != 2 {
                    Picker("Kalite", selection: $quality) { Text("Küçük dosya").tag(1.5); Text("Normal").tag(3.0); Text("En iyi").tag(5.0) }
                    Toggle("Kâğıt çizgileri", isOn: $paper)
                    if !paper { Text("Davet, mektup ve süslü kâğıtların süsleri yine de çıkar.").font(.footnote).foregroundStyle(.secondary) }
                    Toggle("Bantlar kapalı görünsün", isOn: $tapes)
                } else { Text("Metin kutuları, PDF metni ve tanınan el yazısı düz metin olarak çıkar.").foregroundStyle(.secondary) }
            }
        }
    }
}

struct VersionsSheet: View {
    let list: [(url: URL, date: Date)]
    let done: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        SheetShell(title: "Sürüm geçmişi") {
            List(list, id: \.url) { v in
                HStack {
                    Text(v.date, format: .dateTime.day().month().year().hour().minute())
                    Spacer()
                    Button("Bu sürüme dön") { done(v.url); dismiss() }
                }
            }
            .overlay { if list.isEmpty { Text("Henüz sürüm yok. Not her kapandığında bir kopyası saklanır.").foregroundStyle(.secondary) } }
            .safeAreaInset(edge: .bottom) { if !list.isEmpty { Text("Dönüş, Geri al düğmesiyle iptal edilebilir.").font(.footnote).foregroundStyle(.secondary).padding() } }
        }
    }
}

// MARK: Ses kayıtları

struct RecordingsSheet: View {
    @ObservedObject var model: EditorModel
    @StateObject private var tr = Transcriber()
    @State private var picking = false
    @State private var rename: Recording?
    @State private var name = ""
    @State private var ask: Recording?
    @State private var error: String?
    @State private var remove: Recording?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetShell(title: "Ses kayıtları") {
            List {
                ForEach(model.note.recordings) { r in
                    Section {
                        HStack {
                            Button { model.play(r); dismiss() } label: { Label("\(r.name) · \(clock(r.duration))", systemImage: "play.circle") }
                            Spacer()
                            if tr.busy == r.id { ProgressView(value: tr.progress).frame(width: 90); Button("Durdur") { tr.cancel() } } else {
                                Menu {
                                    Button { name = r.name; rename = r } label: { Label("Yeniden adlandır", systemImage: "pencil") }
                                    Button { if Transcriber.onDevice { go(r) } else { ask = r } } label: { Label(r.transcript == nil ? "Yazıya dök" : "Yeniden dök", systemImage: "text.quote") }.disabled(tr.busy != nil)
                                    if let t = r.transcript {
                                        Button { UIPasteboard.general.string = text(t) } label: { Label("Dökümü kopyala", systemImage: "doc.on.doc") }
                                        Button {
                                            var i = model.place(680, 60)
                                            i.x = 60; i.text = t.map(\.text).joined(separator: " "); i.fontSize = 16
                                            model.add(i); dismiss()
                                        } label: { Label("Dökümü nota ekle", systemImage: "text.append") }
                                    }
                                    ShareLink(item: model.dir.appendingPathComponent(r.file)) { Label("Sesi paylaş", systemImage: "square.and.arrow.up") }
                                    Button(role: .destructive) { remove = r } label: { Label("Sil", systemImage: "trash") }
                                } label: { Image(systemName: "ellipsis.circle").font(.title3) }.accessibilityLabel("\(r.name) seçenekleri")
                            }
                        }
                        ForEach(r.transcript ?? [], id: \.self) { l in
                            Button { model.play(r); model.audio.seek(l.time); dismiss() } label: {
                                HStack(alignment: .top) { Text(clock(l.time)).font(.footnote.monospacedDigit()).foregroundStyle(accent).frame(width: 52, alignment: .leading); Text(l.text) }
                            }.buttonStyle(RowStyle())
                        }
                    }
                }
                Button { picking = true } label: { Label("Ses dosyası ekle", systemImage: "square.and.arrow.down") }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio]) { if case let .success(u) = $0 { model.importAudio(u) } }
        .alert("Kaydı yeniden adlandır", isPresented: Binding(get: { rename != nil }, set: { if !$0 { rename = nil } })) {
            TextField("Ad", text: $name)
            Button("Kaydet") { [rename] in if let r = rename, !name.isEmpty { model.editRecording(r.id) { $0.name = name } } }
            Button("Vazgeç", role: .cancel) {}
        }
        .alert("Ses Apple'a gönderilsin mi?", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } })) {
            Button("Gönder ve dök") { [ask] in if let r = ask { go(r) } }
            Button("Vazgeç", role: .cancel) {}
        } message: { Text("Bu iPad'de Türkçe konuşma tanıma cihaz üzerinde yok. Devam edersen kayıt, yazıya dökülmek üzere Apple'ın sunucularına gönderilir.") }
        .alert("Ses kaydı kalıcı olarak silinsin mi?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } })) {
            Button("Sil", role: .destructive) { [remove] in if let r = remove { model.deleteRecording(r) } }
            Button("Vazgeç", role: .cancel) {}
        }
        .alert("Fire Check", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("Tamam") {} } message: { Text(error ?? "") }
    }

    private func text(_ t: [TranscriptLine]) -> String { t.map { "[\(clock($0.time))] \($0.text)" }.joined(separator: "\n") }
    private func go(_ r: Recording) {
        Task {
            do { let l = try await tr.run(r, url: model.dir.appendingPathComponent(r.file)); if !l.isEmpty { model.editRecording(r.id) { $0.transcript = l } } } catch { self.error = error.localizedDescription }
        }
    }
}

/// Liste satırı: yazının yanındaki boşluk da dokunuşa yanıt verir
struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).opacity(configuration.isPressed ? 0.5 : 1)
    }
}

// MARK: Not seçici

struct NotePicker: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let title: String
    let exclude: Set<UUID>
    let done: (Note) -> Void
    @State private var q = ""
    private var list: [Note] {
        store.notes.filter { $0.trashedAt == nil && !exclude.contains($0.id) && !store.isLocked($0.folderID) && (q.isEmpty || $0.title.folded.contains(q.folded)) }
            .sorted { ($0.opened ?? $0.modified) > ($1.opened ?? $1.modified) }
    }
    var body: some View {
        SheetShell(title: title) {
            List(list) { n in
                Button { done(n); dismiss() } label: {
                    HStack(spacing: 12) {
                        Image(uiImage: store.thumb(n.id) ?? UIImage()).resizable().scaledToFill().frame(width: 40, height: 50, alignment: .top).clipShape(RoundedRectangle(cornerRadius: 4))
                        VStack(alignment: .leading) { Text(n.title).bold(); Text(n.modified, format: .dateTime.day().month().hour().minute()).font(.caption).foregroundStyle(.secondary) }
                    }
                }.buttonStyle(RowStyle()).accessibilityIdentifier("pickNote")
            }
            .searchable(text: $q, prompt: "Not ara")
            .overlay { if list.isEmpty { Text("Başka not yok").foregroundStyle(.secondary) } }
        }
    }
}

/// Nottan çalışma kartı üretme: metin panoya kopyalanır, herhangi bir yapay zekâya yapıştırılır, yanıt geri yapıştırılır
struct CardsFromNote: View {
    @EnvironmentObject var store: Store
    @ObservedObject var model: EditorModel
    @State private var text = ""
    @State private var answer = ""
    @State private var copied = false
    private var cards: [StudyCard] { Deck.parse(answer) }

    var body: some View {
        SheetShell(title: "Kart hazırla", ok: cards.isEmpty ? "Kaydet" : "\(cards.count) kartı kaydet", enabled: !cards.isEmpty, act: save) {
            Form {
                Section("1. Notun metnini kopyala") {
                    Text(text.isEmpty ? "Metin okunuyor…" : "\(text.count) karakter bulundu").foregroundStyle(.secondary)
                    Button { UIPasteboard.general.string = Deck.prompt(text); copied = true } label: { Label(copied ? "Kopyalandı" : "İstemi ve notu kopyala", systemImage: copied ? "checkmark" : "doc.on.doc") }.disabled(text.isEmpty)
                }
                Section { Text("Claude ya da ChatGPT uygulamasını aç, yapıştır ve gönder. Gelen yanıtı kopyala.") } header: { Text("2. Yapay zekâya sor") } footer: { Text("Not yalnızca sen yapıştırırsan cihazdan çıkar.") }
                Section("3. Yanıtı yapıştır") {
                    Button { answer = UIPasteboard.general.string ?? "" } label: { Label("Panodan yapıştır", systemImage: "doc.on.clipboard") }
                    TextEditor(text: $answer).frame(minHeight: 160).font(.body.monospaced())
                }
            }
        }
        .task {
            await Task.yield()
            var out: [String] = []
            for i in model.note.pages.indices { out.append(model.pageText(i)); await Task.yield() }
            text = out.filter { !$0.isEmpty }.joined(separator: "\n\n")
            if text.isEmpty { text = "(Bu notta okunabilir metin bulunamadı)" }
        }
    }
    private func save() {
        if let i = store.decks.firstIndex(where: { $0.name == model.note.title }) { store.decks[i].cards += cards } else { store.decks.append(Deck(name: model.note.title, cards: cards)) }
    }
}

// MARK: Sözlük ve çeviri

struct DictionaryView: UIViewControllerRepresentable {
    let term: String
    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController {
        UIReferenceLibraryViewController(term: term)
    }
    func updateUIViewController(_ c: UIReferenceLibraryViewController, context: Context) {}
}

#if canImport(Translation)
@available(iOS 17.4, *)
private struct TranslateButton: View {
    let text: String
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Label("Çevir", systemImage: "globe")
        }
        .translationPresentation(isPresented: $open, text: text)
    }
}
#endif

struct LookupSheet: View {
    let request: LookupRequest
    let onSticky: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var activeWord: String
    @State private var showDictionary = false
    @State private var copied = false

    init(request: LookupRequest, onSticky: @escaping (String) -> Void) {
        self.request = request
        self.onSticky = onSticky
        _activeWord = State(initialValue: request.word.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var words: [String] {
        let parts = request.sentence
            .components(separatedBy: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count > 1 }
        var seen = Set<String>()
        return parts.filter { seen.insert($0.lowercased()).inserted }
    }

    private var hasDefinition: Bool {
        !activeWord.isEmpty && UIReferenceLibraryViewController.dictionaryHasDefinition(forTerm: activeWord)
    }

    var body: some View {
        SheetShell(title: "Sözlük ve çeviri") {
            Form {
                Section {
                    if !activeWord.isEmpty {
                        Text(activeWord).font(.title2.bold())
                    }
                    if !request.sentence.isEmpty, request.sentence != activeWord {
                        Text(request.sentence).font(.body).foregroundStyle(.secondary)
                    }
                    if words.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(words, id: \.self) { w in
                                    Button(w) { activeWord = w }
                                        .buttonStyle(.bordered)
                                        .tint(w == activeWord ? accent : slate)
                                        .controlSize(.small)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                Section {
                    Button { showDictionary = true } label: {
                        Label("Sözlükte aç", systemImage: "character.book.closed")
                    }
                    .disabled(activeWord.isEmpty)
                    #if canImport(Translation)
                    if #available(iOS 17.4, *) {
                        TranslateButton(text: request.sentence.isEmpty ? activeWord : request.sentence)
                    }
                    #endif
                    Button {
                        UIPasteboard.general.string = request.sentence.isEmpty ? activeWord : request.sentence
                        copied = true
                    } label: {
                        Label(copied ? "Kopyalandı" : "Metni kopyala", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    Button {
                        let content = request.sentence.isEmpty ? activeWord : "\(activeWord): \(request.sentence)"
                        onSticky(content)
                        dismiss()
                    } label: {
                        Label("Yapışkan not ekle", systemImage: "note.text.badge.plus")
                    }
                    .disabled(activeWord.isEmpty && request.sentence.isEmpty)
                } footer: {
                    if !activeWord.isEmpty, !hasDefinition {
                        Text("Bu kelime için sistem sözlüğünde tanım bulunamadı. iPad Ayarlar → Genel → Sözlük bölümünden sözlük indirebilirsin.")
                    }
                }
            }
        }
        .sheet(isPresented: $showDictionary) {
            DictionaryView(term: activeWord).ignoresSafeArea()
        }
    }
}
