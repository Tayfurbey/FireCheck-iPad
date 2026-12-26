import CoreImage
import PDFKit
import PencilKit

/// PDF belgeleri bellekte bir kez açılır; PDFKit aynı belgeyi aynı anda iki iş parçacığında çizemez, bu yüzden belge başına kilitlenir.
enum PDFCache {
    static let lock = NSRecursiveLock()
    private static let metaLock = NSLock()
    private static var docLocks: [NSURL: NSRecursiveLock] = [:]
    private static let cache: NSCache<NSURL, PDFDocument> = {
        let c = NSCache<NSURL, PDFDocument>()
        c.countLimit = 4
        return c
    }()

    private static func lock(for key: NSURL) -> NSRecursiveLock {
        metaLock.lock()
        defer { metaLock.unlock() }
        if let l = docLocks[key] { return l }
        let l = NSRecursiveLock()
        docLocks[key] = l
        return l
    }

    /// `turn` kadar çeyrek döndürülmüş sayfayı verir; aynı PDF sayfası başka yerde özgün yönüyle kullanılabilir
    static func withPage(_ url: URL, _ index: Int, turn: Int? = nil, _ body: (PDFPage) -> Void) {
        let key = url as NSURL
        let docLock = lock(for: key)
        docLock.lock()
        defer { docLock.unlock() }
        var doc = cache.object(forKey: key)
        if doc == nil, let d = PDFDocument(url: url) {
            cache.setObject(d, forKey: key)
            doc = d
        }
        guard let p = doc?.page(at: index) else { return }
        guard let turn, turn % 4 != 0 else { body(p); return }
        let own = p.rotation
        p.rotation = (own + turn * 90) % 360
        defer { p.rotation = own }
        body(p)
    }
}

extension PDFPage {
    /// Ekrandaki PDF noktası (sol üst 0,0; genişliği `width`) → PDF'in kendi koordinatı, sayfa dönük olsa da
    func ownPoint(_ p: CGPoint, width: CGFloat) -> CGPoint {
        let box = bounds(for: .cropBox), k = PaperRenderer.pdfSize(self).width / max(1, width), u = p.x * k, v = p.y * k
        switch ((rotation % 360) + 360) % 360 {
        case 90: return CGPoint(x: box.minX + v, y: box.minY + u)
        case 180: return CGPoint(x: box.maxX - u, y: box.minY + v)
        case 270: return CGPoint(x: box.maxX - v, y: box.maxY - u)
        default: return CGPoint(x: box.minX + u, y: box.maxY - v)
        }
    }
}

/// Kâğıdı, PDF'i, metin/resimleri ve mürekkebi çizer. Hem ekran hem dışa aktarma aynı kodu kullanır.
struct PaperRenderer {
    let note: Note
    let dir: URL

    private static let ciContext: CIContext = {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)
        var opts: [CIContextOption: Any] = [.cacheIntermediates: false]
        if let srgb {
            opts[.workingColorSpace] = srgb
            opts[.outputColorSpace] = srgb
        }
        return CIContext(options: opts)
    }()

    static func pdfSize(_ p: PDFPage) -> CGSize {
        let b = p.bounds(for: .cropBox)
        return p.rotation % 180 == 0 ? b.size : CGSize(width: b.height, height: b.width)
    }

    /// Sayfanın zemini, sol üst (0,0) olacak şekilde sayfa koordinatlarında
    /// `lines` kapalıyken yazı çizgileri çizilmez, davet ve mektup süsleri kalır
    static func drawPaper(_ page: Page, color: Paper, pdfTheme: PDFTheme = .original, lines: Bool = true, dir: URL, in ctx: CGContext) {
        let r = CGRect(x: 0, y: 0, width: page.w, height: page.height)
        if let ref = page.pdf {
            let url = dir.appendingPathComponent(ref.file)
            switch pdfTheme {
            case .original:
                ctx.setFillColor(UIColor.white.cgColor)
                ctx.fill(r)
                PDFCache.withPage(url, ref.index, turn: page.turn) { p in
                    let s = pdfSize(p), k = page.pdfW / max(1, s.width)
                    ctx.saveGState()
                    ctx.clip(to: r)
                    ctx.translateBy(x: 0, y: s.height * k)
                    ctx.scaleBy(x: k, y: -k)
                    p.draw(with: .cropBox, to: ctx)
                    ctx.restoreGState()
                }
                if page.margin != nil {
                    ctx.setFillColor(UIColor(white: 0.82, alpha: 1).cgColor)
                    ctx.fill(CGRect(x: page.pdfW, y: 0, width: 1, height: page.height))
                }
            case .sepia:
                ctx.setFillColor(UIColor.white.cgColor)
                ctx.fill(r)
                PDFCache.withPage(url, ref.index, turn: page.turn) { p in
                    let s = pdfSize(p), k = page.pdfW / max(1, s.width)
                    ctx.saveGState()
                    ctx.clip(to: r)
                    ctx.translateBy(x: 0, y: s.height * k)
                    ctx.scaleBy(x: k, y: -k)
                    p.draw(with: .cropBox, to: ctx)
                    ctx.restoreGState()
                }
                ctx.saveGState()
                ctx.setBlendMode(.multiply)
                ctx.setFillColor(UIColor(hex: "#F5EDD6").cgColor)
                ctx.fill(r)
                ctx.restoreGState()
                if page.margin != nil {
                    ctx.setFillColor(UIColor(hex: "#CBBF9F").cgColor)
                    ctx.fill(CGRect(x: page.pdfW, y: 0, width: 1, height: page.height))
                }
            case .dark:
                ctx.setFillColor(UIColor(hex: "#1C1C1E").cgColor)
                ctx.fill(r)
                let pdfRect = CGRect(x: 0, y: 0, width: page.pdfW, height: page.height)
                let rawClip = ctx.boundingBoxOfClipPath.intersection(pdfRect)
                let clip = rawClip.isNull || rawClip.isEmpty ? pdfRect : rawClip
                if clip.width > 0.5 && clip.height > 0.5 {
                    let ctmScale = hypot(ctx.ctm.a, ctx.ctm.b)
                    let scale = min(2.0, max(1.0, ctmScale), 2048.0 / max(clip.width, clip.height))
                    let fmt = UIGraphicsImageRendererFormat()
                    fmt.scale = scale
                    fmt.opaque = true
                    var rendered: UIImage?
                    PDFCache.withPage(url, ref.index, turn: page.turn) { p in
                        let s = pdfSize(p), k = page.pdfW / max(1, s.width)
                        rendered = UIGraphicsImageRenderer(size: clip.size, format: fmt).image { c in
                            let off = c.cgContext
                            UIColor.white.setFill()
                            off.fill(CGRect(origin: .zero, size: clip.size))
                            off.saveGState()
                            off.translateBy(x: -clip.minX, y: -clip.minY)
                            off.translateBy(x: 0, y: s.height * k)
                            off.scaleBy(x: k, y: -k)
                            p.draw(with: .cropBox, to: off)
                            off.restoreGState()
                        }
                    }
                    if let cg = rendered?.cgImage, let inverted = invertPreservingHue(cg) {
                        UIGraphicsPushContext(ctx)
                        UIImage(cgImage: inverted).draw(in: clip)
                        UIGraphicsPopContext()
                    }
                }
                if page.margin != nil {
                    ctx.setFillColor(UIColor(hex: "#1C1C1E").cgColor)
                    ctx.fill(CGRect(x: page.pdfW, y: 0, width: page.w - page.pdfW, height: page.height))
                    ctx.setFillColor(UIColor(hex: "#3B3E48").cgColor)
                    ctx.fill(CGRect(x: page.pdfW, y: 0, width: 1, height: page.height))
                }
            }
            return
        }
        ctx.setFillColor(color.background.cgColor)
        ctx.fill(r)
        ctx.setStrokeColor(color.line.cgColor)
        ctx.setFillColor(color.line.cgColor)
        ctx.setLineWidth(1)
        func hline(_ y: CGFloat, _ x0: CGFloat = 0, _ x1: CGFloat = r.maxX) {
            ctx.move(to: CGPoint(x: x0, y: y)); ctx.addLine(to: CGPoint(x: x1, y: y))
        }
        func vline(_ x: CGFloat, _ y0: CGFloat = 0, _ y1: CGFloat = r.maxY) {
            ctx.move(to: CGPoint(x: x, y: y0)); ctx.addLine(to: CGPoint(x: x, y: y1))
        }
        func label(_ t: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat) {
            UIGraphicsPushContext(ctx)
            (t as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                .font: UIFont.systemFont(ofSize: size, weight: .semibold),
                .foregroundColor: color.isDark ? UIColor(white: 1, alpha: 0.6) : UIColor(white: 0.3, alpha: 1)])
            UIGraphicsPopContext()
        }
        guard page.template == nil || PaperKind(rawValue: page.template!) == nil else { drawTemplate(page, color, lines: lines, in: ctx); return }
        switch page.style {
        case .blank: break
        case .lined:
            for y in stride(from: CGFloat(96), to: r.maxY - 20, by: 32) { hline(y) }
            ctx.strokePath()
        case .narrow:
            for y in stride(from: CGFloat(72), to: r.maxY - 16, by: 24) { hline(y) }
            ctx.strokePath()
        case .millimeter:
            // 5 birim ≈ 1,3 mm; her 5 çizgide bir koyu
            ctx.setLineWidth(0.4)
            for y in stride(from: CGFloat(0), to: r.maxY, by: 5) { hline(y) }
            for x in stride(from: CGFloat(0), to: r.maxX, by: 5) { vline(x) }
            ctx.strokePath()
            ctx.setLineWidth(1.1)
            for y in stride(from: CGFloat(0), to: r.maxY, by: 25) { hline(y) }
            for x in stride(from: CGFloat(0), to: r.maxX, by: 25) { vline(x) }
            ctx.strokePath()
        case .iso:
            let dy: CGFloat = 25, dx = dy * CGFloat(3).squareRoot(), slope = CGFloat(3).squareRoot() / 3
            ctx.saveGState()
            ctx.clip(to: r)
            ctx.setLineWidth(0.7)
            for x in stride(from: CGFloat(0), to: r.maxX, by: dx / 2) { vline(x) }
            for y in stride(from: -r.width * slope, to: r.maxY + r.width * slope, by: dy) {
                ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: r.maxX, y: y + r.width * slope))
                ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: r.maxX, y: y - r.width * slope))
            }
            ctx.strokePath()
            ctx.restoreGState()
        case .checklist:
            for y in stride(from: CGFloat(128), to: r.maxY - 24, by: 38) {
                hline(y, 96)
                ctx.addRect(CGRect(x: 56, y: y - 23, width: 18, height: 18))
            }
            ctx.strokePath()
        case .daily:
            label("Bugün", 48, 40, 26)
            label("Öncelikler", r.maxX * 0.62, 104, 15)
            label("Notlar", r.maxX * 0.62, 340, 15)
            for (i, y) in stride(from: CGFloat(110), to: r.maxY - 40, by: max(40, (r.maxY - 170) / 18)).enumerated() where i < 18 {
                label(String(format: "%02d:00", i + 6), 48, y - 18, 13)
                hline(y, 100, r.maxX * 0.57)
            }
            for y in stride(from: CGFloat(150), to: 330, by: 34) { hline(y, r.maxX * 0.62 + 26, r.maxX - 40); ctx.addRect(CGRect(x: r.maxX * 0.62, y: y - 18, width: 15, height: 15)) }
            for y in stride(from: CGFloat(384), to: r.maxY - 40, by: 32) { hline(y, r.maxX * 0.62, r.maxX - 40) }
            ctx.strokePath()
        case .weekly:
            let days = ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar", "Notlar"]
            let top: CGFloat = 84, w = (r.maxX - 80) / 2, h = (r.maxY - top - 40) / 4
            label("Haftalık plan", 40, 36, 26)
            for (i, d) in days.enumerated() {
                let b = CGRect(x: 40 + CGFloat(i % 2) * w, y: top + CGFloat(i / 2) * h, width: w, height: h)
                ctx.addRect(b)
                label(d, b.minX + 10, b.minY + 8, 15)
            }
            ctx.strokePath()
        case .music:
            for y in stride(from: CGFloat(80), to: r.maxY - 70, by: 96) { for k in 0..<5 { hline(y + CGFloat(k) * 10, 40, r.maxX - 40) } }
            ctx.strokePath()
        case .grid:
            for y in stride(from: CGFloat(25), to: r.maxY, by: 25) { hline(y) }
            for x in stride(from: CGFloat(25), to: r.maxX, by: 25) { vline(x) }
            ctx.setLineWidth(0.8)
            ctx.strokePath()
        case .dotted:
            // Geniş tahtada 36 bin nokta var; yalnızca çizilen karodakiler
            let b = ctx.boundingBoxOfClipPath.intersection(r).insetBy(dx: -3, dy: -3)
            guard !b.isNull else { break }
            for y in stride(from: max(25, (b.minY / 25).rounded(.up) * 25), to: min(r.maxY, b.maxY), by: 25) {
                for x in stride(from: max(25, (b.minX / 25).rounded(.up) * 25), to: min(r.maxX, b.maxX), by: 25) {
                    ctx.fillEllipse(in: CGRect(x: x - 1.3, y: y - 1.3, width: 2.6, height: 2.6))
                }
            }
        case .cornell:
            let foot = r.maxY - 200
            for y in stride(from: CGFloat(128), to: foot - 10, by: 32) { hline(y, 220) }
            ctx.strokePath()
            ctx.setLineWidth(2)
            hline(96); hline(foot); vline(220, 96, foot)
            ctx.strokePath()
        }
    }

    static func font(_ i: Item) -> UIFont {
        let base = UIFont.systemFont(ofSize: i.fontSize)
        var d = base.fontDescriptor
        switch i.font {
        case "serif": d = d.withDesign(.serif) ?? d
        case "rounded": d = d.withDesign(.rounded) ?? d
        case "mono": d = d.withDesign(.monospaced) ?? d
        case let n?: if let f = UIFont(name: n, size: i.fontSize) { d = f.fontDescriptor }
        case nil: break
        }
        var t = d.symbolicTraits
        if i.bold == true { t.insert(.traitBold) }
        if i.italic == true { t.insert(.traitItalic) }
        return UIFont(descriptor: d.withSymbolicTraits(t) ?? d, size: i.fontSize)
    }

    static func attributes(_ i: Item, _ color: Paper) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.alignment = i.align == 1 ? .center : i.align == 2 ? .right : .left
        var a: [NSAttributedString.Key: Any] = [.font: font(i), .foregroundColor: textColor(i, color), .paragraphStyle: p]
        if i.underline == true || i.link != nil { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        return a
    }

    /// Koyu kâğıtta siyah metin görünmez; mürekkepte olduğu gibi beyaza çevrilir
    static func textColor(_ i: Item, _ color: Paper) -> UIColor {
        i.backHex == nil ? adapt(i.colorHex, color) : UIColor(hex: i.colorHex)
    }
    static func adapt(_ hex: String, _ color: Paper) -> UIColor {
        color.isDark && hex == "#1C1C1E" ? .white : UIColor(hex: hex)
    }

    static let textInset: CGFloat = 6

    static func shapePath(_ s: ShapeSpec, in r: CGRect) -> CGPath {
        let p = CGMutablePath()
        func at(_ q: Pt) -> CGPoint { CGPoint(x: r.minX + q.x * r.width, y: r.minY + q.y * r.height) }
        func poly(_ n: Int, start: CGFloat = -.pi / 2, inner: CGFloat? = nil) {
            let m = inner == nil ? n : 2 * n
            p.addLines(between: (0..<m).map { i in
                let a = start + CGFloat(i) * 2 * .pi / CGFloat(m), k = inner != nil && i % 2 == 1 ? inner! : 1
                return CGPoint(x: r.midX + r.width / 2 * k * cos(a), y: r.midY + r.height / 2 * k * sin(a))
            })
            p.closeSubpath()
        }
        switch s.kind {
        case .rect, .area: p.addRect(r)
        case .roundRect:
            let c = min(18, min(r.width, r.height) / 2)
            p.addRoundedRect(in: r, cornerWidth: c, cornerHeight: c)
        case .ellipse: p.addEllipse(in: r)
        case .triangle: p.addLines(between: [CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]); p.closeSubpath()
        case .diamond: poly(4)
        case .pentagon: poly(5)
        case .hexagon: poly(6, start: 0)
        case .star: poly(5, inner: 0.42)
        case .polygon: p.addLines(between: s.points.map(at)); p.closeSubpath()
        case .line, .arrow, .doubleArrow, .length:
            guard s.points.count == 2 else { break }
            let a = at(s.points[0]), b = at(s.points[1])
            p.move(to: a); p.addLine(to: b)
            func head(_ tip: CGPoint, from o: CGPoint) {
                let t = atan2(tip.y - o.y, tip.x - o.x), l = 9 + s.strokeWidth * 2.5
                for d in [CGFloat.pi * 0.83, -CGFloat.pi * 0.83] {
                    p.move(to: tip); p.addLine(to: CGPoint(x: tip.x + l * cos(t + d), y: tip.y + l * sin(t + d)))
                }
            }
            if s.kind != .line { head(b, from: a) }
            if s.kind == .doubleArrow || s.kind == .length { head(a, from: b) }
        }
        return p
    }

    static func measureText(_ i: Item, _ scale: MeasureScale?) -> String? {
        guard let s = i.shape, s.kind.isMeasure else { return nil }
        let k = scale ?? .paper
        if s.kind == .area { return k.text(i.width * i.height * k.perUnit * k.perUnit, square: true) }
        guard s.points.count == 2 else { return nil }
        let d = hypot((s.points[1].x - s.points[0].x) * i.width, (s.points[1].y - s.points[0].y) * i.height)
        return k.text(d * k.perUnit)
    }

    /// Öğenin içeriğini verilen kutuya çizer (dönüş uygulanmadan)
    static func drawContent(_ i: Item, in r: CGRect, paper: Paper, scale: MeasureScale?, dir: URL, ctx: CGContext) {
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        if let hex = i.backHex {
            ctx.setFillColor(UIColor(hex: hex).cgColor)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: min(8, r.width / 2), cornerHeight: min(8, r.height / 2), transform: nil))
            ctx.fillPath()
        }
        if let s = i.shape {
            let path = shapePath(s, in: r)
            if let f = s.fillHex, !s.kind.isLine {
                ctx.setFillColor(adapt(f, paper).withAlphaComponent(s.fillAlpha).cgColor)
                ctx.addPath(path); ctx.fillPath()
            }
            if let c = s.strokeHex {
                ctx.setStrokeColor(adapt(c, paper).cgColor)
                ctx.setLineWidth(s.strokeWidth)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                if s.dash == 1 { ctx.setLineDash(phase: 0, lengths: [s.strokeWidth * 3 + 4, s.strokeWidth * 2 + 5]) }
                if s.dash == 2 { ctx.setLineDash(phase: 0, lengths: [0.1, s.strokeWidth * 2 + 3]) }
                ctx.addPath(path); ctx.strokePath()
                ctx.setLineDash(phase: 0, lengths: [])
            }
            if let t = measureText(i, scale) {
                let a: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: UIColor.white]
                let z = (t as NSString).size(withAttributes: a)
                let b = CGRect(x: r.midX - z.width / 2 - 7, y: r.midY - z.height / 2 - 3, width: z.width + 14, height: z.height + 6)
                ctx.setFillColor(UIColor(hex: "#3D6BF2").cgColor)
                ctx.addPath(CGPath(roundedRect: b, cornerWidth: 6, cornerHeight: 6, transform: nil)); ctx.fillPath()
                (t as NSString).draw(at: CGPoint(x: b.minX + 7, y: b.minY + 3), withAttributes: a)
            }
        } else if let g = i.graph {
            g.draw(in: r, ink: adapt("#1C1C1E", paper), ctx: ctx)
        } else if let f = i.image {
            UIImage(contentsOfFile: dir.appendingPathComponent(f).path)?.draw(in: r, blendMode: .normal, alpha: CGFloat(i.opacity ?? 1))
        } else if let t = i.text {
            (t as NSString).draw(with: r.insetBy(dx: textInset, dy: textInset), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                 attributes: attributes(i, paper), context: nil)
        }
    }

    static func drawItem(_ i: Item, paper: Paper, scale: MeasureScale?, dir: URL, ctx: CGContext) {
        guard i.comment == nil, i.fold == nil else { return }
        ctx.saveGState()
        ctx.translateBy(x: i.frame.midX, y: i.frame.midY)
        ctx.rotate(by: i.angle)
        drawContent(i, in: CGRect(x: -i.width / 2, y: -i.height / 2, width: i.width, height: i.height), paper: paper, scale: scale, dir: dir, ctx: ctx)
        ctx.restoreGState()
    }

    static func drawTape(_ t: Tape, in ctx: CGContext) {
        guard !t.revealed else { return }
        ctx.saveGState()
        ctx.translateBy(x: t.center.x, y: t.center.y)
        ctx.rotate(by: t.angle)
        drawTapeBody(t, in: CGRect(x: -t.length / 2, y: -t.width / 2, width: t.length, height: t.width), ctx: ctx)
        ctx.restoreGState()
    }

    static let tapePatterns = ["Düz", "Çizgili", "Noktalı", "Kareli", "Zikzak"]
    static func drawTapeBody(_ t: Tape, in r: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.clip(to: r)
        ctx.setFillColor(UIColor(hex: t.colorHex).cgColor)
        ctx.fill(r)
        ctx.setFillColor(UIColor(white: 1, alpha: 0.45).cgColor)
        ctx.setStrokeColor(UIColor(white: 1, alpha: 0.45).cgColor)
        ctx.setLineWidth(3)
        switch t.pattern {
        case 1:
            for x in stride(from: r.minX - r.height, to: r.maxX, by: 12) { ctx.move(to: CGPoint(x: x, y: r.maxY)); ctx.addLine(to: CGPoint(x: x + r.height, y: r.minY)) }
        case 2:
            for x in stride(from: r.minX + 6, to: r.maxX, by: 12) { for y in stride(from: r.minY + 6, to: r.maxY, by: 12) { ctx.fillEllipse(in: CGRect(x: x - 2, y: y - 2, width: 4, height: 4)) } }
        case 3:
            ctx.setLineWidth(1.5)
            for x in stride(from: r.minX, to: r.maxX, by: 10) { ctx.move(to: CGPoint(x: x, y: r.minY)); ctx.addLine(to: CGPoint(x: x, y: r.maxY)) }
            for y in stride(from: r.minY, to: r.maxY, by: 10) { ctx.move(to: CGPoint(x: r.minX, y: y)); ctx.addLine(to: CGPoint(x: r.maxX, y: y)) }
        case 4:
            ctx.move(to: CGPoint(x: r.minX, y: r.midY))
            for (k, x) in stride(from: r.minX, to: r.maxX + 8, by: 8).enumerated() { ctx.addLine(to: CGPoint(x: x, y: r.midY + (k % 2 == 0 ? -5 : 5))) }
        default: break
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Dışa aktarma seçenekleri
    struct Options {
        var pages: [Int]?
        var inkScale: CGFloat = 3
        var paper = true
        var tapes = true
        var applyPDFTheme = false
    }

    /// Parlaklığı ters çevirirken renk tonlarını korur (kırmızı kırmızı, mavi mavi kalır) ve siyah/beyazı göz dostu aralığa kısar.
    private static func invertPreservingHue(_ cg: CGImage) -> CGImage? {
        let input = CIImage(cgImage: cg)
        guard let inv = CIFilter(name: "CIColorInvert", parameters: [kCIInputImageKey: input])?.outputImage,
              let hue = CIFilter(name: "CIHueAdjust", parameters: [kCIInputImageKey: inv, kCIInputAngleKey: Float.pi])?.outputImage,
              let clamp = CIFilter(name: "CIColorClamp", parameters: [
                  kCIInputImageKey: hue,
                  "inputMinComponents": CIVector(x: 0.11, y: 0.11, z: 0.118, w: 0),
                  "inputMaxComponents": CIVector(x: 0.92, y: 0.92, z: 0.92, w: 1)
              ])?.outputImage
        else { return nil }
        return ciContext.createCGImage(clamp, from: input.extent)
    }

    /// Tahtada yalnızca dolu bölge, normal notta sayfanın tamamı (sayfa koordinatlarında)
    func content(page i: Int, drawing: PKDrawing) -> CGRect {
        let page = note.pages[i], full = CGRect(x: 0, y: 0, width: page.w, height: page.height)
        guard page.isBoard else { return full }
        var b = drawing.strokes.isEmpty ? CGRect.null : drawing.bounds
        for it in note.items { b = b.union(it.fold?.open == true ? it.frame.union(it.foldFrame(in: page)) : it.frame) }
        guard !b.isNull else { return CGRect(x: full.midX - 400, y: full.midY - 400, width: 800, height: 800) }
        b = b.insetBy(dx: -40, dy: -40)
        // Çok küçük içerik dev gibi görünmesin
        if b.width < 800 { b = b.insetBy(dx: (b.width - 800) / 2, dy: 0) }
        if b.height < 600 { b = b.insetBy(dx: 0, dy: (b.height - 600) / 2) }
        return b.intersection(full)
    }

    /// Sayfayı geçerli UIKit bağlamına çizer. drawing belge koordinatlarındadır; localInk verilirse sayfa koordinatlarında kullanılır.
    func draw(page i: Int, drawing: PKDrawing, inkScale: CGFloat, options: Options = Options(), localInk: PKDrawing? = nil, in ctx: CGContext) {
        let page = note.pages[i], origin = note.pageRects[i].origin
        let theme: PDFTheme = options.applyPDFTheme ? note.effectivePDFTheme : .original
        let paperColor = note.paper(for: page, themed: options.applyPDFTheme)
        let itemPaper: Paper = page.pdf == nil ? paperColor : (theme == .dark ? .dark : .white)
        let inkStyle: UIUserInterfaceStyle = options.applyPDFTheme ? note.inkStyle : (page.pdf == nil ? note.paper.inkStyle : .light)
        if options.paper || page.pdf != nil || page.kind.isDesign { Self.drawPaper(page, color: paperColor, pdfTheme: theme, lines: options.paper, dir: dir, in: ctx) } else {
            var plain = page
            plain.kind = .blank
            Self.drawPaper(plain, color: paperColor.isDark ? paperColor : .white, pdfTheme: theme, dir: dir, in: ctx)
        }
        for item in note.items where item.pageID == page.id { Self.drawItem(item, paper: itemPaper, scale: note.scale(on: page.id), dir: dir, ctx: ctx) }
        let inkSource = localInk ?? drawing
        let localArea = content(page: i, drawing: inkSource)
        let area = localInk != nil ? localArea : localArea.offsetBy(dx: origin.x, dy: origin.y)
        if !inkSource.strokes.isEmpty, inkSource.bounds.intersects(area) {
            let k = min(inkScale, 5000 / max(area.width, area.height))
            UITraitCollection(userInterfaceStyle: inkStyle).performAsCurrent {
                inkSource.image(from: area, scale: k).draw(in: localArea)
            }
        }
        if options.tapes { for t in note.tapes ?? [] where t.pageID == page.id { Self.drawTape(t, in: ctx) } }
        for i in note.items where i.pageID == page.id && i.fold != nil { Self.drawFold(i, page: page, dark: inkStyle == .dark, inkScale: inkScale, ctx: ctx) }
    }

    func image(page i: Int, drawing: PKDrawing, width: CGFloat, options: Options = Options(applyPDFTheme: true), localInk: PKDrawing? = nil) -> UIImage {
        let area = content(page: i, drawing: localInk ?? drawing), k = width / area.width
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: max(1, (area.height * k).rounded(.down))), format: f).image { c in
            c.cgContext.scaleBy(x: k, y: k)
            c.cgContext.translateBy(x: -area.minX, y: -area.minY)
            draw(page: i, drawing: drawing, inkScale: max(1, k), options: options, localInk: localInk, in: c.cgContext)
        }
    }

    /// Sondaki otomatik eklenmiş boş sayfalar olmadan dışa aktarılacak sayfalar
    func exportPages(drawing: PKDrawing) -> [Int] {
        var last = note.pages.count - 1
        let parts = InkPages.split(drawing, rects: note.pageRects)
        while last > 0, note.pages[last].pdf == nil, parts[last].strokes.isEmpty,
              !note.items.contains(where: { $0.pageID == note.pages[last].id }) { last -= 1 }
        return Array(0...last)
    }

    func exportFile(_ ext: String, suffix: String = "") throws -> URL {
        let safe = note.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|\n")).joined(separator: "-")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("\(safe.isEmpty ? "Not" : String(safe.prefix(80)))\(suffix).\(ext)")
    }

    /// Paylaşılacak PDF. Kâğıt ve PDF sayfaları vektör, mürekkep yüksek çözünürlüklü görüntüdür.
    func exportPDF(drawing: PKDrawing, options: Options = Options()) throws -> URL {
        let url = try exportFile("pdf")
        let list = (options.pages ?? exportPages(drawing: drawing)).filter(note.pages.indices.contains)
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).writePDF(to: url) { c in
            for i in list {
                autoreleasepool {
                    let area = content(page: i, drawing: drawing), k = 595 / area.width
                    c.beginPage(withBounds: CGRect(x: 0, y: 0, width: 595, height: area.height * k), pageInfo: [:])
                    c.cgContext.scaleBy(x: k, y: k)
                    c.cgContext.translateBy(x: -area.minX, y: -area.minY)
                    draw(page: i, drawing: drawing, inkScale: options.inkScale, options: options, in: c.cgContext)
                }
            }
        }
        return url
    }

    func exportImages(drawing: PKDrawing, options: Options = Options()) throws -> [URL] {
        try (options.pages ?? exportPages(drawing: drawing)).filter(note.pages.indices.contains).map { i in
            try autoreleasepool {
                let url = try exportFile("png", suffix: "-\(i + 1)")
                try image(page: i, drawing: drawing, width: 800 * options.inkScale, options: options).pngData()?.write(to: url)
                return url
            }
        }
    }
}
