import PDFKit
import PencilKit

/// Tek çizimi sayfalara böler ve geri birleştirir (sayfa taşıma/silme, arama, dışa aktarma).
enum InkPages {
    static func pageIndex(y: CGFloat, rects: [CGRect]) -> Int {
        guard !rects.isEmpty else { return 0 }
        var lo = 0, hi = rects.count - 1
        let half = Layout.gap / 2
        while lo < hi {
            let mid = (lo + hi) >> 1
            if y < rects[mid].maxY + half { hi = mid } else { lo = mid + 1 }
        }
        return lo
    }

    static func pageRange(yMin: CGFloat, yMax: CGFloat, rects: [CGRect]) -> ClosedRange<Int>? {
        guard !rects.isEmpty else { return nil }
        let a = pageIndex(y: yMin, rects: rects), b = pageIndex(y: yMax, rects: rects)
        return min(a, b)...max(a, b)
    }

    /// Her sayfanın çizgileri, sayfanın kendi koordinatlarında
    static func split(_ d: PKDrawing, rects: [CGRect]) -> [PKDrawing] {
        guard !rects.isEmpty else { return [] }
        let strokes = d.strokes
        guard !strokes.isEmpty else { return Array(repeating: PKDrawing(), count: rects.count) }
        var groups = [[PKStroke]](repeating: [], count: rects.count)
        for s in strokes { groups[pageIndex(y: s.renderBounds.midY, rects: rects)].append(s) }
        return zip(groups, rects).map { g, r in
            g.isEmpty ? PKDrawing() : PKDrawing(strokes: g).transformed(using: CGAffineTransform(translationX: 0, y: -r.minY))
        }
    }

    static func join(_ parts: [PKDrawing], rects: [CGRect]) -> PKDrawing {
        var out = PKDrawing()
        for (p, r) in zip(parts, rects) {
            out.append(p.transformed(using: CGAffineTransform(translationX: 0, y: r.minY)))
        }
        return out
    }

    static func signature(_ d: PKDrawing) -> String {
        guard !d.strokes.isEmpty else { return "" }
        let b = d.bounds
        let last = d.strokes.map(\.path.creationDate.timeIntervalSince1970).max() ?? 0
        return "\(d.strokes.count)|\(Int(last))|\(Int(b.minX)),\(Int(b.minY)),\(Int(b.width)),\(Int(b.height))"
    }
}

/// Çizginin sonunda kalem bekletilirse çizimi düzgün şekle çevirir.
enum Shapes {
    enum Shape: Equatable {
        case line(CGPoint, CGPoint)
        case polygon([CGPoint])
        case ellipse(CGRect)
    }

    static let holdTime: TimeInterval = 0.45

    static func snap(_ s: PKStroke, held: TimeInterval, after wait: TimeInterval = holdTime) -> PKStroke? {
        let pts = s.path.map { $0 }
        guard held >= wait, pts.count > 2, let last = pts.last else { return nil }
        let locs = s.path.interpolatedPoints(by: .distance(4)).map { $0.location.applying(s.transform) }
        guard let shape = recognize(locs) else { return nil }
        let sizes = pts.map(\.size.width).sorted()
        let w = sizes[sizes.count / 2], h = pts.map(\.size.height).sorted()[pts.count / 2]
        let opacity = pts.map(\.opacity).sorted()[pts.count / 2]
        var t: TimeInterval = 0
        let cps = outline(shape).map { p -> PKStrokePoint in
            t += 0.005
            return PKStrokePoint(location: p, timeOffset: t, size: CGSize(width: w, height: h), opacity: opacity,
                                 force: 1, azimuth: last.azimuth, altitude: last.altitude)
        }
        return PKStroke(ink: s.ink, path: PKStrokePath(controlPoints: cps, creationDate: s.path.creationDate))
    }

    static func recognize(_ raw: [CGPoint]) -> Shape? {
        guard raw.count > 5, let a = raw.first, let b = raw.last else { return nil }
        let xs = raw.map(\.x), ys = raw.map(\.y)
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        let diag = hypot(box.width, box.height)
        guard diag > 24 else { return nil }
        let chord = dist(a, b)
        if chord > diag * 0.8 {
            let dev = raw.map { lineDist($0, a, b) }.max() ?? 0
            guard dev < chord * 0.07 else { return nil }
            var e = b
            if abs(b.y - a.y) < chord * 0.05 { e.y = a.y }
            if abs(b.x - a.x) < chord * 0.05 { e.x = a.x }
            return .line(a, e)
        }
        guard chord < diag * 0.25 else { return nil }

        // Elips uyumu: noktaların kutuya sığan elipsten ortalama sapması
        let c = CGPoint(x: box.midX, y: box.midY)
        let rx = max(1, box.width / 2), ry = max(1, box.height / 2)
        let dev = raw.map { abs(hypot(($0.x - c.x) / rx, ($0.y - c.y) / ry) - 1) }.reduce(0, +) / CGFloat(raw.count)
        if dev < 0.075 {
            if abs(rx - ry) < max(rx, ry) * 0.12 {
                let r = (rx + ry) / 2
                return .ellipse(CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
            return .ellipse(box)
        }
        // Çokgen: başlangıçtan en uzak noktadan ikiye bölüp sadeleştir
        let far = raw.indices.max { dist(raw[$0], a) < dist(raw[$1], a) }!
        let eps = diag * 0.07
        var corners = simplify(Array(raw[0...far]), eps).dropLast() + simplify(Array(raw[far...]), eps).dropLast()
        // Başlangıç noktası bir kenarın ortasındaysa köşe sayma
        corners = ArraySlice(prune(Array(corners), eps))
        let k = Array(corners)
        if k.count == 3 { return .polygon(k) }
        if k.count == 4 {
            let axis = (0..<4).allSatisfy { i in
                let p = k[i], q = k[(i + 1) % 4], d = max(1, dist(p, q))
                return min(abs(p.x - q.x), abs(p.y - q.y)) / d < 0.2
            }
            guard axis else { return .polygon(k) }
            return .polygon([CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
                             CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)])
        }
        if (5...6).contains(k.count), dev < 0.2 { return .polygon(regular(k, center: c)) }
        return dev < 0.13 ? .ellipse(box) : nil
    }

    /// B-spline kontrol noktaları; köşeler üç kez yinelenerek keskin tutulur
    private static func outline(_ s: Shape) -> [CGPoint] {
        func edge(_ a: CGPoint, _ b: CGPoint) -> [CGPoint] {
            let n = max(2, Int(dist(a, b) / 12))
            return [a, a, a] + (1..<n).map { i in
                let t = CGFloat(i) / CGFloat(n)
                return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            } + [b, b, b]
        }
        switch s {
        case let .line(a, b): return edge(a, b)
        case let .polygon(p): return p.indices.flatMap { edge(p[$0], p[($0 + 1) % p.count]) }
        case let .ellipse(r):
            return (0...75).map { i in
                let t = CGFloat(i) / 72 * 2 * .pi
                return CGPoint(x: r.midX + r.width / 2 * cos(t), y: r.midY + r.height / 2 * sin(t))
            }
        }
    }

    /// Kenarları birbirine yakınsa beşgen/altıgeni düzgünleştirir
    private static func regular(_ k: [CGPoint], center: CGPoint) -> [CGPoint] {
        let c = CGPoint(x: k.map(\.x).reduce(0, +) / CGFloat(k.count), y: k.map(\.y).reduce(0, +) / CGFloat(k.count))
        let sides = k.indices.map { dist(k[$0], k[($0 + 1) % k.count]) }
        guard let lo = sides.min(), let hi = sides.max(), hi < lo * 1.7 else { return k }
        let r = k.map { dist($0, c) }.reduce(0, +) / CGFloat(k.count)
        let clockwise = k.indices.map { i -> CGFloat in
            let a = k[i], b = k[(i + 1) % k.count]
            return a.x * b.y - b.x * a.y
        }.reduce(0, +) > 0
        let step = (clockwise ? 1 : -1) * 2 * CGFloat.pi / CGFloat(k.count)
        // Bir kenar yataya yakınsa tam yatay olsun
        var a0 = atan2(k[0].y - c.y, k[0].x - c.x)
        let unit = CGFloat.pi / CGFloat(k.count)
        let snapped = ((a0 - .pi / 2) / unit).rounded() * unit + .pi / 2
        if abs(snapped - a0) < 0.16 { a0 = snapped }
        return k.indices.map { CGPoint(x: c.x + r * cos(a0 + step * CGFloat($0)), y: c.y + r * sin(a0 + step * CGFloat($0))) }
    }

    private static func prune(_ pts: [CGPoint], _ eps: CGFloat) -> [CGPoint] {
        var p = pts, i = 0
        while p.count > 3, i < p.count {
            let a = p[(i + p.count - 1) % p.count], b = p[(i + 1) % p.count]
            if lineDist(p[i], a, b) < eps { p.remove(at: i); i = 0 } else { i += 1 }
        }
        return p
    }

    private static func simplify(_ p: [CGPoint], _ eps: CGFloat) -> [CGPoint] {
        guard p.count > 2 else { return p }
        var best = 0, d: CGFloat = 0
        for i in 1..<(p.count - 1) {
            let x = lineDist(p[i], p[0], p[p.count - 1])
            if x > d { d = x; best = i }
        }
        if d < eps { return [p[0], p[p.count - 1]] }
        return simplify(Array(p[0...best]), eps).dropLast() + simplify(Array(p[best...]), eps)
    }

    static func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    private static func lineDist(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let l = dist(a, b)
        guard l > 0.001 else { return dist(p, a) }
        return abs((b.x - a.x) * (a.y - p.y) - (a.x - p.x) * (b.y - a.y)) / l
    }
}

/// Yazının üstünü zikzakla karalayınca altındakileri bulur
enum Scribble {
    /// Silinecek çizgilerin sıraları; karalama değilse ya da altında yazı yoksa boş
    static func targets(_ pts: [CGPoint], in strokes: [PKStroke]) -> [Int] {
        guard isScribble(pts) else { return [] }
        let area = hull(pts), box = area.box
        return strokes.indices.filter { i in
            guard strokes[i].renderBounds.intersects(box) else { return false }
            let p = InkStyle.points(strokes[i], every: 4)
            return !p.isEmpty && Double(p.filter(area.polygonContains).count) >= Double(p.count) * 0.7
        }
    }

    /// En az beş gidiş geliş ve kutusuna göre uzun yol
    static func isScribble(_ pts: [CGPoint]) -> Bool {
        guard pts.count > 12 else { return false }
        let box = pts.box, n = CGFloat(pts.count)
        guard hypot(box.width, box.height) > 18 else { return false }
        let len = zip(pts, pts.dropFirst()).map { Shapes.dist($0, $1) }.reduce(0, +)
        guard len > hypot(box.width, box.height) * 3 else { return false }
        let mx = pts.map(\.x).reduce(0, +) / n, my = pts.map(\.y).reduce(0, +) / n
        var xx: CGFloat = 0, yy: CGFloat = 0, xy: CGFloat = 0
        for p in pts { xx += (p.x - mx) * (p.x - mx); yy += (p.y - my) * (p.y - my); xy += (p.x - mx) * (p.y - my) }
        let a = atan2(2 * xy, xx - yy) / 2
        return turns(pts.map { $0.x * cos(a) + $0.y * sin(a) }) >= 4 || turns(pts.map { $0.y * cos(a) - $0.x * sin(a) }) >= 4
    }

    /// Genişliğin yarısından uzun salınımların yön değiştirme sayısı
    private static func turns(_ v: [CGFloat]) -> Int {
        guard let lo = v.min(), let hi = v.max(), hi - lo > 6 else { return 0 }
        let need = (hi - lo) * 0.5
        var n = 0, dir = 0, low = v[0], high = v[0]
        for x in v {
            low = min(low, x)
            high = max(high, x)
            if dir <= 0, x - low >= need { if dir < 0 { n += 1 }; dir = 1; high = x } else if dir >= 0, high - x >= need { if dir > 0 { n += 1 }; dir = -1; low = x }
        }
        return n
    }

    private static func hull(_ pts: [CGPoint]) -> [CGPoint] {
        let p = pts.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        func half(_ s: [CGPoint]) -> [CGPoint] {
            var o: [CGPoint] = []
            for q in s {
                while o.count > 1 {
                    let a = o[o.count - 2], b = o[o.count - 1]
                    if (b.x - a.x) * (q.y - a.y) - (b.y - a.y) * (q.x - a.x) > 0 { break }
                    o.removeLast()
                }
                o.append(q)
            }
            return Array(o.dropLast())
        }
        return half(p) + half(p.reversed())
    }
}

/// Taşırken öteki kutulara, sayfa ortasına ve ızgaraya yapışma
enum Guides {
    /// Eklenecek kayma ve gösterilecek çizgiler
    static func snap(_ r: CGRect, to others: [CGRect], page: CGRect, grid: CGFloat?, reach: CGFloat) -> (shift: CGPoint, lines: [(CGPoint, CGPoint)]) {
        var best: (d: CGFloat, at: CGFloat, o: CGRect)?, bestY: (d: CGFloat, at: CGFloat, o: CGRect)?
        let middle = CGRect(x: page.midX, y: page.midY, width: 0, height: 0)
        for o in others + [middle] {
            for t in o == middle ? [o.midX] : [o.minX, o.midX, o.maxX] {
                for v in o == middle ? [r.midX] : [r.minX, r.midX, r.maxX] where abs(t - v) < min(reach, abs(best?.d ?? reach)) { best = (t - v, t, o) }
            }
            for t in o == middle ? [o.midY] : [o.minY, o.midY, o.maxY] {
                for v in o == middle ? [r.midY] : [r.minY, r.midY, r.maxY] where abs(t - v) < min(reach, abs(bestY?.d ?? reach)) { bestY = (t - v, t, o) }
            }
        }
        var s = CGPoint(x: best?.d ?? 0, y: bestY?.d ?? 0), lines: [(CGPoint, CGPoint)] = []
        if let grid {
            func near(_ v: CGFloat) -> CGFloat { let d = (v / grid).rounded() * grid - v; return abs(d) < reach ? d : 0 }
            if best == nil { s.x = near(r.minX - page.minX) }
            if bestY == nil { s.y = near(r.minY - page.minY) }
        }
        let m = r.offsetBy(dx: s.x, dy: s.y)
        if let b = best { lines.append((CGPoint(x: b.at, y: min(b.o.minY, m.minY)), CGPoint(x: b.at, y: max(b.o.maxY, m.maxY)))) }
        if let b = bestY { lines.append((CGPoint(x: min(b.o.minX, m.minX), y: b.at), CGPoint(x: max(b.o.maxX, m.maxX), y: b.at))) }
        return (s, lines)
    }
}

/// Çizgi biçimleri: yumuşatma, kesikli/noktalı görünüm, renk ve kalınlık değişimi
enum InkStyle {
    /// level 1 orta, 2 yüksek. Uçlar yerinde kalır.
    static func smooth(_ s: PKStroke, level: Int) -> PKStroke {
        let pts = Array(s.path.interpolatedPoints(by: .distance(3)))
        guard level > 0, pts.count > 6 else { return s }
        var loc = pts.map(\.location)
        let k = level == 1 ? 2 : 4
        for _ in 0..<2 {
            let src = loc
            for i in src.indices {
                let r = min(k, min(i, src.count - 1 - i))
                guard r > 0 else { continue }
                let w = src[(i - r)...(i + r)]
                loc[i] = CGPoint(x: w.map(\.x).reduce(0, +) / CGFloat(w.count), y: w.map(\.y).reduce(0, +) / CGFloat(w.count))
            }
        }
        let cps = zip(pts, loc).map { p, l in
            PKStrokePoint(location: l, timeOffset: p.timeOffset, size: p.size, opacity: p.opacity, force: p.force, azimuth: p.azimuth, altitude: p.altitude)
        }
        return PKStroke(ink: s.ink, path: PKStrokePath(controlPoints: cps, creationDate: s.path.creationDate), transform: s.transform, mask: s.mask)
    }

    /// Kesikli/noktalı görünüm maskeyle verilir; çizgi tek parça kalır, silgi ve kement onu bir bütün görür
    static func dashed(_ s: PKStroke, style: Int) -> PKStroke {
        var out = s
        guard style > 0 else { out.mask = nil; return out }
        let pts = s.path.interpolatedPoints(by: .distance(1)).map { $0 }
        guard let first = pts.first else { return s }
        let w = max(1.5, pts.map { max($0.size.width, $0.size.height) }.max() ?? 2)
        let on = style == 1 ? w * 3 + 5 : max(1, w * 0.4), off = style == 1 ? w * 2 + 5 : w * 1.6 + 3
        let mask = CGMutablePath()
        var seg = [first.location], run: CGFloat = 0, drawing = true, last = first.location
        func flush() {
            guard drawing, let a = seg.first else { return }
            if style == 2 || seg.count < 2 {
                mask.addEllipse(in: CGRect(x: a.x - w * 0.6, y: a.y - w * 0.6, width: w * 1.2, height: w * 1.2))
            } else {
                let line = CGMutablePath()
                line.addLines(between: seg)
                mask.addPath(line.copy(strokingWithWidth: w * 2 + 4, lineCap: .butt, lineJoin: .round, miterLimit: 2))
            }
        }
        for p in pts.dropFirst() {
            run += Shapes.dist(p.location, last)
            last = p.location
            if drawing { seg.append(last) }
            if run >= (drawing ? on : off) {
                flush()
                drawing.toggle()
                run = 0
                seg = [last]
            }
        }
        flush()
        out.mask = UIBezierPath(cgPath: mask)
        return out
    }

    /// Aynı kalemle iki nokta arasında düz çizgi. k uç boyutunu ölçekler.
    static func line(like s: PKStroke, from a: CGPoint, to b: CGPoint, scale k: CGFloat = 1) -> PKStroke {
        let sizes = s.path.map(\.size)
        let w = (sizes.map(\.width).max() ?? 3) * k, h = (sizes.map(\.height).max() ?? 3) * k
        let last = s.path.last, n = max(2, Int(Shapes.dist(a, b) / 8))
        let cps = (0...n).map { i -> PKStrokePoint in
            let t = CGFloat(i) / CGFloat(n)
            return PKStrokePoint(location: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), timeOffset: Double(i) * 0.005,
                                 size: CGSize(width: w, height: h), opacity: last?.opacity ?? 1, force: 1,
                                 azimuth: last?.azimuth ?? 0, altitude: last?.altitude ?? 1)
        }
        return PKStroke(ink: s.ink, path: PKStrokePath(controlPoints: cps, creationDate: s.path.creationDate))
    }

    static func recolor(_ s: PKStroke, _ color: UIColor) -> PKStroke {
        var o = s
        o.ink = PKInk(s.ink.inkType, color: color.withAlphaComponent(s.ink.color.cgColor.alpha))
        return o
    }

    static func rescale(_ s: PKStroke, width k: CGFloat) -> PKStroke {
        let cps = s.path.map { p in
            PKStrokePoint(location: p.location, timeOffset: p.timeOffset, size: CGSize(width: p.size.width * k, height: p.size.height * k),
                          opacity: p.opacity, force: p.force, azimuth: p.azimuth, altitude: p.altitude)
        }
        return PKStroke(ink: s.ink, path: PKStrokePath(controlPoints: cps, creationDate: s.path.creationDate), transform: s.transform)
    }

    /// Belge koordinatlarında örnek noktalar
    static func points(_ s: PKStroke, every d: CGFloat = 6) -> [CGPoint] {
        s.path.interpolatedPoints(by: .distance(d)).map { $0.location.applying(s.transform) }
    }

    /// Başı sonuna yakın, içi doldurulabilir çizgi mi?
    static func closedPath(_ s: PKStroke) -> [CGPoint]? {
        let p = points(s)
        guard p.count > 6, let a = p.first, let b = p.last else { return nil }
        let box = s.renderBounds
        return Shapes.dist(a, b) < hypot(box.width, box.height) * 0.2 ? p : nil
    }
}

extension Array where Element == CGPoint {
    func polygonContains(_ p: CGPoint) -> Bool {
        var inside = false
        var j = count - 1
        for i in indices {
            let a = self[i], b = self[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }
    var box: CGRect {
        guard let f = first else { return .null }
        return reduce(CGRect(origin: f, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }
}

/// Fosforlu kalemi PDF'teki metin satırlarına oturtur
enum TextHighlight {
    /// İki sayfa noktası arasında kalan metnin satır kutuları (sayfa koordinatlarında)
    static func lines(_ page: Page, dir: URL, from a: CGPoint, to b: CGPoint) -> [CGRect] {
        guard let ref = page.pdf else { return [] }
        var out: [CGRect] = []
        PDFCache.withPage(dir.appendingPathComponent(ref.file), ref.index) { p in
            let box = p.bounds(for: .cropBox), k = box.width / page.pdfW
            guard p.rotation % 360 == 0, box.width > 0 else { return }
            func pdf(_ q: CGPoint) -> CGPoint { CGPoint(x: box.minX + q.x * k, y: box.maxY - q.y * k) }
            guard let sel = p.selection(from: pdf(a), to: pdf(b)), sel.string?.isEmpty == false else { return }
            out = sel.selectionsByLine().map { l in
                let r = l.bounds(for: p)
                return CGRect(x: (r.minX - box.minX) / k, y: (box.maxY - r.maxY) / k, width: r.width / k, height: r.height / k)
            }.filter { $0.width > 2 && $0.height > 2 }
        }
        // Çizgi metnin üstünden geçmediyse karışma
        guard let first = out.first, first.insetBy(dx: -30, dy: -first.height * 0.6).contains(a) else { return [] }
        return out
    }
}

/// PDF'te uzun basılan noktadaki kelimeyi ve satırı bulur (sözlük ve çeviri için)
enum PDFTextLookup {
    struct Hit: Equatable {
        var word: String
        var line: String
    }

    static func word(in note: Note, page i: Int, at p: CGPoint, dir: URL) -> Hit? {
        guard note.pages.indices.contains(i), let ref = note.pages[i].pdf else { return nil }
        let page = note.pages[i]
        guard p.x >= 0, p.x <= page.pdfW, p.y >= 0, p.y <= page.height else { return nil }
        var out: Hit?
        PDFCache.withPage(dir.appendingPathComponent(ref.file), ref.index) { pdfPage in
            let box = pdfPage.bounds(for: .cropBox), s = PaperRenderer.pdfSize(pdfPage)
            guard s.width > 0, page.pdfW > 0 else { return }
            let k = s.width / page.pdfW
            let u = p.x * k, v = p.y * k
            let rot = ((pdfPage.rotation % 360) + 360) % 360
            let q: CGPoint
            switch rot {
            case 90: q = CGPoint(x: box.minX + v, y: box.minY + u)
            case 180: q = CGPoint(x: box.maxX - u, y: box.minY + v)
            case 270: q = CGPoint(x: box.maxX - v, y: box.maxY - u)
            default: q = CGPoint(x: box.minX + u, y: box.maxY - v)
            }
            guard let sel = pdfPage.selectionForWord(at: q),
                  sel.bounds(for: pdfPage).insetBy(dx: -18, dy: -18).contains(q) else { return }
            let rawWord = sel.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !rawWord.isEmpty else { return }
            let rawLine = pdfPage.selectionForLine(at: q)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            out = Hit(word: rawWord, line: rawLine.isEmpty ? rawWord : rawLine)
        }
        return out
    }
}
