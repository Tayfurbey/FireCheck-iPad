import PencilKit
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Tek parmak/kalemle çizer gibi sürükleme. İkinci parmak gelirse vazgeçer ki yakınlaştırma ve kaydırma çalışsın.
/// Hareketsiz dokunuş `.began` olmadan doğrudan `.ended` verir (dokunma).
final class DrawGesture: UIGestureRecognizer {
    private(set) var points: [CGPoint] = []
    private(set) var moved = false
    var canvasView: UIView?
    private var touch: UITouch?
    private var origin = CGPoint.zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for t in touches {
            if touch == nil {
                touch = t
                origin = t.location(in: view?.window)
                points = [t.location(in: canvasView)]
            } else if !moved, state == .possible { state = .failed } else { ignore(t, for: event) }
        }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = touch, touches.contains(t) else { return }
        for c in event.coalescedTouches(for: t) ?? [t] { points.append(c.location(in: canvasView)) }
        if !moved {
            guard Shapes.dist(t.location(in: view?.window), origin) > (t.type == .pencil ? 3 : 7) else { return }
            moved = true
            state = .began
        } else { state = .changed }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = touch, touches.contains(t) else { return }
        points.append(t.location(in: canvasView))
        state = .ended
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = moved ? .cancelled : .failed }
    override func reset() {
        super.reset()
        touch = nil
        moved = false
    }
}

final class TapeView: UIView {
    var tape: Tape? { didSet { if oldValue != tape { setNeedsDisplay() } } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ rect: CGRect) {
        guard let t = tape, let c = UIGraphicsGetCurrentContext() else { return }
        if t.revealed {
            c.setStrokeColor(UIColor(hex: t.colorHex).cgColor)
            c.setLineWidth(1.5)
            c.setLineDash(phase: 0, lengths: [6, 4])
            c.stroke(bounds.insetBy(dx: 1, dy: 1))
        } else { PaperRenderer.drawTapeBody(t, in: bounds, ctx: c) }
    }
}

/// Mürekkebin üstündeki katman: bantlar, kement seçimi, lazer ve çizilmekte olan şekil. Dokunuş almaz.
final class OverlayView: UIView {
    weak var model: EditorModel?
    private var tapes: [UUID: TapeView] = [:]
    private let tapeHost = UIView()
    private let path = CAShapeLayer()
    private let frameLayer = CAShapeLayer()
    private let knobs = CAShapeLayer()
    private let zoomBox = CAShapeLayer()
    private let guideLayer = CAShapeLayer()
    private let ghost = UIImageView()
    private(set) var dragging = false
    private var mode = Mode.none
    private var laser: CAShapeLayer?
    private var zoom: CGFloat = 1

    private enum Mode { case none, lasso, move, scale, rotate, tape, shape, laser, space }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        addSubview(tapeHost)
        addSubview(ghost)
        for l in [path, frameLayer, zoomBox] {
            l.fillColor = nil
            l.strokeColor = UIColor(hex: "#3D6BF2").cgColor
            layer.addSublayer(l)
        }
        guideLayer.strokeColor = UIColor(hex: "#E815B8").cgColor
        layer.addSublayer(guideLayer)
        knobs.fillColor = UIColor(hex: "#3D6BF2").cgColor
        knobs.strokeColor = UIColor.white.cgColor
        layer.addSublayer(knobs)
    }
    required init?(coder: NSCoder) { fatalError() }

    func sharpen(_ z: CGFloat) {
        zoom = max(0.05, z)
        let s = UIScreen.main.scale * max(1, min(z, 4))
        for v in tapes.values { v.contentScaleFactor = s; v.setNeedsDisplay() }
        for l in [path, frameLayer, knobs, zoomBox] { l.contentsScale = s }
        selectionChanged()
    }

    // MARK: Bantlar

    func syncTapes() {
        guard let model else { return }
        let rects = Dictionary(uniqueKeysWithValues: zip(model.note.pages.map(\.id), model.note.pageRects))
        var keep = Set<UUID>()
        for t in model.note.tapes ?? [] {
            guard let page = rects[t.pageID] else { continue }
            keep.insert(t.id)
            let v = tapes[t.id] ?? {
                let v = TapeView()
                v.contentScaleFactor = UIScreen.main.scale * max(1, min(zoom, 4))
                tapeHost.addSubview(v)
                tapes[t.id] = v
                return v
            }()
            v.transform = .identity
            v.bounds = CGRect(x: 0, y: 0, width: t.length, height: t.width)
            v.center = CGPoint(x: t.center.x + page.minX, y: t.center.y + page.minY)
            v.transform = CGAffineTransform(rotationAngle: t.angle)
            v.tape = t
            v.isHidden = dragging && model.selection?.tapes.contains(t.id) == true
        }
        for (id, v) in tapes where !keep.contains(id) { v.removeFromSuperview(); tapes[id] = nil }
        // Geri alınan bant eski sırasına dönsün
        let order = (model.note.tapes ?? []).compactMap { tapes[$0.id] }
        if !tapeHost.subviews.elementsEqual(order, by: { $0 === $1 }) { order.forEach(tapeHost.bringSubviewToFront) }
    }

    // MARK: Seçim çerçevesi

    private var knobSpots: (scale: CGPoint, rotate: CGPoint)? {
        guard let b = model?.selection?.box, !b.isNull else { return nil }
        return (CGPoint(x: b.maxX + 6 / zoom, y: b.maxY + 6 / zoom), CGPoint(x: b.midX, y: b.minY - 30 / zoom))
    }

    func selectionChanged() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        path.lineWidth = 1.5 / zoom
        path.lineDashPattern = [NSNumber(value: 6 / zoom), NSNumber(value: 4 / zoom)]
        frameLayer.lineWidth = 1.5 / zoom
        frameLayer.lineDashPattern = path.lineDashPattern
        knobs.lineWidth = 2 / zoom
        zoomBox.lineWidth = 2 / zoom
        guard let b = model?.selection?.box, let k = knobSpots else {
            frameLayer.path = nil
            knobs.path = nil
            return
        }
        frameLayer.path = CGPath(rect: b.insetBy(dx: -6 / zoom, dy: -6 / zoom), transform: nil)
        let p = CGMutablePath(), r = 8 / zoom
        for c in [k.scale, k.rotate] { p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
        knobs.path = p
    }

    func showZoomBox(_ r: CGRect?) { zoomBox.path = r.map { CGPath(rect: $0, transform: nil) } }

    // MARK: Hizalama

    func showGuides(_ lines: [(CGPoint, CGPoint)]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let p = CGMutablePath()
        for (a, b) in lines { p.move(to: a); p.addLine(to: b) }
        guideLayer.lineWidth = 1 / zoom
        guideLayer.path = lines.isEmpty ? nil : p
        CATransaction.commit()
    }

    /// Kutunun hizalanmış kayması; kılavuzları da gösterir
    func align(_ r: CGRect, excluding ids: Set<UUID>) -> CGPoint {
        guard let model, model.tools.guides else { return .zero }
        let rects = model.note.pageRects, i = InkPages.pageIndex(y: r.midY, rects: rects), page = model.note.pages[i]
        let others = model.note.items.filter { $0.pageID == page.id && !ids.contains($0.id) && $0.comment == nil }.map { $0.frame.offsetBy(dx: 0, dy: rects[i].minY) }
        let g = Guides.snap(r, to: others, page: rects[i], grid: page.pdf == nil ? page.kind.grid : nil, reach: 6 / zoom)
        showGuides(g.lines)
        return g.shift
    }

    // MARK: Sürükleme

    func handle(_ g: DrawGesture) {
        guard let start = g.points.first, let now = g.points.last else { return }
        switch g.state {
        case .began: begin(start, now, g.points)
        case .changed: update(start, now, g.points)
        case .ended:
            if mode == .none { tap(now) } else { end(start, now, g.points) }
            mode = .none
        case .cancelled, .failed:
            if dragging { stopDrag() }
            showGuides([])
            path.path = nil
            ghost.image = nil
            fadeLaser()
            mode = .none
        default: break
        }
    }

    private func begin(_ a: CGPoint, _ p: CGPoint, _ pts: [CGPoint]) {
        guard let model else { return }
        switch model.tools.kind {
        case .lasso:
            if let s = model.selection, let k = knobSpots, !model.readOnly {
                let reach = 24 / zoom
                if Shapes.dist(a, k.scale) < reach { mode = .scale } else if Shapes.dist(a, k.rotate) < reach { mode = .rotate } else if s.box.insetBy(dx: -10 / zoom, dy: -10 / zoom).contains(a) { mode = .move }
                if mode != .none { startDrag(s); return }
                model.selection = nil
            }
            mode = .lasso
        case .tape: mode = .tape
        case .shape: mode = .shape
        case .space: mode = .space
        case .laser:
            mode = .laser
            let l = CAShapeLayer()
            l.fillColor = nil
            l.strokeColor = UIColor(hex: model.tools.color).cgColor
            l.lineWidth = model.tools.width / zoom
            l.lineCap = .round
            l.lineJoin = .round
            l.shadowColor = l.strokeColor
            l.shadowOpacity = 0.9
            l.shadowRadius = 5 / zoom
            l.shadowOffset = .zero
            l.contentsScale = path.contentsScale
            layer.addSublayer(l)
            laser = l
        default: return
        }
        update(a, p, pts)
    }

    private func update(_ a: CGPoint, _ p: CGPoint, _ pts: [CGPoint]) {
        guard let model else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        path.lineWidth = 1.5 / zoom
        path.lineDashPattern = [NSNumber(value: 6 / zoom), NSNumber(value: 4 / zoom)]
        path.strokeColor = UIColor(hex: "#3D6BF2").cgColor
        path.lineCap = .butt
        path.opacity = 1
        switch mode {
        case .lasso:
            let m = CGMutablePath()
            m.addLines(between: model.tools.lassoRect || model.excerpt == .picking ? Self.corners(a, p) : pts)
            m.closeSubpath()
            path.path = m
        case .tape:
            let m = CGMutablePath()
            m.move(to: a)
            m.addLine(to: abs(p.y - a.y) < abs(p.x - a.x) * 0.12 ? CGPoint(x: p.x, y: a.y) : p)
            path.lineDashPattern = nil
            path.lineWidth = model.tools.width
            path.strokeColor = UIColor(hex: model.tools.color).cgColor
            path.opacity = 0.8
            path.path = m
        case .space:
            // Açılacak (ya da kapanacak) boşluk şerit olarak görünür
            let m = CGMutablePath(), w = bounds.width
            m.move(to: CGPoint(x: 0, y: (a.y + p.y) / 2))
            m.addLine(to: CGPoint(x: w, y: (a.y + p.y) / 2))
            path.lineDashPattern = nil
            path.lineWidth = max(2 / zoom, abs(p.y - a.y))
            path.strokeColor = UIColor(hex: p.y < a.y ? "#E5342B" : "#3D6BF2").cgColor
            path.opacity = 0.18
            path.path = m
        case .shape:
            let (box, spec) = shape(from: a, to: p)
            path.lineDashPattern = nil
            path.lineWidth = spec.strokeWidth
            path.lineCap = .round
            path.strokeColor = PaperRenderer.adapt(model.tools.color, model.note.itemPaper(for: model.note.pages[min(InkPages.pageIndex(y: p.y, rects: model.cachedRects), model.note.pages.count - 1)])).cgColor
            path.path = PaperRenderer.shapePath(spec, in: box)
        case .laser:
            let m = CGMutablePath()
            if model.tools.laserTrail { m.addLines(between: pts) } else { m.move(to: p); m.addLine(to: CGPoint(x: p.x + 0.1, y: p.y)) }
            if !model.tools.laserTrail { laser?.lineWidth = model.tools.width * 2 / zoom }
            laser?.path = m
        case .move, .scale, .rotate:
            guard let b = model.selection?.box else { return }
            let t = transform(a, p, b)
            // Hayalet görüntü ve çerçeve birlikte döner
            let c = CGAffineTransform(translationX: -ghost.center.x, y: -ghost.center.y).inverted()
            ghost.transform = c.concatenating(t).concatenating(c.inverted())
            frameLayer.setAffineTransform(t)
            knobs.setAffineTransform(t)
        case .none: break
        }
    }

    private func end(_ a: CGPoint, _ p: CGPoint, _ pts: [CGPoint]) {
        guard let model else { return }
        let m = mode
        path.path = nil
        defer { showGuides([]) }
        switch m {
        case .lasso:
            let area = model.tools.lassoRect || model.excerpt == .picking ? Self.corners(a, p) : pts
            if model.excerpt == .picking { model.takeExcerpt(area.box) } else { model.select(inside: area) }
        case .tape: model.addTape(from: a, to: p)
        case .shape:
            let (box, spec) = shape(from: a, to: p)
            guard max(box.width, box.height) > 6, !model.readOnly else { return }
            let rects = model.note.pageRects, i = InkPages.pageIndex(y: box.midY, rects: rects)
            var item = Item(pageID: model.note.pages[i].id, x: box.minX, y: box.minY - rects[i].minY, width: box.width, height: box.height)
            item.shape = spec
            model.add(item, select: false)
        case .laser: fadeLaser()
        case .space:
            let rects = model.note.pageRects, i = InkPages.pageIndex(y: a.y, rects: rects)
            model.insertSpace(page: i, at: a.y - rects[i].minY, by: p.y - a.y)
        case .move, .scale, .rotate:
            guard let b = model.selection?.box else { return }
            let t = transform(a, p, b)
            stopDrag()
            model.transformSelection(t)
        case .none: break
        }
    }

    private func tap(_ p: CGPoint) {
        guard let model else { return }
        switch model.tools.kind {
        case .tape: if let t = model.tape(at: p) { model.toggleTape(t.id) }
        case .shape:
            if let i = model.note.items.last(where: { $0.shape != nil && model.docFrame($0).insetBy(dx: -8, dy: -8).contains(p) }) {
                model.tools.kind = .text
                model.selectedItem = i.id
            }
        case .lasso:
            if model.selection != nil { model.selection = nil; return }
            // Dokunulan kutuyu ya da çizgiyi seç
            let r = 14 / zoom
            model.select(near: p, reach: r)
        default: break
        }
    }

    private static func corners(_ a: CGPoint, _ b: CGPoint) -> [CGPoint] { [a, CGPoint(x: b.x, y: a.y), b, CGPoint(x: a.x, y: b.y)] }

    private func shape(from a: CGPoint, to p: CGPoint) -> (CGRect, ShapeSpec) {
        guard let model else { return (.zero, ShapeSpec(kind: .rect)) }
        let t = model.tools
        var p = p
        if t.shapeKind.isLine {
            if abs(p.y - a.y) < abs(p.x - a.x) * 0.05 { p.y = a.y }
            if abs(p.x - a.x) < abs(p.y - a.y) * 0.05 { p.x = a.x }
        } else if abs(abs(p.x - a.x) - abs(p.y - a.y)) < max(abs(p.x - a.x), abs(p.y - a.y)) * 0.08 {
            // Neredeyse eşit kenarlar kare/daire olur
            let d = max(abs(p.x - a.x), abs(p.y - a.y))
            p = CGPoint(x: a.x + (p.x < a.x ? -d : d), y: a.y + (p.y < a.y ? -d : d))
        }
        let b = CGRect(x: min(a.x, p.x), y: min(a.y, p.y), width: max(1, abs(p.x - a.x)), height: max(1, abs(p.y - a.y)))
        var s = ShapeSpec(kind: t.shapeKind, strokeHex: t.color, strokeWidth: t.width, dash: t.dashStyle)
        if t.shapeKind.isLine { s.points = [a, p].map { Pt(($0.x - b.minX) / b.width, ($0.y - b.minY) / b.height) } }
        if t.shapeFill || t.shapeKind == .area { s.fillHex = t.color }
        return (b, s)
    }

    private func transform(_ a: CGPoint, _ p: CGPoint, _ b: CGRect) -> CGAffineTransform {
        let c = CGPoint(x: b.midX, y: b.midY)
        switch mode {
        case .scale:
            let k = max(0.1, min(12, Shapes.dist(p, b.origin) / max(1, Shapes.dist(a, b.origin))))
            return CGAffineTransform(translationX: -b.minX, y: -b.minY).concatenating(CGAffineTransform(scaleX: k, y: k))
                .concatenating(CGAffineTransform(translationX: b.minX, y: b.minY))
        case .rotate:
            var r = atan2(p.y - c.y, p.x - c.x) - atan2(a.y - c.y, a.x - c.x)
            // 15 derecenin katlarına yakınken otur
            let step = CGFloat.pi / 12, near = (r / step).rounded() * step
            if abs(r - near) < 0.045 { r = near }
            return CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(CGAffineTransform(rotationAngle: r))
                .concatenating(CGAffineTransform(translationX: c.x, y: c.y))
        default:
            let d = CGPoint(x: p.x - a.x, y: p.y - a.y)
            // Yalnızca el yazısı taşınırken serbest kalır
            guard let s = model?.selection, !s.items.isEmpty else { return CGAffineTransform(translationX: d.x, y: d.y) }
            let g = align(b.offsetBy(dx: d.x, dy: d.y), excluding: s.items)
            return CGAffineTransform(translationX: d.x + g.x, y: d.y + g.y)
        }
    }

    private func startDrag(_ s: Selection) {
        guard let model else { return }
        ghost.image = model.selectionImage()
        ghost.transform = .identity
        ghost.frame = s.box.insetBy(dx: -6, dy: -6)
        dragging = true
        model.controller?.hideSelected(s)
        syncTapes()
    }

    private func stopDrag() {
        dragging = false
        ghost.image = nil
        ghost.transform = .identity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frameLayer.setAffineTransform(.identity)
        knobs.setAffineTransform(.identity)
        CATransaction.commit()
        model?.controller?.hideSelected(nil)
        syncTapes()
    }

    private func fadeLaser() {
        guard let l = laser else { return }
        laser = nil
        CATransaction.begin()
        CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
        let f = CABasicAnimation(keyPath: "opacity")
        f.fromValue = 1
        f.toValue = 0
        f.beginTime = CACurrentMediaTime() + 0.6
        f.duration = 0.5
        f.fillMode = .both
        f.isRemovedOnCompletion = false
        l.add(f, forKey: "fade")
        CATransaction.commit()
    }
}
