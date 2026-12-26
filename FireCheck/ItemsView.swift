import UIKit

extension String {
    var hasCheckbox: Bool { contains("☐ ") || contains("☑ ") }
}

/// Metin kutuları, resimler, şekiller, grafikler ve yorum iğnelerinin durduğu katman (belge koordinatlarında)
final class ItemsView: UIView {
    weak var model: EditorModel?
    weak var scrollPan: UIPanGestureRecognizer?
    /// Kementle sürüklenirken gizlenenler
    var veiled: Set<UUID> = [] { didSet { for (id, v) in views { v.isHidden = veiled.contains(id) } } }
    private var views: [UUID: ItemView] = [:]
    private var zoom: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "items"
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
    }
    required init?(coder: NSCoder) { fatalError() }

    func sync() {
        guard let model else { return }
        let rects = Dictionary(uniqueKeysWithValues: zip(model.note.pages.map(\.id), model.note.pageRects))
        var keep = Set<UUID>()
        for item in model.note.items where item.fold == nil {
            guard let page = rects[item.pageID] else { continue }
            keep.insert(item.id)
            let v = views[item.id] ?? {
                let v = ItemView(host: self, item: item)
                if let p = scrollPan { for g in v.pans { p.require(toFail: g) } }
                addSubview(v)
                views[item.id] = v
                v.sharpen(zoom)
                return v
            }()
            v.isHidden = veiled.contains(item.id)
            v.show(item, origin: page.origin, model: model, selected: model.selectedItem == item.id)
            if v.isText, abs(v.bounds.height - item.height) > 1 { model.fitHeight(item.id, v.bounds.height) }
        }
        for (id, v) in views where !keep.contains(id) {
            v.removeFromSuperview()
            views[id] = nil
        }
        // Geri alınan öğe eski sırasına dönsün; PDF çıktısı da bu sırayla çizer
        let order = model.note.items.compactMap { views[$0.id] }
        if !subviews.elementsEqual(order, by: { $0 === $1 }) { order.forEach(bringSubviewToFront) }
        model.controller?.folds.sync()
    }

    func edit(_ id: UUID) { views[id]?.beginEditing() }
    func toggleCheck(_ id: UUID, at p: CGPoint) { _ = views[id]?.toggleCheck(at: p) }

    func sharpen(_ z: CGFloat) {
        zoom = z
        views.values.forEach { $0.sharpen(z) }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let model else { return }
        if model.selectedItem != nil { model.selectedItem = nil; endEditing(true); return }
        let p = g.location(in: self)
        guard let i = model.note.pageRects.firstIndex(where: { $0.contains(p) }) else { return }
        model.addText(page: i, at: CGPoint(x: p.x, y: p.y - model.note.pageRects[i].minY))
    }

    /// Kutu başka sayfaya taşındıysa sahibi olan sayfayı güncelle
    func commit(_ v: ItemView, key: String? = nil) {
        guard let model, var item = model.item(v.itemID) else { return }
        let rects = model.note.pageRects
        let i = InkPages.pageIndex(y: v.center.y, rects: rects)
        item.pageID = model.note.pages[i].id
        item.width = v.bounds.width
        item.height = v.bounds.height
        item.x = v.center.x - item.width / 2
        item.y = v.center.y - item.height / 2 - rects[i].minY
        item.rotation = abs(v.angle) < 0.001 ? nil : Double(v.angle)
        if v.isText { item.text = v.text.text }
        if let p = v.linePoints { item.shape?.points = p }
        model.updateItem(item, key: key)
    }

    func select(_ id: UUID) { if model?.selectedItem != id { endEditing(true); model?.selectedItem = id } }
}

/// Şekil ve grafiği PaperRenderer ile çizer; kalın çizgi ve ok ucu kesilmesin diye kutudan taşar
final class ShapeCanvas: UIView {
    static let pad: CGFloat = 24
    var paint: ((CGRect, CGContext) -> Void)? { didSet { setNeedsDisplay() } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ rect: CGRect) {
        if let c = UIGraphicsGetCurrentContext() { paint?(bounds.insetBy(dx: Self.pad, dy: Self.pad), c) }
    }
}

final class ItemView: UIView, UITextViewDelegate {
    let isText: Bool
    let text = UITextView()
    private let picture = UIImageView()
    private let shape = ShapeCanvas()
    private let pin = UIImageView(image: UIImage(systemName: "text.bubble.fill"))
    private lazy var move = UIPanGestureRecognizer(target: self, action: #selector(moved(_:)))
    private lazy var size = UIPanGestureRecognizer(target: self, action: #selector(resized(_:)))
    private lazy var spin = UIPanGestureRecognizer(target: self, action: #selector(spun(_:)))
    var pans: [UIPanGestureRecognizer] { [move, size, spin] }
    private(set) var itemID = UUID()
    private(set) var angle: CGFloat = 0
    /// Uçlarından tutulan çizgi/ok/ölçü
    private(set) var linePoints: [Pt]?
    private var item: Item
    private var imageFile: String?
    private weak var host: ItemsView?
    private let handle = UIView(), knob = UIView()
    private var start = CGRect.zero, startAngle: CGFloat = 0, startEnds: [CGPoint] = []

    init(host: ItemsView, item: Item) {
        self.host = host
        self.item = item
        isText = item.text != nil && item.comment == nil
        super.init(frame: .zero)
        layer.borderColor = UIColor(hex: "#3D6BF2").cgColor
        if isText {
            text.backgroundColor = .clear
            text.isScrollEnabled = false
            text.textContainerInset = UIEdgeInsets(top: PaperRenderer.textInset, left: PaperRenderer.textInset,
                                                   bottom: PaperRenderer.textInset, right: PaperRenderer.textInset)
            text.textContainer.lineFragmentPadding = 0
            text.delegate = self
            text.isUserInteractionEnabled = false
            text.accessibilityIdentifier = "textItem"
            addSubview(text)
        } else if item.comment != nil {
            pin.tintColor = .systemOrange
            pin.contentMode = .scaleAspectFit
            addSubview(pin)
        } else if item.image != nil {
            picture.contentMode = .scaleToFill
            picture.isAccessibilityElement = true
            picture.accessibilityLabel = "Resim"
            addSubview(picture)
        } else { addSubview(shape) }
        for h in [handle, knob] {
            h.backgroundColor = UIColor(hex: "#3D6BF2")
            h.layer.cornerRadius = 8
            h.layer.borderWidth = 2
            h.layer.borderColor = UIColor.white.cgColor
            addSubview(h)
        }
        handle.addGestureRecognizer(size)
        knob.addGestureRecognizer(spin)
        addGestureRecognizer(move)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
    }
    required init?(coder: NSCoder) { fatalError() }

    private var isLine: Bool { item.shape?.kind.isLine == true }

    func show(_ item: Item, origin: CGPoint, model: EditorModel, selected: Bool) {
        self.item = item
        itemID = item.id
        angle = item.angle
        linePoints = isLine ? item.shape?.points : nil
        bounds = CGRect(x: 0, y: 0, width: item.width, height: item.height)
        center = CGPoint(x: item.frame.midX + origin.x, y: item.frame.midY + origin.y)
        transform = CGAffineTransform(rotationAngle: angle)
        layer.borderWidth = selected && !isLine ? 1.5 : 0
        let pinned = item.comment != nil
        handle.isHidden = !selected || pinned
        knob.isHidden = !selected || pinned
        let paper = model.note.itemPaper(on: item.pageID)
        if isText {
            if text.text != item.text { text.text = item.text }
            let a = PaperRenderer.attributes(item, paper)
            if text.text.isEmpty || !NSDictionary(dictionary: text.textStorage.attributes(at: 0, effectiveRange: nil)).isEqual(to: a) {
                text.textStorage.setAttributes(a, range: NSRange(location: 0, length: text.textStorage.length))
            }
            text.typingAttributes = a
            backgroundColor = item.backHex.map { UIColor(hex: $0) }
            layer.cornerRadius = item.backHex == nil ? 0 : 8
            if !selected { text.isUserInteractionEnabled = false }
            fit()
        } else if pinned {
            pin.tintColor = item.resolved == true ? .systemGray : .systemOrange
        } else if let f = item.image {
            if imageFile != f { imageFile = f; picture.image = model.picture(item) }
            picture.alpha = CGFloat(item.opacity ?? 1)
        } else {
            let scale = model.note.scale(on: item.pageID), dir = model.dir
            shape.paint = { r, c in PaperRenderer.drawContent(item, in: r, paper: paper, scale: scale, dir: dir, ctx: c) }
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        text.frame = bounds
        picture.frame = bounds
        pin.frame = bounds
        shape.frame = bounds.insetBy(dx: -ShapeCanvas.pad, dy: -ShapeCanvas.pad)
        func put(_ v: UIView, _ p: CGPoint) { v.frame = CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16) }
        if let e = linePoints, e.count == 2 {
            put(knob, CGPoint(x: e[0].x * bounds.width, y: e[0].y * bounds.height))
            put(handle, CGPoint(x: e[1].x * bounds.width, y: e[1].y * bounds.height))
        } else {
            put(handle, CGPoint(x: bounds.maxX, y: bounds.maxY))
            put(knob, CGPoint(x: bounds.midX, y: -26))
        }
    }

    /// Tutamaklar kutunun dışına taşar; parmakla tutulabilsin diye dokunma alanları geniş.
    /// İçi boş şekillerin ortasına yazı yazılabilsin diye yalnızca kenarları dokunulur.
    override func point(inside p: CGPoint, with event: UIEvent?) -> Bool {
        for h in [handle, knob] where !h.isHidden && h.frame.insetBy(dx: -14, dy: -14).contains(p) { return true }
        if let s = item.shape, handle.isHidden, s.fillHex == nil || s.kind.isLine {
            return PaperRenderer.shapePath(s, in: bounds).copy(strokingWithWidth: 28, lineCap: .round, lineJoin: .round, miterLimit: 2).contains(p)
        }
        return bounds.insetBy(dx: isLine ? -14 : 0, dy: isLine ? -14 : 0).contains(p)
    }
    override func hitTest(_ p: CGPoint, with event: UIEvent?) -> UIView? {
        if isUserInteractionEnabled, !isHidden {
            for h in [handle, knob] where !h.isHidden && h.frame.insetBy(dx: -14, dy: -14).contains(p) { return h }
        }
        return super.hitTest(p, with: event)
    }

    func beginEditing() {
        text.isUserInteractionEnabled = true
        text.becomeFirstResponder()
    }

    func sharpen(_ z: CGFloat) {
        let s = UIScreen.main.scale * max(1, min(z, 4))
        func apply(_ v: UIView) { v.contentScaleFactor = s; v.subviews.forEach(apply) }
        apply(text)
        apply(shape)
        shape.setNeedsDisplay()
    }

    private func fit() {
        let h = max(36, text.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height)
        guard abs(bounds.height - h) > 0.5 else { return }
        // Sol üst köşe yerinde kalsın
        let d = (h - bounds.height) / 2
        bounds.size.height = h
        center = CGPoint(x: center.x - sin(angle) * d, y: center.y + cos(angle) * d)
    }

    // MARK: Yapılacaklar

    /// Satır başındaki kutuya dokunulduysa işaretler
    func toggleCheck(at p: CGPoint) -> Bool {
        guard isText, text.text.hasCheckbox else { return false }
        let q = CGPoint(x: p.x - PaperRenderer.textInset, y: p.y - PaperRenderer.textInset)
        guard q.x < CGFloat(item.fontSize) * 1.6 else { return false }
        let n = text.text as NSString
        let i = text.layoutManager.characterIndex(for: q, in: text.textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
        guard i < n.length else { return false }
        let line = n.lineRange(for: NSRange(location: i, length: 0)), head = n.substring(with: line)
        guard head.hasPrefix("☐ ") || head.hasPrefix("☑ ") else { return false }
        text.text = n.replacingCharacters(in: NSRange(location: line.location, length: 1), with: head.hasPrefix("☐") ? "☑" : "☐")
        host?.commit(self)
        UISelectionFeedbackGenerator().selectionChanged()
        return true
    }

    // MARK: Dokunma

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let host else { return }
        if toggleCheck(at: g.location(in: self)) { return }
        let was = host.model?.selectedItem == itemID
        host.select(itemID)
        if item.comment != nil { host.model?.editingComment = itemID } else if was, isText { beginEditing() }
    }

    @objc private func moved(_ g: UIPanGestureRecognizer) {
        if g.state == .began { host?.select(itemID); start = CGRect(origin: center, size: bounds.size) }
        let t = g.translation(in: superview)
        let w = superview?.bounds.width ?? Layout.pageWidth
        center = CGPoint(x: min(max(start.minX + t.x, 30 - start.width / 2), w - 30 + start.width / 2), y: max(10, start.minY + t.y))
        if let o = host?.model?.controller?.overlay {
            if g.state == .changed || g.state == .ended, angle == 0, item.comment == nil {
                let s = o.align(CGRect(x: center.x - bounds.width / 2, y: center.y - bounds.height / 2, width: bounds.width, height: bounds.height), excluding: [itemID])
                center = CGPoint(x: center.x + s.x, y: center.y + s.y)
            }
            if g.state == .ended || g.state == .cancelled { o.showGuides([]) }
        }
        if g.state == .ended || g.state == .cancelled { host?.commit(self) }
    }

    @objc private func resized(_ g: UIPanGestureRecognizer) {
        if isLine { dragEnd(1, g); return }
        if g.state == .began { start = CGRect(origin: center, size: bounds.size) }
        var t = g.translation(in: superview)
        t = t.applying(CGAffineTransform(rotationAngle: -angle))
        let w = min(max(isText ? 60 : 16, start.width + t.x), Layout.pageWidth * (host?.model?.note.isBoard == true ? 4 : 1))
        let h = isText ? bounds.height : item.image != nil ? w * start.height / max(1, start.width) : max(16, start.height + t.y)
        bounds.size = CGSize(width: w, height: h)
        let d = CGPoint(x: (w - start.width) / 2, y: (h - start.height) / 2).applying(CGAffineTransform(rotationAngle: angle))
        center = CGPoint(x: start.minX + d.x, y: start.minY + d.y)
        if isText { fit() }
        setNeedsLayout()
        if g.state == .ended || g.state == .cancelled { host?.commit(self) }
    }

    @objc private func spun(_ g: UIPanGestureRecognizer) {
        if isLine { dragEnd(0, g); return }
        let p = g.location(in: superview)
        var a = atan2(p.y - center.y, p.x - center.x) + .pi / 2
        let step = CGFloat.pi / 12, near = (a / step).rounded() * step
        if abs(a - near) < 0.05 { a = near }
        angle = a
        transform = CGAffineTransform(rotationAngle: a)
        if g.state == .ended || g.state == .cancelled { host?.commit(self) }
    }

    /// Çizginin bir ucunu taşır; kutu iki uçtan yeniden hesaplanır
    private func dragEnd(_ i: Int, _ g: UIPanGestureRecognizer) {
        guard let pts = linePoints, pts.count == 2, let superview else { return }
        if g.state == .began { startEnds = pts.map { convert(CGPoint(x: $0.x * bounds.width, y: $0.y * bounds.height), to: superview) } }
        guard startEnds.count == 2 else { return }
        var e = startEnds
        let t = g.translation(in: superview), o = e[1 - i]
        e[i] = CGPoint(x: e[i].x + t.x, y: e[i].y + t.y)
        if abs(e[i].y - o.y) < abs(e[i].x - o.x) * 0.03 { e[i].y = o.y }
        if abs(e[i].x - o.x) < abs(e[i].y - o.y) * 0.03 { e[i].x = o.x }
        let b = CGRect(x: min(e[0].x, e[1].x), y: min(e[0].y, e[1].y), width: max(1, abs(e[0].x - e[1].x)), height: max(1, abs(e[0].y - e[1].y)))
        angle = 0
        transform = .identity
        bounds.size = b.size
        center = CGPoint(x: b.midX, y: b.midY)
        let p = e.map { Pt(($0.x - b.minX) / b.width, ($0.y - b.minY) / b.height) }
        linePoints = p
        if let m = host?.model {
            var live = item
            live.shape?.points = p
            live.width = b.width; live.height = b.height
            let paper = m.note.itemPaper(on: item.pageID), scale = m.note.scale(on: item.pageID), dir = m.dir
            shape.paint = { r, c in PaperRenderer.drawContent(live, in: r, paper: paper, scale: scale, dir: dir, ctx: c) }
        }
        setNeedsLayout()
        if g.state == .ended || g.state == .cancelled { host?.commit(self) }
    }

    // MARK: Yazma

    func textView(_ v: UITextView, shouldChangeTextIn r: NSRange, replacementText t: String) -> Bool {
        guard t == "\n" else { return true }
        // Liste satırında Enter aynı işaretle sürer; boş liste satırında liste biter
        let n = v.text as NSString, line = n.lineRange(for: NSRange(location: r.location, length: 0))
        let s = n.substring(with: line).trimmingCharacters(in: .newlines)
        guard let m = ["☐ ", "☑ ", "• "].first(where: s.hasPrefix) else { return true }
        if s.count == 2 {
            v.text = n.replacingCharacters(in: NSRange(location: line.location, length: 2), with: "")
            v.selectedRange = NSRange(location: line.location, length: 0)
        } else {
            let add = "\n" + (m == "• " ? "• " : "☐ ")
            v.text = n.replacingCharacters(in: r, with: add)
            v.selectedRange = NSRange(location: r.location + (add as NSString).length, length: 0)
        }
        textViewDidChange(v)
        return false
    }

    func textViewDidChange(_ textView: UITextView) { fit(); host?.commit(self, key: "text-\(itemID)") }
    func textViewDidEndEditing(_ textView: UITextView) { text.isUserInteractionEnabled = false; host?.commit(self, key: "text-\(itemID)") }
}
