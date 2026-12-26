import SwiftUI

struct Toolbox<Insert: View>: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var audio: AudioEngine
    @EnvironmentObject var store: Store
    @Binding var sheet: EditorSheet?
    let width: CGFloat
    @ViewBuilder let insert: () -> Insert
    @State private var more = false
    @State private var editColor = false
    @State private var editWidth = false
    @State private var confirm: Recording?
    @State private var asking: Ask?
    @State private var text = ""

    private enum Ask {
        case link, calibrate, penSet
        var title: String { switch self { case .link: return "Web adresi"; case .calibrate: return "Bu çizginin gerçek uzunluğu"; case .penSet: return "Takımın adı" } }
        var hint: String { switch self { case .link: return "ornek.com"; case .calibrate: return "Örnek: 12 cm"; case .penSet: return "Termo" } }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) { if more { extras } else { tools } }
                .frame(height: 44)
            if hasSecondRow {
                Divider()
                HStack(spacing: 0) { secondRow }.frame(height: 44)
            }
        }
        .padding(.horizontal, 8)
        .frame(width: width)
        .modifier(Floating())
        .confirmationDialog("Ses kaydı kalıcı olarak silinsin mi?", isPresented: Binding(
            get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            Button("Sil", role: .destructive) { if let r = confirm { model.deleteRecording(r) } }
        }
        .alert(asking?.title ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
            TextField(asking?.hint ?? "", text: $text).autocorrectionDisabled().textInputAutocapitalization(.never)
            Button("Tamam") { [asking] in answer(asking) }
            Button("Vazgeç", role: .cancel) {}
        }
    }

    private var kind: ToolKind { model.tools.kind }
    private var inkColor: Color { Color(UIColor(hex: model.tools.color)) }
    private var selected: Item? { model.item(model.selectedItem) }

    private func answer(_ a: Ask?) {
        let t = text.trimmingCharacters(in: .whitespaces)
        if a == .penSet { if !t.isEmpty { model.tools.saveSet(t) }; return }
        if a == .link { if !t.isEmpty { model.edit(model.selectedItem) { $0.link = t } } } else if a == .calibrate, let i = selected {
            let n = t.prefix { $0.isNumber || $0 == "," || $0 == "." }, unit = t.dropFirst(n.count).trimmingCharacters(in: .whitespaces)
            guard let v = Double(n.replacingOccurrences(of: ",", with: ".")), v > 0, let p = i.shape?.points, p.count == 2 else { model.alert = "Sayı ve birim yaz, örneğin: 12 cm"; return }
            let d = hypot((p[1].x - p[0].x) * i.width, (p[1].y - p[0].y) * i.height)
            model.checkpoint()
            model.note.scale = MeasureScale(perUnit: v / max(d, 1) / (1 + (model.note.pages.first { $0.id == i.pageID }?.margin ?? 0)), unit: unit.isEmpty ? "cm" : unit)
            model.controller?.items.sync()
            model.changed()
        }
    }

    // MARK: Birinci satır

    @ViewBuilder private var tools: some View {
        ForEach(model.tools.bar) { barButton($0) }
        if audio.recording == nil, let last = audio.playing ?? model.note.recordings.last {
            Button { audio.isPlaying ? audio.pause() : model.play(last) } label: {
                glyph(audio.isPlaying ? "pause.circle.fill" : "play.circle", audio.playing == nil ? slate : accent)
            }
            .accessibilityLabel(audio.isPlaying ? "Duraklat" : "Oynat").accessibilityIdentifier("play")
        }
        Divider().frame(height: 22).padding(.horizontal, 4)
        tool(.hand)
        Button { more = true } label: { glyph("chevron.right", slate) }.accessibilityLabel("Diğer araçlar").accessibilityIdentifier("moreTools")
    }

    @ViewBuilder private func barButton(_ k: BarKey) -> some View {
        switch k {
        case .pen: tool(.pen, on: kind.isPen) { model.select(model.tools.lastPen) }
        case .insert:
            Menu(content: insert) { glyph("plus.circle", slate) }
                .disabled(model.readOnly).accessibilityLabel("Ekle").accessibilityIdentifier("add")
        case .mic:
            Button { model.toggleRecording() } label: { glyph(audio.recording == nil ? "mic" : "stop.circle.fill", audio.recording == nil ? slate : .red) }
                .disabled(model.readOnly)
                .accessibilityLabel(audio.recording == nil ? "Ses kaydet" : "Kaydı bitir").accessibilityIdentifier("record")
        default: if let t = ToolKind(rawValue: k.rawValue) { tool(t) }
        }
    }

    @ViewBuilder private var extras: some View {
        Button { more = false } label: { glyph("chevron.left", slate).frame(width: 36) }.accessibilityLabel("Araçlara dön").accessibilityIdentifier("lessTools")
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(BarKey.allCases.filter { !model.tools.bar.contains($0) }) { barButton($0).frame(width: 42) }
                Divider().frame(height: 22).padding(.horizontal, 4)
                toggle("Cetvel", "ruler", $model.ruler)
                toggle("Yakın yaz", "plus.magnifyingglass", $model.zoomPanel).accessibilityIdentifier("zoomWrite")
                toggle("Parmakla çiz", "hand.draw", $model.tools.fingerDraws)
                toggle("Şekil düzelt", "square.on.circle", $model.tools.snapShapes)
                toggle("Karalayarak sil", "scribble", $model.tools.scribbleErase)
                toggle("Yakınlaştırmayı kilitle", "lock", $model.tools.zoomLock)
                toggle("Odak", "arrow.up.left.and.arrow.down.right", $model.focus)
            }
        }
    }

    private func toggle(_ t: String, _ icon: String, _ v: Binding<Bool>) -> some View {
        Button { v.wrappedValue.toggle() } label: {
            Label(t, systemImage: icon).font(.system(size: 14, weight: .medium)).fixedSize()
                .foregroundStyle(v.wrappedValue ? accent : slate)
                .padding(.horizontal, 10).frame(height: 34)
                .background(v.wrappedValue ? accent.opacity(0.12) : .clear, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(v.wrappedValue ? .isSelected : [])
    }

    private func glyph(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: 19)).foregroundStyle(color)
            .frame(maxWidth: .infinity).frame(height: 44).contentShape(Rectangle())
    }

    private func tool(_ k: ToolKind, on: Bool? = nil, act: (() -> Void)? = nil) -> some View {
        let sel = (on ?? (kind == k)) && audio.playing == nil
        let tint = !sel ? slate : k.isInk ? inkColor : accent
        return Button { if let act { act() } else { model.select(k) } } label: {
            glyph(k.icon, k.isInk && sel && k != .marker ? tint : sel && !k.isInk ? accent : slate)
                .overlay(alignment: .bottom) {
                    if sel { Capsule().fill(tint).frame(width: 22, height: 3).padding(.bottom, 5) }
                }
        }
        .buttonStyle(.plain)
        .disabled(model.readOnly && ![.hand, .laser].contains(k))
        .accessibilityLabel(k.title).accessibilityIdentifier("tool-\(k.rawValue)")
        .accessibilityAddTraits(sel ? .isSelected : [])
    }

    // MARK: İkinci satır

    private var hasSecondRow: Bool { audio.playing != nil || audio.recording != nil || (kind != .hand && (!model.readOnly || kind == .laser)) }

    @ViewBuilder private var secondRow: some View {
        if audio.playing != nil { player } else if audio.recording != nil, kind == .hand {
            Text("Kaydediliyor · \(clock(audio.time))").foregroundStyle(.red).font(.subheadline.monospacedDigit())
        } else {
            switch kind {
            case .lasso: lassoRow
            case .eraser: eraserRow
            case .text: itemRow
            case .hand: EmptyView()
            case .space: Text("Kalemi aşağı sürükle: boşluk aç · yukarı: kapat").font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
            case .shape:
                Menu { shapePicker } label: { menuGlyph(model.tools.shapeKind.icon) }.accessibilityLabel("Şekil seç").accessibilityIdentifier("shapeKind")
                swatches
                rule
                sizes.frame(width: 96)
                action(model.tools.shapeFill ? "square.fill" : "square.dashed", "Dolgu") { model.tools.shapeFill.toggle() }
                Menu { dashPicker } label: { menuGlyph("line.3.horizontal.decrease") }.accessibilityLabel("Çizgi biçimi")
            case .tape:
                swatches
                rule
                sizes.frame(width: 96)
                Menu {
                    Picker("Desen", selection: $model.tools.tapePattern) { ForEach(Array(PaperRenderer.tapePatterns.enumerated()), id: \.offset) { Text($1).tag($0) } }
                    Section {
                        Button { model.setTapes(revealed: true) } label: { Label("Hepsini aç", systemImage: "eye") }
                        Button { model.setTapes(revealed: false) } label: { Label("Hepsini kapat", systemImage: "eye.slash") }
                        Button(role: .destructive) { model.deleteTapes(nil) } label: { Label("Bütün bantları sil", systemImage: "trash") }
                    }
                } label: { menuGlyph("ellipsis.circle") }.accessibilityLabel("Bant seçenekleri").accessibilityIdentifier("tapeMenu")
            case .laser:
                swatches
                rule
                sizes.frame(width: 96)
                Button { model.tools.laserTrail.toggle() } label: { menuGlyph(model.tools.laserTrail ? "scribble" : "smallcircle.filled.circle") }.buttonStyle(.plain).accessibilityLabel(model.tools.laserTrail ? "Lazer: iz bırakır" : "Lazer: nokta")
            default:
                swatches
                rule
                sizes.frame(width: 104)
                rule
                Menu { penMenu } label: {
                    Squiggle(thick: kind == .fountain || kind == .watercolor).fill(slate).frame(width: 34, height: 14)
                        .frame(width: 48, height: 40).contentShape(Rectangle())
                }
                .accessibilityLabel("Kalem ucu").accessibilityIdentifier("penStyle")
            }
        }
    }

    // MARK: Kalem

    @ViewBuilder private var penMenu: some View {
        if kind.isPen, ToolKind.pens.count > 1 {
            Picker("Kalem ucu", selection: Binding(get: { kind }, set: { model.select($0) })) {
                ForEach(ToolKind.pens) { Label($0.title, systemImage: $0.icon).tag($0) }
            }
        }
        if kind != .pencil { dashPicker }
        if kind == .marker {
            Toggle("Düz çizgi çek", isOn: $model.tools.markerStraight)
            Toggle("PDF metnine otur", isOn: $model.tools.markerText)
        } else {
            Picker("Yumuşatma", selection: $model.tools.smoothing) { Text("Kapalı").tag(0); Text("Orta").tag(1); Text("Yüksek").tag(2) }.pickerStyle(.menu)
        }
        setMenu
        Section("Kayıtlı kalemler") {
            ForEach(model.tools.presets) { p in
                Button { use(p) } label: {
                    Label { Text("\(p.kind.title) · \(p.width, specifier: "%g")") } icon: {
                        Image(uiImage: UIImage(systemName: "circle.fill")!.withTintColor(UIColor(hex: p.color), renderingMode: .alwaysOriginal))
                    }
                }
            }
            Button { model.tools.presets.append(PenPreset(kind: kind, color: model.tools.color, width: model.tools.width, dash: model.tools.dashStyle)) } label: { Label("Bu kalemi kaydet", systemImage: "star") }
                .disabled(model.tools.presets.contains { $0.kind == kind && $0.color == model.tools.color && $0.width == model.tools.width && $0.dash == model.tools.dashStyle })
            if !model.tools.presets.isEmpty {
                Menu("Kayıtlıyı sil") { ForEach(model.tools.presets) { p in Button("\(p.kind.title) · \(p.width, specifier: "%g")", role: .destructive) { model.tools.presets.removeAll { $0.id == p.id } } } }
            }
        }
    }

    private var setMenu: some View {
        Menu {
            ForEach(model.tools.penSets) { s in Button(s.name) { model.tools.use(s) } }
            Section {
                Button { text = ""; asking = .penSet } label: { Label("Şimdiki renk ve kalemleri takım yap", systemImage: "plus") }
                if !model.tools.penSets.isEmpty {
                    Menu("Takımı sil") { ForEach(model.tools.penSets) { s in Button(s.name, role: .destructive) { model.tools.penSets.removeAll { $0.id == s.id } } } }
                }
            }
        } label: { Label("Kalem takımları", systemImage: "square.stack") }
    }

    private func use(_ p: PenPreset) {
        var t = model.tools
        t.kind = p.kind
        t.colors[p.kind.key] = p.color
        t.dash[p.kind.key] = p.dash
        t.customWidths["\(p.kind.rawValue)-\(t.slot)"] = p.width
        model.tools = t
    }

    private var dashPicker: some View {
        Picker("Çizgi biçimi", selection: Binding(get: { model.tools.dash[kind.key] ?? 0 }, set: { model.tools.dash[kind.key] = $0 })) {
            Text("Düz").tag(0); Text("Kesikli").tag(1); Text("Noktalı").tag(2)
        }
    }

    private var shapePicker: some View {
        Picker("Şekil", selection: $model.tools.shapeKind) { ForEach(ShapeKind.pickable) { Label($0.title, systemImage: $0.icon).tag($0) } }
    }

    // MARK: Silgi

    @ViewBuilder private var eraserRow: some View {
        Spacer(minLength: 0)
        Picker("Silgi", selection: $model.tools.pixelEraser) {
            Text("Çizgiyi sil").tag(false)
            Text("Kısmen sil").tag(true)
        }
        .pickerStyle(.segmented).frame(width: 200)
        if model.tools.pixelEraser { sizes.frame(width: 110).padding(.leading, 8) }
        Button { model.tools.eraseMarkerOnly.toggle() } label: {
            HStack(spacing: 4) { Text("Yalnızca"); Image(systemName: "highlighter") }.font(.system(size: 13, weight: .medium)).foregroundStyle(model.tools.eraseMarkerOnly ? accent : slate)
                .padding(.horizontal, 8).frame(height: 32).background(model.tools.eraseMarkerOnly ? accent.opacity(0.12) : .clear, in: Capsule())
        }
        .buttonStyle(.plain).accessibilityLabel("Yalnızca fosforluyu sil").padding(.leading, 6)
        Spacer(minLength: 0)
    }

    // MARK: Kement

    @ViewBuilder private var lassoRow: some View {
        if let s = model.selection {
            Menu { ForEach(Array(model.tools.palette.enumerated()), id: \.offset) { i, h in
                Button { model.recolorSelection(h) } label: { Label { Text("Renk \(i + 1)") } icon: { dot(h) } }
            } } label: { menuGlyph("paintpalette") }.accessibilityLabel("Seçimin rengi").accessibilityIdentifier("selColor")
            Spacer(minLength: 0)
            action("scissors", "Kes") { model.copySelection(); model.deleteSelection() }
            action("doc.on.doc", "Kopyala") { model.copySelection() }
            action("plus.square.on.square", "Çoğalt") { model.duplicateSelection() }.accessibilityIdentifier("selDuplicate")
            action("text.viewfinder", "Metne çevir") { model.convertSelectionToText() }.disabled(s.strokes.isEmpty)
            action("trash", "Seçimi sil") { model.deleteSelection() }
            Spacer(minLength: 0)
            Menu {
                Button { model.solveSelection() } label: { Label("Hesapla ya da grafiğini çiz", systemImage: "function") }.disabled(s.strokes.isEmpty)
                Menu("İçini doldur") { ForEach(Array(model.tools.palette.enumerated()), id: \.offset) { i, h in Button { model.fillSelection(h) } label: { Label { Text("Renk \(i + 1)") } icon: { dot(h) } } } }
                Menu("Kalınlık") {
                    Button("Daha ince") { model.restyleSelection { InkStyle.rescale($0, width: 0.75) } }
                    Button("Daha kalın") { model.restyleSelection { InkStyle.rescale($0, width: 1.35) } }
                }
                Menu("Çizgi biçimi") { ForEach(0..<3) { d in Button(["Düz", "Kesikli", "Noktalı"][d]) { model.restyleSelection { InkStyle.dashed($0, style: d) } } } }
                Button("Yazıyı yumuşat") { model.restyleSelection { InkStyle.smooth($0, level: 2) } }
                Section {
                    Button {
                        let t = model.selectionText().trimmingCharacters(in: .whitespacesAndNewlines)
                        if !t.isEmpty {
                            let w = t.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)).first { !$0.isEmpty } ?? t
                            model.lookup = LookupRequest(word: w, sentence: t, pageID: nil, point: nil)
                        } else {
                            model.alert = "Yazı tanınamadı."
                        }
                    } label: { Label("Sözlük ve çeviri", systemImage: "character.book.closed") }
                    Button { if let i = model.selectionImage() { store.addSticker(i) } } label: { Label("Çıkartma yap", systemImage: "face.smiling") }
                    Button { if let i = model.selectionImage(paper: true) { UIPasteboard.general.image = i } } label: { Label("Resim olarak kopyala", systemImage: "photo") }
                    Button { UIPasteboard.general.string = model.selectionText() } label: { Label("Metin olarak kopyala", systemImage: "text.quote") }
                }
            } label: { menuGlyph("ellipsis.circle") }.accessibilityLabel("Seçim seçenekleri").accessibilityIdentifier("selMenu")
        } else {
            Picker("Kement", selection: $model.tools.lassoRect) { Image(systemName: "lasso").tag(false); Image(systemName: "rectangle.dashed").tag(true) }
                .pickerStyle(.segmented).frame(width: 100)
            Text(model.excerpt == .picking ? "PDF'te alanı seç" : model.excerpt == .ready ? "Alıntı hazır: yapıştır" : "Çevrele ya da dokun").lineLimit(1).minimumScaleFactor(0.7).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            Menu {
                Picker("Neler seçilsin", selection: $model.tools.lassoFilter) { ForEach(0..<4) { Text(["Her şey", "Yalnızca yazı", "Yalnızca fosforlu", "Yalnızca kutular"][$0]).tag($0) } }
            } label: { menuGlyph(model.tools.lassoFilter == 0 ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }.accessibilityLabel("Kement süzgeci")
            if model.note.hasPDF {
                action("quote.opening", "PDF'ten alıntı al") { model.excerpt = model.excerpt == .picking ? .off : .picking }
                    .background(model.excerpt == .picking ? accent.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8)).accessibilityIdentifier("excerpt")
            }
            action("doc.on.clipboard", "Yapıştır") { model.excerpt = .off; model.paste() }.accessibilityIdentifier("paste")
        }
    }

    private func dot(_ hex: String) -> Image {
        Image(uiImage: UIImage(systemName: "circle.fill")!.withTintColor(UIColor(hex: hex), renderingMode: .alwaysOriginal))
    }

    // MARK: Seçili öğe

    @ViewBuilder private var itemRow: some View {
        if let item = selected {
            if item.shape != nil {
                swatches
                rule
                Menu {
                    Picker("Kalınlık", selection: itemBinding(item, \.shape!.strokeWidth, 2.5)) { ForEach([1, 1.5, 2.5, 4, 6, 10], id: \.self) { Text("\($0, specifier: "%g")").tag($0) } }
                    Picker("Çizgi biçimi", selection: itemBinding(item, \.shape!.dash, 0)) { Text("Düz").tag(0); Text("Kesikli").tag(1); Text("Noktalı").tag(2) }
                    if item.shape?.kind.isLine == false {
                        Button(item.shape?.fillHex == nil ? "İçini doldur" : "Dolguyu kaldır") { let fill = item.shape?.fillHex == nil ? item.shape?.strokeHex ?? "#1769FF" : nil; model.edit(item.id) { $0.shape?.fillHex = fill } }
                        Picker("Dolgu opaklığı", selection: itemBinding(item, \.shape!.fillAlpha, 0.25)) { ForEach([0.1, 0.25, 0.5, 0.75, 1], id: \.self) { Text("%\(Int($0 * 100))").tag($0) } }.pickerStyle(.menu)
                    }
                    if item.shape?.kind == .length { Button("Ölçeği ayarla…") { text = ""; asking = .calibrate } }
                } label: { menuGlyph("slider.horizontal.3") }.accessibilityLabel("Şekil ayarları")
            } else if item.graph != nil {
                hint("Grafik")
                action("slider.horizontal.3", "Grafiği düzenle") { sheet = .graph(item.id) }
            } else if item.image != nil {
                hint("Köşesinden boyutlandır, üstünden döndür")
                action("crop", "Kırp") { sheet = .crop(item.id) }
                Menu {
                    Picker("Opaklık", selection: Binding(get: { item.opacity ?? 1 }, set: { v in model.edit(item.id) { $0.opacity = v } })) { ForEach([1, 0.75, 0.5, 0.25], id: \.self) { Text("%\(Int($0 * 100))").tag($0) } }
                    Button { model.edit(item.id) { $0.rotation = ($0.rotation ?? 0) + .pi / 2 } } label: { Label("90° döndür", systemImage: "rotate.right") }
                    if Cutout.available { Button { cutout(item) } label: { Label("Arka planı sil", systemImage: "person.and.background.dotted") } }
                    if let i = model.picture(item) { Button { store.addSticker(i) } label: { Label("Çıkartma yap", systemImage: "face.smiling") } }
                    if let l = item.link { Button { model.follow(l) } label: { Label("Kaynağı aç", systemImage: "link") } }
                } label: { menuGlyph("ellipsis.circle") }.accessibilityLabel("Resim seçenekleri")
            } else if item.comment != nil { hint("Yorum") } else {
                swatches
                rule
                Menu { textMenu(item) } label: { menuGlyph("textformat.alt") }.accessibilityLabel("Yazı biçimi").accessibilityIdentifier("textStyle")
                action("textformat.size.smaller", "Yazıyı küçült") { resize(item, -2) }
                action("textformat.size.larger", "Yazıyı büyüt") { resize(item, 2) }
            }
            action("trash", "Sil") { model.deleteItem(item.id) }
        } else { hint("Yazmak için sayfaya, düzenlemek için kutuya dokun") }
    }

    private func itemBinding<V>(_ item: Item, _ k: WritableKeyPath<Item, V>, _ d: V) -> Binding<V> {
        Binding(get: { model.item(item.id).flatMap { $0.shape == nil ? nil : $0[keyPath: k] } ?? d }, set: { v in model.edit(item.id) { $0[keyPath: k] = v } })
    }

    private func cutout(_ item: Item) {
        guard let i = model.picture(item) else { return }
        Task { if let o = await Cutout.run(i) { model.replaceImage(item.id, with: o) } else { model.alert = "Resimde ayrılacak bir nesne bulunamadı." } }
    }

    private static var backs: [(String, String?)] { [("Yok", nil), ("Sarı not", "#FFF3A3"), ("Pembe not", "#FFD1E3"), ("Mavi not", "#CFE6FF"), ("Yeşil not", "#D3F5D0"), ("Gri", "#ECEEF1")] }

    @ViewBuilder private func textMenu(_ item: Item) -> some View {
        Picker("Yazı tipi", selection: Binding(get: { item.font }, set: { v in model.edit(item.id) { $0.font = v } })) {
            ForEach([("Sistem", nil), ("Serif", "serif"), ("Yuvarlak", "rounded"), ("Daktilo", "mono"), ("Georgia", "Georgia"), ("Avenir", "Avenir Next"),
                     ("El yazısı", "Bradley Hand"), ("Tahta", "Chalkboard SE"), ("Not defteri", "Noteworthy")] as [(String, String?)], id: \.0) { Text($0.0).tag($0.1) }
        }.pickerStyle(.menu)
        Toggle("Kalın", isOn: flag(item, \.bold))
        Toggle("İtalik", isOn: flag(item, \.italic))
        Toggle("Altı çizili", isOn: flag(item, \.underline))
        Picker("Hizalama", selection: Binding(get: { item.align ?? 0 }, set: { v in model.edit(item.id) { $0.align = v } })) { Text("Sola").tag(0); Text("Ortaya").tag(1); Text("Sağa").tag(2) }.pickerStyle(.menu)
        Picker("Arka plan", selection: Binding(get: { item.backHex }, set: { v in model.edit(item.id) { $0.backHex = v } })) { ForEach(Self.backs, id: \.0) { Text($0.0).tag($0.1) } }.pickerStyle(.menu)
        Section {
            Button { mark(item, "☐ ") } label: { Label("Yapılacaklar listesi", systemImage: "checklist") }
            Button { mark(item, "• ") } label: { Label("Madde işaretleri", systemImage: "list.bullet") }
            Button { model.edit(item.id) { if $0.font == "mono", $0.backHex == "#1E1E2E" { $0.font = nil; $0.backHex = nil; $0.colorHex = "#1C1C1E" } else { $0.font = "mono"; $0.backHex = "#1E1E2E"; $0.colorHex = "#E6E6E6" } } } label: { Label("Kod bloğu", systemImage: "chevron.left.forwardslash.chevron.right") }
        }
        Section {
            Menu {
                Button("Web adresi…") { text = item.link ?? ""; asking = .link }
                Button("Başka not…") { sheet = .notePicker(.link) }
                Menu("Bu nottaki sayfa") { ForEach(Array(model.note.pages.prefix(100).enumerated()), id: \.element.id) { i, p in Button("Sayfa \(i + 1)") { model.edit(item.id) { $0.link = "page:\(p.id.uuidString)" } } } }
                if let l = item.link {
                    Button("Bağlantıyı aç") { model.follow(l) }
                    Button("Bağlantıyı kaldır", role: .destructive) { model.edit(item.id) { $0.link = nil } }
                }
            } label: { Label("Bağlantı", systemImage: "link") }
            Button { Speaker.shared.toggle(item.text ?? "") } label: { Label("Sesli oku / durdur", systemImage: "speaker.wave.2") }
            Button {
                let t = (item.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty {
                    let w = t.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)).first { !$0.isEmpty } ?? t
                    model.lookup = LookupRequest(word: w, sentence: t, pageID: item.pageID, point: CGPoint(x: item.frame.midX, y: item.frame.maxY))
                }
            } label: { Label("Sözlük ve çeviri", systemImage: "character.book.closed") }
                .disabled((item.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func flag(_ item: Item, _ k: WritableKeyPath<Item, Bool?>) -> Binding<Bool> {
        Binding(get: { item[keyPath: k] ?? false }, set: { v in model.edit(item.id) { $0[keyPath: k] = v ? true : nil } })
    }

    /// Bütün satırlara işaret koyar; hepsinde varsa kaldırır
    private func mark(_ item: Item, _ m: String) {
        let lines = (item.text ?? "").components(separatedBy: "\n")
        let bare = lines.map { l in ["☐ ", "☑ ", "• "].first(where: l.hasPrefix) == nil ? l : String(l.dropFirst(2)) }
        let all = lines.allSatisfy { $0.hasPrefix(m) || (m == "☐ " && $0.hasPrefix("☑ ")) }
        model.edit(item.id) { $0.text = (all ? bare : bare.map { m + $0 }).joined(separator: "\n") }
    }

    // MARK: Ortak parçalar

    private var rule: some View { Divider().frame(height: 26).padding(.horizontal, 4) }

    private func hint(_ t: String) -> some View {
        Text(t).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
    }

    private func menuGlyph(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 17)).foregroundStyle(slate).frame(width: 38, height: 40).contentShape(Rectangle())
    }

    private func action(_ icon: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { menuGlyph(icon) }.buttonStyle(.plain).accessibilityLabel(label)
    }

    private func resize(_ item: Item, _ d: Double) {
        model.edit(item.id) { $0.fontSize = min(96, max(10, $0.fontSize + d)) }
    }

    /// Nokta boyutuyla gösterilen üç kalınlık; seçiliye yeniden dokununca değeri ayarlanır
    private var sizes: some View {
        HStack(spacing: 0) {
            ForEach(Array([5.0, 11.0, 19.0].enumerated()), id: \.offset) { i, d in
                let on = model.tools.slot == i
                Circle().fill(slate).frame(width: d, height: d)
                    .frame(width: 27, height: 27)
                    .background(on ? accent.opacity(0.1) : Color(.systemGray6), in: Circle())
                    .overlay(Circle().stroke(accent, lineWidth: on ? 1.5 : 0))
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .contentShape(Rectangle())
                    .onTapGesture { if on { editWidth = true } else { model.tools.widthIndex[kind.key] = i } }
                    .accessibilityElement()
                    .accessibilityLabel(["İnce", "Orta", "Kalın"][i]).accessibilityIdentifier("size-\(i)")
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .popover(isPresented: $editWidth) {
            let key = "\(kind.rawValue)-\(model.tools.slot)", top = (kind.widths.last ?? 10) * 1.6
            VStack(spacing: 10) {
                Text("Kalınlık: \(model.tools.width, specifier: "%.1f")").font(.headline.monospacedDigit())
                Slider(value: Binding(get: { model.tools.width }, set: { model.tools.customWidths[key] = ($0 * 2).rounded() / 2 }), in: 0.5...top)
                Button("Varsayılana dön") { model.tools.customWidths[key] = nil }
            }
            .padding(18).frame(width: 280)
        }
    }

    private var isMarker: Bool { kind == .marker }
    private var palette: [String] { isMarker ? model.tools.markerPalette : model.tools.palette }
    private var current: String { selected.map { $0.shape?.strokeHex ?? $0.shape?.fillHex ?? $0.colorHex } ?? model.tools.color }

    /// Seçili renge yeniden dokununca o yuvanın rengi değiştirilir
    private var swatches: some View {
        HStack(spacing: 0) {
            ForEach(Array(palette.enumerated()), id: \.offset) { i, hex in
                let on = current == hex
                Circle().fill(Color(UIColor(hex: hex)))
                    .frame(width: 22, height: 22)
                    .overlay { if on { Image(systemName: "pencil").font(.system(size: 11, weight: .bold)).foregroundStyle(isMarker ? .black : .white) } }
                    .padding(2.5)
                    .overlay(Circle().stroke(Color(UIColor(hex: hex)), lineWidth: on ? 1.5 : 0))
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .contentShape(Rectangle())
                    .onTapGesture { if on { editColor = true } else { pick(hex) } }
                    .accessibilityElement()
                    .accessibilityLabel("Renk \(i + 1)").accessibilityIdentifier("color-\(i)")
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .popover(isPresented: $editColor) {
            ColorPanel(hex: current) { replaceColor(with: $0) }.frame(width: 360, height: 560)
        }
    }

    private func pick(_ hex: String) {
        model.tools.colors[kind.key] = hex
        model.edit(model.selectedItem) { i in
            if i.shape == nil { i.colorHex = hex; return }
            if i.shape?.strokeHex != nil { i.shape?.strokeHex = hex }
            if i.shape?.fillHex != nil { i.shape?.fillHex = hex }
        }
    }

    private func replaceColor(with hex: String) {
        guard hex != current else { return }
        if let i = palette.firstIndex(of: current), !palette.contains(hex) {
            if isMarker { model.tools.markerPalette[i] = hex } else { model.tools.palette[i] = hex }
        }
        pick(hex)
    }

    // MARK: Oynatıcı

    @ViewBuilder private var player: some View {
        let total = max(0.1, audio.playing?.duration ?? 0.1)
        action("gobackward.10", "10 saniye geri") { audio.seek(audio.time - 10) }
        action("goforward.10", "10 saniye ileri") { audio.seek(audio.time + 10) }
        Slider(value: Binding(get: { min(audio.time, total) }, set: { audio.seek($0) }), in: 0...total)
            .padding(.horizontal, 8).accessibilityLabel("Kayıt konumu")
        Text(clock(audio.time)).font(.footnote.monospacedDigit()).foregroundStyle(slate).frame(width: 46)
            .accessibilityIdentifier("playTime")
        Menu {
            Section("Kayıtlar") {
                ForEach(model.note.recordings) { r in Button("\(r.name) · \(clock(r.duration))") { model.play(r) } }
            }
            Picker("Hız", selection: $audio.rate) {
                ForEach([0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { Text("\($0, specifier: "%g")×").tag($0) }
            }.pickerStyle(.menu)
            Toggle("Yazıyla eşle", isOn: Binding(get: { model.replay }, set: { model.setReplay($0) }))
            Button { sheet = .recordings } label: { Label("Bütün kayıtlar ve döküm", systemImage: "text.quote") }
            if let r = audio.playing { Button("\(r.name) sil", role: .destructive) { confirm = r } }
            Button("Oynatıcıyı kapat") { model.closePlayer() }
        } label: { Image(systemName: "ellipsis.circle").foregroundStyle(slate).frame(width: 38, height: 40) }
            .accessibilityLabel("Kayıt seçenekleri").accessibilityIdentifier("playerMenu")
    }
}

/// Ayarlar: araç kutusunun birinci satırı
struct ToolbarEditor: View {
    @Binding var tools: ToolSettings
    private var hidden: [BarKey] { BarKey.allCases.filter { !tools.bar.contains($0) } }
    var body: some View {
        List {
            Section {
                ForEach(tools.bar) { k in row(k) }
                    .onMove { tools.bar.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { if tools.bar.count > 1 { tools.bar.remove(atOffsets: $0) } }
            } header: { Text("Birinci satır") } footer: { Text("Sürükleyerek sırala, kaldırdıkların › sayfasında durur. En fazla 9 araç.") }
            Section("Diğer araçlar") {
                ForEach(hidden) { k in
                    Button { tools.bar.append(k) } label: { HStack { Image(systemName: "plus.circle.fill").foregroundStyle(.green); row(k) } }.disabled(tools.bar.count >= 9)
                }
            }
            Button("Varsayılana dön") { tools.bar = BarKey.standard }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Araç kutusu")
    }
    private func row(_ k: BarKey) -> some View {
        Label(k.title, systemImage: k == .insert ? "plus.circle" : k == .mic ? "mic" : ToolKind(rawValue: k.rawValue)?.icon ?? "circle")
    }
}
