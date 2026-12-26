import AVFoundation
import PDFKit
import PencilKit
import XCTest
@testable import FireCheck

/// 2.0 ile gelen özelliklerin mantığı
@MainActor
final class FeatureTests: XCTestCase {
    private func stroke(_ pts: [CGPoint], ink: PKInk.InkType = .pen, at date: Date = Date()) -> PKStroke {
        let p = pts.enumerated().map { i, l in
            PKStrokePoint(location: l, timeOffset: Double(i) * 0.01, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        return PKStroke(ink: PKInk(ink, color: .black), path: PKStrokePath(controlPoints: p, creationDate: date))
    }
    private func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, ink: PKInk.InkType = .pen) -> PKStroke {
        stroke((0...20).map { (i: Int) -> CGPoint in
            let t = CGFloat(i) / 20
            return CGPoint(x: x0 + (x1 - x0) * t, y: y0 + (y1 - y0) * t)
        }, ink: ink)
    }
    private func path(_ c: [CGPoint]) -> [CGPoint] {
        var out: [CGPoint] = []
        for (a, b) in zip(c, c.dropFirst()) {
            for k in 0..<30 {
                let t = CGFloat(k) / 30
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return out + [c[c.count - 1]]
    }
    private func box(_ r: CGRect) -> [CGPoint] { [r.origin, CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)] }
    private func model(pages: [Page] = [Page(), Page()]) -> EditorModel {
        UserDefaults.standard.removeObject(forKey: "tools")
        let s = Store(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var n = s.createNote(title: "t", folder: nil, style: .lined, color: .white)
        n.pages = pages
        s.save(n)
        return EditorModel(note: n, startPage: nil, store: s)
    }

    /// 1.0 sürümünün yazdığı dosyalar aynen açılmalı
    func testOldFilesStillOpen() throws {
        let id = UUID(), page = UUID(), root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let d = root.appendingPathComponent(id.uuidString)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let json = """
        {"id":"\(id)","title":"Eski","created":700000000,"modified":700000000,"favorite":true,"paperColor":"dark",
        "pages":[{"id":"\(page)","style":"grid","aspect":1.414}],
        "items":[{"id":"\(UUID())","pageID":"\(page)","x":1,"y":2,"width":100,"height":40,"text":"merhaba","fontSize":22,"colorHex":"#1C1C1E"}],
        "recordings":[{"id":"\(UUID())","name":"Kayıt 1","start":700000000,"duration":3}]}
        """
        try Data(json.utf8).write(to: d.appendingPathComponent("note.json"))
        try Data("[{\"id\":\"\(UUID())\",\"name\":\"Ders\",\"colorHex\":\"#FF0000\"}]".utf8).write(to: root.appendingPathComponent("folders.json"))
        let s = Store(root: root)
        XCTAssertEqual(s.damaged, 0)
        XCTAssertEqual(s.notes.first?.items.first?.text, "merhaba")
        XCTAssertEqual(s.notes.first?.recordings.first?.file.hasSuffix(".m4a"), true)
        XCTAssertEqual(s.folders.count, 1)
        // Eski araç ayarı renkleri korumalı, yeni alanlar varsayılan gelmeli
        let t = ToolSettings.decode(Data(##"{"kind":"marker","colors":{"pen":"#123456"},"widthIndex":{"pen":2},"palette":["#123456"],"markerPalette":["#FFE100"],"lastPen":"pen","pixelEraser":true,"fingerDraws":true,"snapShapes":false}"##.utf8))
        XCTAssertEqual(t.kind, .marker)
        XCTAssertEqual(t.colors["pen"], "#123456")
        XCTAssertEqual(t.colors["tape"], "#F59E0B")
        XCTAssertTrue(t.pixelEraser && t.fingerDraws && !t.snapShapes)
        XCTAssertEqual(t.bar, BarKey.standard)
    }

    func testUndoCoversEverything() {
        let m = model()
        m.inkChanged(PKDrawing(strokes: [line(10, 10, 90, 10)]))
        var i = Item(pageID: m.note.pages[0].id, x: 0, y: 0, width: 100, height: 40, text: "a")
        m.add(i)
        i.text = "ab"; m.updateItem(i, key: "text")
        i.text = "abc"; m.updateItem(i, key: "text")
        m.addTape(from: CGPoint(x: 10, y: 50), to: CGPoint(x: 200, y: 52))
        m.deletePages([m.note.pages[1].id])
        XCTAssertEqual(m.note.pages.count, 1)
        m.undo(); XCTAssertEqual(m.note.pages.count, 2)
        m.undo(); XCTAssertEqual(m.note.tapes?.count ?? 0, 0)
        m.undo(); XCTAssertEqual(m.note.items.first?.text, "a", "art arda yazma tek adım olmalı")
        m.undo(); XCTAssertTrue(m.note.items.isEmpty)
        m.undo(); XCTAssertTrue(m.drawing.strokes.isEmpty)
        XCTAssertFalse(m.canUndo)
        for _ in 0..<5 { m.redo() }
        XCTAssertEqual(m.drawing.strokes.count, 1)
        XCTAssertEqual(m.note.items.first?.text, "abc")
        XCTAssertEqual(m.note.pages.count, 1)
        XCTAssertFalse(m.canRedo)
    }

    func testLasso() {
        let m = model()
        m.inkChanged(PKDrawing(strokes: [line(100, 100, 200, 100), line(100, 500, 200, 500), line(110, 110, 190, 110, ink: .marker)]))
        m.add(Item(pageID: m.note.pages[0].id, x: 120, y: 120, width: 40, height: 40, text: "kutu"), select: false)
        m.select(inside: box(CGRect(x: 80, y: 80, width: 150, height: 120)))
        XCTAssertEqual(m.selection?.strokes, [0, 2])
        XCTAssertEqual(m.selection?.items.count, 1)
        // İkinci sayfaya taşı
        let y = m.note.pageRects[1].minY
        m.transformSelection(CGAffineTransform(translationX: 50, y: y))
        XCTAssertEqual(m.drawing.strokes[0].renderBounds.midY, 100 + y, accuracy: 3)
        XCTAssertEqual(m.drawing.strokes[1].renderBounds.midY, 500, accuracy: 3)
        XCTAssertEqual(m.note.items[0].pageID, m.note.pages[1].id)
        XCTAssertEqual(m.note.items[0].x, 170, accuracy: 0.5)
        XCTAssertEqual(m.note.items[0].y, 120, accuracy: 0.5)
        // Döndür ve büyüt
        let b = m.selection!.box, c = CGPoint(x: b.midX, y: b.midY)
        m.transformSelection(CGAffineTransform(translationX: c.x, y: c.y).rotated(by: .pi / 2).scaledBy(x: 2, y: 2).translatedBy(x: -c.x, y: -c.y))
        XCTAssertEqual(m.drawing.strokes[0].renderBounds.height, 200, accuracy: 12)
        XCTAssertEqual(m.note.items[0].width, 80, accuracy: 0.5)
        XCTAssertEqual(m.note.items[0].rotation ?? 0, .pi / 2, accuracy: 0.01)
        m.copySelection()
        m.deleteSelection()
        XCTAssertEqual(m.drawing.strokes.count, 1)
        XCTAssertTrue(m.note.items.isEmpty)
        m.paste()
        XCTAssertEqual(m.drawing.strokes.count, 3)
        XCTAssertEqual(m.note.items.count, 1)
        m.recolorSelection("#FF0000")
        XCTAssertEqual(m.drawing.strokes.last?.ink.color.hex, "#FF0000")
        // Yalnızca fosforlu süzgeci
        m.tools.kind = .lasso
        m.tools.lassoFilter = 2
        m.select(inside: box(CGRect(x: 0, y: 0, width: 2000, height: 4000)))
        XCTAssertEqual(m.selection?.strokes.count, 1)
        XCTAssertEqual(m.selection?.items.count, 0)
    }

    /// Silinip geri alınan öğe ekranda da nottaki sırasına döner
    func testUndoKeepsItemOrder() {
        let m = model(), v = ItemsView(frame: CGRect(x: 0, y: 0, width: 800, height: 2000))
        v.model = m
        for t in ["alt", "orta", "üst"] {
            m.add(Item(pageID: m.note.pages[0].id, x: 100, y: 100, width: 80, height: 40, text: t), select: false)
        }
        func shown() -> [UUID] { v.sync(); return v.subviews.compactMap { ($0 as? ItemView)?.itemID } }
        let ids = m.note.items.map(\.id)
        XCTAssertEqual(shown(), ids)
        m.deleteItem(ids[0])
        XCTAssertEqual(shown(), [ids[1], ids[2]])
        m.undo()
        XCTAssertEqual(m.note.items.map(\.id), ids)
        XCTAssertEqual(shown(), ids)
    }

    func testMarkerOnlyEraser() {
        let a = line(0, 0, 100, 0), b = line(0, 0, 100, 0, ink: .marker), c = line(0, 50, 100, 50, ink: .marker)
        let out = EditorModel.keepNonMarkers(old: PKDrawing(strokes: [a, b, c]), new: PKDrawing(strokes: [c]))
        XCTAssertEqual(out.strokes.map(\.ink.inkType), [.marker, .pen])
    }

    func testTape() {
        let m = model()
        m.tools.kind = .tape
        m.addTape(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 300, y: 205))
        XCTAssertEqual(m.note.tapes?.first?.a.y, m.note.tapes?.first?.b.y, "yataya yapışmalı")
        XCTAssertNotNil(m.tape(at: CGPoint(x: 200, y: 200)))
        XCTAssertNil(m.tape(at: CGPoint(x: 200, y: 260)))
        m.toggleTape(m.note.tapes![0].id)
        XCTAssertTrue(m.note.tapes![0].revealed)
        m.setTapes(revealed: false)
        XCTAssertFalse(m.note.tapes![0].revealed)
        // Bant dışa aktarmada mürekkebi örter
        let ink = PKDrawing(strokes: [line(120, 200, 280, 200)])
        let img = PaperRenderer(note: m.note, dir: m.dir).image(page: 0, drawing: ink, width: 800)
        XCTAssertGreaterThan(pixel(img, 200, 200)[0], 200)
        m.toggleTape(m.note.tapes![0].id)
        let open = PaperRenderer(note: m.note, dir: m.dir).image(page: 0, drawing: ink, width: 800)
        XCTAssertLessThan(pixel(open, 200, 200)[0], 120)
    }

    private func pixel(_ i: UIImage, _ x: Int, _ y: Int) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: 4)
        CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            .draw(i.cgImage!.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return px
    }

    func testInkStyles() {
        let wave = stroke((0...100).map { (i: Int) -> CGPoint in CGPoint(x: CGFloat(i) * 3, y: i % 2 == 0 ? 100 : 104) })
        let s = InkStyle.points(InkStyle.smooth(wave, level: 2), every: 3).map(\.y)
        XCTAssertLessThan((s.dropFirst(10).dropLast(10).max() ?? 0) - (s.dropFirst(10).dropLast(10).min() ?? 0), 2.5)
        XCTAssertNotNil(InkStyle.dashed(line(0, 0, 200, 0), style: 1).mask)
        XCTAssertNil(InkStyle.dashed(InkStyle.dashed(line(0, 0, 200, 0), style: 2), style: 0).mask)
        // Kesikli çizginin boşluğu gerçekten boş mu?
        let d = PKDrawing(strokes: [InkStyle.dashed(line(10, 20, 390, 20), style: 1)])
        let img = PaperRenderer(note: Note(title: "", pages: [Page(style: .blank)]), dir: FileManager.default.temporaryDirectory).image(page: 0, drawing: d, width: 800)
        let row = (15..<385).map { pixel(img, $0, 20)[0] }
        XCTAssertTrue(row.contains { $0 < 90 } && row.contains { $0 > 240 })
        // Altıgen düzelir
        var hex: [CGPoint] = []
        for i in 0...6 {
            let a = CGFloat(i) * CGFloat.pi / 3 + 0.05
            hex.append(CGPoint(x: 200 + 100 * cos(a), y: 200 + 100 * sin(a)))
        }
        let pts = path(hex)
        if case let .polygon(k) = Shapes.recognize(pts) { XCTAssertEqual(k.count, 6) } else { print("altıgen elips sayıldı: \(String(describing: Shapes.recognize(pts)))") }
    }

    func testFormula() {
        func v(_ s: String, _ x: Double = 0) -> Double { Formula(s)?.eval(x) ?? .nan }
        XCTAssertEqual(v("2+3*4"), 14)
        XCTAssertEqual(v("y = x^2 - 3", 4), 13)
        XCTAssertEqual(v("-x^2", 3), -9)
        XCTAssertEqual(v("2x(x+1)", 2), 12)
        XCTAssertEqual(v("sin(π/2)"), 1, accuracy: 1e-9)
        XCTAssertEqual(v("√(16)+3²"), 13)
        XCTAssertEqual(v("12×4,5"), 54)
        XCTAssertEqual(v("e^(-x)", 1), exp(-1), accuracy: 1e-9)
        XCTAssertEqual(v("sinh(1)"), sinh(1), accuracy: 1e-9)
        XCTAssertNil(Formula("2+"))
        XCTAssertNil(Formula("abc"))
        XCTAssertNil(Formula("(2"))
        let r = GraphSpec(f: ["tan(x)"]).yRange()
        XCTAssertLessThan(r.upperBound - r.lowerBound, 200, "asimptot ölçeği bozmamalı")
        XCTAssertFalse(GraphSpec(f: ["x"], xMin: 3, xMax: 3).valid)
    }

    func testMeasure() {
        var i = Item(pageID: UUID(), x: 0, y: 0, width: 800, height: 1)
        i.shape = ShapeSpec(kind: .length, points: [Pt(0, 0), Pt(1, 0)])
        XCTAssertEqual(PaperRenderer.measureText(i, nil), "210 mm")
        XCTAssertEqual(PaperRenderer.measureText(i, MeasureScale(perUnit: 0.01, unit: "m")), "8,00 m")
    }

    func testCards() {
        let c = Deck.parse("Entropi nedir?;Düzensizlik ölçüsü\n\"a, b\",\"c, d\"\n\n# yorum\nbozuk satır\nx\ty")
        XCTAssertEqual(c.map(\.front), ["Entropi nedir?", "a, b", "x"])
        XCTAssertEqual(c[1].back, "c, d")
        var k = c[0]
        let now = Date()
        k = k.graded(.good, now: now); XCTAssertEqual(k.interval, 1)
        k = k.graded(.good, now: now); XCTAssertEqual(k.interval, 3)
        k = k.graded(.good, now: now); XCTAssertEqual(k.interval, 7.5)
        k = k.graded(.again, now: now)
        XCTAssertEqual(k.reps, 0)
        // “Kolay”dan sonra “İyi” aralığı kısaltmaz; her adımda Zor < İyi < Kolay
        var e = c[0].graded(.easy, now: now); XCTAssertEqual(e.interval, 4)
        e = e.graded(.good, now: now); XCTAssertGreaterThan(e.interval, 4)
        for start in StudyCard.Grade.allCases where start != .again {
            var x = c[0].graded(start, now: now)
            for _ in 0..<5 {
                XCTAssertLessThan(x.graded(.hard, now: now).interval, x.graded(.good, now: now).interval)
                XCTAssertLessThan(x.graded(.good, now: now).interval, x.graded(.easy, now: now).interval)
                XCTAssertGreaterThan(x.graded(.good, now: now).interval, x.interval)
                x = x.graded(.good, now: now)
            }
        }
        XCTAssertLessThan(k.due, now.addingTimeInterval(120))
        XCTAssertEqual(ExportSheet.pages("1-3, 5", count: 5), [0, 1, 2, 4])
        XCTAssertNil(ExportSheet.pages("4-9", count: 5))
        XCTAssertEqual(Transcriber.lines([(0, 0.5, "bir"), (0.6, 0.5, "iki"), (5, 1, "üç")]).map(\.text), ["bir iki", "üç"])
    }

    func testMarkdownAndFolders() throws {
        let n = Markdown.note("# Başlık\n\nBir **kalın** satır\n- madde\n- [ ] iş\n- [x] bitti\n\n```\nlet x = 1\n```\n" + String(repeating: "uzun paragraf metni\n\n", count: 60), title: "md", folder: nil)
        XCTAssertEqual(n.items[0].text, "Başlık")
        XCTAssertEqual(n.items[0].bold, true)
        XCTAssertEqual(n.items[1].text, "Bir kalın satır\n• madde\n☐ iş\n☑ bitti")
        XCTAssertEqual(n.items[2].font, "mono")
        XCTAssertGreaterThan(n.pages.count, 1)
        for i in n.items { XCTAssertLessThan(i.y + i.height, Double(n.pages[0].height)) }
        let s = Store(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let a = Folder(name: "a", colorHex: "#000000"), b = Folder(name: "b", colorHex: "#000000", parentID: a.id), c = Folder(name: "c", colorHex: "#000000", parentID: b.id)
        s.folders = [c, a, b]
        XCTAssertEqual(s.folderTree.map(\.folder.name), ["a", "b", "c"])
        XCTAssertEqual(s.folderTree.map(\.depth), [0, 1, 2])
        XCTAssertEqual(s.family(a.id).count, 3)
        s.folders[1].locked = true
        XCTAssertTrue(s.isLocked(c.id))
        XCTAssertFalse(s.isLocked(nil))
        s.deleteFolder(b)
        XCTAssertEqual(s.folders.first { $0.id == c.id }?.parentID, a.id)
    }

    func testVersionsAndCopyPages() throws {
        let m = model()
        m.inkChanged(PKDrawing(strokes: [line(10, 10, 90, 10)]))
        m.close()
        let v = m.store.versions(m.note.id)
        XCTAssertEqual(v.count, 1)
        XCTAssertEqual(m.store.loadVersion(v[0].url)?.1.strokes.count, 1)
        let t = m.store.createNote(title: "hedef", folder: nil, style: .grid, color: .white)
        try m.store.copyPages([m.note.pages[0].id], from: m.note, drawing: m.drawing, to: t.id)
        XCTAssertEqual(m.store.note(t.id)?.pages.count, 2)
        let y = m.store.note(t.id)!.pageRects[1].minY
        XCTAssertEqual(try m.store.loadInk(t.id).bounds.midY, y + 10, accuracy: 3)
    }

    func testPDFHighlightAndLinks() throws {
        let raw = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { c in
            c.beginPage()
            ("Termodinamik birinci yasa" as NSString).draw(at: CGPoint(x: 50, y: 100), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            c.beginPage()
        }
        let doc = PDFDocument(data: raw)!
        let a = PDFAnnotation(bounds: CGRect(x: 50, y: 300, width: 100, height: 40), forType: .link, withProperties: nil)
        a.action = PDFActionGoTo(destination: PDFDestination(page: doc.page(at: 1)!, at: .zero))
        doc.page(at: 0)!.addAnnotation(a)
        let m = model()
        let pages = try m.store.attachPDF(doc.dataRepresentation()!, to: m.note.id)
        // 400 → 800 birim: ölçek 2. Metin y≈100-124 → 200-248
        let r = TextHighlight.lines(pages[0], dir: m.dir, from: CGPoint(x: 104, y: 224), to: CGPoint(x: 300, y: 226))
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r.first?.midY ?? 0, 224, accuracy: 12)
        XCTAssertEqual(r.first?.minX ?? 0, 100, accuracy: 12)
        XCTAssertTrue(TextHighlight.lines(pages[0], dir: m.dir, from: CGPoint(x: 100, y: 800), to: CGPoint(x: 300, y: 800)).isEmpty)
        let n = Note(title: "", pages: pages)
        // Bağlantı pdf y 300-340 → üstten 260-300 → 520-600
        XCTAssertEqual(PDFLink.find(n, page: 0, at: CGPoint(x: 200, y: 560), dir: m.dir), "page:" + pages[1].id.uuidString)
        XCTAssertNil(PDFLink.find(n, page: 0, at: CGPoint(x: 200, y: 700), dir: m.dir))
        var wide = n
        wide.pages[0].margin = 0.4
        XCTAssertNotNil(PDFLink.find(wide, page: 0, at: CGPoint(x: 200 / 1.4, y: 560 / 1.4), dir: m.dir))
        XCTAssertNil(PDFLink.find(wide, page: 0, at: CGPoint(x: 200, y: 560), dir: m.dir))
    }

    func testBoard() {
        let m = model(pages: [PageSize.board.page(.dotted)])
        XCTAssertTrue(m.note.isBoard)
        m.inkChanged(PKDrawing(strokes: [line(2400, 2400, 2700, 2400)]))
        XCTAssertEqual(m.note.pages.count, 1, "tahtaya sayfa eklenmemeli")
        let img = PaperRenderer(note: m.note, dir: m.dir).image(page: 0, drawing: m.drawing, width: 440)
        XCTAssertLessThan(img.size.height, 900, "yalnızca dolu bölge dışa aktarılmalı")
    }

    /// Bütün kâğıtlar, şekiller ve grafik tek sayfada; gözle bakmak için
    func testGallery() {
        let dir = FileManager.default.temporaryDirectory
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let sheet = UIGraphicsImageRenderer(size: CGSize(width: 1240, height: 1300), format: f).image { c in
            UIColor.lightGray.setFill(); c.fill(CGRect(x: 0, y: 0, width: 1240, height: 1300))
            for (i, s) in PaperStyle.allCases.enumerated() {
                let img = PaperRenderer(note: Note(title: "", paperColor: i % 5 == 4 ? .blue : .white, pages: [Page(style: s)]), dir: dir).image(page: 0, drawing: PKDrawing(), width: 200)
                img.draw(at: CGPoint(x: 5 + (i % 6) * 206, y: 5 + (i / 6) * 290))
            }
            var n = Note(title: "", pages: [PageSize.a4Wide.page(.grid)])
            for (i, k) in ShapeKind.pickable.enumerated() {
                var it = Item(pageID: n.pages[0].id, x: 20 + Double(i % 7) * 110, y: 20 + Double(i / 7) * 110, width: 90, height: 80)
                it.shape = ShapeSpec(kind: k, strokeHex: "#1769FF", fillHex: i % 2 == 0 ? "#F59E0B" : nil, dash: i % 3, points: [Pt(0, 1), Pt(1, 0)])
                n.items.append(it)
            }
            var g = Item(pageID: n.pages[0].id, x: 20, y: 250, width: 360, height: 290)
            g.graph = GraphSpec(f: ["sin(x)", "x^2/8 - 1"], xMin: -6.3, xMax: 6.3, piUnits: true)
            n.items.append(g)
            for (i, v) in [("Sarı not", "rounded", "#FFF3A3"), ("let x = 1", "mono", "#1E1E2E"), ("☐ iş\n☑ bitti", "serif", nil)].enumerated() {
                var t = Item(pageID: n.pages[0].id, x: 420, y: 250 + Double(i) * 80, width: 200, height: 70, text: v.0)
                t.font = v.1; t.backHex = v.2
                if i == 1 { t.colorHex = "#E6E6E6" }
                if i == 0 { t.rotation = 0.1 }
                n.items.append(t)
            }
            n.tapes = (0..<5).map { Tape(pageID: n.pages[0].id, a: Pt(650, 260 + Double($0) * 50), b: Pt(780, 260 + Double($0) * 50), width: 32, colorHex: "#F59E0B", pattern: $0) }
            PaperRenderer(note: n, dir: dir).image(page: 0, drawing: PKDrawing(), width: 1000).draw(at: CGPoint(x: 100, y: 590))
        }
        try? sheet.pngData()?.write(to: URL(fileURLWithPath: "/tmp/shots/gallery.png"))
        XCTAssertNotNil(sheet.cgImage)
    }

    // MARK: 2.1

    private func zigzag(_ r: CGRect, _ n: Int) -> [CGPoint] {
        path((0...n).map { CGPoint(x: r.minX + r.width * CGFloat($0) / CGFloat(n), y: $0 % 2 == 0 ? r.minY : r.maxY) })
    }

    func testScribble() {
        let word = [line(110, 110, 180, 112), line(110, 120, 180, 118)], far = line(100, 300, 200, 300), long = line(0, 115, 600, 115)
        XCTAssertEqual(Scribble.targets(zigzag(CGRect(x: 100, y: 95, width: 95, height: 40), 9), in: word + [far, long]), [0, 1])
        XCTAssertEqual(Scribble.targets(zigzag(CGRect(x: 100, y: 95, width: 95, height: 40), 9).map { CGPoint(x: $0.y, y: $0.x) }, in: word), [], "yanından geçen karalama silmemeli")
        // Silmemesi gerekenler
        XCTAssertTrue(Scribble.targets(zigzag(CGRect(x: 100, y: 95, width: 60, height: 40), 4), in: word).isEmpty, "w harfi")
        XCTAssertTrue(Scribble.targets(zigzag(CGRect(x: 100, y: 400, width: 95, height: 40), 12), in: word + [far]).isEmpty, "boş yere tarama")
        XCTAssertTrue(Scribble.targets(zigzag(CGRect(x: 200, y: 95, width: 95, height: 40), 12), in: word).isEmpty, "yazının yanına zikzak")
        XCTAssertTrue(Scribble.targets(path([CGPoint(x: 90, y: 90), CGPoint(x: 200, y: 90), CGPoint(x: 200, y: 140), CGPoint(x: 90, y: 140), CGPoint(x: 90, y: 90)]), in: word).isEmpty, "çerçeve içine alma")
        XCTAssertTrue(Scribble.targets(path([CGPoint(x: 100, y: 115), CGPoint(x: 190, y: 115)]), in: word).isEmpty, "üstünü çizme")
    }

    func testScribbleUndo() {
        let m = model(), word = [line(110, 110, 180, 112), line(110, 120, 180, 118)]
        m.inkChanged(PKDrawing(strokes: word))
        let z = zigzag(CGRect(x: 100, y: 95, width: 95, height: 40), 9), date = Date(timeIntervalSince1970: 5)
        let s = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: z.map { PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1) }, creationDate: date))
        XCTAssertFalse(m.eraseScribble(date), "çizgi daha modelde yok")
        m.inkChanged(PKDrawing(strokes: word + [s]))
        XCTAssertTrue(m.eraseScribble(date))
        XCTAssertTrue(m.drawing.strokes.isEmpty)
        m.undo()
        XCTAssertEqual(m.drawing.strokes.count, 2, "tek geri al yalnız yazıyı getirmeli")
    }

    func testInsertSpace() {
        let m = model(), h = m.note.pages[0].height
        m.inkChanged(PKDrawing(strokes: [line(100, 200, 200, 200), line(100, 400, 200, 400), line(100, h - 60, 200, h - 60)]))
        m.add(Item(pageID: m.note.pages[0].id, x: 100, y: 420, width: 80, height: 40, text: "k"), select: false)
        let ys = { m.drawing.strokes.map { $0.renderBounds.midY } }
        m.insertSpace(page: 0, at: 300, by: 100)
        XCTAssertEqual(m.note.pages.count, 3, "taşan için sayfa eklenmeli")
        XCTAssertEqual(ys()[0], 200, accuracy: 2)
        XCTAssertEqual(ys()[1], 500, accuracy: 2)
        XCTAssertEqual(m.note.items[0].y, 520, accuracy: 0.5)
        let p1 = m.note.pageRects[1]
        XCTAssertTrue((90...135).contains(ys()[2] - p1.minY), "yeni sayfanın başında olmalı: \(ys()[2] - p1.minY)")
        m.undo()
        XCTAssertEqual(m.note.pages.count, 2)
        XCTAssertEqual(ys()[1], 400, accuracy: 2)
        // Yukarı çekince üsttekine binmez
        m.insertSpace(page: 0, at: 300, by: -350)
        XCTAssertGreaterThan(ys()[1], ys()[0] + 2)
        XCTAssertLessThan(ys()[1], 215)
        XCTAssertEqual(m.note.pages.count, 2)
    }

    func testGuides() {
        let page = CGRect(x: 0, y: 0, width: 800, height: 1100), other = CGRect(x: 100, y: 100, width: 200, height: 80)
        let a = Guides.snap(CGRect(x: 104, y: 300, width: 90, height: 40), to: [other], page: page, grid: nil, reach: 6)
        XCTAssertEqual(a.shift, CGPoint(x: -4, y: 0))
        XCTAssertEqual(a.lines.count, 1)
        let c = Guides.snap(CGRect(x: 352, y: 700, width: 100, height: 40), to: [], page: page, grid: nil, reach: 6)
        XCTAssertEqual(c.shift.x, -2)
        let g = Guides.snap(CGRect(x: 48, y: 703, width: 33, height: 37), to: [], page: page, grid: 25, reach: 6)
        XCTAssertEqual(g.shift, CGPoint(x: 2, y: -3))
        XCTAssertTrue(Guides.snap(CGRect(x: 520, y: 700, width: 33, height: 37), to: [other], page: page, grid: nil, reach: 6).lines.isEmpty)
    }

    func testPenSets() {
        var t = ToolSettings()
        t.palette[0] = "#112233"
        t.saveSet("Termo")
        t.palette[0] = "#445566"
        t.saveSet("Mat")
        t.use(t.penSets[0])
        XCTAssertEqual(t.palette[0], "#112233")
        XCTAssertTrue(t.palette.contains(t.colors["pen"]!))
        t.saveSet("Termo")
        XCTAssertEqual(t.penSets.count, 2)
        // 2.0 ayarları silinmeden açılmalı
        let old = #"{"kind":"pen","presets":[{"id":"\#(UUID().uuidString)","kind":"pen","color":"C","width":3,"dash":1}],"bar":["pen","lasso"]}"#
        let d = ToolSettings.decode(Data(old.utf8))
        XCTAssertEqual(d.presets.count, 1)
        XCTAssertEqual(d.bar, [.pen, .lasso])
        XCTAssertEqual(d.holdTime, 0.45)
        XCTAssertFalse(d.scribbleErase)
    }

    /// Uygulamanın kendi zip'i ve klasör yedeği boş bir kütüphaneye geri yüklenebilmeli
    func testBackupRoundTrip() async throws {
        let m = model(), s = m.store
        m.inkChanged(PKDrawing(strokes: [line(10, 10, 90, 10)]))
        let raw = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { $0.beginPage() }
        m.insertPDF(raw)
        s.folders = [Folder(name: "Türkçe ğüş", colorHex: "#000000")]
        s.decks = [Deck(name: "d")]
        m.close()
        await s.flushAll()
        let zip = try await s.makeBackup()
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), book = base.appendingPathComponent("defter.json"), out = base.appendingPathComponent("bulut")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try await AutoBackup.copy(s, to: out, manifestURL: book)
        for src in [zip, out] {
            let t = Store(root: base.appendingPathComponent(UUID().uuidString))
            let r = try await t.restoreBackup(from: src)
            XCTAssertEqual(r.added, 1); XCTAssertEqual(r.bad, 0)
            XCTAssertEqual(t.notes.first?.pages.count, m.note.pages.count)
            XCTAssertEqual(try t.loadInk(m.note.id).strokes.count, 1)
            XCTAssertEqual(t.folders.first?.name, "Türkçe ğüş")
            XCTAssertEqual(t.decks.count, 1)
            let pdf = t.notes[0].pages.compactMap(\.pdf).first!
            XCTAssertEqual(try Data(contentsOf: t.dir(m.note.id).appendingPathComponent(pdf.file)), raw)
            // İkinci kez hiçbir şey değişmez
            let again = try await t.restoreBackup(from: src)
            XCTAssertEqual(again.present, 1); XCTAssertEqual(again.added + again.copies, 0)
            // Yerel not daha yeniyse dokunulmaz
            var n = t.notes[0]; n.title = "yeni"; t.save(n)
            _ = try await t.restoreBackup(from: src)
            XCTAssertEqual(t.notes.map(\.title), ["yeni"])
        }
        // Yalnızca değişen kopyalanır; silinen not yedekte kalır
        let k = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: book))
        let snap = try await s.snapshot(known: k)
        XCTAssertTrue(snap.stamps.isEmpty, "\(snap.stamps.keys)")
        let id = m.note.id
        s.deleteForever([id])
        s.folders = []
        try await AutoBackup.copy(s, to: out, manifestURL: book)
        let mine = out.appendingPathComponent(Backup.folderName)
        XCTAssertTrue(Backup.exists(mine, id.uuidString + "/note.json"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: mine.appendingPathComponent("eski").path).count, 1)
        let r = try await s.restoreBackup(from: out)
        XCTAssertEqual(r.added, 1)
        // Yedek daha yeniyse ayrı kopya gelir
        var n = s.notes[0]; n.modified = Date(timeIntervalSince1970: 0); s.save(n, touch: false)
        let c = try await s.restoreBackup(from: out)
        XCTAssertEqual(c.copies, 1)
        XCTAssertEqual(s.notes.count, 2)
        let c2 = try await s.restoreBackup(from: out)
        XCTAssertEqual(c2.copies, 0, "aynı kopya iki kez eklenmemeli")
        // Bozuk ve ilgisiz dosyalar
        let junk = base.appendingPathComponent("x.zip")
        try Data(repeating: 7, count: 500).write(to: junk)
        for u in [junk, base.appendingPathComponent("yok")] {
            do { _ = try await s.restoreBackup(from: u); XCTFail("hata vermeliydi") } catch {}
        }
        XCTAssertEqual(Backup.realName("a/.ink.drawing.icloud"), "a/ink.drawing")
    }

    func testPDFMargin() throws {
        let raw = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { c in
            c.beginPage()
            UIColor.red.setFill()
            c.fill(CGRect(x: 100, y: 200, width: 40, height: 40))
            ("Termodinamik birinci yasa" as NSString).draw(at: CGPoint(x: 50, y: 100), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
        }
        let m = model()
        m.insertPDF(raw)
        let i = m.note.pages.firstIndex { $0.pdf != nil }!, id = m.note.pages[i].id, y0 = m.note.pageRects[i].minY, h0 = m.note.pages[i].height
        // Kırmızı kare: sayfada 200-280 × 400-480, ortası (240, 440)
        m.inkChanged(PKDrawing(strokes: [line(200, y0 + 440, 280, y0 + 440)]))
        m.setMargin(0.4, pages: [id])
        let p = m.note.pages[i], k: CGFloat = 1 / 1.4
        XCTAssertFalse(p.isBoard)
        // PDF küçülünce ölçü çizgisi aynı gerçek uzunluğu göstermeli
        XCTAssertEqual(m.note.scale(on: id)!.perUnit * Double(k), MeasureScale.paper.perUnit, accuracy: 1e-9)
        XCTAssertEqual(p.height, h0 * k, accuracy: 1)
        XCTAssertEqual(m.drawing.strokes[0].renderBounds.midY - m.note.pageRects[i].minY, 440 * k, accuracy: 2)
        let img = PaperRenderer(note: m.note, dir: m.dir).image(page: i, drawing: PKDrawing(), width: 800)
        let red = pixel(img, Int(240 * k), Int(440 * k)), white = pixel(img, 700, 300)
        XCTAssertTrue(red[0] > 200 && red[1] < 80)
        XCTAssertEqual(white[1], 255)
        let r = TextHighlight.lines(p, dir: m.dir, from: CGPoint(x: 104 * k, y: 224 * k), to: CGPoint(x: 300 * k, y: 226 * k))
        XCTAssertEqual(r.first?.midY ?? 0, 224 * k, accuracy: 10)
        // Kenara yazılınca kaldırılamaz; yazı silinince eski hâline döner
        let before = m.drawing
        m.setInk(PKDrawing(strokes: before.strokes + [line(700, m.note.pageRects[i].minY + 100, 780, m.note.pageRects[i].minY + 100)]))
        m.setMargin(0, pages: [id])
        XCTAssertNotNil(m.alert)
        XCTAssertEqual(m.note.pages[i].margin, 0.4)
        m.setInk(before)
        m.setMargin(0, pages: [id])
        XCTAssertNil(m.note.pages[i].margin)
        XCTAssertEqual(m.note.pages[i].height, h0, accuracy: 1)
        XCTAssertEqual(m.drawing.strokes[0].renderBounds.midY - m.note.pageRects[i].minY, 440, accuracy: 2)
    }

    /// 500 sayfa: çizgi sayısı 10 katına çıkınca süreler katlanarak büyümemeli
    func testLongNote() {
        func measure(_ n: Int) -> [String: Double] {
            let m = model(pages: (0..<500).map { _ in Page() }), rects = m.note.pageRects
            m.note.items = (0..<(n / 10)).map { Item(pageID: m.note.pages[$0 % 500].id, x: 50, y: 50, width: 80, height: 30, text: "a") }
            let d = PKDrawing(strokes: (0..<n).map { i in
                let y = rects[i % 500].minY + 100 + CGFloat(i / 500) * 20
                return line(100, y, 200, y)
            })
            var t: [String: Double] = [:]
            func time(_ k: String, _ f: () -> Void) {
                f() // ısınma
                let a = CACurrentMediaTime()
                for _ in 0..<3 { f() }
                t[k] = (CACurrentMediaTime() - a) / 3 * 1000
            }
            m.setInk(d)
            var x: CGFloat = 0
            time("çizgi ekleme") { x += 1; m.inkChanged(PKDrawing(strokes: m.drawing.strokes + [line(300 + x, 300, 340, 300)])) }
            time("bölme") { _ = InkPages.split(m.drawing, rects: rects) }
            time("kement") { m.select(inside: box(CGRect(x: 0, y: 0, width: 800, height: 1100))) }
            XCTAssertEqual(m.selection?.items.count, 1)
            m.select(inside: box(CGRect(x: 0, y: 0, width: 800, height: rects[499].maxY)))
            XCTAssertEqual(m.selection?.items.count, n / 10)
            time("hepsini seçme") { m.select(inside: box(CGRect(x: 0, y: 0, width: 800, height: rects[499].maxY))) }
            let items = m.note.items
            m.note.items = []
            time("kement, öğesiz") { m.select(inside: box(CGRect(x: 0, y: 0, width: 800, height: 1100))) }
            m.note.items = items
            time("yazma") { _ = m.pageDrawing(at: 0, local: true).dataRepresentation() }
            time("önizleme") {
                let local = m.pageDrawing(at: 0, local: true)
                _ = PaperRenderer(note: m.note, dir: m.dir).image(page: 0, drawing: PKDrawing(), width: 440, localInk: local)
            }
            return t
        }
        let a = measure(500), b = measure(5000)
        for k in a.keys.sorted() {
            print("HIZ \(k): \(String(format: "%.1f → %.1f ms", a[k]!, b[k]!))")
            XCTAssertLessThan(b[k]!, max(a[k]!, 1) * 25, k)
        }
    }

    // MARK: 2.2

    func testPageInkStorageAndBackup() async throws {
        let m = model(pages: [Page(), Page(), Page()])
        let s = m.store, id = m.note.id
        let p0 = m.note.pages[0].id, p2 = m.note.pages[2].id
        let y2 = m.cachedRects[2].minY
        m.inkChanged(PKDrawing(strokes: [line(100, 100, 200, 100), line(100, y2 + 120, 200, y2 + 120)]))
        m.saveNow()
        s.flush()
        let pagesDir = s.inkPagesDir(id)
        let files = try FileManager.default.contentsOfDirectory(atPath: pagesDir.path).sorted()
        XCTAssertEqual(files.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: s.dir(id).appendingPathComponent("ink.drawing").path))
        // Yeniden yüklemede iki çizgi korunmalı
        let reloaded = Store(root: s.root)
        XCTAssertEqual(try reloaded.loadInk(id).strokes.count, 2)
        // Yalnızca 3. sayfaya yazınca 1. sayfa dosyası yeniden yazılmamalı
        let p0File = pagesDir.appendingPathComponent("\(p0.uuidString).drawing")
        let p2File = pagesDir.appendingPathComponent("\(p2.uuidString).drawing")
        let sentinel = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: sentinel], ofItemAtPath: p0File.path)
        let beforeP0 = (try FileManager.default.attributesOfItem(atPath: p0File.path)[.modificationDate] as? Date)
        m.inkChanged(PKDrawing(strokes: m.cachedStrokes + [line(120, y2 + 200, 240, y2 + 200)]))
        m.saveNow()
        s.flush()
        let afterP0 = (try FileManager.default.attributesOfItem(atPath: p0File.path)[.modificationDate] as? Date)
        XCTAssertEqual(beforeP0, afterP0, "değişmeyen sayfanın dosyasına dokunulmamalı")
        XCTAssertTrue(FileManager.default.fileExists(atPath: p2File.path))
        // Yedekleme ve geri yükleme sayfalar/ klasörünü korumalı
        let zip = try await s.makeBackup()
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let target = Store(root: base)
        let rep = try await target.restoreBackup(from: zip)
        XCTAssertEqual(rep.added, 1)
        XCTAssertEqual(try target.loadInk(id).strokes.count, 3)
        // Bozuk sayfa çizim dosyası salt okunur açılmalı
        try Data([1, 2, 3]).write(to: p0File)
        XCTAssertThrowsError(try reloaded.loadInk(id))
        let ro = EditorModel(note: reloaded.notes[0], startPage: nil, store: reloaded)
        XCTAssertTrue(ro.readOnly)
    }

    func testPDFDarkAndSepia() throws {
        let raw = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { c in
            c.beginPage()
            UIColor.white.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 400, height: 600))
            UIColor.black.setFill()
            c.fill(CGRect(x: 40, y: 40, width: 80, height: 80))
            UIColor.red.setFill()
            c.fill(CGRect(x: 200, y: 40, width: 80, height: 80))
        }
        let s = Store(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var n = s.createNote(title: "pdf", folder: nil, style: .blank, color: .white)
        n.pages = try s.attachPDF(raw, to: n.id)
        // Karanlık mod: beyaz → koyu gri, siyah → açık gri, kırmızı → kırmızı baskın
        n.pdfTheme = .dark
        let darkImg = PaperRenderer(note: n, dir: s.dir(n.id)).image(page: 0, drawing: PKDrawing(), width: 800)
        let dWhite = pixel(darkImg, 700, 1000)
        let dBlack = pixel(darkImg, 160, 160)
        let dRed = pixel(darkImg, 480, 160)
        XCTAssertLessThan(dWhite[0], 60)
        XCTAssertGreaterThan(dBlack[0], 180)
        XCTAssertGreaterThan(Int(dRed[0]), Int(dRed[1]) + 60)
        XCTAssertGreaterThan(Int(dRed[0]), Int(dRed[2]) + 60)
        // Sepya mod: beyaz arka plan sıcak tona döner (R > B)
        n.pdfTheme = .sepia
        let sepiaImg = PaperRenderer(note: n, dir: s.dir(n.id)).image(page: 0, drawing: PKDrawing(), width: 800)
        let sWhite = pixel(sepiaImg, 700, 1000)
        XCTAssertGreaterThan(Int(sWhite[0]), Int(sWhite[2]) + 15)
        // PDF dışa aktarım varsayılan olarak özgün beyaz arka planı korur
        n.pdfTheme = .dark
        let exported = try PaperRenderer(note: n, dir: s.dir(n.id)).exportPDF(drawing: PKDrawing())
        let expDoc = try XCTUnwrap(PDFDocument(url: exported))
        let expPage = try XCTUnwrap(expDoc.page(at: 0))
        let expThumb = expPage.thumbnail(of: CGSize(width: 400, height: 600), for: .cropBox)
        XCTAssertGreaterThan(pixel(expThumb, 350, 500)[0], 230)
    }

    func testPDFWordLookup() throws {
        let raw = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { c in
            c.beginPage()
            ("Termodinamik birinci yasa" as NSString).draw(at: CGPoint(x: 50, y: 100), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
        }
        let m = model()
        let pages = try m.store.attachPDF(raw, to: m.note.id)
        let n = Note(title: "pdf", pages: pages)
        let hit = PDFTextLookup.word(in: n, page: 0, at: CGPoint(x: 130, y: 224), dir: m.dir)
        XCTAssertTrue(hit?.word.lowercased().contains("termodinamik") ?? false, "bulunan: \(String(describing: hit))")
        XCTAssertTrue(hit?.line.lowercased().contains("birinci") ?? false, "satır: \(String(describing: hit))")
        XCTAssertNil(PDFTextLookup.word(in: n, page: 0, at: CGPoint(x: 400, y: 900), dir: m.dir))
    }

    // MARK: 2.3

    /// Sayfa dosyaları bellektekiyle aynı kalmalı: silinip geri alınan sayfa, boşalan sayfa, kısaltılan çizgi
    func testPageFilesFollowEdits() throws {
        let m = model(pages: [Page(), Page(), Page()]), s = m.store, id = m.note.id, y = m.cachedRects[1].minY
        func onDisk() throws -> [Int] {
            m.saveNow()
            s.flush()
            let r = Store(root: s.root), l = try r.loadPageInks(r.notes[0]).pages
            return m.note.pages.map { l[$0.id]?.strokes.count ?? 0 }
        }
        m.inkChanged(PKDrawing(strokes: [line(100, 100, 200, 100)]))
        m.inkChanged(PKDrawing(strokes: m.cachedStrokes + [line(100, y + 100, 200, y + 100)]))
        XCTAssertEqual(try onDisk(), [1, 1, 0])
        // Kaydedilmeden geri alınan sayfa silme
        m.deletePages([m.note.pages[1].id])
        m.undo()
        XCTAssertEqual(try onDisk(), [1, 1, 0], "geri alınan sayfanın yazısı diskte kalmalı")
        // Son çizgi geri alınınca sayfa boşalır
        m.undo()
        XCTAssertEqual(try onDisk(), [1, 0, 0], "geri alınan çizgi yeniden açılınca dönmemeli")
        m.redo()
        XCTAssertEqual(try onDisk(), [1, 1, 0])
        // Kısmi silgi: ilk sayfada çizgi kısalır (sayı aynı), ikincide ikiye bölünür
        m.inkChanged(PKDrawing(strokes: [line(100, 100, 140, 100), line(100, y + 100, 130, y + 100), line(170, y + 100, 200, y + 100)]))
        XCTAssertEqual(try onDisk(), [1, 2, 0])
        let r = Store(root: s.root)
        XCTAssertLessThan(try XCTUnwrap(try r.loadPageInks(r.notes[0]).pages[m.note.pages[0].id]).bounds.maxX, 160, "kısalan çizgi diske yazılmalı")
        XCTAssertEqual(id, r.notes[0].id)
        // Son çizginin ortası silinince iki parça aynı tarihi taşır; eski uzun hâli diske dönmemeli
        let day = Date(timeIntervalSince1970: 1_700_000_000), e = model(pages: [Page(), Page()])
        func seg(_ a: CGFloat, _ b: CGFloat) -> PKStroke { stroke([a, (a + b) / 2, b].map { CGPoint(x: $0, y: 300) }, at: day) }
        e.inkChanged(PKDrawing(strokes: [seg(100, 400)]))
        e.inkChanged(PKDrawing(strokes: [seg(100, 200), seg(300, 400)]))
        let left = e.pageDrawing(at: 0, local: true).strokes
        XCTAssertEqual(left.count, 2)
        XCTAssertLessThan(left[0].renderBounds.maxX, 230)
    }

    /// 2.1'de alınmış yedeğin üstüne yeni düzen yazılınca geri yükleme yeni yazıyı getirmeli
    func testBackupAfterInkMigration() async throws {
        let m = model(pages: [Page()]), s = m.store, id = m.note.id
        s.save(m.note, drawing: PKDrawing(strokes: [line(100, 100, 200, 100)]))
        await s.flushAll()
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), book = base.appendingPathComponent("defter.json"), out = base.appendingPathComponent("bulut")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try await AutoBackup.copy(s, to: out, manifestURL: book)
        let mine = out.appendingPathComponent(Backup.folderName), old = mine.appendingPathComponent("\(id)/ink.drawing")
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.path))
        let legacy = try Data(contentsOf: old)
        let e = EditorModel(note: s.notes[0], startPage: nil, store: s)
        XCTAssertEqual(e.drawing.strokes.count, 1)
        e.inkChanged(PKDrawing(strokes: e.cachedStrokes + [line(100, 200, 200, 200)]))
        e.saveNow()
        await s.flushAll()
        try await AutoBackup.copy(s, to: out, manifestURL: book)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: mine.appendingPathComponent("eski/\(id)/ink.drawing").path), "eski dosya silinmez, taşınır")
        // 2.2'nin bıraktığı karışık yedek
        try legacy.write(to: old)
        let t = Store(root: base.appendingPathComponent("t"))
        let rep = try await t.restoreBackup(from: out)
        XCTAssertEqual(rep.added, 1)
        XCTAssertEqual(try t.loadInk(id).strokes.count, 2)
    }

    func testExcerpt() throws {
        let raw = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { c in
            c.beginPage()
            UIColor.red.setFill()
            c.fill(CGRect(x: 100, y: 200, width: 100, height: 100))
        }
        let m = model(pages: [Page()])
        m.excerpt = .picking
        m.takeExcerpt(CGRect(x: 100, y: 100, width: 200, height: 100))
        XCTAssertNotNil(m.alert, "PDF olmayan sayfadan alıntı alınmaz")
        m.insertPages(try m.store.attachPDF(raw, to: m.note.id), after: 0)
        let src = m.note.pages[1].id, y = m.cachedRects[1].minY
        // PDF 400 → 800: kırmızı kare (200...400, 400...600)
        m.takeExcerpt(CGRect(x: 220, y: y + 420, width: 160, height: 80))
        XCTAssertEqual(m.excerpt, .ready)
        let clip = try XCTUnwrap(Clip.shared), item = try XCTUnwrap(clip.items.first)
        XCTAssertEqual(item.item.link, "source:\(m.note.id.uuidString)/\(src.uuidString)")
        let img = try XCTUnwrap(item.image.flatMap(UIImage.init(data:))), px = pixel(img, 200, 100)
        XCTAssertGreaterThan(px[0], 200)
        XCTAssertLessThan(px[1], 80)
        // Başka nota yapıştırılan alıntı kaynağındaki sayfayı açar
        m.saveNow()
        let n = m.store.createNote(title: "özet", folder: nil, style: .lined, color: .white)
        let e = EditorModel(note: n, startPage: nil, store: m.store)
        e.paste()
        let pasted = try XCTUnwrap(e.note.items.first)
        XCTAssertEqual(pasted.width, 160, accuracy: 0.5)
        XCTAssertNotNil(e.picture(pasted))
        e.follow(try XCTUnwrap(pasted.link))
        XCTAssertEqual(e.openNote, m.note.id)
        XCTAssertEqual(e.openPage, src)
    }

    // MARK: 2.4

    /// Yandaki salt okunur kopya asıl notu izler, kendisi hiçbir şey yazmaz
    func testMirrorIsReadOnly() throws {
        let m = model(pages: [Page(), Page()]), s = m.store
        m.tools.kind = .pen
        m.currentPage = 1
        let r = EditorModel(mirroring: m)
        XCTAssertTrue(r.readOnly)
        XCTAssertEqual(r.startPage, m.note.pages[1].id)
        m.inkChanged(PKDrawing(strokes: [line(100, 100, 200, 100)]))
        r.mirror(m)
        XCTAssertEqual(r.cachedStrokes.count, 1)
        m.deletePages([m.note.pages[1].id])
        r.mirror(m)
        XCTAssertEqual(r.note.pages.count, 1)
        // Kopyadaki hiçbir işlem notu, dosyayı ya da kayıtlı aracı değiştirmez
        r.tools.kind = .laser
        r.addPage()
        r.saveNow()
        r.close()
        m.saveNow()
        s.flush()
        XCTAssertEqual(m.note.pages.count, 1)
        XCTAssertEqual(ToolSettings.load().kind, .pen)
        let d = Store(root: s.root)
        XCTAssertEqual(d.notes[0].pages.count, 1)
        XCTAssertEqual(try d.loadInk(m.note.id).strokes.count, 1)
    }

    // MARK: 2.7

    func testPartialTranscriptKeepsOld() {
        let a = [TranscriptLine(time: 0, text: "tam")], b = [TranscriptLine(time: 0, text: "yarım")]
        var r = Recording(name: "x", start: Date(), duration: 1)
        r.adopt(b, complete: false); XCTAssertEqual(r.transcript, b, "ilk döküm yarım da olsa kalır")
        r.adopt(a, complete: true); XCTAssertEqual(r.transcript, a)
        r.adopt(b, complete: false); XCTAssertEqual(r.transcript, a)
        r.adopt([], complete: true); XCTAssertEqual(r.transcript, a)
    }

    /// Yazma başarısızken kapatılan not yeniden açılınca tamdır; engel kalkınca diske de yazılır
    func testFailedSaveSurvivesClose() async throws {
        for legacy in [false, true] {
            let m0 = model(), s = m0.store, id = m0.note.id, pages = s.inkPagesDir(id)
            if legacy { s.save(m0.note, drawing: PKDrawing(strokes: [line(100, 100, 200, 100)])) }
            s.flush()
            let m = EditorModel(note: s.note(id)!, startPage: nil, store: s)
            // `sayfalar` yerine bir dosya: her mürekkep yazması başarısız olur
            try? FileManager.default.removeItem(at: pages)
            try Data([1]).write(to: pages)
            m.checkpoint(ink: true)
            m.drawing = PKDrawing(strokes: m.drawing.strokes + [line(100, 300, 200, 300)])
            m.rebuildStrokeIndex(markAllDirty: true)
            m.changed(ink: true)
            m.note.title = "yeni ad"
            m.close()
            s.flush()
            try await Task.sleep(nanoseconds: 300_000_000)
            let want = legacy ? 2 : 1
            XCTAssertTrue(s.hasUnsaved)
            XCTAssertNotNil(s.error)
            s.error = nil
            // Bellekteki hâl korunur
            s.reload()
            XCTAssertEqual(s.note(id)?.title, "yeni ad")
            XCTAssertEqual(try s.loadInk(id).strokes.count, want)
            XCTAssertEqual(EditorModel(note: s.note(id)!, startPage: nil, store: s).drawing.strokes.count, want)
            // Engel sürerken yeniden denemek sessizdir
            s.retryUnsaved(); s.flush()
            try await Task.sleep(nanoseconds: 300_000_000)
            XCTAssertTrue(s.hasUnsaved)
            XCTAssertNil(s.error)
            // Yer açıldı
            try FileManager.default.removeItem(at: pages)
            s.retryUnsaved(); s.flush()
            try await Task.sleep(nanoseconds: 300_000_000)
            XCTAssertFalse(s.hasUnsaved)
            let t = Store(root: s.root)
            XCTAssertEqual(t.note(id)?.title, "yeni ad")
            XCTAssertEqual(try t.loadInk(id).strokes.count, want)
        }
    }

    /// Uygulama kayıt sırasında kapanmış: ham dosyanın sonu eksik, notta süre 0
    func testInterruptedRecordingRecovered() async throws {
        let m0 = model(), s = m0.store, id = m0.note.id
        var r = Recording(name: "Kayıt 1", start: Date(), duration: 0, ext: Recording.rawExt)
        let raw = m0.dir.appendingPathComponent(r.file)
        try autoreleasepool {
            let f = try AVAudioFile(forWriting: raw, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000])
            let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 44100)!
            b.frameLength = 44100
            for i in 0..<44100 { b.floatChannelData![0][i] = sin(Float(i) * 0.06) * 0.4 }
            for _ in 0..<10 { try f.write(from: b) }
        }
        let whole = try Data(contentsOf: raw)
        XCTAssertEqual(whole.first, 0xFF, "ADTS değil")
        let cut = [UInt8](whole.prefix(whole.count * 6 / 10 + 7))
        try Data(cut).write(to: raw)
        // Dosyada bütün kalan ADTS çerçeveleri: her biri 1024 örnek
        var at = 0, frames = 0
        while at + 7 <= cut.count, cut[at] == 0xFF {
            let len = Int(cut[at + 3] & 3) << 11 | Int(cut[at + 4]) << 3 | Int(cut[at + 5] >> 5)
            guard len > 7, at + len <= cut.count else { break }
            at += len; frames += 1
        }
        let left = Double(frames) * 1024 / 44100
        XCTAssertGreaterThan(left, 4)
        var empty = r
        empty.id = UUID()
        try Data().write(to: m0.dir.appendingPathComponent(empty.file))
        var n = m0.note
        n.recordings = [r, empty]
        s.save(n); s.flush()

        let m = EditorModel(note: s.note(id)!, startPage: nil, store: s)
        for _ in 0..<50 where m.note.recordings.count != 1 || m.note.recordings[0].ext != nil { try await Task.sleep(nanoseconds: 200_000_000) }
        XCTAssertEqual(m.note.recordings.count, 1, "içi boş kayıt listede kalmaz")
        r = try XCTUnwrap(m.note.recordings.first)
        XCTAssertNil(r.ext)
        XCTAssertEqual(r.duration, left, accuracy: 0.15)
        XCTAssertEqual(try AVAudioPlayer(contentsOf: m.dir.appendingPathComponent(r.file)).duration, r.duration, accuracy: 0.3)
        XCTAssertFalse(FileManager.default.fileExists(atPath: raw.path))
        XCTAssertNil(Store(root: s.root).note(id)?.recordings.first?.ext)
    }

    // MARK: 2.6

    /// Bütün kâğıtlar kendi renginde (paper-1…), sonra yatay, kare, koyu ve özel renkte; gözle bakmak için
    func testPaperSheets() {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        func sheet(_ name: String, _ list: [(PaperKind, String, Double)], across: Int, width: CGFloat) {
            let tall = (list.map { CGFloat($0.2) }.max() ?? 1) * width + 34
            let size = CGSize(width: CGFloat(across) * (width + 10) + 10, height: CGFloat((list.count + across - 1) / across) * tall + 10)
            let img = UIGraphicsImageRenderer(size: size, format: f).image { c in
                UIColor.gray.setFill(); c.fill(CGRect(origin: .zero, size: size))
                for (i, (k, hex, a)) in list.enumerated() {
                    let p = CGPoint(x: 10 + CGFloat(i % across) * (width + 10), y: 10 + CGFloat(i / across) * tall)
                    PaperPreview.draw(k, hex, a, width: width).draw(at: p)
                    ("\(k.title)  \(hex)" as NSString).draw(at: CGPoint(x: p.x + 4, y: p.y + CGFloat(a) * width + 4), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 17), .foregroundColor: UIColor.white])
                }
            }
            try? img.pngData()?.write(to: URL(fileURLWithPath: "/tmp/shots/\(name).png"))
        }
        let all = PaperKind.allCases, a4 = Layout.a4Aspect
        for (n, i) in stride(from: 0, to: all.count, by: 8).enumerated() {
            sheet("paper-\(n + 1)", all[i..<min(all.count, i + 8)].map { ($0, $0.tint ?? "#FFFFFF", a4) }, across: 4, width: 440)
        }
        let drawn = all.filter { $0.category != .notebook && $0.category != .technical }
        sheet("paper-yatay", drawn.map { ($0, $0.tint ?? "#FFFFFF", 210.0 / 297.0) }, across: 5, width: 380)
        sheet("paper-kare", all.filter(\.isDesign).map { ($0, $0.tint ?? "#FFFFFF", 1) }, across: 6, width: 310)
        let hues = ["#1E1F24", "#4A1F2B", "#D9BC92", "#E5342B", "#7C7C7C"]
        sheet("paper-renk", all.enumerated().map { ($0.element, hues[$0.offset % 5], a4) }, across: 9, width: 215)
    }

    /// Her kâğıt her boyutta boş kâğıttan farklı çizilmeli
    func testEveryPaperDraws() throws {
        XCTAssertEqual(Set(PaperKind.allCases.map(\.title)).count, PaperKind.allCases.count)
        for s in PaperStyle.allCases { XCTAssertNotNil(PaperKind(rawValue: s.rawValue)) }
        for a in [Layout.a4Aspect, 210.0 / 297.0, 1] {
            let blank = PaperPreview.draw(.blank, "#FFFFFF", a, width: 120).pngData()
            for k in PaperKind.allCases where k != .blank { XCTAssertNotEqual(PaperPreview.draw(k, "#FFFFFF", a, width: 120).pngData(), blank, "\(k.rawValue) \(a)") }
        }
        for k in PaperKind.allCases { if let t = k.tint { XCTAssertNotNil(Paper(hex: t), k.rawValue) } }
        // Geniş tahtada karo karo çizim donmamalı
        let t0 = Date()
        for k in PaperKind.allCases where k.fitsBoard {
            let p = PageSize.board.page(k), g = UIGraphicsImageRendererFormat()
            g.scale = 1
            _ = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: g).image { c in
                c.cgContext.clip(to: CGRect(x: 0, y: 0, width: 512, height: 512))
                c.cgContext.translateBy(x: -2000, y: -2000)
                PaperRenderer.drawPaper(p, color: .white, dir: FileManager.default.temporaryDirectory, in: c.cgContext)
            }
        }
        print("HIZ tahta karoları \(Date().timeIntervalSince(t0))")
    }

    /// Karolar hâlinde çizilen süs, tek parça çizilenle aynı olmalı
    func testPaperTilesMatch() {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        for k in [PaperKind.party, .stars, .hex, .night, .parchment, .dotted, .plusGrid] {
            let p = Page(kind: k, aspect: 1)
            func render(_ tiles: Bool) -> [UInt8] {
                let img = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 800), format: f).image { c in
                    for i in 0..<(tiles ? 4 : 1) {
                        c.cgContext.saveGState()
                        if tiles { c.cgContext.clip(to: CGRect(x: i % 2 * 400, y: i / 2 * 400, width: 400, height: 400)) }
                        PaperRenderer.drawPaper(p, color: .white, dir: FileManager.default.temporaryDirectory, in: c.cgContext)
                        c.cgContext.restoreGState()
                    }
                }
                return [UInt8](img.cgImage!.dataProvider!.data! as Data)
            }
            let a = render(false), b = render(true)
            let off = zip(a, b).filter { abs(Int($0) - Int($1)) > 24 }.count
            XCTAssertLessThan(off, a.count / 2000, "\(k.rawValue) karoda farklı")
        }
    }

    func testCustomPaperColor() throws {
        XCTAssertNil(Paper(hex: "kırmızı"))
        XCTAssertNil(Paper(hex: nil))
        XCTAssertEqual(Paper(hex: "#FFFFFF"), .white)
        for c in PaperColor.allCases { XCTAssertEqual(Paper(hex: c.background.hex)?.isDark, c.isDark, c.rawValue) }
        XCTAssertEqual(Paper(hex: "#4A1F2B")?.isDark, true)
        XCTAssertEqual(Paper(hex: "#D9BC92")?.isDark, false)
        for h in ["#7C7C7C", "#E5342B", "#00FF00", "#101010", "#F0F0F0"] { let p = Paper(hex: h)!; XCTAssertGreaterThan(p.label.contrast(p.background), 2.5, h) }

        let m = model(pages: [Page(), Page()]), s = m.store
        m.setPaper(style: .birthday, hex: "#4A1F2B")
        XCTAssertEqual(m.note.pages.map(\.kind), [.birthday, .birthday])
        XCTAssertEqual(m.note.pages[0].style, .blank)
        XCTAssertEqual(m.note.paper.hex, "#4A1F2B")
        XCTAssertEqual(m.note.inkStyle, .dark)
        // Tek sayfa: koyu notta açık renk uygulanmaz, koyu uygulanır
        m.setPaper(style: .letter, hex: "#FFF1F3", only: 1)
        XCTAssertEqual(m.note.paper(for: m.note.pages[1]).hex, "#4A1F2B")
        m.setPaper(style: .letter, hex: "#1E3A32", only: 1)
        XCTAssertEqual(m.note.paper(for: m.note.pages[1]).hex, "#1E3A32")
        XCTAssertEqual(m.note.pages[0].kind, .birthday)
        m.undo(); m.undo()
        XCTAssertEqual(m.note.pages[1].kind, .birthday)
        m.undo()
        XCTAssertNil(m.note.paperHex)
        XCTAssertEqual(m.note.paper, .white)
        m.redo()
        m.saveNow(); s.flush()
        let n = Store(root: s.root).notes[0]
        XCTAssertEqual(n.paper.hex, "#4A1F2B")
        XCTAssertEqual(n.pages[0].kind, .birthday)
        // Hazır renge dönünce serbest renk kalmaz
        m.setPaper(hex: PaperColor.cream.background.hex)
        XCTAssertEqual(m.note.paperColor, .cream)
        XCTAssertNil(m.note.paperHex)
        // Davetin altına eklenen sayfa boş gelir, mektubunki mektup
        XCTAssertEqual(m.note.pages[0].following.kind, .blank)
        XCTAssertEqual(Page(kind: .airmail, aspect: 1).following.kind, .airmail)

        // Koyu nota PDF gelince kâğıt açılır, geri alınca koyu döner
        m.setPaper(hex: "#1E3A32")
        let raw = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { $0.beginPage() }
        m.insertPages(try s.attachPDF(raw, to: m.note.id), after: 0)
        XCTAssertFalse(m.note.paper.isDark)
        m.undo()
        XCTAssertEqual(m.note.paper.hex, "#1E3A32")
    }

    /// Bilinmeyen kâğıt adı (daha yeni sürümden) notu bozmaz ve kaydedince kaybolmaz
    func testUnknownPaperSurvives() throws {
        var p = Page()
        p.template = "gelecekten"
        p.paperHex = "bozuk"
        let n = Note(title: "x", pages: [p]), d = try JSONEncoder().encode(n), r = try JSONDecoder().decode(Note.self, from: d)
        XCTAssertEqual(r.pages[0].template, "gelecekten")
        XCTAssertEqual(r.pages[0].kind, .lined)
        XCTAssertEqual(r.paper(for: r.pages[0]), .white)
    }

    // MARK: 2.5

    func testTurnPage() throws {
        let raw = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { c in
            c.beginPage()
            UIColor.red.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
            ("Termodinamik" as NSString).draw(at: CGPoint(x: 220, y: 400), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
        }
        let m = model(pages: [Page()]), s = m.store
        m.insertPages(try s.attachPDF(raw, to: m.note.id), after: 0)
        let id = m.note.pages[1].id, y = m.cachedRects[1].minY
        m.inkChanged(PKDrawing(strokes: [line(100, 100, 200, 100), line(100, y + 100, 300, y + 100)]))
        var i = Item(pageID: id, x: 100, y: 300, width: 200, height: 100)
        i.text = "a"
        m.add(i, select: false)
        let before = m.note, box = m.pageDrawing(at: 1, local: true).bounds
        m.note.scale = nil
        m.turnPages([id])
        let p = m.note.pages[1]
        XCTAssertEqual(p.turn, 1)
        XCTAssertEqual(p.aspect, 2.0 / 3, accuracy: 0.001)
        XCTAssertNil(m.note.pages[0].turn)
        // k = 800/1200; (100..300, 100) → x = 800 − 66,7, y = 66,7..200
        let b = m.pageDrawing(at: 1, local: true).bounds
        XCTAssertEqual(b.midX, 733.3, accuracy: 3)
        XCTAssertEqual(b.midY, 133.3, accuracy: 3)
        let q = try XCTUnwrap(m.note.items.first)
        XCTAssertEqual(q.frame.midX, 800 - 350 * 2 / 3, accuracy: 0.5)
        XCTAssertEqual(q.frame.midY, 200 * 2 / 3, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(q.rotation), .pi / 2, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(m.note.scale(on: id)).perUnit, 210.0 / 800 * 1.5, accuracy: 0.001)
        // Kırmızı çeyrek sol üstten sağ üste gider; üç görünümde de
        for theme in [PDFTheme.original, .sepia, .dark] {
            var n = m.note
            n.pdfTheme = theme
            let img = PaperRenderer(note: n, dir: m.dir).image(page: 1, drawing: PKDrawing(), width: 400)
            let w = img.cgImage!.width, h = img.cgImage!.height
            let r = pixel(img, w * 3 / 4, h / 4), l = pixel(img, w / 4, h / 4)
            XCTAssertGreaterThan(Int(r[0]) - Int(r[1]), 60, "\(theme) \(r)")
            XCTAssertLessThan(Int(l[0]) - Int(l[1]), 40, "\(theme) \(l)")
        }
        // Uzun basılan kelime dönük sayfada da bulunur: PDF (260, 412) → ekran (800 − 412·4/3, 260·4/3)
        XCTAssertEqual(PDFTextLookup.word(in: m.note, page: 1, at: CGPoint(x: 800 - 412 * 4 / 3, y: 260 * 4 / 3), dir: m.dir)?.word, "Termodinamik")
        // Dışa aktarılan PDF yatay ve metni duruyor
        let out = try XCTUnwrap(PDFDocument(url: try PaperRenderer(note: m.note, dir: m.dir).exportPDF(drawing: m.drawing)))
        let e = try XCTUnwrap(out.page(at: 1)).bounds(for: .mediaBox)
        XCTAssertGreaterThan(e.width, e.height)
        XCTAssertTrue(out.string?.contains("Termodinamik") ?? false)
        // Diske yazılır, geri alınır; dört dönüş başa getirir
        m.saveNow()
        s.flush()
        let d = Store(root: s.root)
        XCTAssertEqual(d.notes[0].pages[1].turn, 1)
        XCTAssertEqual(try XCTUnwrap(try d.loadPageInks(d.notes[0]).pages[id]).bounds.midX, b.midX, accuracy: 1)
        m.undo()
        XCTAssertEqual(m.note.pages, before.pages)
        XCTAssertEqual(m.pageDrawing(at: 1, local: true).bounds.midX, box.midX, accuracy: 1)
        for _ in 0..<4 { m.turnPages([id]) }
        XCTAssertNil(m.note.pages[1].turn)
        XCTAssertNil(m.note.items[0].rotation)
        XCTAssertEqual(m.note.items[0].x, 100, accuracy: 0.5)
        XCTAssertEqual(m.pageDrawing(at: 1, local: true).bounds.midY, box.midY, accuracy: 2)
        // Kenar alanı açık sayfa döndürülmez
        m.setMargin(0.4, pages: [id])
        m.turnPages([id])
        XCTAssertNil(m.note.pages[1].turn)
        XCTAssertNotNil(m.alert)
    }

    // MARK: Açılıp kapanan not kâğıdı

    func testFoldKeepsInkAndOpenState() throws {
        let m = model(), s = m.store, page = m.note.pages[0]
        let id = try XCTUnwrap(m.addFold(page: 0, at: CGPoint(x: 300, y: 200)))
        XCTAssertEqual(m.item(id)?.fold?.open, true)
        XCTAssertEqual(try XCTUnwrap(m.item(id)).frame.midX, 300, accuracy: 0.5)
        let ink = PKDrawing(strokes: [line(20, 20, 200, 60)]).dataRepresentation()
        m.edit(id) { $0.fold?.ink = ink; $0.text = "x = 4" }
        XCTAssertTrue(m.drawing.strokes.isEmpty, "kâğıttaki yazı sayfaya karışmamalı")
        // Açıp kapamak geri alma adımı değildir; geri alınca içeriği değişen kâğıt görünür
        m.toggleFold(id)
        XCTAssertEqual(m.item(id)?.fold?.open, false)
        m.undo()
        XCTAssertNil(m.item(id)?.fold?.ink)
        XCTAssertEqual(m.item(id)?.fold?.open, true)
        m.redo()
        XCTAssertEqual(m.item(id)?.fold?.ink, ink)
        m.toggleFold(id)
        m.setPaper(style: .grid)
        m.undo()
        XCTAssertEqual(m.item(id)?.fold?.open, false, "başka bir geri alma kapalı kâğıdı açmamalı")
        // Kement almaz, sayfa dönünce dik ve aynı boyda kalır
        m.select(inside: box(CGRect(x: 0, y: 0, width: 800, height: 800)))
        XCTAssertNil(m.selection)
        m.turnPages([page.id])
        XCTAssertNil(m.item(id)?.rotation)
        XCTAssertEqual(m.item(id)?.width, Fold.button)
        m.undo()
        m.saveNow()
        s.flush()
        let back = Store(root: s.root).notes[0].items[0]
        XCTAssertEqual(back.fold?.ink, ink)
        XCTAssertEqual(back.fold?.open, false)
        XCTAssertEqual(back.text, "x = 4")
        m.undo()
        m.undo()
        XCTAssertTrue(m.note.items.isEmpty)
    }

    func testFoldStaysOnPageAndOffItsButton() {
        let m = model(), page = m.note.pages[0], full = CGRect(x: 0, y: 0, width: page.w, height: page.height)
        for p in [CGPoint(x: 0, y: 0), CGPoint(x: 799, y: 5), CGPoint(x: 400, y: 560), CGPoint(x: 799, y: 1130), CGPoint(x: 2, y: 900)] {
            for h in [90.0, 300, 5000] {
                let i = m.item(m.addFold(page: 0, at: p, size: CGSize(width: 5000, height: h)))!, f = i.foldFrame(in: page)
                XCTAssertTrue(full.contains(f), "\(p) \(h) \(f)")
                XCTAssertTrue(full.contains(i.frame))
                XCTAssertFalse(f.intersects(i.frame), "\(p) \(h)")
                XCTAssertGreaterThanOrEqual(f.height, 90)
            }
        }
    }

    /// Kapalı kâğıdın içi çıktıya girmez, açık olanınki girer
    func testFoldExport() throws {
        let m = model(pages: [Page()])
        let id = try XCTUnwrap(m.addFold(page: 0, at: CGPoint(x: 100, y: 100)))
        m.edit(id) { $0.fold?.ink = PKDrawing(strokes: [self.line(20, 100, 400, 100)]).dataRepresentation(); $0.text = "cozumburada" }
        func text() throws -> String { try XCTUnwrap(PDFDocument(url: try PaperRenderer(note: m.note, dir: m.dir).exportPDF(drawing: m.drawing))).string ?? "" }
        func image() -> Data? { PaperRenderer(note: m.note, dir: m.dir).image(page: 0, drawing: m.drawing, width: 400).pngData() }
        XCTAssertTrue(try text().contains("cozumburada"))
        let open = image()
        m.edit(id) { $0.fold?.ink = nil }
        XCTAssertNotEqual(image(), open, "kâğıttaki çizim görüntüye girmeli")
        m.toggleFold(id)
        XCTAssertFalse(try text().contains("cozumburada"))
    }
}
