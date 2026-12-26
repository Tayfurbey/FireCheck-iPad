import UIKit

/// Hep aynı diziyi üretir: karolar, küçük resim ve PDF aynı süsü çizsin
private struct Dice {
    var s: UInt64
    init(_ seed: UInt64) { s = seed }
    mutating func next() -> CGFloat {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat((s >> 33) % 100_000) / 100_000
    }
    mutating func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * next() }
    mutating func pick<T>(_ a: [T]) -> T { a[min(a.count - 1, Int(next() * CGFloat(a.count)))] }
}

/// Yeni kâğıtları çizer. Birden çok iş parçacığından çağrılır; değişen ortak durumu yoktur.
/// Ölçüler sayfa birimidir (genişlik 800), süsler kısa kenara göre küçülür.
private struct PaperPen {
    let c: CGContext
    let paper: Paper
    let r: CGRect
    /// Yazı çizgileri çizilsin mi
    let lines: Bool
    let clip: CGRect

    var w: CGFloat { r.width }
    var h: CGFloat { r.height }
    var s: CGFloat { min(w, h) / 800 }
    /// Yatay ya da kare sayfa
    var low: Bool { h < w * 1.15 }

    enum Face { case plain, serif, round }

    // MARK: Temel çizim

    func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    func stroke(_ col: UIColor, _ width: CGFloat = 1, dash: [CGFloat] = [], _ build: (CGMutablePath) -> Void) {
        let p = CGMutablePath()
        build(p)
        guard p.boundingBox.insetBy(dx: -width, dy: -width).intersects(clip) else { return }
        c.saveGState()
        c.setStrokeColor(col.cgColor)
        c.setLineWidth(width)
        c.setLineJoin(.round)
        if !dash.isEmpty { c.setLineDash(phase: 0, lengths: dash) }
        if dash.isEmpty ? width > 1.6 : dash[0] < 1 { c.setLineCap(.round) }
        c.addPath(p)
        c.strokePath()
        c.restoreGState()
    }
    func fill(_ col: UIColor, _ build: (CGMutablePath) -> Void) {
        let p = CGMutablePath()
        build(p)
        guard p.boundingBox.intersects(clip) else { return }
        c.setFillColor(col.cgColor)
        c.addPath(p)
        c.fillPath()
    }
    func box(_ b: CGRect, _ col: UIColor? = nil, _ width: CGFloat = 1, radius: CGFloat = 0) {
        stroke(col ?? paper.line, width) { $0.addPath(CGPath(roundedRect: b, cornerWidth: min(radius, b.width / 2), cornerHeight: min(radius, b.height / 2), transform: nil)) }
    }
    func block(_ b: CGRect, _ col: UIColor, radius: CGFloat = 0) {
        fill(col) { $0.addPath(CGPath(roundedRect: b, cornerWidth: min(radius, b.width / 2), cornerHeight: min(radius, b.height / 2), transform: nil)) }
    }
    func dot(_ p: CGPoint, _ rad: CGFloat, _ col: UIColor) { fill(col) { $0.addEllipse(in: CGRect(x: p.x - rad, y: p.y - rad, width: 2 * rad, height: 2 * rad)) } }
    func ring(_ p: CGPoint, _ rad: CGFloat, _ col: UIColor, _ width: CGFloat = 1) { stroke(col, width) { $0.addEllipse(in: CGRect(x: p.x - rad, y: p.y - rad, width: 2 * rad, height: 2 * rad)) } }

    /// Yatay yazı çizgileri
    func rows(_ from: CGFloat, _ to: CGFloat, _ step: CGFloat, _ x0: CGFloat, _ x1: CGFloat, dash: [CGFloat] = []) {
        guard lines, to > from else { return }
        stroke(paper.line, 1, dash: dash) { p in
            for y in stride(from: from, through: to, by: step) where y >= clip.minY - 2 && y <= clip.maxY + 2 { p.move(to: P(x0, y)); p.addLine(to: P(x1, y)) }
        }
    }
    func seg(_ a: CGPoint, _ b: CGPoint, _ col: UIColor? = nil, _ width: CGFloat = 1, dash: [CGFloat] = []) {
        stroke(col ?? paper.line, width, dash: dash) { $0.move(to: a); $0.addLine(to: b) }
    }

    func font(_ size: CGFloat, _ face: Face, bold: Bool, italic: Bool) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .medium)
        var d = base.fontDescriptor
        if face != .plain { d = d.withDesign(face == .serif ? .serif : .rounded) ?? d }
        if italic { d = d.withSymbolicTraits(d.symbolicTraits.union(.traitItalic)) ?? d }
        return UIFont(descriptor: d, size: size)
    }
    /// `x` ortalıysa metnin ortası, değilse solu; `y` üstü
    func text(_ t: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ col: UIColor? = nil, face: Face = .plain, bold: Bool = false, italic: Bool = false, center: Bool = false, fit: CGFloat? = nil) {
        var f = font(size, face, bold: bold, italic: italic)
        var z = (t as NSString).size(withAttributes: [.font: f])
        if let fit, z.width > fit {
            f = font(size * fit / z.width, face, bold: bold, italic: italic)
            z = (t as NSString).size(withAttributes: [.font: f])
        }
        let at = P(center ? x - z.width / 2 : x, y)
        guard CGRect(origin: at, size: z).insetBy(dx: -4, dy: -4).intersects(clip) else { return }
        UIGraphicsPushContext(c)
        (t as NSString).draw(at: at, withAttributes: [.font: f, .foregroundColor: col.map(paper.ink) ?? paper.label])
        UIGraphicsPopContext()
    }

    // MARK: Yerleşim

    func split(_ a: CGRect, rows k: [CGFloat], gap: CGFloat = 14) -> [CGRect] {
        let u = (a.height - gap * CGFloat(k.count - 1)) / k.reduce(0, +)
        var y = a.minY
        return k.map { v in defer { y += v * u + gap }; return CGRect(x: a.minX, y: y, width: a.width, height: v * u) }
    }
    func split(_ a: CGRect, cols k: [CGFloat], gap: CGFloat = 14) -> [CGRect] {
        let u = (a.width - gap * CGFloat(k.count - 1)) / k.reduce(0, +)
        var x = a.minX
        return k.map { v in defer { x += v * u + gap }; return CGRect(x: x, y: a.minY, width: v * u, height: a.height) }
    }

    /// Başlıklı bölüm; içi çizgili, kareli ya da boş
    enum Inside { case empty, ruled, squares, checks, numbers }
    func panel(_ b: CGRect, _ title: String, _ inside: Inside = .ruled, _ hue: String = "#5B7BD5", step: CGFloat = 32) {
        let band: CGFloat = 28
        c.saveGState()
        c.addPath(CGPath(roundedRect: b, cornerWidth: 10, cornerHeight: 10, transform: nil))
        c.clip()
        block(CGRect(x: b.minX, y: b.minY, width: b.width, height: band), paper.wash(hue, 0.18))
        let top = b.minY + band
        switch inside {
        case .empty: break
        case .ruled: rows(top + step, b.maxY - 8, step, b.minX + 12, b.maxX - 12)
        case .squares: squares(CGRect(x: b.minX, y: top, width: b.width, height: b.height - band), 20)
        case .checks, .numbers:
            var n = 1
            for y in stride(from: top + step + 2, through: b.maxY - 8, by: step + 2) {
                if inside == .checks { box(CGRect(x: b.minX + 14, y: y - 19, width: 15, height: 15), paper.tone(hue).mixed(paper.background, 0.35), 1.3, radius: 3) } else { text("\(n)", b.minX + 14, y - 21, 14, paper.tone(hue), bold: true) }
                if lines { seg(P(b.minX + 40, y), P(b.maxX - 12, y)) }
                n += 1
            }
        }
        c.restoreGState()
        box(b, nil, 1.2, radius: 10)
        text(title, b.minX + 12, b.minY + 6, 13.5, nil, bold: true, fit: b.width - 20)
    }
    func squares(_ b: CGRect, _ step: CGFloat, _ width: CGFloat = 0.7) {
        guard lines else { return }
        stroke(paper.line, width) { p in
            for y in stride(from: b.minY + step, to: b.maxY - 0.5, by: step) where y >= clip.minY - 2 && y <= clip.maxY + 2 { p.move(to: P(b.minX, y)); p.addLine(to: P(b.maxX, y)) }
            for x in stride(from: b.minX + step, to: b.maxX - 0.5, by: step) where x >= clip.minX - 2 && x <= clip.maxX + 2 { p.move(to: P(x, b.minY)); p.addLine(to: P(x, b.maxY)) }
        }
    }
    /// "Ders ______" biçiminde doldurulacak alan
    func field(_ t: String, _ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat, face: Face = .plain, _ col: UIColor? = nil) {
        let k = (t as NSString).size(withAttributes: [.font: font(14, face, bold: true, italic: false)]).width
        text(t, x0, y - 20, 14, col, face: face, bold: true)
        seg(P(x0 + k + 8, y), P(x1, y), col?.mixed(paper.background, 0.45), 1)
    }
    /// Başlık ve sağında alanlar; altındaki boş alanı döndürür
    func header(_ title: String, _ hue: String, _ fields: [String]) -> CGRect {
        text(title, 40, 32, 27, nil, bold: true)
        block(CGRect(x: 40, y: 68, width: 54, height: 4), paper.tone(hue), radius: 2)
        let f = split(CGRect(x: 40, y: 0, width: w - 80, height: 1), cols: fields.map { _ in 1 }, gap: 22)
        for (i, t) in fields.enumerated() { field(t, f[i].minX, f[i].maxX, 106) }
        let top: CGFloat = fields.isEmpty ? 90 : 124
        return CGRect(x: 40, y: top, width: w - 80, height: h - top - 36)
    }
    func table(_ b: CGRect, _ heads: [String], _ widths: [CGFloat], _ hue: String, step: CGFloat = 34) {
        let cols = split(b, cols: widths, gap: 0), n = max(1, ((b.height - 30) / step).rounded(.down)), hgt = 30 + n * step
        for k in stride(from: CGFloat(1), to: n, by: 2) { block(CGRect(x: b.minX, y: b.minY + 30 + k * step, width: b.width, height: step), paper.wash(hue, 0.05)) }
        block(CGRect(x: b.minX, y: b.minY, width: b.width, height: 30), paper.wash(hue, 0.2))
        stroke(paper.line, 1) { p in
            for k in stride(from: CGFloat(0), to: n, by: 1) { p.move(to: P(b.minX, b.minY + 30 + k * step)); p.addLine(to: P(b.maxX, b.minY + 30 + k * step)) }
            for q in cols.dropFirst() { p.move(to: P(q.minX, b.minY)); p.addLine(to: P(q.minX, b.minY + hgt)) }
        }
        box(CGRect(x: b.minX, y: b.minY, width: b.width, height: hgt), nil, 1.2, radius: 4)
        for (i, t) in heads.enumerated() { text(t, cols[i].minX + 8, b.minY + 7, 13.5, bold: true, fit: cols[i].width - 12) }
    }

    // MARK: Süs parçaları

    func heart(_ p: CGPoint, _ z: CGFloat, _ col: UIColor, tilt: CGFloat = 0, line: CGFloat? = nil) {
        let t = CGAffineTransform(translationX: p.x, y: p.y).rotated(by: tilt).scaledBy(x: z, y: z)
        let build: (CGMutablePath) -> Void = { q in
            q.move(to: P(0, 0.9), transform: t)
            q.addCurve(to: P(0, -0.42), control1: P(-1.35, 0.05), control2: P(-0.8, -1.12), transform: t)
            q.addCurve(to: P(0, 0.9), control1: P(0.8, -1.12), control2: P(1.35, 0.05), transform: t)
            q.closeSubpath()
        }
        if let line { stroke(col, line, build) } else { fill(col, build) }
    }
    func star(_ p: CGPoint, _ z: CGFloat, _ col: UIColor, n: Int = 5, inner: CGFloat = 0.45, tilt: CGFloat = 0) {
        fill(col) { q in
            for i in 0..<(2 * n) {
                let a = tilt - .pi / 2 + CGFloat(i) * .pi / CGFloat(n), k = i % 2 == 0 ? z : z * inner, v = P(p.x + cos(a) * k, p.y + sin(a) * k)
                if i == 0 { q.move(to: v) } else { q.addLine(to: v) }
            }
            q.closeSubpath()
        }
    }
    func leaf(_ a: CGPoint, _ angle: CGFloat, _ len: CGFloat, _ col: UIColor, fat: CGFloat = 0.42, vein: Bool = true) {
        let e = P(a.x + cos(angle) * len, a.y + sin(angle) * len), n = P(-sin(angle) * len * fat, cos(angle) * len * fat), m = P((a.x + e.x) / 2, (a.y + e.y) / 2)
        fill(col) { q in
            q.move(to: a)
            q.addQuadCurve(to: e, control: P(m.x + n.x, m.y + n.y))
            q.addQuadCurve(to: a, control: P(m.x - n.x, m.y - n.y))
        }
        if vein, len > 14 { seg(a, P(a.x + cos(angle) * len * 0.8, a.y + sin(angle) * len * 0.8), col.mixed(paper.background, 0.45), max(0.7, len / 40)) }
    }
    /// Eğri dal: `bend` dalın kıvrımı, yapraklar iki yanda
    func branch(_ a: CGPoint, _ angle: CGFloat, _ len: CGFloat, bend: CGFloat, leaves n: Int, _ size: CGFloat, _ cols: [UIColor], stem: UIColor, berries: UIColor? = nil) {
        var pts = [a], ang = angle
        for _ in 0..<n { ang += bend / CGFloat(n); let l = pts[pts.count - 1]; pts.append(P(l.x + cos(ang) * len / CGFloat(n), l.y + sin(ang) * len / CGFloat(n))) }
        stroke(stem, max(1.2, size / 16)) { q in q.addLines(between: pts) }
        ang = angle
        for i in 1...n {
            ang += bend / CGFloat(n)
            let k = size * (1 - 0.45 * CGFloat(i) / CGFloat(n))
            leaf(pts[i], ang - 0.85, k, cols[i % cols.count])
            leaf(pts[i], ang + 0.85, k, cols[(i + 1) % cols.count])
            if let berries, i % 2 == 0 { dot(P(pts[i].x + cos(ang - 1.6) * k * 0.7, pts[i].y + sin(ang - 1.6) * k * 0.7), size * 0.1, berries) }
        }
        leaf(pts[n], ang, size * 0.6, cols[0])
    }
    func flower(_ p: CGPoint, _ z: CGFloat, _ col: UIColor, _ heart: UIColor, petals n: Int = 6, tilt: CGFloat = 0) {
        for i in 0..<n {
            let a = tilt + CGFloat(i) * 2 * .pi / CGFloat(n), q = P(p.x + cos(a) * z * 0.55, p.y + sin(a) * z * 0.55)
            dot(q, z * 0.42, i % 2 == 0 ? col : col.mixed(paper.background, 0.16))
        }
        dot(p, z * 0.3, heart)
    }
    /// İç içe yapraklı gül
    func rose(_ p: CGPoint, _ z: CGFloat, _ col: UIColor) {
        for i in 0..<7 { let a = CGFloat(i) * 2 * .pi / 7; dot(P(p.x + cos(a) * z * 0.5, p.y + sin(a) * z * 0.5), z * 0.52, col.mixed(paper.background, i % 2 == 0 ? 0.45 : 0.3)) }
        dot(p, z * 0.62, col.mixed(paper.background, 0.15))
        stroke(col.mixed(paper.isDark ? .white : .black, 0.18), max(1, z * 0.06)) { q in
            for (k, a) in [(CGFloat(0.46), CGFloat(0.4)), (0.32, 2.4), (0.18, 4.2)] {
                q.move(to: P(p.x + cos(a) * z * k, p.y + sin(a) * z * k))
                q.addArc(center: p, radius: z * k, startAngle: a, endAngle: a + 4, clockwise: false)
            }
        }
    }
    func balloon(_ p: CGPoint, _ z: CGFloat, _ col: UIColor, to knot: CGPoint) {
        let foot = P(p.x, p.y + z * 1.28)
        stroke(paper.label.mixed(paper.background, 0.45), 1.3) { q in
            q.move(to: foot)
            q.addCurve(to: knot, control1: P(foot.x + z * 0.35, foot.y + (knot.y - foot.y) * 0.35), control2: P(knot.x - z * 0.35, foot.y + (knot.y - foot.y) * 0.7))
        }
        fill(col) { q in
            q.move(to: P(p.x, p.y + z * 1.2))
            q.addCurve(to: P(p.x, p.y - z), control1: P(p.x - z * 1.35, p.y + z * 0.45), control2: P(p.x - z * 1.05, p.y - z))
            q.addCurve(to: P(p.x, p.y + z * 1.2), control1: P(p.x + z * 1.05, p.y - z), control2: P(p.x + z * 1.35, p.y + z * 0.45))
            q.closeSubpath()
            q.move(to: P(p.x, p.y + z * 1.14)); q.addLine(to: P(p.x - z * 0.13, foot.y + 2)); q.addLine(to: P(p.x + z * 0.13, foot.y + 2)); q.closeSubpath()
        }
        stroke(col.mixed(.white, 0.55), max(1.5, z * 0.09)) { $0.addArc(center: P(p.x - z * 0.05, p.y - z * 0.12), radius: z * 0.58, startAngle: .pi * 1.05, endAngle: .pi * 1.38, clockwise: false) }
    }
    func confetti(_ b: CGRect, _ n: Int, _ cols: [UIColor], seed: UInt64, big: CGFloat = 1) {
        var d = Dice(seed)
        for _ in 0..<n {
            let p = P(d.range(b.minX, b.maxX), d.range(b.minY, b.maxY)), col = d.pick(cols), k = d.range(4, 8) * big, a = d.range(0, .pi), kind = d.next()
            if kind < 0.35 { dot(p, k * 0.6, col) } else if kind < 0.8 {
                fill(col) { q in q.addRect(CGRect(x: -k, y: -k * 0.35, width: 2 * k, height: k * 0.7), transform: CGAffineTransform(translationX: p.x, y: p.y).rotated(by: a)) }
            } else {
                stroke(col, 2 * big) { q in
                    let t = CGAffineTransform(translationX: p.x, y: p.y).rotated(by: a)
                    q.move(to: P(-k * 1.4, 0), transform: t)
                    q.addCurve(to: P(k * 1.4, 0), control1: P(-k * 0.5, -k * 1.6), control2: P(k * 0.5, k * 1.6), transform: t)
                }
            }
        }
    }
    /// İki uç arasında sarkan üçgen flamalar
    func bunting(_ a: CGPoint, _ b: CGPoint, sag: CGFloat, n: Int, _ cols: [UIColor], _ size: CGFloat) {
        func at(_ t: CGFloat) -> CGPoint { P(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t + sag * 4 * t * (1 - t)) }
        for i in 0..<n {
            let p = at((CGFloat(i) + 0.12) / CGFloat(n)), q = at((CGFloat(i) + 0.88) / CGFloat(n))
            fill(cols[i % cols.count]) { m in m.move(to: p); m.addLine(to: q); m.addLine(to: P((p.x + q.x) / 2 - (q.y - p.y) * 0.8, (p.y + q.y) / 2 + size)); m.closeSubpath() }
        }
        stroke(paper.label.mixed(paper.background, 0.35), 2) { m in m.addLines(between: (0...24).map { at(CGFloat($0) / 24) }) }
    }
    func snow(_ p: CGPoint, _ z: CGFloat, _ col: UIColor) {
        stroke(col, max(1.2, z / 12)) { q in
            for i in 0..<6 {
                let a = CGFloat(i) * .pi / 3
                q.move(to: p); q.addLine(to: P(p.x + cos(a) * z, p.y + sin(a) * z))
                for (k, l) in [(CGFloat(0.5), CGFloat(0.3)), (0.75, 0.2)] {
                    let m = P(p.x + cos(a) * z * k, p.y + sin(a) * z * k)
                    for v in [a - 0.8, a + 0.8] { q.move(to: m); q.addLine(to: P(m.x + cos(v) * z * l, m.y + sin(v) * z * l)) }
                }
            }
        }
    }
    func pine(_ x: CGFloat, _ base: CGFloat, _ z: CGFloat, _ col: UIColor) {
        block(CGRect(x: x - z * 0.06, y: base - z * 0.14, width: z * 0.12, height: z * 0.16), paper.tone("#8B6242"))
        for (k, t) in [(CGFloat(0.42), CGFloat(0.0)), (0.34, 0.27), (0.25, 0.52)] {
            fill(col.mixed(paper.background, t * 0.3)) { q in q.move(to: P(x - z * k, base - z * (0.12 + t))); q.addLine(to: P(x + z * k, base - z * (0.12 + t))); q.addLine(to: P(x, base - z * (0.55 + t))); q.closeSubpath() }
        }
    }
    func cloud(_ p: CGPoint, _ z: CGFloat, _ col: UIColor) {
        fill(col) { q in
            q.addPath(CGPath(roundedRect: CGRect(x: p.x - z, y: p.y, width: 2 * z, height: z * 0.5), cornerWidth: z * 0.25, cornerHeight: z * 0.25, transform: nil))
        }
        for (dx, dy, k) in [(CGFloat(-0.48), CGFloat(0.05), CGFloat(0.36)), (0.02, -0.12, 0.5), (0.52, 0.08, 0.32)] { dot(P(p.x + dx * z, p.y + dy * z), k * z, col) }
    }
    func paw(_ p: CGPoint, _ z: CGFloat, _ a: CGFloat, _ col: UIColor) {
        let t = CGAffineTransform(translationX: p.x, y: p.y).rotated(by: a)
        fill(col) { q in q.addEllipse(in: CGRect(x: -z * 0.5, y: -z * 0.1, width: z, height: z * 0.8), transform: t) }
        for (x, y) in [(CGFloat(-0.68), CGFloat(-0.12)), (-0.26, -0.5), (0.26, -0.5), (0.68, -0.12)] { fill(col) { q in q.addEllipse(in: CGRect(x: (x - 0.19) * z, y: (y - 0.24) * z, width: 0.38 * z, height: 0.48 * z), transform: t) } }
    }
    func stamp(_ b: CGRect, _ hue: String) {
        let col = paper.tone(hue)
        stroke(col.mixed(paper.background, 0.3), 5, dash: [0.1, 9]) { $0.addRect(b) }
        block(b.insetBy(dx: 7, dy: 7), paper.wash(hue, 0.22))
        box(b.insetBy(dx: 7, dy: 7), col, 1.4)
        heart(P(b.midX, b.midY), b.width * 0.2, col)
    }
    func postmark(_ p: CGPoint, _ z: CGFloat) {
        let col = paper.label.mixed(paper.background, 0.45)
        ring(p, z, col, 1.6); ring(p, z * 0.66, col, 1.2)
        for i in 0..<4 {
            let y = p.y - z * 0.6 + CGFloat(i) * z * 0.4
            stroke(col, 1.6) { q in
                q.move(to: P(p.x + z * 1.1, y))
                for k in 0..<4 { let x = p.x + z * (1.1 + CGFloat(k) * 0.55); q.addCurve(to: P(x + z * 0.55, y), control1: P(x + z * 0.18, y - z * 0.22), control2: P(x + z * 0.37, y + z * 0.22)) }
            }
        }
    }
    /// Ortada küçük bir süsle bölünmüş çizgi
    func divider(_ y: CGFloat, _ half: CGFloat, _ col: UIColor) {
        seg(P(w / 2 - half, y), P(w / 2 - 14, y), col, 1.3)
        seg(P(w / 2 + 14, y), P(w / 2 + half, y), col, 1.3)
        fill(col) { q in q.move(to: P(w / 2, y - 6)); q.addLine(to: P(w / 2 + 6, y)); q.addLine(to: P(w / 2, y + 6)); q.addLine(to: P(w / 2 - 6, y)); q.closeSubpath() }
    }
    /// Davet yazısı: başlık, alt satır, isim çizgisi ve tarih, saat, yer
    func invite(_ title: String, _ sub: String, top: CGFloat, bottom: CGFloat, _ col: UIColor, face: Face = .round, italic: Bool = false, inset: CGFloat = 130) {
        let z = max(26, 46 * s), room = bottom - top
        text(title, w / 2, top, z, col, face: face, bold: true, italic: italic, center: true, fit: w - 2 * inset)
        text(sub, w / 2, top + z * 1.4, max(15, 19 * s), nil, face: face, italic: italic, center: true, fit: w - 2 * inset)
        let y0 = top + z * 1.4 + 60 * max(0.7, s), foot = min(bottom, max(y0 + 130, top + room))
        if low {
            let k = split(CGRect(x: inset, y: 0, width: w - 2 * inset, height: 1), cols: [1, 1, 1], gap: 20)
            for (i, t) in ["Tarih", "Saat", "Yer"].enumerated() { field(t, k[i].minX, k[i].maxX, foot - 6, face: face, col) }
            rows(y0, foot - 50, 34, inset, w - inset)
        } else {
            for (i, t) in ["Tarih", "Saat", "Yer"].enumerated() { field(t, inset + 20, w - inset - 20, foot - 96 + CGFloat(i) * 44, face: face, col) }
            rows(y0, foot - 160, 40, inset, w - inset)
        }
    }

    // MARK: Kâğıtlar

    func draw(_ k: PaperKind) {
        switch k.category {
        case .notebook, .technical: patterns(k)
        case .study: study(k)
        case .plan: plan(k)
        case .event: event(k)
        case .letter: letter(k)
        case .fancy: fancy(k)
        }
    }

    private func patterns(_ k: PaperKind) {
        let red = paper.tone("#E08A8A")
        switch k {
        case .wide: rows(104, h - 20, 44, 0, w)
        case .margin:
            rows(96, h - 20, 32, 0, w)
            seg(P(96, 0), P(96, h), red, 1.4)
            for y in [h * 0.12, h * 0.5, h * 0.88] { dot(P(38, y), 11, paper.wash(paper.isDark ? "#000000" : "#7C8798", 0.3)) }
        case .seyes:
            // Her satırın arasında üç ince kılavuz, 8 mm'de bir dikey çizgi
            let thin = paper.line.mixed(paper.background, 0.45)
            stroke(thin, 0.8) { p in for y in stride(from: CGFloat(72), to: h - 20, by: 8) where y >= clip.minY - 2 && y <= clip.maxY + 2 { p.move(to: P(0, y)); p.addLine(to: P(w, y)) } }
            stroke(paper.line, 1.1) { p in for x in stride(from: CGFloat(160), to: w, by: 32) { p.move(to: P(x, 0)); p.addLine(to: P(x, h)) } }
            stroke(paper.tone("#9AA9DA"), 1.2) { p in for y in stride(from: CGFloat(104), to: h - 20, by: 32) { p.move(to: P(0, y)); p.addLine(to: P(w, y)) } }
            seg(P(128, 0), P(128, h), red, 1.5)
        case .handwriting:
            for y in stride(from: CGFloat(96), to: h - 60, by: 72) {
                block(CGRect(x: 40, y: y + 16, width: w - 80, height: 16), paper.wash("#7CA7E8", 0.1))
                seg(P(40, y), P(w - 40, y)); seg(P(40, y + 48), P(w - 40, y + 48))
                seg(P(40, y + 16), P(w - 40, y + 16), nil, 1, dash: [7, 6])
                seg(P(40, y + 32), P(w - 40, y + 32), paper.tone("#8FA3C8"), 1.6)
            }
        case .twoColumn:
            rows(96, h - 20, 32, 32, w / 2 - 20)
            rows(96, h - 20, 32, w / 2 + 20, w - 32)
            seg(P(w / 2, 64), P(w / 2, h - 28), paper.line.mixed(paper.label, 0.25), 1.6)
        case .half:
            let m = (h * 0.48 / 32).rounded() * 32
            box(CGRect(x: 40, y: 48, width: w - 80, height: m - 48), nil, 1.4, radius: 12)
            rows(m + 48, h - 20, 32, 40, w - 40)
        case .legal:
            block(CGRect(x: 0, y: 0, width: w, height: 58), paper.tone("#8C4A3C"))
            stroke(paper.tone("#8C4A3C").mixed(.white, 0.45), 2, dash: [10, 7]) { $0.move(to: P(0, 46)); $0.addLine(to: P(w, 46)) }
            rows(112, h - 20, 32, 0, w)
            seg(P(104, 58), P(104, h), red, 1.3); seg(P(110, 58), P(110, h), red, 1.3)
        case .smallGrid: squares(r, 16)
        case .bigGrid: squares(r, 50, 0.9)
        case .plusGrid:
            let b = clip.insetBy(dx: -6, dy: -6)
            stroke(paper.line.mixed(paper.label, 0.12), 1.1) { p in
                for y in stride(from: max(25, (b.minY / 25).rounded(.up) * 25), to: min(h, b.maxY), by: 25) {
                    for x in stride(from: max(25, (b.minX / 25).rounded(.up) * 25), to: min(w, b.maxX), by: 25) {
                        p.move(to: P(x - 3.5, y)); p.addLine(to: P(x + 3.5, y)); p.move(to: P(x, y - 3.5)); p.addLine(to: P(x, y + 3.5))
                    }
                }
            }
        case .engineering:
            let b = CGRect(x: 80, y: 80, width: w - 80, height: h - 80)
            squares(b, 20, 0.6)
            stroke(paper.line.mixed(paper.label, 0.2), 1.2) { p in
                for y in stride(from: b.minY, to: h, by: 100) { p.move(to: P(80, y)); p.addLine(to: P(w, y)) }
                for x in stride(from: b.minX, to: w, by: 100) { p.move(to: P(x, 80)); p.addLine(to: P(x, h)) }
            }
            let f = split(CGRect(x: 0, y: 0, width: w, height: 80), cols: [2, 1.6, 1, 0.7], gap: 0)
            for (i, t) in ["Konu", "Hazırlayan", "Tarih", "Sayfa"].enumerated() { box(f[i], paper.line.mixed(paper.label, 0.2), 1.2); text(t, f[i].minX + 10, 8, 12.5, bold: true) }
        case .hex:
            let a: CGFloat = 18, dx = a * CGFloat(3).squareRoot()
            let b = clip.intersection(r)
            guard !b.isNull else { return }
            let r0 = Int(max(0, (b.minY / (1.5 * a) - 1).rounded(.down))), r1 = Int(b.maxY / (1.5 * a)) + 1
            let c0 = Int(max(0, (b.minX / dx - 1).rounded(.down))), c1 = Int(b.maxX / dx) + 1
            c.saveGState(); c.clip(to: r)
            stroke(paper.line, 0.9) { p in
                for i in r0...max(r0, r1) { for j in c0...max(c0, c1) {
                    let o = P(CGFloat(j) * dx + (i % 2 == 0 ? 0 : dx / 2), CGFloat(i) * 1.5 * a)
                    // Her altıgenin üç kenarı; kalanını komşuları çizer
                    p.move(to: P(o.x - dx / 2, o.y + a / 2)); p.addLine(to: P(o.x - dx / 2, o.y - a / 2)); p.addLine(to: P(o.x, o.y - a)); p.addLine(to: P(o.x + dx / 2, o.y - a / 2))
                } }
            }
            c.restoreGState()
        case .polar:
            let m = P(w / 2, h / 2), R = min(w, h) / 2 - 46, bold = paper.line.mixed(paper.label, 0.25)
            for i in 1...20 { ring(m, R * CGFloat(i) / 20, i % 5 == 0 ? bold : paper.line, i % 5 == 0 ? 1.4 : 0.7) }
            for d in stride(from: 0, to: 360, by: 5) {
                let a = CGFloat(d) * .pi / 180, major = d % 30 == 0, from = major ? 0 : R * 0.15
                seg(P(m.x + cos(a) * from, m.y - sin(a) * from), P(m.x + cos(a) * R, m.y - sin(a) * R), major ? bold : paper.line, major ? 1.2 : 0.5)
                if major { text("\(d)°", m.x + cos(a) * (R + 22), m.y - sin(a) * (R + 18) - 9, 13, center: true) }
            }
        case .semilog:
            // Dikey eksen logaritmik (tam sayıda onluk), yatay eksen doğrusal
            let b = CGRect(x: 70, y: 50, width: w - 110, height: h - 110), n = low ? 3 : 4, u = b.height / CGFloat(n), bold = paper.line.mixed(paper.label, 0.28)
            stroke(paper.line, 0.6) { p in for i in 0...50 { let x = b.minX + b.width * CGFloat(i) / 50; p.move(to: P(x, b.minY)); p.addLine(to: P(x, b.maxY)) } }
            stroke(bold, 1.2) { p in for i in 0...10 { let x = b.minX + b.width * CGFloat(i) / 10; p.move(to: P(x, b.minY)); p.addLine(to: P(x, b.maxY)) } }
            for d in 0..<n { for m in 1...9 {
                let y = b.maxY - (CGFloat(d) + log10(CGFloat(m))) * u
                seg(P(b.minX, y), P(b.maxX, y), m == 1 ? bold : paper.line, m == 1 ? 1.4 : 0.7)
                if m < 9 { text("\(m)", b.minX - (m == 1 ? 22 : 16), y - 8, m == 1 ? 14 : 10.5, bold: m == 1) }
            } }
            seg(P(b.minX, b.minY), P(b.maxX, b.minY), bold, 1.4)
        default: break
        }
    }

    private func study(_ k: PaperKind) {
        switch k {
        case .lecture:
            let a = split(header("Ders notu", "#3D6BF2", ["Ders", "Konu", "Tarih"]), rows: [4.6, 1])
            let m = split(a[0], cols: [2.5, 1]), n = split(m[1], rows: [1.2, 1])
            panel(m[0], "Notlar")
            panel(n[0], "Anahtar kavramlar", .ruled, "#12805C"); panel(n[1], "Anlamadıklarım", .ruled, "#E5342B")
            panel(a[1], "Üç cümlede özet", .ruled, "#F59E0B")
        case .problem:
            let a = split(header("Problem çözümü", "#8B12C9", ["Ders", "Soru no", "Tarih"]), rows: low ? [1.5, 2] : [1.3, 2.6, 0.55]), t = split(a[0], cols: [1, 1])
            let g = split(t[0], rows: [1.5, 1])
            panel(g[0], "Verilenler", .ruled, "#3D6BF2"); panel(g[1], "İstenen", .ruled, "#E5342B")
            panel(t[1], "Şekil", .squares, "#12805C")
            panel(a[1], "Çözüm", .squares, "#8B12C9")
            if a.count > 2 { panel(a[2], "Sonuç ve birim kontrolü", .empty, "#F59E0B") }
        case .formula:
            let a = header("Formül kâğıdı", "#F59E0B", ["Ders", "Konu"]), n = low ? 2 : 4, hues = ["#3D6BF2", "#12805C", "#E5342B", "#8B12C9"]
            for (i, row) in split(a, rows: Array(repeating: 1, count: n)).enumerated() {
                for (j, b) in split(row, cols: [1, 1]).enumerated() {
                    panel(b, "Formül", .empty, hues[(i + j) % 4])
                    let y = b.minY + b.height * 0.55
                    seg(P(b.minX + 12, y), P(b.maxX - 12, y), nil, 1, dash: [5, 5])
                    text("Semboller ve birimler", b.minX + 12, y + 6, 11.5); text("Ne zaman kullanılır", b.minX + 12, y + (b.maxY - y) * 0.52, 11.5)
                }
            }
        case .lab:
            let a = split(header("Laboratuvar föyü", "#12805C", ["Deney", "Grup", "Tarih"]), rows: low ? [1, 1.4] : [1, 1.7, 1]), t = split(a[0], cols: [1, 1]), m = split(a[1], cols: [1, 1.15])
            panel(t[0], "Amaç", .ruled, "#3D6BF2"); panel(t[1], "Düzenek", .empty, "#8B12C9")
            table(m[0], ["No", "Ölçüm", "Sonuç"], [0.5, 1, 1], "#12805C", step: 30)
            panel(m[1], "Grafik", .squares, "#F59E0B")
            if a.count > 2 { let z = split(a[2], cols: [1, 1.4]); panel(z[0], "Hata kaynakları", .ruled, "#E5342B"); panel(z[1], "Sonuç", .ruled, "#12805C") }
        case .exam:
            let a = split(header("Sınav planı", "#E5342B", ["Ders", "Sınav tarihi", "Hedef"]), rows: [3.4, 1])
            table(a[0], ["Konu", "1. tekrar", "2. tekrar", "3. tekrar", "Güven"], [2.6, 0.8, 0.8, 0.8, 0.7], "#E5342B")
            let z = split(a[1], cols: [1, 1]); panel(z[0], "Eksiklerim", .ruled, "#F59E0B"); panel(z[1], "Sınavdan bir gün önce", .checks, "#3D6BF2")
        case .mistakes:
            let a = header("Yanlış defteri", "#E5342B", ["Ders", "Kaynak"]), n = low ? 1 : 3
            for b in split(a, rows: Array(repeating: 1, count: n)) {
                let c2 = split(b, cols: [1.1, 1]), z = split(c2[1], rows: [1.2, 1])
                panel(c2[0], "Soru", .squares, "#3D6BF2"); panel(z[0], "Doğru çözüm", .ruled, "#12805C"); panel(z[1], "Neden yanlış yaptım?   Tekrar: ___ / ___", .ruled, "#E5342B")
            }
        case .qa:
            let a = header("Soru - cevap", "#3D6BF2", ["Ders", "Konu"]), n = max(3, Int(a.height / 118)), cw = a.width * 0.4
            text("Cevabı bantla kapat, sonra kendini sına.", a.maxX - 300, 40, 13, paper.label.mixed(paper.background, 0.25))
            for (i, b) in split(a, rows: Array(repeating: 1, count: n), gap: 0).enumerated() {
                block(CGRect(x: b.minX, y: b.minY, width: cw, height: b.height), paper.wash("#3D6BF2", i % 2 == 0 ? 0.08 : 0.04))
                text("S\(i + 1)", b.minX + 10, b.minY + 8, 14, paper.tone("#3D6BF2"), bold: true); text("C", b.minX + cw + 12, b.minY + 8, 14, paper.tone("#12805C"), bold: true)
                rows(b.minY + 38, b.maxY - 10, 30, b.minX + cw + 34, b.maxX - 10)
                seg(P(b.minX, b.maxY), P(b.maxX, b.maxY), nil, 1.3)
            }
            seg(P(a.minX + cw, a.minY), P(a.minX + cw, a.maxY), nil, 1.6)
        case .reading:
            let a = split(header("Okuma özeti", "#8B12C9", ["Kaynak", "Yazar", "Sayfa"]), rows: low ? [1, 1.3] : [1, 1.5, 1.1]), m = split(a[1], cols: [1.4, 1])
            panel(a[0], "Ana fikir", .ruled, "#8B12C9")
            panel(m[0], "Kanıtlar ve örnekler", .numbers, "#3D6BF2"); panel(m[1], "Alıntılar", .ruled, "#F59E0B")
            if a.count > 2 { let z = split(a[2], cols: [1, 1]); panel(z[0], "Sorularım", .ruled, "#E5342B"); panel(z[1], "Kendi yorumum", .ruled, "#12805C") }
        case .storyboard:
            let a = header("Resimli taslak", "#F59E0B", ["Başlık", "Bölüm"]), across = low ? 3 : 2, down = low ? 1 : 3
            for (i, row) in split(a, rows: Array(repeating: 1, count: down), gap: 18).enumerated() { for (j, b) in split(row, cols: Array(repeating: 1, count: across), gap: 20).enumerated() {
                let f = CGRect(x: b.minX, y: b.minY, width: b.width, height: b.height * 0.66)
                box(f, paper.line.mixed(paper.label, 0.2), 1.6, radius: 8)
                text("\(i * across + j + 1)", f.minX + 10, f.minY + 8, 15, paper.tone("#F59E0B"), bold: true)
                rows(f.maxY + 26, b.maxY, 26, b.minX, b.maxX)
            } }
        default: break
        }
    }

    private func plan(_ k: PaperKind) {
        switch k {
        case .monthly:
            let a = split(header("Aylık plan", "#3D6BF2", ["Ay", "Öncelik"]), rows: low ? [1] : [3.6, 1]), g = a[0], cw = g.width / 7, top = g.minY + 28, ch = (g.maxY - top) / 6
            block(CGRect(x: g.minX, y: g.minY, width: g.width, height: 28), paper.wash("#3D6BF2", 0.18))
            block(CGRect(x: g.minX + 5 * cw, y: top, width: 2 * cw, height: 6 * ch), paper.wash("#F59E0B", 0.08))
            for (i, d) in ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"].enumerated() { text(d, g.minX + (CGFloat(i) + 0.5) * cw, g.minY + 6, 13.5, bold: true, center: true) }
            stroke(paper.line, 1) { p in
                for i in 0...7 { p.move(to: P(g.minX + CGFloat(i) * cw, g.minY)); p.addLine(to: P(g.minX + CGFloat(i) * cw, g.maxY)) }
                for i in 0...6 { p.move(to: P(g.minX, top + CGFloat(i) * ch)); p.addLine(to: P(g.maxX, top + CGFloat(i) * ch)) }
                p.move(to: P(g.minX, g.minY)); p.addLine(to: P(g.maxX, g.minY))
            }
            // Gün numarası için köşe
            for i in 0..<42 { let q = P(g.minX + CGFloat(i % 7) * cw, top + CGFloat(i / 7) * ch); seg(P(q.x + 24, q.y), P(q.x + 24, q.y + 22), paper.line.mixed(paper.background, 0.35)); seg(P(q.x, q.y + 22), P(q.x + 24, q.y + 22), paper.line.mixed(paper.background, 0.35)) }
            if a.count > 1 { let z = split(a[1], cols: [1, 1]); panel(z[0], "Yapılacaklar", .checks, "#12805C"); panel(z[1], "Notlar", .ruled, "#F59E0B") }
        case .habit:
            let a = header("Alışkanlık takibi", "#12805C", ["Ay", "Ödülüm"]), hues = ["#3D6BF2", "#12805C", "#F59E0B", "#E5342B", "#8B12C9"], n = low ? 9 : 20, name: CGFloat = 150, u = (a.width - name) / 31, rh = min(46, (a.height - 26) / CGFloat(n))
            for d in 1...31 { text("\(d)", a.minX + name + (CGFloat(d) - 0.5) * u, a.minY + 2, 10, bold: true, center: true) }
            for i in 0..<n {
                let y = a.minY + 26 + (CGFloat(i) + 0.5) * rh
                if i % 2 == 0 { block(CGRect(x: a.minX, y: y - rh / 2, width: a.width, height: rh), paper.wash("#7C8798", 0.06)) }
                seg(P(a.minX + 6, y + 10), P(a.minX + name - 14, y + 10))
                stroke(paper.tone(hues[i % 5]).mixed(paper.background, 0.25), 1.2) { p in for d in 0..<31 { p.addEllipse(in: CGRect(x: a.minX + name + (CGFloat(d) + 0.5) * u - 7, y: y - 7, width: 14, height: 14)) } }
            }
        case .meeting:
            let a = split(header("Toplantı notu", "#3D6BF2", ["Konu", "Tarih", "Yer"]), rows: low ? [1, 1.6] : [1, 2.2, 1.5]), t = split(a[0], cols: [1, 1])
            panel(t[0], "Katılanlar", .ruled, "#12805C"); panel(t[1], "Gündem", .numbers, "#3D6BF2")
            panel(a[1], "Konuşulanlar", .ruled, "#7C8798")
            if a.count > 2 { let z = split(a[2], cols: [1, 1.3]); panel(z[0], "Kararlar", .ruled, "#F59E0B"); panel(z[1], "Görevler (kim, ne zaman)", .checks, "#E5342B") }
        case .project:
            let a = split(header("Proje panosu", "#8B12C9", ["Proje", "Teslim"]), rows: [1, 5]), hues = ["#7C8798", "#F59E0B", "#12805C"]
            panel(a[0], "Hedef", .empty, "#8B12C9")
            for (i, b) in split(a[1], cols: [1, 1, 1]).enumerated() {
                panel(b, ["Yapılacak", "Yapılıyor", "Bitti"][i], .empty, hues[i])
                let n = max(2, Int((b.height - 40) / 130))
                for q in split(CGRect(x: b.minX + 12, y: b.minY + 42, width: b.width - 24, height: b.height - 54), rows: Array(repeating: 1, count: n), gap: 12) { block(q, paper.wash(hues[i], 0.09), radius: 8); box(q, nil, 1, radius: 8) }
            }
        case .budget:
            let a = split(header("Bütçe", "#12805C", ["Ay", "Gelir", "Hedef birikim"]), rows: [4.4, 1])
            table(a[0], ["Tarih", "Açıklama", "Tür", "Gelir", "Gider"], [0.8, 2.4, 1, 0.9, 0.9], "#12805C")
            for (i, b) in split(a[1], cols: [1, 1, 1]).enumerated() { panel(b, ["Toplam gelir", "Toplam gider", "Kalan"][i], .empty, ["#12805C", "#E5342B", "#3D6BF2"][i]) }
        case .goals:
            let a = split(header("Hedefler", "#F59E0B", ["Dönem"]), rows: low ? [1, 1] : [1.1, 1, 1, 1])
            panel(a[0], "Büyük hedefim ve nedeni", .ruled, "#F59E0B")
            for (i, b) in a.dropFirst().enumerated() { let z = split(b, cols: [1.4, 1]); panel(z[0], "\(i + 1). adım", .checks, ["#3D6BF2", "#12805C", "#8B12C9"][i]); panel(z[1], "Engel ve çözüm", .ruled, "#E5342B") }
        case .journal:
            let a = split(header("Günlük", "#E815B8", ["Tarih", "Hava"]), rows: low ? [0.5, 2.4] : [0.45, 3.4, 1.4]), m = a[0]
            text("Bugün nasılım?", m.minX, m.midY - 11, 16, bold: true)
            for i in 0..<5 {
                let p = P(m.maxX - 270 + CGFloat(i) * 62, m.midY), col = paper.tone(["#E5342B", "#F08A24", "#F2B705", "#7DB84A", "#12805C"][i]), q = CGFloat(i - 2) * 4
                ring(p, 20, col, 2.4); dot(P(p.x - 7, p.y - 5), 2.4, col); dot(P(p.x + 7, p.y - 5), 2.4, col)
                stroke(col, 2.2) { $0.move(to: P(p.x - 8, p.y + 8 - q * 0.4)); $0.addQuadCurve(to: P(p.x + 8, p.y + 8 - q * 0.4), control: P(p.x, p.y + 8 + q)) }
            }
            panel(a[1], "Bugün", .ruled, "#E815B8")
            if a.count > 2 { let z = split(a[2], cols: [1, 1]); panel(z[0], "Teşekkür ettiklerim", .numbers, "#F59E0B"); panel(z[1], "Yarın", .checks, "#3D6BF2") }
        case .recipe:
            let red = paper.tone("#D9583B")
            block(CGRect(x: 0, y: 0, width: w, height: 22), red)
            stroke(red.mixed(.white, 0.75), 11, dash: [22, 22]) { $0.move(to: P(0, 11)); $0.addLine(to: P(w, 11)) }
            let a = split(header("Tarif", "#D9583B", ["Yemek", "Kişi", "Süre"]), cols: [1, 1.9])
            panel(a[0], "Malzemeler", .checks, "#D9583B"); panel(a[1], "Yapılışı", .numbers, "#7DB84A", step: 58)
            // Çatal ve kaşık
            let x = w - 96, y: CGFloat = 38, ink = red
            stroke(ink, 4) { p in p.move(to: P(x, y + 18)); p.addLine(to: P(x, y + 48)) }
            stroke(ink, 2.4) { p in for d in [CGFloat(-7), 0, 7] { p.move(to: P(x + d, y)); p.addLine(to: P(x + d, y + 12)) }; p.move(to: P(x - 7, y + 12)); p.addQuadCurve(to: P(x + 7, y + 12), control: P(x, y + 24)) }
            stroke(ink, 4) { p in p.move(to: P(x + 32, y + 20)); p.addLine(to: P(x + 32, y + 48)) }
            fill(ink) { $0.addEllipse(in: CGRect(x: x + 23, y: y - 2, width: 18, height: 25)) }
        default: break
        }
    }

    private func event(_ k: PaperKind) {
        let bright = ["#F2545B", "#F7A928", "#2FA8A0", "#4C7DF0", "#B05CD6"].map(paper.tone)
        switch k {
        case .birthday:
            bunting(P(-10, 18), P(w / 2, 26), sag: 60 * s, n: 7, bright, 58 * s); bunting(P(w / 2, 26), P(w + 10, 18), sag: 60 * s, n: 7, bright.reversed(), 58 * s)
            confetti(CGRect(x: 30, y: 150 * s, width: w - 60, height: 90 * s), 34, bright, seed: 7, big: max(0.7, s))
            let cake: CGFloat = low ? 0 : 230
            invite("Doğum günüme davetlisin!", "Birlikte kutlayalım", top: 250 * s, bottom: h - 60 - cake, bright[0])
            if !low {
                let x = w / 2, y = h - 56
                block(CGRect(x: x - 150, y: y, width: 300, height: 10), paper.wash("#7C8798", 0.4), radius: 5)
                block(CGRect(x: x - 120, y: y - 74, width: 240, height: 74), bright[0].mixed(paper.background, 0.25), radius: 10)
                block(CGRect(x: x - 84, y: y - 134, width: 168, height: 66), bright[1].mixed(paper.background, 0.2), radius: 10)
                for (cx, n, top, half) in [(x, 8, y - 74, CGFloat(120)), (x, 6, y - 134, CGFloat(84))] {
                    // Akan krema
                    fill(paper.background.mixed(.white, 0.75)) { p in
                        p.addRect(CGRect(x: cx - half, y: top, width: 2 * half, height: 12))
                        for i in 0..<n { let u = 2 * half / CGFloat(n), d: CGFloat = i % 2 == 0 ? 26 : 16; p.addPath(CGPath(roundedRect: CGRect(x: cx - half + CGFloat(i) * u, y: top, width: u, height: d), cornerWidth: min(u / 2, 8), cornerHeight: 8, transform: nil)) }
                    }
                }
                for i in 0..<5 {
                    let cx = x - 56 + CGFloat(i) * 28
                    block(CGRect(x: cx - 4, y: y - 168, width: 8, height: 34), bright[(i + 2) % 5], radius: 3)
                    fill(paper.tone("#F7A928")) { p in p.move(to: P(cx, y - 188)); p.addQuadCurve(to: P(cx, y - 170), control: P(cx + 10, y - 174)); p.addQuadCurve(to: P(cx, y - 188), control: P(cx - 10, y - 174)) }
                }
            }
        case .balloons:
            let z = 46 * max(0.62, s)
            for (side, x) in [(CGFloat(1), 80 * max(0.7, s)), (-1, w - 80 * max(0.7, s))] {
                let knot = P(x - side * 10, h - 40), y0 = 90 * max(0.7, s)
                for (i, (dx, dy)) in [(CGFloat(-0.7), CGFloat(1.7)), (0.75, 1.45), (0, 0), (-0.15, 3.3), (0.95, 3.6)].enumerated() { balloon(P(x + side * dx * z * 0.8, y0 + dy * z), z * (i == 2 ? 1.08 : 0.94), bright[(i + (side > 0 ? 0 : 2)) % 5], to: knot) }
                fill(bright[side > 0 ? 0 : 2]) { p in for d in [CGFloat(-1), 1] { p.move(to: knot); p.addLine(to: P(knot.x + d * 18, knot.y - 10)); p.addLine(to: P(knot.x + d * 18, knot.y + 10)); p.closeSubpath() } }
            }
            invite("Kutlamaya davetlisin!", "Balonlar hazır, bir tek sen eksiksin", top: low ? 70 : h * 0.14, bottom: h - 70, bright[3], inset: 185)
        case .party:
            let d = 150 * max(0.6, s)
            confetti(CGRect(x: 10, y: 10, width: w - 20, height: d), 95, bright, seed: 21, big: 1.25 * max(0.7, s))
            confetti(CGRect(x: 10, y: h - d * 0.8, width: w - 20, height: d * 0.8 - 10), 75, bright, seed: 33, big: 1.25 * max(0.7, s))
            confetti(CGRect(x: 8, y: d, width: 60, height: h - 2 * d), 26, bright, seed: 5); confetti(CGRect(x: w - 68, y: d, width: 60, height: h - 2 * d), 26, bright, seed: 9)
            invite("Parti zamanı!", "Müzik, ikram ve bolca dans", top: d + 50 * s, bottom: h - d - 20, bright[4])
        case .elegant:
            let gold = paper.tone("#B8923F")
            box(r.insetBy(dx: 30, dy: 30), gold, 2.2); box(r.insetBy(dx: 40, dy: 40), gold, 1)
            // Art deco köşe yelpazeleri
            for (x, y, dx, dy) in [(CGFloat(40), CGFloat(40), CGFloat(1), CGFloat(1)), (w - 40, 40, -1, 1), (40, h - 40, 1, -1), (w - 40, h - 40, -1, -1)] {
                let R = 96 * max(0.65, s)
                for q in [CGFloat(0.4), 0.7, 1] { stroke(gold, q == 1 ? 2 : 1.2) { p in p.addLines(between: (0...12).map { let a = CGFloat($0) / 12 * .pi / 2; return P(x + dx * cos(a) * R * q, y + dy * sin(a) * R * q) }) } }
                for i in 1..<6 { let a = CGFloat(i) / 6 * .pi / 2; seg(P(x + dx * cos(a) * R * 0.4, y + dy * sin(a) * R * 0.4), P(x + dx * cos(a) * R, y + dy * sin(a) * R), gold, 1.1) }
            }
            let top = low ? 100 : h * 0.17
            divider(top, w * 0.2, gold)
            invite("Davetlisiniz", "Bu özel günde sizi aramızda görmekten mutluluk duyarız", top: top + 26, bottom: h - 118, gold, face: .serif, inset: 150)
            divider(h - 82, w * 0.2, gold)
        case .wedding:
            let rose1 = paper.tone("#D98C93"), rose2 = paper.tone("#E8B7A0"), greens = ["#8FAE8B", "#A9C3A0"].map(paper.tone), z = 40 * max(0.6, s)
            box(r.insetBy(dx: 36, dy: 36), paper.tone("#C9A46A"), 1.4)
            for (x, y, a, v) in [(CGFloat(62), CGFloat(62), CGFloat(0), CGFloat(1)), (w - 62, h - 62, CGFloat.pi, CGFloat(1))] {
                branch(P(x, y), a + 0.05, 230 * max(0.6, s), bend: 0.25 * v, leaves: 6, z * 0.95, greens, stem: greens[0], berries: rose1)
                branch(P(x, y), a + .pi / 2 - 0.05, 230 * max(0.6, s), bend: -0.25 * v, leaves: 6, z * 0.95, greens, stem: greens[0], berries: rose1)
                let f: CGFloat = a == 0 ? 1 : -1
                rose(P(x + f * z * 0.4, y + f * z * 0.4), z, rose1); rose(P(x + f * z * 1.9, y + f * z * 0.2), z * 0.72, rose2); rose(P(x + f * z * 0.2, y + f * z * 1.9), z * 0.72, rose2)
            }
            let top = low ? 90 : h * 0.24, gold = paper.tone("#C9A46A"), q = 24 * max(0.7, s)
            ring(P(w / 2 - q * 0.6, top), q, gold, 3.4); ring(P(w / 2 + q * 0.6, top), q, gold, 3.4)
            star(P(w / 2 + q * 0.6, top - q - 5), 8, gold, n: 4, inner: 0.35)
            invite("Evleniyoruz", "Mutluluğumuza ortak olmanızı dileriz", top: top + q + 22, bottom: h - (low ? 150 : 250), rose1, face: .serif, italic: true, inset: 170)
        case .graduation:
            let navy = paper.tone("#2C4A8A"), gold = paper.tone("#D9A62E"), z = 84 * max(0.6, s), m = P(w / 2, 150 * max(0.62, s))
            box(r.insetBy(dx: 32, dy: 32), navy, 2, radius: 14)
            fill(navy.mixed(.black, 0.15)) { p in p.move(to: P(m.x - z * 0.58, m.y)); p.addLine(to: P(m.x - z * 0.58, m.y + z * 0.5)); p.addQuadCurve(to: P(m.x + z * 0.58, m.y + z * 0.5), control: P(m.x, m.y + z * 0.86)); p.addLine(to: P(m.x + z * 0.58, m.y)); p.closeSubpath() }
            fill(navy) { p in p.move(to: P(m.x, m.y - z * 0.5)); p.addLine(to: P(m.x + z * 1.2, m.y)); p.addLine(to: P(m.x, m.y + z * 0.5)); p.addLine(to: P(m.x - z * 1.2, m.y)); p.closeSubpath() }
            stroke(gold, 3) { p in p.move(to: m); p.addQuadCurve(to: P(m.x + z * 0.92, m.y + z * 0.75), control: P(m.x + z * 0.92, m.y + z * 0.1)) }
            fill(gold) { p in p.move(to: P(m.x + z * 0.92, m.y + z * 0.68)); p.addLine(to: P(m.x + z * 1.04, m.y + z * 1.08)); p.addLine(to: P(m.x + z * 0.8, m.y + z * 1.08)); p.closeSubpath() }
            var d = Dice(12)
            for _ in 0..<18 { let x = d.range(60, w - 60), y = d.range(60, m.y + z); if abs(x - m.x) > z * 1.4 { star(P(x, y), d.range(5, 12), gold.mixed(paper.background, d.range(0, 0.4)), tilt: d.next()) } }
            invite("Mezun oluyorum!", "Bu günü seninle paylaşmak istiyorum", top: m.y + z * 1.3, bottom: h - 80, navy, face: .serif)
        case .newYear:
            let blue = paper.tone("#7FB2C9"), green = paper.tone("#3F7F5F")
            var d = Dice(4)
            for i in 0..<26 { let x = d.range(20, w - 20), y = d.range(20, h * 0.8), edge = x < 110 || x > w - 110 || y < 130 * s; let z = d.range(9, 24) * max(0.7, s); if edge { snow(P(x, y), z, blue.mixed(paper.background, d.range(0, 0.35))) } else if i % 2 == 0 { dot(P(x, y), 2.5, blue.mixed(paper.background, 0.5)) } }
            let foot = 150 * max(0.55, s)
            fill(paper.background.mixed(paper.isDark ? .black : .white, 0.8)) { p in p.move(to: P(0, h)); p.addLine(to: P(0, h - foot * 0.35)); p.addCurve(to: P(w, h - foot * 0.42), control1: P(w * 0.3, h - foot * 0.85), control2: P(w * 0.62, h)); p.addLine(to: P(w, h)); p.closeSubpath() }
            for (x, z, m) in [(CGFloat(0.07), CGFloat(1), CGFloat(0.35)), (0.17, 0.72, 0.42), (0.26, 0.5, 0.4), (0.76, 0.55, 0.12), (0.84, 0.8, 0.2), (0.94, 1.05, 0.28)] { pine(w * x, h - foot * m + 8, foot * z, green) }
            let red = paper.tone("#C8413B")
            invite("Mutlu yıllar!", "Yeni yıla birlikte girelim", top: low ? 60 : h * 0.17, bottom: h - foot - 40, red)
        case .spring:
            let greens = ["#8DB580", "#B4CF9C"].map(paper.tone), cols = ["#F29CA3", "#F6BE6A", "#B79BE0", "#86B8E8"].map(paper.tone), mid = paper.tone("#F2C230"), k = max(0.6, s)
            for (y, f) in [(CGFloat(34), CGFloat(1)), (h - 34, -1)] {
                for i in 0...10 {
                    let x = w * CGFloat(i) / 10, dy = f * (i % 2 == 0 ? 6 : 26) * k
                    leaf(P(x, y + dy), f * 0.6, 46 * k, greens[i % 2]); leaf(P(x, y + dy), .pi - f * 0.6, 46 * k, greens[(i + 1) % 2])
                    flower(P(x, y + dy), (i % 3 == 0 ? 34 : 25) * k, cols[i % 4], mid, petals: i % 2 == 0 ? 6 : 5, tilt: CGFloat(i))
                }
            }
            invite("Baharı kutluyoruz", "Çiçekler açtı, sen de gel", top: 130 * k + (low ? 0 : 60), bottom: h - 110 * k - (low ? 0 : 50), cols[0], face: .serif, italic: true)
        case .program:
            let hues = ["#F2545B", "#F7A928", "#2FA8A0", "#4C7DF0", "#B05CD6"], a = header("Etkinlik programı", "#F2545B", ["Etkinlik", "Tarih", "Yer"]), n = max(4, Int(a.height / 96)), x = a.minX + 104, u = a.height / CGFloat(n)
            seg(P(x, a.minY + u * 0.4), P(x, a.maxY - u * 0.6), nil, 3)
            for i in 0..<n {
                let y = a.minY + (CGFloat(i) + 0.4) * u, col = paper.tone(hues[i % 5])
                dot(P(x, y), 13, paper.background); ring(P(x, y), 10, col, 3.4)
                text("__ : __", a.minX, y - 10, 17, col, bold: true)
                let b = CGRect(x: x + 28, y: y - u * 0.36, width: a.maxX - x - 28, height: u * 0.76)
                block(b, paper.wash(hues[i % 5], 0.09), radius: 10)
                rows(b.minY + b.height * 0.46, b.maxY - 8, b.height * 0.38, b.minX + 14, b.maxX - 14)
            }
        case .guests:
            let a = header("Davetli listesi", "#B05CD6", ["Etkinlik", "Tarih", "Toplam"])
            table(a, ["", "Ad soyad", "Kişi", "Geliyor", "Not"], [0.35, 2.4, 0.6, 0.8, 1.8], "#B05CD6")
            let n = Int((a.height - 30) / 34)
            for i in 0..<n { text("\(i + 1)", a.minX + 10, a.minY + 38 + CGFloat(i) * 34, 13, bold: true) }
        case .ticket:
            let n = low ? 2 : 4, area = r.insetBy(dx: 44, dy: 44)
            for (i, b) in split(area, rows: Array(repeating: 1, count: n), gap: 26).enumerated() {
                let col = bright[i % 5], x = b.maxX - b.width * 0.25, notch: CGFloat = 15
                block(b, col.mixed(paper.background, 0.82), radius: 16); box(b, col, 2.4, radius: 16)
                for y in [b.minY, b.maxY] { dot(P(x, y), notch, paper.background); stroke(col, 2.4) { $0.addArc(center: P(x, y), radius: notch, startAngle: y == b.minY ? 0 : .pi, endAngle: y == b.minY ? .pi : 2 * .pi, clockwise: false) }; block(CGRect(x: x - notch - 2, y: y == b.minY ? y - notch - 2 : y + 1.5, width: 2 * notch + 4, height: notch + 0.5), paper.background) }
                seg(P(x, b.minY + notch + 8), P(x, b.maxY - notch - 6), col, 2, dash: [7, 7])
                text("GİRİŞ BİLETİ", b.minX + 28, b.minY + 24, 26 * max(0.8, s), col, face: .round, bold: true)
                star(P(x - 34, b.minY + 40), 13, col)
                for (j, t) in ["Etkinlik", "Tarih", "Yer"].enumerated() { let y = b.minY + b.height * (0.5 + 0.2 * CGFloat(j)); field(t, b.minX + 28, x - 28, y) }
                text("No", x + 22, b.minY + 26, 14, bold: true); box(CGRect(x: x + 22, y: b.minY + 48, width: b.maxX - x - 44, height: b.height * 0.24), col, 1.4, radius: 6)
                text("Koltuk", x + 22, b.midY + 12, 14, bold: true); box(CGRect(x: x + 22, y: b.midY + 34, width: b.maxX - x - 44, height: b.height * 0.24), col, 1.4, radius: 6)
            }
        case .thanks:
            let green = ["#8FAE8B", "#6F9A78"].map(paper.tone), coral = paper.tone("#E57F70"), R = 150 * max(0.62, s), m = P(w / 2, low ? h * 0.36 : h * 0.27)
            box(r.insetBy(dx: 34, dy: 34), green[0], 1.6, radius: 18)
            // Defne çelengi
            for f in [CGFloat(1), -1] {
                for i in 0...13 {
                    let a = .pi / 2 + f * (0.25 + CGFloat(i) * 0.185), p = P(m.x + cos(a) * R * 1.25, m.y + sin(a) * R)
                    let t = atan2(cos(a) * R * f, -sin(a) * R * 1.25 * f)
                    leaf(p, t - 0.55, 36 * max(0.62, s), green[i % 2]); leaf(p, t + 0.55, 36 * max(0.62, s), green[(i + 1) % 2])
                }
            }
            heart(P(m.x, m.y + R * 1.02), 17 * max(0.7, s), coral)
            text("Teşekkürler", m.x, m.y - 32 * s, max(28, 48 * s), coral, face: .serif, bold: true, italic: true, center: true, fit: R * 1.95)
            rows(m.y + R * 1.02 + 80 * s, h - 110, 40, 130, w - 130)
            text("Sevgiyle,", w - 250, h - 92, 18, face: .serif, italic: true)
        default: break
        }
    }

    private func letter(_ k: PaperKind) {
        /// Hitap, satırlar ve imza
        func body(_ top: CGFloat, _ bottom: CGFloat, _ inset: CGFloat, _ hue: UIColor, step: CGFloat = 38) {
            text("Sevgili", inset, top, 21, hue, face: .serif, italic: true)
            seg(P(inset + 76, top + 25), P(inset + 300, top + 25), hue.mixed(paper.background, 0.5))
            rows(top + 25 + step, bottom, step, inset, w - inset)
        }
        switch k {
        case .letter:
            let col = paper.tone("#6B7FA8")
            box(r.insetBy(dx: 34, dy: 34), col, 1.6); box(r.insetBy(dx: 41, dy: 41), col.mixed(paper.background, 0.4), 1)
            for (x, y, dx, dy) in [(CGFloat(34), CGFloat(34), CGFloat(1), CGFloat(1)), (w - 34, 34, -1, 1), (34, h - 34, 1, -1), (w - 34, h - 34, -1, -1)] {
                block(CGRect(x: x - 14, y: y - 14, width: 28, height: 28), paper.background)
                stroke(col, 2) { p in
                    for (a, b) in [(CGFloat(1), CGFloat(0)), (0, 1)] {
                        // İki kıvrım, köşegene göre bakışımlı
                        func q(_ u: CGFloat, _ v: CGFloat) -> CGPoint { P(x + dx * (a * u + b * v), y + dy * (a * v + b * u)) }
                        p.move(to: q(66, 0)); p.addCurve(to: q(14, 14), control1: q(44, 0), control2: q(26, 2)); p.addCurve(to: q(34, 22), control1: q(4, 28), control2: q(28, 38)); p.addCurve(to: q(22, 18), control1: q(38, 12), control2: q(24, 8))
                    }
                }
                dot(P(x + dx * 5, y + dy * 5), 4, col)
            }
            field("Tarih", w - 270, w - 90, 104, face: .serif, col)
            body(136, h - 130, 90, col)
            text("Sevgilerimle,", w - 290, h - 104, 19, col, face: .serif, italic: true)
        case .airmail:
            let red = paper.tone("#D9484C"), blue = paper.tone("#3E67B1"), b: CGFloat = 24, u: CGFloat = 30
            c.saveGState()
            let frame = CGMutablePath(); frame.addRect(r); frame.addRect(r.insetBy(dx: b, dy: b)); c.addPath(frame); c.clip(using: .evenOdd)
            for i in 0..<Int((w + h) / u) + 2 where i % 2 == 0 {
                let x = CGFloat(i) * u
                fill(i % 4 == 0 ? red : blue) { p in p.move(to: P(x, 0)); p.addLine(to: P(x + u * 0.95, 0)); p.addLine(to: P(x + u * 0.95 - h, h)); p.addLine(to: P(x - h, h)); p.closeSubpath() }
            }
            c.restoreGState()
            text("UÇAK İLE", 62, 58, 24, blue, bold: true, italic: true); text("PAR AVION", 62, 88, 14, red, bold: true, italic: true)
            stamp(CGRect(x: w - 152, y: 52, width: 92, height: 108), "#D9484C"); postmark(P(w - 262, 104), 36)
            body(188, h - 60, 66, blue)
        case .postcard:
            let teal = paper.tone("#2FA8A0"), card = low ? r.insetBy(dx: 30, dy: 30) : CGRect(x: 30, y: h * 0.52, width: w - 60, height: h * 0.48 - 30)
            if !low {
                let p = CGRect(x: 30, y: 30, width: w - 60, height: h * 0.52 - 52)
                box(p, teal, 2.2, radius: 12); box(p.insetBy(dx: 10, dy: 10), teal.mixed(paper.background, 0.55), 1, radius: 8)
                text("Resim ya da fotoğraf", p.midX, p.midY - 10, 15, paper.label.mixed(paper.background, 0.4), center: true)
            }
            box(card, teal, 2.2, radius: 12)
            text("KARTPOSTAL", card.midX, card.minY + 18, 19, teal, bold: true, center: true)
            let m = card.midX + 10
            seg(P(m, card.minY + 56), P(m, card.maxY - 26), teal, 1.6)
            rows(card.minY + 92, card.maxY - 30, 34, card.minX + 26, m - 22)
            let z = min(100, card.height * 0.24)
            stamp(CGRect(x: card.maxX - z - 18, y: card.minY + 22, width: z * 0.86, height: z), "#F08A24")
            postmark(P(card.maxX - z - 126, card.minY + 26 + z * 0.62), 27)
            for i in 0..<4 { seg(P(m + 26, card.maxY - 40 - CGFloat(3 - i) * 42), P(card.maxX - 26, card.maxY - 40 - CGFloat(3 - i) * 42), nil, 1.4) }
            text("Kime:", m + 26, card.maxY - 40 - 3 * 42 - 24, 14, bold: true)
        case .botanical:
            let g = ["#7FA37A", "#A8C29A", "#5E8A6B"].map(paper.tone), berry = paper.tone("#D98C6A"), k2 = max(0.62, s)
            for (x, y, a) in [(w + 6, CGFloat(-6), CGFloat.pi), (CGFloat(-6), h + 6, CGFloat(0))] {
                branch(P(x, y), a - 0.22, 330 * k2, bend: -0.35, leaves: 8, 58 * k2, g, stem: g[2], berries: berry)
                branch(P(x, y), a - 0.75, 270 * k2, bend: -0.3, leaves: 6, 52 * k2, [g[1], g[0]], stem: g[2])
                branch(P(x, y), a - 1.3, 330 * k2, bend: 0.3, leaves: 8, 58 * k2, [g[2], g[1]], stem: g[2], berries: berry)
            }
            body(low ? 80 : 150, h - (low ? 60 : 130), 92, g[2])
        case .sealed:
            let red = paper.tone("#B4372F"), fold = 190 * max(0.6, s), edge = paper.line.mixed(paper.label, 0.15)
            fill(paper.wash("#8A7A5C", 0.1)) { p in p.move(to: P(0, 0)); p.addLine(to: P(w, 0)); p.addLine(to: P(w / 2, fold)); p.closeSubpath() }
            stroke(edge, 1.8) { p in p.move(to: P(0, 0)); p.addLine(to: P(w / 2, fold)); p.addLine(to: P(w, 0)) }
            let m = P(w / 2, fold - 4), R = 46 * max(0.7, s)
            // Mumun düzensiz kenarı
            fill(red) { p in
                for i in 0...40 { let a = CGFloat(i) / 40 * 2 * .pi, q = R * (1 + 0.06 * sin(a * 5) + 0.045 * sin(a * 8 + 1)), v = P(m.x + cos(a) * q, m.y + sin(a) * q); if i == 0 { p.move(to: v) } else { p.addLine(to: v) } }
                p.closeSubpath()
            }
            ring(m, R * 0.74, red.mixed(.black, 0.25), 2.6); ring(P(m.x - 1, m.y - 1), R * 0.74, red.mixed(.white, 0.25), 1.1)
            heart(P(m.x, m.y - 1), R * 0.36, red.mixed(.white, 0.32))
            body(fold + R + 26, h - 60, 80, red)
        case .love:
            let cols = ["#EE8A98", "#F4B3BC", "#D9596C"].map(paper.tone)
            var d = Dice(18)
            for i in 0..<46 {
                // Kenar şeridinde dolaşır
                let t = (CGFloat(i) + d.range(0.1, 0.9)) / 46, len = 2 * (w + h) * t, o = d.range(18, 50), p: CGPoint
                if len < w { p = P(len, o) } else if len < w + h { p = P(w - o, len - w) } else if len < 2 * w + h { p = P(2 * w + h - len, h - o) } else { p = P(o, 2 * (w + h) - len) }
                if i % 4 == 3 { heart(p, d.range(9, 14), cols[2], tilt: d.range(-0.5, 0.5), line: 1.8) } else { heart(p, d.range(7, 16), cols[i % 2], tilt: d.range(-0.5, 0.5)) }
            }
            box(r.insetBy(dx: 72, dy: 72), cols[0], 1.6, radius: 20)
            body(102, h - 140, 104, cols[2])
            text("Seni seven,", w - 290, h - 128, 20, cols[2], face: .serif, italic: true)
        case .parchment:
            let brown = paper.tone("#A67C45"), shade = paper.wash("#A67C45", 0.18), mid = paper.wash("#A67C45", 0.09)
            /// Kenarları yıpranmış çerçeve
            func worn(_ o: CGFloat, _ amp: CGFloat, _ seed: UInt64, _ p: CGMutablePath) {
                var d = Dice(seed), pts: [CGPoint] = []
                for x in stride(from: o, to: w - o, by: 22) { pts.append(P(x, o + d.range(-amp, amp))) }
                for y in stride(from: o, to: h - o, by: 22) { pts.append(P(w - o + d.range(-amp, amp), y)) }
                for x in stride(from: w - o, to: o, by: -22) { pts.append(P(x, h - o + d.range(-amp, amp))) }
                for y in stride(from: h - o, to: o, by: -22) { pts.append(P(o + d.range(-amp, amp), y)) }
                p.addLines(between: pts); p.closeSubpath()
            }
            block(r, shade); fill(mid) { worn(20, 7, 3, $0) }; fill(paper.background) { worn(38, 9, 8, $0) }
            stroke(brown.mixed(paper.background, 0.45), 1.6) { worn(20, 7, 3, $0) }
            var d = Dice(40)
            for _ in 0..<26 { dot(P(d.range(50, w - 50), d.range(50, h - 50)), d.range(1, 3), mid) }
            divider(92, w * 0.24, brown)
            body(116, h - 116, 88, brown)
            divider(h - 84, w * 0.24, brown)
        case .sea:
            let foot = h - 170 * max(0.55, s), k2 = max(0.6, s), sun = paper.tone("#F6BE6A")
            dot(P(w - 110 * k2, 100 * k2), 40 * k2, sun)
            for i in 0..<12 { let a = CGFloat(i) * .pi / 6; seg(P(w - 110 * k2 + cos(a) * 52 * k2, 100 * k2 + sin(a) * 52 * k2), P(w - 110 * k2 + cos(a) * 68 * k2, 100 * k2 + sin(a) * 68 * k2), sun, 4 * k2) }
            let bx = w * 0.72, by = foot + 10 * k2, red = paper.tone("#D9583B")
            fill(red) { p in p.move(to: P(bx - 56 * k2, by - 12 * k2)); p.addLine(to: P(bx + 56 * k2, by - 12 * k2)); p.addLine(to: P(bx + 36 * k2, by + 20 * k2)); p.addLine(to: P(bx - 36 * k2, by + 20 * k2)); p.closeSubpath() }
            seg(P(bx, by - 12 * k2), P(bx, by - 116 * k2), paper.tone("#8B6242"), 4 * k2)
            fill(paper.background.mixed(paper.isDark ? .white : .black, 0.12)) { p in p.move(to: P(bx + 6, by - 112 * k2)); p.addLine(to: P(bx + 52 * k2, by - 22 * k2)); p.addLine(to: P(bx + 6, by - 22 * k2)); p.closeSubpath() }
            fill(red.mixed(paper.background, 0.45)) { p in p.move(to: P(bx - 6, by - 94 * k2)); p.addLine(to: P(bx - 40 * k2, by - 22 * k2)); p.addLine(to: P(bx - 6, by - 22 * k2)); p.closeSubpath() }
            for (i, q) in [CGFloat(0.28), 0.45, 0.65].enumerated() { wave(foot + CGFloat(i) * 46 * k2 + 14 * k2, 13 * k2, 150, CGFloat(i) * 50, paper.wash("#3E9BB3", q)) }
            body(low ? 70 : 150, foot - 130 * k2, 80, paper.tone("#2F7F96"))
        default: break
        }
    }

    /// Sayfanın altını dolduran dalgalı şerit
    func wave(_ y: CGFloat, _ amp: CGFloat, _ len: CGFloat, _ shift: CGFloat, _ col: UIColor) {
        fill(col) { p in
            p.move(to: P(0, h)); p.addLine(to: P(0, y))
            for x in stride(from: CGFloat(0), through: w, by: 8) { p.addLine(to: P(x, y + sin((x + shift) / len * 2 * .pi) * amp)) }
            p.addLine(to: P(w, y)); p.addLine(to: P(w, h)); p.closeSubpath()
        }
    }

    /// Bütün sayfaya eşit dağılmış, hafif kaydırılmış noktalar. Yalnızca çizilen karodakiler dolaşılır.
    private func scatter(_ step: CGFloat, _ seed: UInt64, _ act: (CGPoint, inout Dice) -> Void) {
        let b = clip.intersection(r).insetBy(dx: -step, dy: -step)
        guard !b.isNull else { return }
        for i in Int(max(0, b.minY / step))...Int(max(0, min(h, b.maxY) / step)) {
            for j in Int(max(0, b.minX / step))...Int(max(0, min(w, b.maxX) / step)) {
                var d = Dice(seed &+ UInt64(i) &* 7919 &+ UInt64(j) &* 104729)
                _ = d.next(); _ = d.next()
                act(P((CGFloat(j) + d.range(0.2, 0.8)) * step, (CGFloat(i) + d.range(0.2, 0.8)) * step), &d)
            }
        }
    }

    private func fancy(_ k: PaperKind) {
        switch k {
        case .night:
            let gold = paper.tone("#F4D58A"), k2 = max(0.6, s)
            scatter(62, 77) { p, d in let q = d.next(); if q < 0.12 { star(p, d.range(6, 10), gold, n: 4, inner: 0.3) } else { dot(p, d.range(0.9, 2.3), paper.background.mixed(paper.isDark ? .white : .black, d.range(0.25, 0.7))) } }
            let m = P(w - 130 * k2, 130 * k2)
            dot(m, 62 * k2, gold); dot(P(m.x + 26 * k2, m.y - 14 * k2), 52 * k2, paper.background)
            // Takımyıldız
            let q = [P(0, 0), P(70, 34), P(128, 14), P(190, 60), P(176, 124), P(108, 104), P(128, 14)].map { P(70 * k2 + $0.x * k2, 80 * k2 + $0.y * k2) }
            stroke(paper.background.mixed(paper.isDark ? .white : .black, 0.35), 1.3) { $0.addLines(between: q) }
            for v in q { star(v, 7 * k2, gold, n: 4, inner: 0.4) }
            for (i, t) in [CGFloat(0.12), 0.22].enumerated() { wave(h - (110 - CGFloat(i) * 48) * k2, 26 * k2, 620, CGFloat(i) * 210, paper.background.mixed(paper.isDark ? .black : UIColor(hex: "#3E5486"), paper.isDark ? t + 0.25 : t)) }
        case .clouds: scatter(210, 5) { p, d in cloud(p, d.range(34, 66), paper.background.mixed(paper.isDark ? .white : (paper.background.luminance > 0.93 ? UIColor(hex: "#7FB2E5") : .white), paper.isDark ? d.range(0.06, 0.13) : (paper.background.luminance > 0.93 ? d.range(0.1, 0.2) : d.range(0.5, 0.85)))) }
        case .leaves: scatter(118, 9) { p, d in let a = d.range(0, 2 * .pi); leaf(p, a, d.range(34, 60), paper.wash(d.pick(["#7FA37A", "#C9A65E", "#5E8A6B", "#D08A5C"]), d.range(0.2, 0.38))) }
        case .paws: scatter(130, 13) { p, d in paw(p, d.range(17, 25), d.range(-0.7, 0.7), paper.wash(d.pick(["#C98A62", "#8A9BB5", "#D99AA5"]), 0.32)) }
        case .stars: scatter(88, 31) { p, d in star(p, d.range(6, 15), paper.wash(d.pick(["#F2B705", "#F29C6B", "#7C9BE8"]), d.range(0.28, 0.5)), tilt: d.range(0, 1.2)) }
        case .memphis:
            scatter(112, 50) { p, d in
                let col = paper.wash(d.pick(["#F2545B", "#F7A928", "#2FA8A0", "#4C7DF0", "#B05CD6"]), 0.42), z = d.range(12, 20), a = d.range(0, 2 * .pi), t = CGAffineTransform(translationX: p.x, y: p.y).rotated(by: a)
                switch Int(d.next() * 5) {
                case 0: ring(p, z * 0.8, col, 4)
                case 1: fill(col) { q in q.move(to: P(0, -z), transform: t); q.addLine(to: P(z * 0.9, z * 0.6), transform: t); q.addLine(to: P(-z * 0.9, z * 0.6), transform: t); q.closeSubpath() }
                case 2: stroke(col, 4) { q in q.move(to: P(-z * 1.5, 0), transform: t); for i in 0..<4 { q.addLine(to: P(-z * 1.5 + CGFloat(i + 1) * z * 0.75, i % 2 == 0 ? -z * 0.6 : z * 0.3), transform: t) } }
                case 3: stroke(col, 4.5) { q in q.move(to: P(-z * 0.7, 0), transform: t); q.addLine(to: P(z * 0.7, 0), transform: t); q.move(to: P(0, -z * 0.7), transform: t); q.addLine(to: P(0, z * 0.7), transform: t) }
                default: for i in 0..<3 { for j in 0..<3 { dot(P(p.x + CGFloat(i - 1) * 10, p.y + CGFloat(j - 1) * 10), 2.4, col) } }
                }
            }
        case .hills:
            let k2 = max(0.55, s)
            dot(P(w * 0.72, h - 330 * k2), 58 * k2, paper.wash("#F29C6B", 0.5))
            for (i, (hue, q)) in [("#C58B9B", CGFloat(0.22)), ("#A98BB5", 0.32), ("#7C86B0", 0.42), ("#4F6E8E", 0.55)].enumerated() { wave(h - (250 - CGFloat(i) * 62) * k2, (44 - CGFloat(i) * 7) * k2, 700 - CGFloat(i) * 110, CGFloat(i) * 190 + 60, paper.wash(hue, q)) }
            for x in [CGFloat(0.06), 0.12, 0.86, 0.93] { pine(w * x, h - 40 * k2, (x < 0.1 || x > 0.9 ? 120 : 84) * k2, paper.wash("#2F4F63", 0.75)) }
        default: break
        }
    }
}

extension PaperRenderer {
    /// 12 eski tür dışındaki kâğıtlar. Zemin çizilmiş olmalı.
    static func drawTemplate(_ page: Page, _ color: Paper, lines: Bool, in ctx: CGContext) {
        let q = page.turn ?? 0, odd = q % 2 != 0
        // Döndürülmüş sayfada tasarım özgün boyutunda çizilip sayfayla birlikte döner
        let size = odd ? CGSize(width: page.w, height: page.w / max(0.01, page.aspect)) : CGSize(width: page.w, height: page.height)
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 0, width: page.w, height: page.height))
        if q != 0 {
            let k = odd ? page.w / size.height : 1
            ctx.translateBy(x: page.w / 2, y: page.height / 2)
            ctx.rotate(by: CGFloat(q) * .pi / 2)
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: -size.width / 2, y: -size.height / 2)
        }
        let r = CGRect(origin: .zero, size: size)
        PaperPen(c: ctx, paper: color, r: r, lines: lines, clip: ctx.boundingBoxOfClipPath.insetBy(dx: -4, dy: -4)).draw(page.kind)
        ctx.restoreGState()
    }
}
