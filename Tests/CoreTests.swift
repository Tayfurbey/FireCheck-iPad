import PDFKit
import PencilKit
import XCTest
@testable import FireCheck

@MainActor
final class CoreTests: XCTestCase {
    private func stroke(_ pts: [CGPoint]) -> PKStroke {
        var t = 0.0
        let p = pts.map { l -> PKStrokePoint in
            t += 0.01
            return PKStrokePoint(location: l, timeOffset: t, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: p, creationDate: Date()))
    }
    private func path(_ corners: [CGPoint]) -> [CGPoint] {
        zip(corners, corners.dropFirst()).flatMap { a, b in
            (0..<40).map { i in
                let t = CGFloat(i) / 40, n = CGFloat((i * 7) % 5) - 2
                return CGPoint(x: a.x + (b.x - a.x) * t + n, y: a.y + (b.y - a.y) * t + n)
            }
        } + [corners.last!]
    }
    private func tempStore() -> Store {
        Store(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    }

    func testShapes() {
        guard case .line = Shapes.recognize(path([CGPoint(x: 10, y: 10), CGPoint(x: 300, y: 18)])) else { return XCTFail("line") }
        let rect = path([CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 6), CGPoint(x: 204, y: 120), CGPoint(x: 3, y: 124), CGPoint(x: 0, y: 3)])
        guard case let .polygon(r) = Shapes.recognize(rect), r.count == 4 else { return XCTFail("rect") }
        // Kenarın ortasından başlayan dikdörtgen
        let mid = path([CGPoint(x: 100, y: 0), CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 120), CGPoint(x: 0, y: 120), CGPoint(x: 0, y: 0), CGPoint(x: 98, y: 1)])
        guard case let .polygon(m) = Shapes.recognize(mid), m.count == 4 else { return XCTFail("rect-mid \(String(describing: Shapes.recognize(mid)))") }
        let tri = path([CGPoint(x: 100, y: 0), CGPoint(x: 200, y: 180), CGPoint(x: 0, y: 180), CGPoint(x: 98, y: 4)])
        guard case let .polygon(t) = Shapes.recognize(tri), t.count == 3 else { return XCTFail("tri") }
        let circ = (0...80).map { i -> CGPoint in
            let a = CGFloat(i) / 80 * 2 * .pi
            return CGPoint(x: 100 + 80 * cos(a) + CGFloat(i % 3), y: 100 + 76 * sin(a))
        }
        guard case let .ellipse(e) = Shapes.recognize(circ) else { return XCTFail("circle") }
        XCTAssertEqual(e.width, e.height, accuracy: 0.01)
        let wave = (0...100).map { CGPoint(x: CGFloat($0) * 3, y: 50 + 40 * sin(CGFloat($0) / 6)) }
        XCTAssertNil(Shapes.recognize(wave))
        // Beklemeden bırakılan çizgi değişmez
        let l = path([CGPoint(x: 10, y: 10), CGPoint(x: 300, y: 18)])
        XCTAssertNil(Shapes.snap(stroke(l), held: 0.1))
        XCTAssertNotNil(Shapes.snap(stroke(l), held: 0.6))
    }

    func testPagesMoveWithInk() {
        let n = Note(title: "t", pages: [Page(), Page(aspect: 1), Page()])
        let r = n.pageRects
        let d = PKDrawing(strokes: r.map { stroke(path([CGPoint(x: 50, y: $0.minY + 100), CGPoint(x: 90, y: $0.minY + 160)])) })
        let parts = InkPages.split(d, rects: r)
        XCTAssertEqual(parts.map { $0.strokes.count }, [1, 1, 1])
        for p in parts { XCTAssertEqual(p.bounds.midY, 130, accuracy: 8) }
        XCTAssertEqual(InkPages.join(parts, rects: r).bounds.midY, d.bounds.midY, accuracy: 1)
    }

    func testSaveAndReload() throws {
        let s = tempStore()
        var n = s.createNote(title: "Isı transferi", folder: nil, style: .grid, color: .dark)
        n.items.append(Item(pageID: n.pages[0].id, x: 1, y: 2, width: 100, height: 40, text: "Fourier yasası İşte"))
        s.save(n, drawing: PKDrawing(strokes: [stroke(path([CGPoint(x: 0, y: 0), CGPoint(x: 90, y: 90)]))]))
        s.folders = [Folder(name: "Ders", colorHex: "#FF0000")]
        s.flush()
        let b = Store(root: s.root)
        XCTAssertEqual(b.notes.count, 1)
        XCTAssertEqual(b.folders.first?.name, "Ders")
        XCTAssertEqual(try b.loadInk(n.id).strokes.count, 1)
        XCTAssertNotNil(b.match(b.notes[0], "isi TRANSFERI"))
        XCTAssertEqual(b.match(b.notes[0], "işte")?.pageID, n.pages[0].id)
        XCTAssertNil(b.match(b.notes[0], "yokboyle"))
        // Bozuk mürekkep dosyası boş çizim sayılmamalı
        try Data([1, 2, 3]).write(to: s.dir(n.id).appendingPathComponent("ink.drawing"))
        XCTAssertThrowsError(try b.loadInk(n.id))
        let m = EditorModel(note: b.notes[0], startPage: nil, store: b)
        XCTAssertTrue(m.readOnly)
        m.close()
        b.flush()
        XCTAssertEqual(try Data(contentsOf: s.dir(n.id).appendingPathComponent("ink.drawing")).count, 3)
    }

    /// Sol üst köşesi kırmızı sayfa, döndürülmüş PDF'te de doğru yerde ve dolu çizilmeli
    func testRotatedPDFAndExport() throws {
        let raw = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { c in
            c.beginPage()
            UIColor.red.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
            ("Termodinamik" as NSString).draw(at: CGPoint(x: 220, y: 400), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
        }
        for rot in [0, 90] {
            let doc = PDFDocument(data: raw)!
            doc.page(at: 0)!.rotation = rot
            let s = tempStore()
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("r\(rot).pdf")
            try doc.dataRepresentation()!.write(to: u)
            let n = try XCTUnwrap(s.importPDF(from: u, folder: nil))
            XCTAssertEqual(n.pages[0].aspect, rot == 0 ? 1.5 : 400.0 / 600, accuracy: 0.01)
            let img = PaperRenderer(note: n, dir: s.dir(n.id)).image(page: 0, drawing: PKDrawing(), width: 400)
            func red(_ fx: CGFloat, _ fy: CGFloat) -> Bool {
                let c = img.cgImage!.cropping(to: CGRect(x: img.size.width * fx, y: img.size.height * fy, width: 1, height: 1))!
                var px = [UInt8](repeating: 0, count: 4)
                CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(c, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                return px[0] > 200 && px[1] < 90
            }
            // 90° saat yönünde dönünce sol üst köşe sağ üste gider
            XCTAssertEqual(red(0.25, 0.25), rot == 0, "rot \(rot)")
            XCTAssertEqual(red(0.75, 0.25), rot == 90, "rot \(rot)")
            XCTAssertFalse(red(0.25, 0.75))
            let out = try PaperRenderer(note: n, dir: s.dir(n.id)).exportPDF(drawing: PKDrawing(strokes: [stroke(path([CGPoint(x: 0, y: 0), CGPoint(x: 90, y: 90)]))]))
            XCTAssertEqual(PDFDocument(url: out)?.pageCount, 1)
            XCTAssertTrue(PDFDocument(url: out)?.string?.contains("Termodinamik") ?? false)
        }
    }

    func testBackup() async throws {
        let s = tempStore()
        _ = s.createNote(title: "a", folder: nil, style: .lined, color: .white)
        let u = try await s.makeBackup()
        XCTAssertEqual(try Data(contentsOf: u).prefix(2), Data("PK".utf8))
    }

    func testReplayFiltersByTime() {
        let s = tempStore()
        let n = s.createNote(title: "a", folder: nil, style: .lined, color: .white)
        let m = EditorModel(note: n, startPage: nil, store: s)
        m.inkChanged(PKDrawing(strokes: [stroke(path([CGPoint(x: 0, y: 0), CGPoint(x: 90, y: 90)]))]))
        XCTAssertEqual(m.note.pages.count, 2, "son sayfaya yazınca yeni sayfa eklenmeli")
        m.editPages { $0.swapAt(0, 1) }
        XCTAssertGreaterThan(m.drawing.bounds.minY, n.pageRects[0].maxY)
        XCTAssertEqual(m.replayDrawing().strokes.count, 1)
    }
}
