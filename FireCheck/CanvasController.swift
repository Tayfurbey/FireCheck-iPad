import PDFKit
import PencilKit
import SwiftUI

/// Yakınlaştıkça keskin kalan, arka planda karo karo çizilen kâğıt katmanı
final class PaperLayer: CATiledLayer {
    private let guardLock = NSLock()
    private var spec: (Page, Paper, PDFTheme, URL)?

    override init() {
        super.init()
        setup()
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { super.init(coder: coder); setup() }

    private func setup() {
        tileSize = CGSize(width: 1024, height: 1024)
        levelsOfDetail = 4
        levelsOfDetailBias = 3
    }

    override class func fadeDuration() -> CFTimeInterval { 0 }

    func show(_ page: Page, _ color: Paper, _ pdfTheme: PDFTheme, _ dir: URL) {
        guardLock.lock()
        let same = spec.map { $0.0 == page && $0.1 == color && $0.2 == pdfTheme } ?? false
        spec = (page, color, pdfTheme, dir)
        guardLock.unlock()
        if !same { setNeedsDisplay() }
    }

    override func draw(in ctx: CGContext) {
        guardLock.lock()
        let s = spec
        guardLock.unlock()
        if let s { PaperRenderer.drawPaper(s.0, color: s.1, pdfTheme: s.2, dir: s.3, in: ctx) }
    }
}

final class PaperView: UIView {
    override class var layerClass: AnyClass { PaperLayer.self }
    var paper: PaperLayer { layer as! PaperLayer }
}

/// PencilKit dokunuşları kendi katmanına yönlendirir; metin modunda önce metin/resim katmanına sorulur.
final class NoteCanvas: PKCanvasView {
    weak var items: ItemsView?
    /// Tuval odak alınca menü açılışında gereksiz klavye çıkıyor
    override var canBecomeFirstResponder: Bool { false }
    /// PencilKit'in kendi geçmişi kapalı; geri alma EditorModel'de tek yerden yürür
    private let sink: UndoManager = { let u = UndoManager(); u.disableUndoRegistration(); return u }()
    override var undoManager: UndoManager? { sink }
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let items, items.isUserInteractionEnabled, let hit = items.hitTest(convert(point, to: items), with: event) { return hit }
        return super.hitTest(point, with: event)
    }
}

/// Kalem kaldırılmadan önce ne kadar bekledi? PencilKit hareketsiz anları çizgiye yazmadığından dokunuştan ölçülür.
/// Hiçbir zaman "tanınmaz"; çizimi ve kaydırmayı etkilemeden yalnızca izler.
final class HoldTracker: UIGestureRecognizer {
    private(set) var held: TimeInterval = 0
    private var anchor = CGPoint.zero
    private var lastMove: TimeInterval = 0

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = touches.first else { return }
        held = 0
        anchor = t.location(in: view?.window)
        lastMove = t.timestamp
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = touches.first else { return }
        let p = t.location(in: view?.window)
        if Shapes.dist(p, anchor) > 5 { anchor = p; lastMove = t.timestamp }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let t = touches.first { held = t.timestamp - lastMove }
        state = .failed
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}

/// Bütün sayfalar tek bir PKCanvasView içinde alt alta durur: kement, geri alma ve kaydırma sayfalar arasında kesintisizdir.
/// Katmanlar alttan üste: kâğıt (pagesView) → metin/resim/şekil (items) → PencilKit mürekkebi → bant, seçim, lazer (overlay).
final class CanvasController: UIViewController, PKCanvasViewDelegate, UIPencilInteractionDelegate, UIGestureRecognizerDelegate {
    let canvas = NoteCanvas()
    let items = ItemsView()
    let overlay = OverlayView()
    private let draw = DrawGesture()
    private lazy var handTap = UITapGestureRecognizer(target: self, action: #selector(tappedPage(_:)))
    private lazy var longPress = UILongPressGestureRecognizer(target: self, action: #selector(longPressedPage(_:)))
    private var zoomPanel: ZoomPanel?
    private var using = false
    private var applyingInk = false
    private var eraseID = 0
    private var beforeErase: PKDrawing?
    /// Bitince biçim uygulanacak çizgiler
    private var pending: [(date: Date, tools: ToolSettings)] = []
    private var pendingTimer: Timer?
    private let pagesView = UIView()
    private var papers: [UUID: PaperView] = [:]
    private let model: EditorModel
    private var lastWidth: CGFloat = 0
    /// İlk sayfanın üstünde, yüzen araç kutusunun altında kalan kâğıt uzantısı
    private let topPaper = UIView()
    private var rects: [CGRect] = []
    private var replayCount = -1
    private let hold = HoldTracker()
    private lazy var replayTap = UITapGestureRecognizer(target: self, action: #selector(tappedInk(_:)))

    init(model: EditorModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
        model.controller = self
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .secondarySystemBackground
        canvas.frame = view.bounds
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.alwaysBounceVertical = true
        canvas.delegate = self
        canvas.accessibilityIdentifier = "canvas"
        view.addSubview(canvas)

        for v in [pagesView, items, overlay] {
            v.layer.anchorPoint = .zero
            v.layer.position = .zero
        }
        pagesView.isUserInteractionEnabled = false
        pagesView.addSubview(topPaper)
        canvas.insertSubview(pagesView, at: 0)
        canvas.insertSubview(items, aboveSubview: pagesView)
        items.model = model
        canvas.items = items
        items.scrollPan = canvas.panGestureRecognizer
        overlay.model = model
        canvas.addSubview(overlay)

        hold.cancelsTouchesInView = false
        hold.delaysTouchesEnded = false
        canvas.addGestureRecognizer(hold)
        replayTap.isEnabled = false
        canvas.addGestureRecognizer(replayTap)
        draw.canvasView = overlay
        draw.addTarget(self, action: #selector(drew(_:)))
        canvas.addGestureRecognizer(draw)
        canvas.panGestureRecognizer.require(toFail: draw)
        handTap.delegate = self
        handTap.cancelsTouchesInView = false
        canvas.addGestureRecognizer(handTap)
        longPress.minimumPressDuration = 0.45
        longPress.delegate = self
        longPress.cancelsTouchesInView = false
        canvas.addGestureRecognizer(longPress)
        // İki parmak geri al, üç parmak ileri al, dört parmak odak modu
        for (n, a) in [(2, #selector(undo)), (3, #selector(redo)), (4, #selector(toggleFocus))] {
            let g = UITapGestureRecognizer(target: self, action: a)
            g.numberOfTouchesRequired = n
            g.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            canvas.addGestureRecognizer(g)
        }
        let pencil = UIPencilInteraction()
        pencil.delegate = self
        view.addInteraction(pencil)

        applyingInk = true
        canvas.drawing = model.drawing
        applyingInk = false
        applyTool()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = view.bounds.width
        guard w > 50 else { return }
        // Sekme çubuğu gizlenip gösterilince yalnızca üst boşluk değişir
        guard w != lastWidth else { applyZoom(); return }
        let first = lastWidth == 0
        let topDoc = first ? 0 : (canvas.contentOffset.y + canvas.contentInset.top) / canvas.zoomScale
        lastWidth = w
        let fit = w / Layout.pageWidth
        canvas.minimumZoomScale = model.note.isBoard ? w / CGFloat(Layout.boardWidth) : fit * 0.5
        canvas.maximumZoomScale = fit * 5
        canvas.zoomScale = fit
        layoutPages()
        canvas.contentOffset = CGPoint(x: -canvas.contentInset.left, y: topDoc * fit - canvas.contentInset.top)
        if first, model.note.isBoard {
            // Tahtada son çalışılan yere, boşsa ortaya aç
            let d = model.cachedBounds.last ?? model.note.items.last.map { model.docFrame($0) } ?? CGRect(origin: CGPoint(x: Layout.boardWidth / 2, y: Layout.boardWidth / 2), size: .zero)
            canvas.contentOffset = CGPoint(x: max(0, d.midX * fit - w / 2), y: max(0, d.midY * fit - view.bounds.height / 2))
        }
        if first, let i = model.note.pages.firstIndex(where: { $0.id == model.startPage }) { scroll(toPage: i, animated: false) }
        updateVisible()
        zoomPanel?.layoutPanel(in: view)
    }

    // MARK: Sayfa düzeni

    func layoutPages() {
        rects = model.cachedRects
        canvas.overrideUserInterfaceStyle = model.note.inkStyle
        let size = model.note.docSize
        for v in [pagesView, items, overlay] { v.bounds = CGRect(origin: .zero, size: size) }
        applyZoom()
        items.sync()
        overlay.syncTapes()
        updateVisible()
    }

    func reloadAll() {
        showInk()
        layoutPages()
    }

    /// Modeldeki çizimi tuvale koyar
    func showInk() {
        applyingInk = true
        canvas.drawing = model.drawing
        applyingInk = false
        // Tuval çizimi kendi biçiminde saklarsa karşılaştırmalar şaşmasın
        if canvas.drawing != model.drawing { model.syncDrawingFromCanvas(canvas.drawing) }
        zoomPanel?.sync()
    }

    /// Seçim sürüklenirken asılları gizlenir; nil hepsini geri getirir
    func hideSelected(_ s: Selection?) {
        items.veiled = s?.items ?? []
        applyingInk = true
        defer { applyingInk = false }
        guard let s, !s.strokes.isEmpty else { canvas.drawing = model.drawing; return }
        let drop = Set(s.strokes)
        canvas.drawing = PKDrawing(strokes: model.cachedStrokes.enumerated().filter { !drop.contains($0.offset) }.map(\.element))
    }

    private func applyZoom() {
        let z = canvas.zoomScale, size = model.note.docSize
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pagesView.transform = CGAffineTransform(scaleX: z, y: z)
        items.transform = CGAffineTransform(scaleX: z, y: z)
        overlay.transform = CGAffineTransform(scaleX: z, y: z)
        CATransaction.commit()
        let content = CGSize(width: size.width * z, height: size.height * z)
        if abs(canvas.contentSize.width - content.width) > 0.5 || abs(canvas.contentSize.height - content.height) > 0.5 {
            canvas.contentSize = content
        }
        // Ekrandan geniş sayfa iki yana ekranın üçte biri kadar daha kayar. Pay yakınlaştıkça açılır ki sığmış sayfa yerinde dursun.
        let screen = canvas.bounds.width, over = screen > 0 ? content.width / screen - 1 : 0
        let side = over > 0 ? screen / 3 * min(1, over / 0.15) : max(0, (screen - content.width) / 2)
        let inset = UIEdgeInsets(top: topInset, left: side, bottom: zoomPanel == nil ? 140 : 380, right: side)
        if canvas.contentInset != inset { canvas.contentInset = inset }
    }

    /// Araç kutusunun kapladığı yükseklik: ilk satırlar altında kalmasın
    private var topInset: CGFloat {
        view.bounds.width < 780 ? 118 : 66
    }

    private var visibleDoc: CGRect {
        let z = max(canvas.zoomScale, 0.01), b = canvas.bounds
        return CGRect(x: b.minX / z, y: b.minY / z, width: b.width / z, height: b.height / z)
    }

    /// Yalnızca ekrandaki (ve hemen yakınındaki) sayfalar bellekte tutulur; yüzlerce sayfalık PDF'te de hafif kalır.
    private func updateVisible() {
        guard lastWidth > 0, !rects.isEmpty else { return }
        topPaper.isHidden = model.note.isBoard
        topPaper.frame = CGRect(x: 0, y: -3000, width: Layout.pageWidth, height: 3001)
        topPaper.backgroundColor = model.note.pageBackground(for: model.note.pages[0])
        let vis = visibleDoc, near = vis.insetBy(dx: -10_000, dy: -vis.height * 0.6)
        let theme = model.note.effectivePDFTheme
        var keep = Set<UUID>()
        if let range = InkPages.pageRange(yMin: near.minY, yMax: near.maxY, rects: rects) {
            for i in range where rects[i].intersects(near) {
                let r = rects[i]
                let page = model.note.pages[i]
                let bg = model.note.pageBackground(for: page)
                keep.insert(page.id)
                let v = papers[page.id] ?? {
                    let v = PaperView()
                    v.layer.contentsScale = UIScreen.main.scale
                    pagesView.addSubview(v)
                    papers[page.id] = v
                    return v
                }()
                v.backgroundColor = bg
                if v.frame != r { v.frame = r; v.paper.setNeedsDisplay() }
                v.paper.show(page, model.note.paper(for: page), theme, model.dir)
            }
        }
        for (id, v) in papers where !keep.contains(id) {
            v.removeFromSuperview()
            papers[id] = nil
        }
        let cur = InkPages.pageIndex(y: vis.minY + vis.height * 0.4, rects: rects)
        if cur != model.currentPage { DispatchQueue.main.async { self.model.currentPage = cur } }
    }

    func scroll(toPage i: Int, animated: Bool = true) {
        guard rects.indices.contains(i) else { return }
        let z = canvas.zoomScale
        let maxY = max(0, canvas.contentSize.height + canvas.contentInset.bottom - canvas.bounds.height)
        canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: min(rects[i].minY * z - canvas.contentInset.top, maxY)), animated: animated)
    }

    func visibleCenter(inPage i: Int) -> CGPoint {
        let r = rects[i], v = visibleDoc.intersection(r)
        let c = v.isNull ? r : v
        return CGPoint(x: c.midX, y: c.midY - r.minY)
    }

    func fitWidth() {
        let z = canvas.bounds.width / Layout.pageWidth, y = visibleDoc.minY
        canvas.setZoomScale(z, animated: false)
        applyZoom()
        canvas.contentOffset = CGPoint(x: -canvas.contentInset.left, y: y * z)
        items.sharpen(z)
        overlay.sharpen(z)
        updateVisible()
    }

    /// Sayfa sayfa görünüm: bırakınca en yakın sayfa başına oturur
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity v: CGPoint, targetContentOffset t: UnsafeMutablePointer<CGPoint>) {
        guard model.note.snapPages == true, !rects.isEmpty else { return }
        let z = canvas.zoomScale, inset = canvas.contentInset.top
        // Sayfa ekrandan uzunsa içinde serbest gezilebilsin
        guard rects[0].height * z < canvas.bounds.height * 1.6 else { return }
        let y = (t.pointee.y + inset) / z
        let i = rects.indices.min { abs(rects[$0].minY - y) < abs(rects[$1].minY - y) } ?? 0
        let maxY = max(-inset, canvas.contentSize.height + canvas.contentInset.bottom - canvas.bounds.height)
        t.pointee.y = min(rects[i].minY * z - inset, maxY)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { updateVisible() }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { applyZoom(); updateVisible() }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        applyZoom()
        items.sharpen(scale)
        overlay.sharpen(scale)
    }

    // MARK: Araçlar

    func applyTool() {
        let t = model.tools, text = t.kind == .text, hand = t.kind == .hand, live = !model.replay && !model.readOnly
        if !text { items.endEditing(true) }
        canvas.tool = t.pkTool()
        // .anyInput açıkken PencilKit kaydırmaya iki parmak ister; gezinirken ve salt okunurken tek parmak yetsin
        canvas.drawingPolicy = t.fingerDraws && !hand && live ? .anyInput : .pencilOnly
        canvas.drawingGestureRecognizer.isEnabled = !text && !hand && !t.kind.isOverlay && live
        items.isUserInteractionEnabled = text && live
        draw.isEnabled = t.kind.isOverlay && !model.replay && (live || t.kind == .laser || t.kind == .lasso)
        // Fosforlu gibi araçlarda parmak kaydırır; "parmakla çiz" açıksa parmak da çizer
        let types: [UITouch.TouchType] = t.fingerDraws ? [.pencil, .direct, .indirectPointer] : [.pencil, .indirectPointer]
        draw.allowedTouchTypes = types.map { NSNumber(value: $0.rawValue) }
        canvas.pinchGestureRecognizer?.isEnabled = !t.zoomLock
        zoomPanel?.applyTool()
        // Metin modunda kutulara dokunulabilsin diye mürekkebin üstüne alınır
        if text { canvas.bringSubviewToFront(items) } else { canvas.insertSubview(items, aboveSubview: pagesView) }
        items.sync()
    }

    @objc private func drew(_ g: DrawGesture) { overlay.handle(g) }

    @objc private func toggleFocus() { model.focus.toggle() }

    /// Gezinme aracında her dokunuş; yazarken yalnızca bantlara ve (parmak çizmiyorsa) bağlantılara dokunuş işlenir
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if g === longPress {
            let k = model.tools.kind
            if model.replay || !model.note.hasPDF { return false }
            if k == .hand { return true }
            return touch.type == .direct && !model.tools.fingerDraws && !k.isOverlay && k != .text
        }
        guard g === handTap else { return true }
        let k = model.tools.kind
        if model.replay || k == .text || k.isOverlay { return false }
        if k == .hand || model.zoomPanel { return k == .hand || touch.type == .direct }
        return touch.type == .direct && !model.tools.fingerDraws && target(at: touch.location(in: overlay)) != nil
    }

    @objc private func longPressedPage(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        let p = g.location(in: overlay)
        let i = InkPages.pageIndex(y: p.y, rects: rects)
        guard rects.indices.contains(i) else { return }
        let local = CGPoint(x: p.x, y: p.y - rects[i].minY)
        guard let hit = PDFTextLookup.word(in: model.note, page: i, at: local, dir: model.dir) else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        model.lookup = LookupRequest(word: hit.word, sentence: hit.line, pageID: model.note.pages[i].id, point: local)
    }

    private enum Target { case tape(UUID), item(Item), pdf(String) }

    private func target(at p: CGPoint) -> Target? {
        if let t = model.tape(at: p) { return .tape(t.id) }
        if let i = model.note.items.last(where: { ($0.link != nil || $0.comment != nil || $0.text?.hasCheckbox == true) && model.docFrame($0).contains(p) }) { return .item(i) }
        let i = InkPages.pageIndex(y: p.y, rects: rects)
        guard rects.indices.contains(i) else { return nil }
        return PDFLink.find(model.note, page: i, at: CGPoint(x: p.x, y: p.y - rects[i].minY), dir: model.dir).map { .pdf($0) }
    }

    @objc private func tappedPage(_ g: UITapGestureRecognizer) {
        let p = g.location(in: overlay)
        switch target(at: p) {
        case let .tape(id): model.toggleTape(id)
        case let .item(i):
            if i.comment != nil { model.editingComment = i.id } else if let l = i.link { model.follow(l) } else {
                // Dönmüş kutuda dokunuş, kutunun kendi eksenine çevrilir
                let c = model.docCenter(i), q = CGPoint(x: p.x - c.x, y: p.y - c.y).applying(CGAffineTransform(rotationAngle: -i.angle))
                items.toggleCheck(i.id, at: CGPoint(x: q.x + i.width / 2, y: q.y + i.height / 2))
            }
        case let .pdf(l): model.follow(l)
        case nil: zoomPanel?.move(to: p)
        }
    }

    func zoomPanelChanged() {
        if model.zoomPanel, zoomPanel == nil {
            let z = ZoomPanel(model: model)
            zoomPanel = z
            view.addSubview(z)
            z.layoutPanel(in: view)
            let v = visibleDoc, page = rects[min(model.currentPage, rects.count - 1)]
            z.move(to: CGPoint(x: page.minX + 200, y: max(page.minY, v.minY) + v.height * 0.25))
        } else if !model.zoomPanel {
            zoomPanel?.removeFromSuperview()
            zoomPanel = nil
            overlay.showZoomBox(nil)
        }
        applyZoom()
    }

    /// Yakın yazma kutusu ekranda kalsın
    func reveal(_ r: CGRect) {
        let z = canvas.zoomScale, v = CGRect(x: r.minX * z, y: r.minY * z, width: r.width * z, height: r.height * z)
        let top = canvas.contentOffset.y + topInset, bottom = canvas.contentOffset.y + canvas.bounds.height - 340
        if v.minY < top || v.maxY > bottom { canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: max(-canvas.contentInset.top, v.minY - topInset - 80)), animated: true) }
    }

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) { model.toggleEraser() }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        if squeeze.phase == .ended { undo() }
    }

    // MARK: Mürekkep

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        using = true
        eraseID += 1
        if model.filteredErase { beforeErase = model.drawing }
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        using = false
        if let old = beforeErase {
            beforeErase = nil
            DispatchQueue.main.async { [self] in
                pullInk()
                model.setInk(EditorModel.keepNonMarkers(old: old, new: canvas.drawing))
            }
        }
        if !pending.isEmpty { schedule() }
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !applyingInk, !model.replay, !overlay.dragging else { return }
        let before = model.cachedStrokes.count, t = model.tools
        pullInk()
        zoomPanel?.sync()
        guard t.kind.isInk, model.cachedStrokes.count == before + 1, let s = model.cachedStrokes.last,
              let end = s.path.last?.timeOffset, abs(s.path.creationDate.addingTimeInterval(end).timeIntervalSinceNow) < 3
        else { return }
        finished(s, held: hold.held)
    }

    /// Yeni biten çizgi: bekletildiyse şekle çevrilir, değilse seçili biçim kısa süre sonra uygulanır.
    func finished(_ s: PKStroke, held: TimeInterval) {
        let t = model.tools, date = s.path.creationDate
        if t.scribbleErase, t.kind == .pen || t.kind == .fountain, held < t.holdTime {
            // Çizgi modele bu çağrıdan sonra işlenebilir; bir tur beklenir
            DispatchQueue.main.async { [self] in
                if !model.eraseScribble(date) { style(date, t) }
            }
            return
        }
        if t.snapShapes, held >= t.holdTime {
            DispatchQueue.main.async { [self] in
                guard let last = model.cachedStrokes.last, last.path.creationDate == date, let snapped = Shapes.snap(last, held: held, after: t.holdTime) else { return }
                var strokes = model.cachedStrokes
                let dashed = InkStyle.dashed(snapped, style: t.dashStyle)
                strokes[strokes.count - 1] = dashed
                let p = InkPages.pageIndex(y: dashed.renderBounds.midY, rects: rects)
                let dirty: Set<UUID>? = model.note.pages.indices.contains(p) ? [model.note.pages[p].id] : nil
                // İlk "geri al" serbest çizimi geri getirir
                model.checkpoint(ink: true)
                model.restyle(PKDrawing(strokes: strokes), dirty: dirty)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            return
        }
        style(date, t)
    }

    private func style(_ date: Date, _ t: ToolSettings) {
        let marker = t.kind == .marker && (t.markerStraight || (t.markerText && model.note.hasPDF))
        if t.dashStyle > 0 || t.smoothing > 0 || marker { pending.append((date, t)); schedule() }
    }

    private func schedule() {
        pendingTimer?.invalidate()
        pendingTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.applyPending() }
        }
    }

    /// Kullanıcı yazarken tuvale dokunulmaz; kalem kalkınca topluca uygulanır
    func applyPending() {
        guard !using, !overlay.dragging, !model.replay, !pending.isEmpty else { return }
        let jobs = pending
        pending = []
        var strokes = model.cachedStrokes, changed = false
        var dirty = Set<UUID>()
        for job in jobs {
            guard let i = strokes.lastIndex(where: { $0.path.creationDate == job.date }) else { continue }
            let p = InkPages.pageIndex(y: strokes[i].renderBounds.midY, rects: rects)
            if model.note.pages.indices.contains(p) { dirty.insert(model.note.pages[p].id) }
            let new = styled(strokes[i], job.tools)
            strokes.replaceSubrange(i...i, with: new)
            changed = true
        }
        guard changed else { return }
        model.selection = nil
        model.restyle(PKDrawing(strokes: strokes), dirty: dirty.isEmpty ? nil : dirty)
    }

    private func styled(_ s: PKStroke, _ t: ToolSettings) -> [PKStroke] {
        if t.kind == .marker {
            let pts = InkStyle.points(s)
            guard let a = pts.first, let b = pts.last else { return [s] }
            let i = InkPages.pageIndex(y: a.y, rects: rects), y = rects[i].minY
            if t.markerText, model.note.pages[i].pdf != nil {
                let lines = TextHighlight.lines(model.note.pages[i], dir: model.dir, from: CGPoint(x: a.x, y: a.y - y), to: CGPoint(x: b.x, y: b.y - y))
                let h = s.path.map { max($0.size.width, $0.size.height) }.max() ?? 20
                if !lines.isEmpty {
                    return lines.map { r in
                        InkStyle.dashed(InkStyle.line(like: s, from: CGPoint(x: r.minX, y: r.midY + y), to: CGPoint(x: r.maxX, y: r.midY + y), scale: r.height * 1.05 / h), style: t.dashStyle)
                    }
                }
            }
            if t.markerStraight {
                var e = b
                if abs(b.y - a.y) < abs(b.x - a.x) * 0.15 { e.y = a.y }
                return [InkStyle.dashed(InkStyle.line(like: s, from: a, to: e), style: t.dashStyle)]
            }
        }
        return [InkStyle.dashed(InkStyle.smooth(s, level: t.kind == .marker ? 0 : t.smoothing), style: t.dashStyle)]
    }

    func pullInk() {
        guard !model.replay, !overlay.dragging else { return }
        model.inkChanged(canvas.drawing, key: model.tools.kind == .eraser ? "erase-\(eraseID)" : nil)
    }

    @objc func undo() { model.undo() }
    @objc func redo() { model.redo() }

    // MARK: Sesle eşleme

    func replayChanged() {
        replayCount = -1
        replayTap.isEnabled = model.replay
        applyTool()
        if model.replay { updateReplay() } else {
            applyingInk = true
            canvas.drawing = model.drawing
            applyingInk = false
        }
    }

    func updateReplay() {
        guard model.replay else { return }
        let n = model.aheadCount
        if n != replayCount {
            replayCount = n
            applyingInk = true
            canvas.drawing = model.replayDrawing()
            applyingInk = false
        }
    }

    @objc private func tappedInk(_ g: UITapGestureRecognizer) {
        let p = g.location(in: canvas), z = canvas.zoomScale
        model.seekToInk(at: CGPoint(x: p.x / z, y: p.y / z))
    }
}

/// PDF içindeki bağlantılar (dijital planlayıcı sekmeleri gibi)
enum PDFLink {
    static func find(_ note: Note, page i: Int, at p: CGPoint, dir: URL) -> String? {
        guard let ref = note.pages[i].pdf else { return nil }
        var out: String?
        PDFCache.withPage(dir.appendingPathComponent(ref.file), ref.index, turn: note.pages[i].turn) { page in
            let q = page.ownPoint(p, width: note.pages[i].pdfW)
            guard let a = page.annotations.last(where: { $0.type == "Link" && $0.bounds.contains(q) }) else { return }
            if let u = a.url ?? (a.action as? PDFActionURL)?.url { out = u.absoluteString; return }
            guard let to = (a.destination ?? (a.action as? PDFActionGoTo)?.destination)?.page, let n = page.document?.index(for: to),
                  let hit = note.pages.first(where: { $0.pdf?.file == ref.file && $0.pdf?.index == n }) else { return }
            out = "page:" + hit.id.uuidString
        }
        return out
    }
}

struct CanvasHost: UIViewControllerRepresentable {
    let model: EditorModel
    func makeUIViewController(context: Context) -> CanvasController { CanvasController(model: model) }
    func updateUIViewController(_ c: CanvasController, context: Context) {}
}
