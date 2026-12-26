import UIKit

/// f(x) ifadesini çözer: + - * / ^, parantez, örtük çarpım (2x), x, π, e ve yaygın fonksiyonlar
struct Formula {
    typealias Fn = (Double) -> Double
    let eval: Fn

    init?(_ raw: String) {
        var t = raw.lowercased().replacingOccurrences(of: " ", with: "")
        if let i = t.lastIndex(of: "=") {
            // Yalnızca y= ya da f(x)= ön ekine izin ver
            guard ["y", "f(x)", "g(x)"].contains(String(t[..<i])) else { return nil }
            t = String(t[t.index(after: i)...])
        }
        for (a, b) in [("²", "^2"), ("³", "^3"), ("×", "*"), ("·", "*"), ("÷", "/"), ("−", "-"), ("–", "-"), (",", "."), ("√", "sqrt"), ("pi", "π")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        guard !t.isEmpty else { return nil }
        var p = Parser(Array(t))
        guard let f = p.sum(), p.done else { return nil }
        eval = f
    }

    private struct Parser {
        let s: [Character]
        var i = 0
        /// Uzun adlar önce: "sinh", "sin"den önce denenmeli
        static let functions: [(String, Fn)] = {
            var t: [(String, Fn)] = []
            func add(_ n: String, _ f: @escaping Fn) { t.append((n, f)) }
            add("arcsin") { Foundation.asin($0) }
            add("arccos") { Foundation.acos($0) }
            add("arctan") { Foundation.atan($0) }
            add("asin") { Foundation.asin($0) }
            add("acos") { Foundation.acos($0) }
            add("atan") { Foundation.atan($0) }
            add("sinh") { Foundation.sinh($0) }
            add("cosh") { Foundation.cosh($0) }
            add("tanh") { Foundation.tanh($0) }
            add("sin") { Foundation.sin($0) }
            add("cos") { Foundation.cos($0) }
            add("tan") { Foundation.tan($0) }
            add("sqrt") { $0.squareRoot() }
            add("exp") { Foundation.exp($0) }
            add("abs") { $0.magnitude }
            add("ln") { Foundation.log($0) }
            add("log") { Foundation.log10($0) }
            return t
        }()
        init(_ s: [Character]) { self.s = s }
        var done: Bool { i == s.count }
        private var cur: Character? { i < s.count ? s[i] : nil }

        mutating func sum() -> Fn? {
            guard var l = product() else { return nil }
            while let c = cur, c == "+" || c == "-" {
                i += 1
                guard let r = product() else { return nil }
                let a = l
                l = c == "+" ? { a($0) + r($0) } : { a($0) - r($0) }
            }
            return l
        }
        private mutating func product() -> Fn? {
            guard var l = unary() else { return nil }
            while let c = cur, c != "+", c != "-", c != ")" {
                let a = l
                if c == "*" || c == "/" {
                    i += 1
                    guard let r = unary() else { return nil }
                    l = c == "*" ? { a($0) * r($0) } : { a($0) / r($0) }
                } else {
                    guard let r = power() else { return nil }
                    l = { a($0) * r($0) }
                }
            }
            return l
        }
        private mutating func unary() -> Fn? {
            if cur == "-" { i += 1; guard let f = unary() else { return nil }; return { -f($0) } }
            if cur == "+" { i += 1; return unary() }
            return power()
        }
        private mutating func power() -> Fn? {
            guard let b = atom() else { return nil }
            guard cur == "^" else { return b }
            i += 1
            guard let e = unary() else { return nil }
            return { pow(b($0), e($0)) }
        }
        private mutating func atom() -> Fn? {
            guard let c = cur else { return nil }
            if c == "(" {
                i += 1
                guard let f = sum(), cur == ")" else { return nil }
                i += 1
                return f
            }
            if c.isASCII, c.isNumber || c == "." {
                let a = i
                while let d = cur, d.isASCII, d.isNumber || d == "." { i += 1 }
                guard let v = Double(String(s[a..<i])) else { return nil }
                return { _ in v }
            }
            let rest = String(s[i...])
            for (n, f) in Self.functions where rest.hasPrefix(n) {
                i += n.count
                guard let a = cur == "(" ? atom() : power() else { return nil }
                return { f(a($0)) }
            }
            i += 1
            switch c {
            case "x": return { $0 }
            case "π": return { _ in Double.pi }
            case "e": return { _ in M_E }
            default: return nil
            }
        }
    }
}

struct GraphSpec: Codable, Hashable {
    var f = ["x^2"]
    var xMin = -6.0
    var xMax = 6.0
    /// Boşsa eğriye göre seçilir
    var yMin: Double?
    var yMax: Double?
    var axes = true
    var piUnits = false

    static let colors = ["#1769FF", "#E5342B"]
    var valid: Bool { xMax > xMin && f.contains { Formula($0) != nil } && (yMin == nil || yMax == nil || yMin! < yMax!) }

    func yRange() -> ClosedRange<Double> {
        let fs = f.compactMap { Formula($0)?.eval }
        var v = fs.flatMap { g in (0...200).map { g(xMin + (xMax - xMin) * Double($0) / 200) } }.filter(\.isFinite).sorted()
        // Asimptotlar ölçeği bozmasın
        if v.count > 40 { v = Array(v[(v.count / 40)..<(v.count - v.count / 40)]) }
        var lo = yMin ?? min(0, v.first ?? -5), hi = yMax ?? max(0, v.last ?? 5)
        if hi - lo < 1e-6 { lo -= 1; hi += 1 }
        let pad = (hi - lo) * 0.08
        if yMin == nil { lo -= pad }
        if yMax == nil { hi += pad }
        return lo < hi ? lo...hi : -5...5
    }

    private static func step(_ span: Double) -> Double {
        let raw = span / 6, m = pow(10, floor(log10(raw))), k = raw / m
        return (k < 1.5 ? 1 : k < 3.5 ? 2 : k < 7.5 ? 5 : 10) * m
    }

    func draw(in r: CGRect, ink: UIColor, ctx: CGContext) {
        let y = yRange()
        func px(_ v: Double) -> CGFloat { r.minX + CGFloat((v - xMin) / (xMax - xMin)) * r.width }
        func py(_ v: Double) -> CGFloat { r.maxY - CGFloat((v - y.lowerBound) / (y.upperBound - y.lowerBound)) * r.height }
        ctx.saveGState()
        ctx.clip(to: r)
        if axes {
            let sx = piUnits ? Double.pi / 2 * max(1, ((xMax - xMin) / Double.pi / 4).rounded()) : Self.step(xMax - xMin)
            let sy = Self.step(y.upperBound - y.lowerBound)
            let ax = min(max(py(0), r.minY + 1), r.maxY - 1), ay = min(max(px(0), r.minX + 1), r.maxX - 1)
            let att: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: ink.withAlphaComponent(0.7)]
            ctx.setStrokeColor(ink.withAlphaComponent(0.13).cgColor)
            ctx.setLineWidth(1)
            for k in Int((xMin / sx).rounded(.up))...max(Int((xMin / sx).rounded(.up)), Int((xMax / sx).rounded(.down))) {
                let v = Double(k) * sx
                ctx.move(to: CGPoint(x: px(v), y: r.minY)); ctx.addLine(to: CGPoint(x: px(v), y: r.maxY))
                if k != 0 { (label(v) as NSString).draw(at: CGPoint(x: px(v) + 3, y: min(ax + 2, r.maxY - 15)), withAttributes: att) }
            }
            for k in Int((y.lowerBound / sy).rounded(.up))...max(Int((y.lowerBound / sy).rounded(.up)), Int((y.upperBound / sy).rounded(.down))) {
                let v = Double(k) * sy
                ctx.move(to: CGPoint(x: r.minX, y: py(v))); ctx.addLine(to: CGPoint(x: r.maxX, y: py(v)))
                if k != 0 { (String(format: "%g", v) as NSString).draw(at: CGPoint(x: min(ay + 4, r.maxX - 30), y: py(v) - 14), withAttributes: att) }
            }
            ctx.strokePath()
            ctx.setStrokeColor(ink.cgColor)
            ctx.setLineWidth(1.6)
            ctx.move(to: CGPoint(x: r.minX, y: ax)); ctx.addLine(to: CGPoint(x: r.maxX, y: ax))
            ctx.move(to: CGPoint(x: ay, y: r.minY)); ctx.addLine(to: CGPoint(x: ay, y: r.maxY))
            ctx.strokePath()
        }
        ctx.setLineWidth(2.6)
        ctx.setLineJoin(.round)
        for (n, src) in f.enumerated() {
            guard let g = Formula(src)?.eval else { continue }
            ctx.setStrokeColor(UIColor(hex: Self.colors[n % Self.colors.count]).cgColor)
            var pen = false, prev = 0.0
            let count = max(100, Int(r.width))
            for i in 0...count {
                let v = g(xMin + (xMax - xMin) * Double(i) / Double(count))
                // Süreksizlikte (tan x gibi) dikey çizgi çekme
                let ok = v.isFinite && abs(v) < 1e7
                if ok, pen, abs(v - prev) < (y.upperBound - y.lowerBound) * 1.5 { ctx.addLine(to: CGPoint(x: px(xMin + (xMax - xMin) * Double(i) / Double(count)), y: py(v))) }
                else if ok { ctx.move(to: CGPoint(x: px(xMin + (xMax - xMin) * Double(i) / Double(count)), y: py(v))) }
                pen = ok
                prev = v
            }
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func label(_ v: Double) -> String {
        guard piUnits else { return String(format: "%g", v) }
        let k = v / .pi
        return abs(k) == 1 ? (k < 0 ? "-π" : "π") : String(format: "%gπ", k)
    }
}
