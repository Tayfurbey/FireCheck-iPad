import PencilKit
import UIKit

/// Sayfadaki küçük bir düğmeden açılıp kapanan not kâğıdı. `Item`'ın kendi kutusu düğmedir; içindeki yazı `Item.text`'tedir.
struct Fold: Codable, Hashable {
    /// Açık kâğıdın boyu (sayfa birimi)
    var width: Double = 460
    var height: Double = 300
    var open = true
    /// Kâğıda göre çizim; sol üst köşesi (0, 0)
    var ink: Data?
    var tint: Int?

    static let button = 30.0
    static let gap = 6.0
    static let tints = ["Sarı", "Beyaz", "Mavi", "Yeşil"]
    static func color(_ tint: Int?, dark: Bool) -> UIColor {
        let list = dark ? ["#3A3623", "#2A2C33", "#22304A", "#213A2A"] : ["#FFF8D6", "#FFFFFF", "#E6F0FF", "#E5F7E8"]
        let i = tint ?? 0
        return UIColor(hex: list.indices.contains(i) ? list[i] : list[0])
    }
}

extension Item {
    /// Açık kâğıdın sayfadaki yeri: düğmenin altı, sığmazsa üstü. Sayfadan taşmaz, düğmeyi örtmez.
    func foldFrame(in page: Page) -> CGRect {
        guard let f = fold else { return frame }
        let w = min(f.width, Double(page.w) - 16)
        let below = y + height + Fold.gap, above = y - Fold.gap
        let roomBelow = Double(page.height) - 8 - below, roomAbove = above - 8
        let up = f.height > roomBelow && roomAbove > roomBelow
        let h = max(60, min(f.height, up ? roomAbove : roomBelow))
        return CGRect(x: min(max(8, x), Double(page.w) - w - 8), y: up ? above - h : below, width: w, height: h)
    }
}

extension EditorModel {
    /// Basılan yerde açık bir not kâğıdı oluşturur
    @discardableResult
    func addFold(page i: Int, at p: CGPoint, size: CGSize = CGSize(width: 460, height: 300)) -> UUID? {
        guard !readOnly, note.pages.indices.contains(i) else { return nil }
        let page = note.pages[i], s = Fold.button
        var item = Item(pageID: page.id, x: min(max(4, Double(p.x) - s / 2), Double(page.w) - s - 4),
                        y: min(max(4, Double(p.y) - s / 2), Double(page.height) - s - 4), width: s, height: s)
        item.fold = Fold(width: Double(size.width), height: Double(size.height))
        add(item, select: false)
        return item.id
    }

    /// Bantlar gibi: açıp kapamak geri alma adımı sayılmaz
    func toggleFold(_ id: UUID) {
        guard let i = note.items.firstIndex(where: { $0.id == id }), note.items[i].fold != nil else { return }
        note.items[i].fold?.open.toggle()
        controller?.folds.sync()
        changed()
    }

    /// Geri alırken kâğıtlar açık ya da kapalı kalır; içeriği değişen kâğıt görülsün diye açılır
    static func keepFolds(_ new: [Item], from old: [Item]) -> [Item] {
        new.map { n in
            guard let f = n.fold, let o = old.first(where: { $0.id == n.id }), let was = o.fold else { return n }
            var n = n
            n.fold?.open = was.open || was.ink != f.ink || o.text != n.text
            return n
        }
    }
}

extension PaperRenderer {
    static let foldText: CGFloat = 20
    static func foldAttributes(dark: Bool) -> [NSAttributedString.Key: Any] {
        [.font: UIFont.systemFont(ofSize: foldText), .foregroundColor: dark ? UIColor(white: 0.93, alpha: 1) : UIColor(hex: "#1C1C1E")]
    }

    /// Dışa aktarma ve küçük resimler: kapalıysa yalnızca düğmesi, açıksa kâğıdı da çizilir
    static func drawFold(_ i: Item, page: Page, dark: Bool, inkScale: CGFloat, ctx: CGContext) {
        guard let f = i.fold else { return }
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        let edge = UIColor(hex: dark ? "#8A8F9C" : "#C9B25A")
        if f.open {
            let r = i.foldFrame(in: page)
            ctx.saveGState()
            let path = CGPath(roundedRect: r, cornerWidth: 10, cornerHeight: 10, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(Fold.color(f.tint, dark: dark).cgColor)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.clip()
            if let t = i.text {
                (t as NSString).draw(with: r.insetBy(dx: textInset, dy: textInset), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: foldAttributes(dark: dark), context: nil)
            }
            if let d = f.ink.flatMap({ try? PKDrawing(data: $0) }), !d.strokes.isEmpty {
                UITraitCollection(userInterfaceStyle: dark ? .dark : .light).performAsCurrent {
                    d.image(from: CGRect(origin: .zero, size: r.size), scale: min(inkScale, 5000 / max(r.width, r.height))).draw(in: r)
                }
            }
            ctx.restoreGState()
            ctx.addPath(path)
            ctx.setStrokeColor(edge.cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()
        }
        ctx.setFillColor(Fold.color(f.tint, dark: dark).cgColor)
        ctx.fillEllipse(in: i.frame)
        ctx.setStrokeColor(edge.cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: i.frame.insetBy(dx: 0.75, dy: 0.75))
        ctx.setLineCap(.round)
        ctx.setStrokeColor(UIColor(hex: dark ? "#E6E8EE" : "#5B4B12").cgColor)
        ctx.setLineWidth(2)
        for k in [-4.0, 1.0, 6.0] {
            ctx.move(to: CGPoint(x: i.frame.midX - 6, y: i.frame.midY + k - 1))
            ctx.addLine(to: CGPoint(x: i.frame.midX + (k > 5 ? 1 : 6), y: i.frame.midY + k - 1))
        }
        ctx.strokePath()
    }
}

/// Kalemin en son ne zaman dokunduğunu izler; yazarken dayanan avuç not kâğıdı açmasın
final class PencilWatch: UIGestureRecognizer {
    private(set) var last: TimeInterval = -100
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { last = event.timestamp }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { last = event.timestamp }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { last = event.timestamp; state = .failed }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { last = event.timestamp; state = .failed }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}

/// Not kâğıtlarının katmanı. Tuvalin içinde değil üstünde durur: kâğıda yazılan, alttaki sayfaya da yazılmaz.
final class FoldsView: UIView {
    weak var model: EditorModel?
    weak var canvas: UIScrollView?
    private var items: [UUID: Item] = [:]
    private var pages: [UUID: (page: Page, rect: CGRect)] = [:]
    private var buttons: [UUID: FoldButton] = [:]
    private var sheets: [UUID: FoldSheet] = [:]
    private var sharp: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ p: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(p, with: event)
        return v === self ? nil : v
    }

    func sync() {
        guard let model else { return }
        let all = model.note.items.filter { $0.fold != nil }
        items = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        pages = all.isEmpty ? [:] : Dictionary(zip(model.note.pages, model.note.pageRects).map { ($0.0.id, (page: $0.0, rect: $0.1)) }, uniquingKeysWith: { a, _ in a })
        for item in all where buttons[item.id] == nil {
            let b = FoldButton(host: self, id: item.id)
            buttons[item.id] = b
            addSubview(b)
        }
        for (id, b) in buttons where items[id] == nil { b.removeFromSuperview(); buttons[id] = nil }
        let dark = model.note.inkStyle == .dark
        for (id, b) in buttons { if let f = items[id]?.fold { b.show(f, dark: dark) } }
        place()
        for (id, s) in sheets { if let i = items[id] { s.show(i, dark: dark) } }
    }

    /// Kaydırma ve yakınlaştırmada her karede çağrılır
    func place() {
        guard let model, let canvas, !(buttons.isEmpty && sheets.isEmpty) else { return }
        let z = canvas.zoomScale, o = canvas.contentOffset
        func screen(_ r: CGRect, _ page: CGRect) -> CGRect {
            CGRect(x: (r.minX + page.minX) * z - o.x, y: (r.minY + page.minY) * z - o.y, width: r.width * z, height: r.height * z)
        }
        for (id, b) in buttons {
            guard let i = items[id], let p = pages[i.pageID] else { b.isHidden = true; continue }
            b.isHidden = false
            let r = screen(i.frame, p.rect), k = min(max(z, 0.75), 1.8)
            b.center = CGPoint(x: r.midX, y: r.midY)
            b.transform = CGAffineTransform(scaleX: k, y: k)
        }
        for (id, i) in items where i.fold?.open == true {
            guard let p = pages[i.pageID] else { continue }
            let doc = i.foldFrame(in: p.page), r = screen(doc, p.rect)
            guard r.intersects(bounds.insetBy(dx: -80, dy: -80)) else {
                // Uzaktaki kâğıt bellekte tutulmaz
                if let s = sheets[id], !s.isBusy { s.removeFromSuperview(); sheets[id] = nil }
                continue
            }
            if sheets[id] == nil {
                let s = FoldSheet(host: self, model: model, id: id)
                sheets[id] = s
                insertSubview(s, at: 0)
                s.layout(doc.size, zoom: sharp)
                s.show(i, dark: model.note.inkStyle == .dark)
                s.applyTool()
                s.alpha = 0
                UIView.animate(withDuration: 0.16) { s.alpha = 1 }
            }
            guard let s = sheets[id] else { continue }
            s.layout(doc.size, zoom: sharp)
            s.up = doc.minY < CGFloat(i.y)
            s.center = CGPoint(x: r.midX, y: r.midY)
            s.transform = CGAffineTransform(scaleX: z / sharp, y: z / sharp)
        }
        for (id, s) in sheets where items[id]?.fold?.open != true {
            s.endEditing(true)
            sheets[id] = nil
            s.isUserInteractionEnabled = false
            s.accessibilityIdentifier = nil
            UIView.animate(withDuration: 0.14) { s.alpha = 0 } completion: { _ in s.removeFromSuperview() }
        }
    }

    func sharpen(_ z: CGFloat) {
        guard z > 0, abs(z - sharp) > 0.0001 else { return }
        sharp = z
        place()
    }

    func applyTool() {
        if model?.tools.kind != .text { endEditing(true) }
        sheets.values.forEach { $0.applyTool() }
    }

    /// Kâğıt ekranın altında ya da üstünde kaldıysa sayfa kaydırılır
    func reveal(_ id: UUID) {
        guard let c = model?.controller, let i = items[id], let p = pages[i.pageID] else { return }
        let r = i.foldFrame(in: p.page).union(i.frame).offsetBy(dx: p.rect.minX, dy: p.rect.minY)
        c.show(r)
    }

    // MARK: Düğme

    fileprivate func toggle(_ id: UUID) {
        guard let model else { return }
        model.toggleFold(id)
        if model.item(id)?.fold?.open == true { reveal(id) }
    }

    fileprivate func drag(_ id: UUID, _ g: UIPanGestureRecognizer) {
        guard let model, !model.readOnly, let start = model.item(id), let p = pages[start.pageID], let z = canvas?.zoomScale else { return }
        let t = g.translation(in: self)
        var i = start
        i.x = min(max(4, start.x + Double(t.x / z)), Double(p.page.w) - i.width - 4)
        i.y = start.y + Double(t.y / z)
        switch g.state {
        case .changed:
            items[id] = i
            place()
        case .ended:
            // Düğme başka sayfaya bırakıldıysa kâğıt o sayfanın olur
            let rects = model.note.pageRects, y = p.rect.minY + i.frame.midY, n = InkPages.pageIndex(y: y, rects: rects)
            i.pageID = model.note.pages[n].id
            i.x = min(max(4, i.x), Double(rects[n].width) - i.width - 4)
            i.y = min(max(4, Double(y - rects[n].minY) - i.height / 2), Double(rects[n].height) - i.height - 4)
            model.updateItem(i)
            sync()
        case .cancelled, .failed: sync()
        default: break
        }
    }

    // MARK: Kâğıt

    fileprivate func resize(_ id: UUID, _ g: UIPanGestureRecognizer) {
        guard let model, !model.readOnly, let start = model.item(id), let p = pages[start.pageID], let z = canvas?.zoomScale else { return }
        let t = g.translation(in: self), was = start.foldFrame(in: p.page), up = was.minY < CGFloat(start.y)
        var i = start
        i.fold?.width = min(max(140, Double(was.width + t.x / z)), Double(p.page.w) - 16)
        let room = up ? start.y - Fold.gap - 8 : Double(p.page.height) - 8 - start.y - start.height - Fold.gap
        i.fold?.height = min(max(90, Double(was.height + (up ? -t.y : t.y) / z)), max(90, room))
        switch g.state {
        case .changed:
            items[id] = i
            place()
        case .ended:
            model.updateItem(i)
            sync()
        case .cancelled, .failed: sync()
        default: break
        }
    }

    /// Kâğıdın üstündeki parmak da sayfayı kaydırır ve yakınlaştırır
    fileprivate func pan(_ g: UIPanGestureRecognizer) {
        guard let c = model?.controller else { return }
        let t = g.translation(in: self), v = g.velocity(in: self)
        g.setTranslation(.zero, in: self)
        c.nudge(t, velocity: g.state == .ended ? v : nil)
    }
    fileprivate func pinch(_ g: UIPinchGestureRecognizer) {
        guard let c = model?.controller, model?.tools.zoomLock != true else { return }
        if g.state == .changed, g.numberOfTouches == 2 { c.zoom(by: g.scale, at: g.location(in: self)) }
        g.scale = 1
        if g.state == .ended || g.state == .cancelled { c.zoomEnded() }
    }
}

/// Kâğıdı açıp kapatan küçük düğme; sürüklenince yer değiştirir
private final class FoldButton: UIView {
    private weak var host: FoldsView?
    private let id: UUID
    private let icon = UIImageView()

    init(host: FoldsView, id: UUID) {
        self.host = host
        self.id = id
        super.init(frame: CGRect(x: 0, y: 0, width: Fold.button, height: Fold.button))
        layer.cornerRadius = Fold.button / 2
        layer.borderWidth = 1.5
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.2
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        icon.frame = bounds.insetBy(dx: 7, dy: 7)
        icon.contentMode = .scaleAspectFit
        addSubview(icon)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "fold"
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged(_:))))
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ f: Fold, dark: Bool) {
        backgroundColor = Fold.color(f.tint, dark: dark)
        layer.borderColor = UIColor(hex: dark ? "#8A8F9C" : "#C9B25A").cgColor
        icon.tintColor = UIColor(hex: dark ? "#E6E8EE" : "#5B4B12")
        icon.image = UIImage(systemName: f.open ? "chevron.up" : "text.alignleft", withConfiguration: UIImage.SymbolConfiguration(weight: .bold))
        accessibilityLabel = f.open ? "Not kâğıdını kapat" : "Not kâğıdını aç"
    }

    /// Parmakla kolay tutulsun
    override func point(inside p: CGPoint, with event: UIEvent?) -> Bool { bounds.insetBy(dx: -6, dy: -6).contains(p) }

    override func accessibilityActivate() -> Bool { host?.toggle(id); return true }
    @objc private func tapped() { host?.toggle(id) }
    @objc private func dragged(_ g: UIPanGestureRecognizer) { host?.drag(id, g) }
}

/// Açık not kâğıdı: altta klavye yazısı, üstünde kendi çizim yüzeyi
private final class FoldSheet: UIView, PKCanvasViewDelegate, UITextViewDelegate, UIGestureRecognizerDelegate {
    private weak var host: FoldsView?
    private weak var model: EditorModel?
    private let id: UUID
    private let ink = NoteCanvas()
    private let text = UITextView()
    private let menu = UIButton(type: .system)
    private let handle = UIImageView(image: UIImage(systemName: "arrow.up.left.and.arrow.down.right"))
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
    private var size = CGSize.zero, zoom: CGFloat = 0
    /// Yüzeye son konan ya da yüzeyden son alınan çizim
    private var data: Data?
    private var loaded = PKDrawing()
    private var loading = false
    private var stroke = 0
    private var using = false
    private var tint: Int?
    /// Kâğıt düğmenin üstüne açıldıysa tutamak da üst köşededir
    var up = false { didSet { if up != oldValue { corners() } } }
    var isBusy: Bool { using || text.isFirstResponder }

    init(host: FoldsView, model: EditorModel, id: UUID) {
        self.host = host
        self.model = model
        self.id = id
        super.init(frame: .zero)
        accessibilityIdentifier = "foldSheet"
        layer.cornerRadius = 10
        layer.borderWidth = 1
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 3)
        text.backgroundColor = .clear
        text.isScrollEnabled = false
        text.textContainerInset = UIEdgeInsets(top: PaperRenderer.textInset, left: PaperRenderer.textInset, bottom: PaperRenderer.textInset, right: PaperRenderer.textInset)
        text.textContainer.lineFragmentPadding = 0
        text.clipsToBounds = true
        text.delegate = self
        text.accessibilityIdentifier = "foldText"
        addSubview(text)
        ink.isOpaque = false
        ink.backgroundColor = .clear
        ink.isScrollEnabled = false
        ink.contentInsetAdjustmentBehavior = .never
        ink.pinchGestureRecognizer?.isEnabled = false
        ink.layer.cornerRadius = 10
        ink.clipsToBounds = true
        ink.delegate = self
        ink.accessibilityIdentifier = "foldInk"
        addSubview(ink)
        menu.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        menu.tintColor = .systemGray
        menu.showsMenuAsPrimaryAction = true
        menu.accessibilityLabel = "Not kâğıdı seçenekleri"
        menu.accessibilityIdentifier = "foldMenu"
        addSubview(menu)
        handle.tintColor = .systemGray
        handle.contentMode = .center
        handle.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        handle.isUserInteractionEnabled = true
        handle.isAccessibilityElement = true
        handle.accessibilityLabel = "Not kâğıdını boyutlandır"
        handle.accessibilityIdentifier = "foldResize"
        handle.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(resized(_:))))
        addSubview(handle)
        for g in [pan, pinch] as [UIGestureRecognizer] {
            g.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            g.delegate = self
            addGestureRecognizer(g)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Çizim yüzeyi gerçek büyüklüğünde durur ki yakınlaşınca bulanıklaşmasın; yakınlaştırma sürerken görünüm ölçeklenir
    func layout(_ s: CGSize, zoom z: CGFloat) {
        guard s != size || z != zoom else { return }
        size = s
        zoom = z
        bounds = CGRect(x: 0, y: 0, width: s.width * z, height: s.height * z)
        ink.frame = bounds
        ink.minimumZoomScale = z
        ink.maximumZoomScale = z
        ink.zoomScale = z
        ink.contentSize = bounds.size
        ink.contentOffset = .zero
        text.transform = .identity
        text.bounds = CGRect(origin: .zero, size: s)
        text.center = CGPoint(x: bounds.midX, y: bounds.midY)
        text.transform = CGAffineTransform(scaleX: z, y: z)
        func sharpen(_ v: UIView) { v.contentScaleFactor = UIScreen.main.scale * max(1, min(z, 4)); v.subviews.forEach(sharpen) }
        sharpen(text)
        corners()
    }

    private func corners() {
        let w = bounds.width, h = bounds.height
        menu.frame = CGRect(x: up ? 2 : w - 38, y: 2, width: 36, height: 32)
        handle.frame = CGRect(x: w - 34, y: up ? 0 : h - 34, width: 34, height: 34)
        handle.transform = up ? CGAffineTransform(rotationAngle: -.pi / 2) : .identity
    }

    func show(_ i: Item, dark: Bool) {
        guard let f = i.fold else { return }
        tint = f.tint
        backgroundColor = Fold.color(f.tint, dark: dark)
        layer.borderColor = UIColor(hex: dark ? "#8A8F9C" : "#C9B25A").cgColor
        ink.overrideUserInterfaceStyle = dark ? .dark : .light
        text.overrideUserInterfaceStyle = dark ? .dark : .light
        let a = PaperRenderer.foldAttributes(dark: dark)
        if text.text != (i.text ?? "") { text.text = i.text ?? "" }
        text.font = a[.font] as? UIFont
        text.textColor = a[.foregroundColor] as? UIColor
        if f.ink != data {
            data = f.ink
            loading = true
            ink.drawing = f.ink.flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
            loaded = ink.drawing
            loading = false
        }
        menu.menu = UIMenu(children: [
            UIMenu(options: .displayInline, children: Fold.tints.indices.map { n in
                UIAction(title: Fold.tints[n], state: (f.tint ?? 0) == n ? .on : .off) { [weak self] _ in self?.edit { $0.fold?.tint = n == 0 ? nil : n } }
            }),
            UIAction(title: "Not kâğıdını sil", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                if let self { self.model?.deleteItem(self.id) }
            },
        ])
    }

    func applyTool() {
        guard let model else { return }
        let t = model.tools, live = !model.replay && !model.readOnly, writes = live && (t.kind.isInk || t.kind == .eraser), types = live && t.kind == .text
        ink.tool = t.pkTool()
        ink.drawingPolicy = t.fingerDraws && writes ? .anyInput : .pencilOnly
        ink.drawingGestureRecognizer.isEnabled = writes
        text.isUserInteractionEnabled = types
        if types { insertSubview(text, aboveSubview: ink) } else { insertSubview(text, belowSubview: ink) }
        // Parmak çiziyorsa kaydırma iki parmakla
        pan.minimumNumberOfTouches = t.fingerDraws && writes ? 2 : 1
        menu.isHidden = !live
        handle.isHidden = !live
    }

    private func edit(key: String? = nil, _ change: (inout Item) -> Void) { model?.edit(id, key: key, change) }

    @objc private func panned(_ g: UIPanGestureRecognizer) { host?.pan(g) }
    @objc private func pinched(_ g: UIPinchGestureRecognizer) { host?.pinch(g) }
    @objc private func resized(_ g: UIPanGestureRecognizer) { host?.resize(id, g) }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool {
        (g === pan && o === pinch) || (g === pinch && o === pan)
    }
    /// Köşedeki düğmeler sayfayı kaydırmasın
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        touch.view !== handle && touch.view?.isDescendant(of: menu) != true
    }

    // MARK: Mürekkep ve yazı

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { using = true; stroke += 1 }
    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) { using = false }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !loading, let model, ink.drawing != loaded else { return }
        loaded = ink.drawing
        data = loaded.strokes.isEmpty ? nil : loaded.dataRepresentation()
        // Silginin bir sürüyüşü tek geri alma adımıdır
        edit(key: model.tools.kind == .eraser ? "fold-erase-\(id)-\(stroke)" : nil) { $0.fold?.ink = data }
    }

    func textViewDidChange(_ v: UITextView) { edit(key: "fold-text-\(id)") { $0.text = v.text.isEmpty ? nil : v.text } }
}
