import PencilKit
import UIKit

/// Kementle seçilenler. Çizgiler `drawing.strokes` içindeki sıralarıyla tutulur; çizim değişince seçim bırakılır.
struct Selection: Equatable {
    var strokes: [Int] = []
    var items: Set<UUID> = []
    var tapes: Set<UUID> = []
    /// Belge koordinatlarında sınır kutusu
    var box: CGRect = .null
    var isEmpty: Bool { strokes.isEmpty && items.isEmpty && tapes.isEmpty }
}

/// Notlar arasında da yapıştırılabilen kes/kopyala içeriği. Konumlar kutunun ortasına göredir.
struct Clip {
    static var shared: Clip?
    var ink: PKDrawing
    var items: [(item: Item, image: Data?)]
    var tapes: [Tape]
    var box: CGRect
    var pasteboardVersion = 0
}

@MainActor
extension EditorModel {
    private func origin(_ page: UUID) -> CGPoint {
        pageRect(for: page)?.origin ?? .zero
    }
    private var selectedInk: PKDrawing {
        PKDrawing(strokes: selection?.strokes.filter(cachedStrokes.indices.contains).map { cachedStrokes[$0] } ?? [])
    }
    private func affectedPages(strokes: [Int], extra: [CGRect] = []) -> Set<UUID> {
        var ids = Set<UUID>()
        let rects = cachedRects
        for i in strokes where cachedBounds.indices.contains(i) {
            let p = InkPages.pageIndex(y: cachedBounds[i].midY, rects: rects)
            if note.pages.indices.contains(p) { ids.insert(note.pages[p].id) }
        }
        for b in extra where !b.isNull {
            let p = InkPages.pageIndex(y: b.midY, rects: rects)
            if note.pages.indices.contains(p) { ids.insert(note.pages[p].id) }
        }
        return ids
    }
    /// Öğenin belge koordinatlarındaki merkezi (dönmüşken de aynı)
    func docCenter(_ i: Item) -> CGPoint {
        let o = origin(i.pageID)
        return CGPoint(x: i.frame.midX + o.x, y: i.frame.midY + o.y)
    }
    /// Dönmüş öğenin belge koordinatlarındaki sınır kutusu
    func docFrame(_ i: Item) -> CGRect {
        let o = origin(i.pageID), f = i.frame.offsetBy(dx: o.x, dy: o.y)
        let t = CGAffineTransform(translationX: f.midX, y: f.midY).rotated(by: i.angle).translatedBy(x: -f.midX, y: -f.midY)
        return f.applying(t)
    }

    // MARK: Seçme

    func select(inside poly: [CGPoint]) {
        let area = poly.box, filter = tools.lassoFilter
        guard area.width > 4 || area.height > 4 else { selection = nil; return }
        var s = Selection()
        if filter != 3, let range = InkPages.pageRange(yMin: area.minY, yMax: area.maxY, rects: cachedRects) {
            for p in range where pageStrokeIndices.indices.contains(p) {
                for i in pageStrokeIndices[p] where cachedBounds[i].intersects(area) {
                    let k = cachedStrokes[i]
                    let marker = k.ink.inkType == .marker
                    if (filter == 1 && marker) || (filter == 2 && !marker) { continue }
                    let pts = InkStyle.points(k)
                    if pts.filter(poly.polygonContains).count * 2 > pts.count { s.strokes.append(i) }
                }
            }
            s.strokes.sort()
        }
        if filter == 0 || filter == 3 {
            for i in note.items where i.fold == nil { let f = docFrame(i); if poly.polygonContains(CGPoint(x: f.midX, y: f.midY)) { s.items.insert(i.id) } }
            for t in note.tapes ?? [] {
                let o = origin(t.pageID)
                if poly.polygonContains(CGPoint(x: t.center.x + o.x, y: t.center.y + o.y)) { s.tapes.insert(t.id) }
            }
        }
        setSelection(s)
    }

    /// Tek dokunuşla seçme: önce kutu, yoksa en yakın çizgi
    func select(near p: CGPoint, reach: CGFloat) {
        var s = Selection()
        if let i = note.items.last(where: { $0.fold == nil && docFrame($0).insetBy(dx: -reach, dy: -reach).contains(p) }) { s.items = [i.id] } else if let t = tape(at: p) { s.tapes = [t.id] } else if let range = InkPages.pageRange(yMin: p.y - reach, yMax: p.y + reach, rects: cachedRects) {
            var found: Int?
            for pg in range.reversed() where pageStrokeIndices.indices.contains(pg) {
                if let hit = pageStrokeIndices[pg].reversed().first(where: { n in
                    cachedBounds[n].insetBy(dx: -reach, dy: -reach).contains(p) && InkStyle.points(cachedStrokes[n]).contains { Shapes.dist($0, p) < reach }
                }) {
                    found = hit
                    break
                }
            }
            if let found { s.strokes = [found] }
        }
        setSelection(s)
    }

    private func setSelection(_ s: Selection) {
        guard !s.isEmpty else { selection = nil; return }
        var s = s
        s.box = .null
        for i in s.strokes where cachedBounds.indices.contains(i) { s.box = s.box.union(cachedBounds[i]) }
        for i in note.items where s.items.contains(i.id) { s.box = s.box.union(docFrame(i)) }
        for t in note.tapes ?? [] where s.tapes.contains(t.id) {
            let o = origin(t.pageID), r = CGFloat(t.width) / 2
            s.box = s.box.union([t.a.cg, t.b.cg].box.insetBy(dx: -r, dy: -r).offsetBy(dx: o.x, dy: o.y))
        }
        selection = s
    }

    private func refreshSelection() {
        guard let s = selection else { return }
        selection = nil
        setSelection(s)
    }

    // MARK: Dönüştürme

    func transformSelection(_ t: CGAffineTransform) {
        guard let s = selection, !readOnly else { return }
        checkpoint(ink: true)
        let k = hypot(t.a, t.b), turn = atan2(t.b, t.a), rects = cachedRects
        let moved = selectedInk.transformed(using: t).strokes
        let dirtyBefore = affectedPages(strokes: s.strokes)
        var all = cachedStrokes
        var extraBounds: [CGRect] = []
        for (n, i) in s.strokes.enumerated() where all.indices.contains(i) && moved.indices.contains(n) {
            all[i] = moved[n]
            extraBounds.append(moved[n].renderBounds)
        }
        for n in note.items.indices where s.items.contains(note.items[n].id) {
            var i = note.items[n]
            let o = origin(i.pageID)
            let c = CGPoint(x: i.frame.midX + o.x, y: i.frame.midY + o.y).applying(t)
            let page = InkPages.pageIndex(y: c.y, rects: rects)
            i.width *= k; i.height *= k; i.fontSize *= k
            i.x = c.x - i.width / 2
            i.y = c.y - i.height / 2 - rects[page].minY
            i.pageID = note.pages[page].id
            if abs(turn) > 0.001 { i.rotation = Double(i.angle + turn) }
            note.items[n] = i
        }
        for n in (note.tapes ?? []).indices where s.tapes.contains(note.tapes![n].id) {
            var tp = note.tapes![n]
            let o = origin(tp.pageID)
            func map(_ p: Pt) -> CGPoint { CGPoint(x: p.x + o.x, y: p.y + o.y).applying(t) }
            let a = map(tp.a), b = map(tp.b), page = InkPages.pageIndex(y: (a.y + b.y) / 2, rects: rects)
            tp.a = Pt(a.x, a.y - rects[page].minY); tp.b = Pt(b.x, b.y - rects[page].minY)
            tp.width *= k
            tp.pageID = note.pages[page].id
            note.tapes![n] = tp
        }
        let dirty = dirtyBefore.union(affectedPages(strokes: [], extra: extraBounds))
        setInk(PKDrawing(strokes: all), dirty: dirty)
        controller?.items.sync()
        controller?.overlay.syncTapes()
        refreshSelection()
    }

    /// Seçili çizgileri tek tek değiştirir (renk, kalınlık, biçim)
    func restyleSelection(_ f: (PKStroke) -> PKStroke) {
        guard let s = selection, !s.strokes.isEmpty else { return }
        checkpoint(ink: true)
        let dirty = affectedPages(strokes: s.strokes)
        var all = cachedStrokes
        for i in s.strokes where all.indices.contains(i) { all[i] = f(all[i]) }
        setInk(PKDrawing(strokes: all), dirty: dirty)
        refreshSelection()
    }

    func recolorSelection(_ hex: String) {
        guard let s = selection else { return }
        let c = UIColor(hex: hex)
        checkpoint(ink: true)
        let dirty = affectedPages(strokes: s.strokes)
        for n in note.items.indices where s.items.contains(note.items[n].id) {
            if note.items[n].shape != nil {
                if note.items[n].shape?.strokeHex != nil { note.items[n].shape?.strokeHex = hex }
                if note.items[n].shape?.fillHex != nil { note.items[n].shape?.fillHex = hex }
            } else { note.items[n].colorHex = hex }
        }
        for n in (note.tapes ?? []).indices where s.tapes.contains(note.tapes![n].id) { note.tapes![n].colorHex = hex }
        var all = cachedStrokes
        for i in s.strokes where all.indices.contains(i) { all[i] = InkStyle.recolor(all[i], c) }
        setInk(PKDrawing(strokes: all), dirty: dirty)
        controller?.items.sync()
        controller?.overlay.syncTapes()
        refreshSelection()
    }

    /// Seçili kapalı çizgilerin içini doldurur; dolgu mürekkebin altında ayrı bir şekildir
    func fillSelection(_ hex: String) {
        guard let s = selection else { return }
        let polys = s.strokes.compactMap { cachedStrokes.indices.contains($0) ? InkStyle.closedPath(cachedStrokes[$0]) : nil }
        let shapes = note.items.filter { s.items.contains($0.id) && $0.shape?.kind.isLine == false }
        guard !polys.isEmpty || !shapes.isEmpty else { alert = "Doldurmak için başı sonuyla birleşen bir şekil seç."; return }
        checkpoint()
        let rects = cachedRects
        for p in polys {
            let b = p.box, page = InkPages.pageIndex(y: b.midY, rects: rects)
            var i = Item(pageID: note.pages[page].id, x: b.minX, y: b.minY - rects[page].minY, width: max(1, b.width), height: max(1, b.height))
            i.shape = ShapeSpec(kind: .polygon, strokeHex: nil, fillHex: hex, points: p.map { Pt(($0.x - b.minX) / max(1, b.width), ($0.y - b.minY) / max(1, b.height)) })
            note.items.append(i)
            selection?.items.insert(i.id)
        }
        for sh in shapes { if let n = note.items.firstIndex(where: { $0.id == sh.id }) { note.items[n].shape?.fillHex = hex } }
        controller?.items.sync()
        changed()
        refreshSelection()
    }

    // MARK: Pano

    private func makeClip() -> Clip? {
        guard let s = selection else { return nil }
        let b = s.box, back = CGAffineTransform(translationX: -b.midX, y: -b.midY)
        let items = note.items.filter { s.items.contains($0.id) }.map { i -> (item: Item, image: Data?) in
            var c = i
            let o = origin(i.pageID)
            c.x += o.x - b.midX; c.y += o.y - b.midY
            return (c, i.image.flatMap { try? Data(contentsOf: dir.appendingPathComponent($0)) })
        }
        let tapes = (note.tapes ?? []).filter { s.tapes.contains($0.id) }.map { t -> Tape in
            var c = t
            let o = origin(t.pageID)
            c.a = Pt(t.a.x + o.x - b.midX, t.a.y + o.y - b.midY); c.b = Pt(t.b.x + o.x - b.midX, t.b.y + o.y - b.midY)
            return c
        }
        return Clip(ink: selectedInk.transformed(using: back), items: items, tapes: tapes, box: b)
    }

    func copySelection() {
        guard var c = makeClip() else { return }
        // Başka uygulamalara resim olarak yapıştırılabilsin
        if let img = selectionImage() { UIPasteboard.general.image = img }
        c.pasteboardVersion = UIPasteboard.general.changeCount
        Clip.shared = c
    }

    func paste() {
        guard !readOnly else { return }
        let pb = UIPasteboard.general
        if let c = Clip.shared, c.pasteboardVersion == pb.changeCount || !(pb.hasImages || pb.hasStrings) { insert(c, offset: nil); return }
        if let i = pb.image, let d = i.pngData() { addImage(d) } else if let t = pb.string {
            var i = place(420, 40)
            i.text = t
            i.colorHex = tools.colors["text"] ?? "#1C1C1E"
            add(i)
        }
    }

    /// PDF'te çevrelenen alanı, üstündeki yazılarla birlikte kaynağına bağlı bir resim olarak panoya alır
    func takeExcerpt(_ area: CGRect) {
        let i = InkPages.pageIndex(y: area.midY, rects: cachedRects)
        guard note.pages.indices.contains(i), note.pages[i].pdf != nil else { alert = "Alıntı için PDF sayfasında bir alan çevrele."; return }
        let page = cachedRects[i], b = area.intersection(page)
        guard !b.isNull, b.width > 12, b.height > 12 else { return }
        let f = UIGraphicsImageRendererFormat()
        f.scale = 2.5
        f.opaque = true
        let img = UIGraphicsImageRenderer(size: b.size, format: f).image { c in
            c.cgContext.translateBy(x: page.minX - b.minX, y: page.minY - b.minY)
            PaperRenderer(note: note, dir: dir).draw(page: i, drawing: PKDrawing(), inkScale: 2.5, localInk: pageDrawing(at: i, local: true), in: c.cgContext)
        }
        guard let png = img.pngData() else { return }
        let w = min(560, b.width), h = w * b.height / b.width
        var item = Item(pageID: note.pages[i].id, x: Double(-w / 2), y: Double(-h / 2), width: Double(w), height: Double(h))
        item.image = "alinti.png"
        item.link = "source:\(note.id.uuidString)/\(note.pages[i].id.uuidString)"
        UIPasteboard.general.image = img
        Clip.shared = Clip(ink: PKDrawing(), items: [(item: item, image: png)], tapes: [], box: CGRect(x: -w / 2, y: -h / 2, width: w, height: h),
                           pasteboardVersion: UIPasteboard.general.changeCount)
        excerpt = .ready
    }

    func duplicateSelection() { if let c = makeClip() { insert(c, offset: CGPoint(x: c.box.midX + 24, y: c.box.midY + 24)) } }

    private func insert(_ c: Clip, offset: CGPoint?) {
        let page = min(currentPage, note.pages.count - 1), rects = cachedRects
        let mid = controller?.visibleCenter(inPage: page) ?? CGPoint(x: 400, y: 400)
        let at = offset ?? CGPoint(x: mid.x, y: mid.y + rects[page].minY)
        checkpoint(ink: true)
        var s = Selection()
        for (item, image) in c.items {
            var i = item
            i.id = UUID()
            let cy = i.y + i.height / 2 + at.y, p = InkPages.pageIndex(y: cy, rects: rects)
            i.x += at.x; i.y += at.y - rects[p].minY
            i.pageID = note.pages[p].id
            if let image {
                let f = "\(UUID().uuidString).png"
                guard (try? image.write(to: dir.appendingPathComponent(f), options: .atomic)) != nil else { continue }
                i.image = f
            }
            note.items.append(i)
            s.items.insert(i.id)
        }
        for tape in c.tapes {
            var t = tape
            t.id = UUID()
            let p = InkPages.pageIndex(y: t.center.y + at.y, rects: rects)
            t.a = Pt(t.a.x + at.x, t.a.y + at.y - rects[p].minY); t.b = Pt(t.b.x + at.x, t.b.y + at.y - rects[p].minY)
            t.pageID = note.pages[p].id
            note.tapes = (note.tapes ?? []) + [t]
            s.tapes.insert(t.id)
        }
        let first = cachedStrokes.count
        var d = drawing
        let pasted = c.ink.transformed(using: CGAffineTransform(translationX: at.x, y: at.y))
        let pastedBounds = pasted.strokes.map(\.renderBounds)
        d.append(pasted)
        s.strokes = Array(first..<(first + pastedBounds.count))
        tools.kind = .lasso
        setInk(d, dirty: affectedPages(strokes: [], extra: pastedBounds))
        controller?.items.sync()
        controller?.overlay.syncTapes()
        setSelection(s)
    }

    func deleteSelection() {
        guard let s = selection, !readOnly else { return }
        checkpoint(ink: true)
        remove(s)
    }

    private func remove(_ s: Selection) {
        let dirty = affectedPages(strokes: s.strokes)
        selection = nil
        let drop = Set(s.strokes)
        note.items.removeAll { s.items.contains($0.id) }
        note.tapes?.removeAll { s.tapes.contains($0.id) }
        setInk(PKDrawing(strokes: cachedStrokes.enumerated().filter { !drop.contains($0.offset) }.map(\.element)), dirty: dirty)
        controller?.items.sync()
        controller?.overlay.syncTapes()
    }

    // MARK: Dönüştür

    func selectionText() -> String {
        var parts: [String] = []
        let d = selectedInk
        if !d.strokes.isEmpty {
            let t = Handwriting.recognize(d, in: d.bounds.insetBy(dx: -30, dy: -30)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { parts.append(t) }
        }
        if let s = selection, !s.items.isEmpty {
            let texts = note.items.filter { s.items.contains($0.id) }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
                .compactMap { $0.text?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            parts += texts
        }
        return parts.joined(separator: "\n")
    }

    func convertSelectionToText() {
        guard let s = selection, !s.strokes.isEmpty else { return }
        let t = selectionText()
        guard !t.isEmpty else { alert = "Yazı tanınamadı. Biraz daha büyük ve ayrık yazmayı dene."; return }
        let ink = selectedInk, page = InkPages.pageIndex(y: ink.bounds.midY, rects: cachedRects)
        checkpoint(ink: true)
        remove(Selection(strokes: s.strokes))
        let lines = Double(t.components(separatedBy: "\n").count)
        var i = Item(pageID: note.pages[page].id, x: ink.bounds.minX, y: ink.bounds.minY - cachedRects[page].minY,
                     width: max(120, ink.bounds.width + 40), height: ink.bounds.height, text: t)
        i.fontSize = min(48, max(14, (Double(ink.bounds.height) / lines * 0.62).rounded()))
        if let c = ink.strokes.first?.ink.color { i.colorHex = c.hex == "#000000" ? "#1C1C1E" : c.hex }
        note.items.append(i)
        tools.kind = .text
        selectedItem = i.id
        controller?.items.sync()
        changed()
    }

    /// El yazısı işlemi hesaplar ya da x içeriyorsa grafiğini ekler
    func solveSelection() {
        let raw = selectionText().replacingOccurrences(of: "\n", with: "")
        let t = raw.hasSuffix("=") ? String(raw.dropLast()) : raw
        guard let f = Formula(t) else { alert = raw.isEmpty ? "Yazı tanınamadı." : "“\(raw)” bir işlem olarak anlaşılamadı."; return }
        let box = selection?.box ?? .zero
        if t.lowercased().contains("x"), !t.lowercased().hasPrefix("exp") {
            var i = place(420, 320)
            i.graph = GraphSpec(f: [t])
            add(i)
        } else {
            let page = InkPages.pageIndex(y: box.midY, rects: cachedRects), v = f.eval(0)
            guard v.isFinite else { alert = "Sonuç tanımsız."; return }
            var i = Item(pageID: note.pages[page].id, x: Double(min(box.maxX + 8, note.pages[page].w - 130)), y: Double(box.midY - cachedRects[page].minY) - 20.0,
                         width: 180, height: 40, text: (raw.hasSuffix("=") ? "" : "= ") + String(format: "%.6g", v).replacingOccurrences(of: ".", with: ","))
            i.fontSize = min(44, max(18, Double(box.height) * 0.6))
            i.colorHex = "#1769FF"
            add(i)
        }
    }

    // MARK: Görüntü

    func selectionImage(paper: Bool = false) -> UIImage? {
        guard let s = selection, !s.box.isNull else { return nil }
        let b = s.box.insetBy(dx: -6, dy: -6), ink = selectedInk
        let f = UIGraphicsImageRendererFormat()
        f.scale = min(3, 3000 / max(b.width, b.height))
        f.opaque = paper
        let inkStyle = note.inkStyle
        return UIGraphicsImageRenderer(size: b.size, format: f).image { c in
            if paper { note.pageBackground(for: note.pages[min(InkPages.pageIndex(y: b.midY, rects: cachedRects), note.pages.count - 1)]).setFill(); c.fill(CGRect(origin: .zero, size: b.size)) }
            c.cgContext.translateBy(x: -b.minX, y: -b.minY)
            for i in note.items where s.items.contains(i.id) {
                let o = origin(i.pageID)
                let p = note.itemPaper(on: i.pageID)
                c.cgContext.saveGState()
                c.cgContext.translateBy(x: o.x, y: o.y)
                PaperRenderer.drawItem(i, paper: p, scale: note.scale(on: i.pageID), dir: dir, ctx: c.cgContext)
                c.cgContext.restoreGState()
            }
            if !ink.strokes.isEmpty {
                UITraitCollection(userInterfaceStyle: inkStyle).performAsCurrent {
                    ink.image(from: b, scale: f.scale).draw(in: b)
                }
            }
            for t in note.tapes ?? [] where s.tapes.contains(t.id) {
                let o = origin(t.pageID)
                c.cgContext.saveGState()
                c.cgContext.translateBy(x: o.x, y: o.y)
                PaperRenderer.drawTape(t, in: c.cgContext)
                c.cgContext.restoreGState()
            }
        }
    }
}
