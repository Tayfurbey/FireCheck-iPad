import PencilKit
import UIKit

/// Yakın yazma: sayfanın küçük bir kutusu altta büyütülür; satır sonuna gelince kutu kendiliğinden ilerler.
final class ZoomPanel: UIView, PKCanvasViewDelegate {
    private let model: EditorModel
    private let canvas = NoteCanvas()
    private let paper = UIImageView()
    private let bar = UIStackView()
    private var box = CGRect(x: 0, y: 0, width: 320, height: 100)
    private var timer: Timer?
    private var syncing = false

    init(model: EditorModel) {
        self.model = model
        super.init(frame: .zero)
        accessibilityIdentifier = "zoomPanel"
        backgroundColor = .systemBackground
        layer.cornerRadius = 12
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 12
        canvas.delegate = self
        canvas.isScrollEnabled = false
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.clipsToBounds = true
        canvas.pinchGestureRecognizer?.isEnabled = false
        addSubview(paper)
        addSubview(canvas)
        bar.distribution = .fillEqually
        addSubview(bar)
        button("minus.magnifyingglass", "Kutuyu büyüt") { [weak self] in self?.resize(1.2) }
        button("plus.magnifyingglass", "Kutuyu küçült") { [weak self] in self?.resize(1 / 1.2) }
        button("arrow.left", "Sola") { [weak self] in self?.advance(-0.5) }
        button("arrow.right", "Sağa") { [weak self] in self?.advance(0.5) }
        button("return.left", "Sonraki satır") { [weak self] in self?.newline() }
        button("xmark", "Yakın yazmayı kapat") { [weak self] in self?.model.zoomPanel = false }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func button(_ icon: String, _ label: String, _ act: @escaping () -> Void) {
        let b = UIButton(type: .system, primaryAction: UIAction { _ in act() })
        b.setImage(UIImage(systemName: icon), for: .normal)
        b.accessibilityLabel = label
        bar.addArrangedSubview(b)
    }

    func layoutPanel(in v: UIView) {
        let w = min(v.bounds.width - 24, 900), h: CGFloat = 270
        frame = CGRect(x: (v.bounds.width - w) / 2, y: v.bounds.height - h - max(12, v.safeAreaInsets.bottom), width: w, height: h)
        bar.frame = CGRect(x: 8, y: 0, width: w - 16, height: 44)
        canvas.frame = CGRect(x: 0, y: 44, width: w, height: h - 44)
        paper.frame = canvas.frame
        applyTool()
        show()
    }

    func applyTool() {
        canvas.tool = model.tools.pkTool()
        canvas.drawingPolicy = model.tools.fingerDraws ? .anyInput : .pencilOnly
        canvas.drawingGestureRecognizer.isEnabled = !model.readOnly && !model.replay && (model.tools.kind.isInk || model.tools.kind == .eraser)
    }

    private var page: CGRect { model.cachedRects[InkPages.pageIndex(y: box.midY, rects: model.cachedRects)] }

    func move(to p: CGPoint) {
        box.origin = CGPoint(x: p.x - box.width / 2, y: p.y - box.height / 2)
        show()
    }
    private func resize(_ k: CGFloat) {
        box.size.width = min(700, max(140, box.width * k))
        show()
    }
    private func advance(_ k: CGFloat) {
        let pg = page
        if k > 0, box.maxX >= pg.maxX - 4 { newline(); return }
        box.origin.x += box.width * k
        show()
    }
    private func newline() {
        let i = InkPages.pageIndex(y: box.midY, rects: model.cachedRects)
        box.origin.x = page.minX + 30
        box.origin.y += model.note.pages[i].style == .narrow ? 24 : 32
        show()
    }

    private func show() {
        guard canvas.bounds.width > 0 else { return }
        box.size.height = box.width * canvas.bounds.height / canvas.bounds.width
        let pg = page
        box.origin.x = min(max(pg.minX, box.minX), max(pg.minX, pg.maxX - box.width))
        box.origin.y = max(0, box.minY)
        let z = canvas.bounds.width / box.width, size = model.note.docSize
        canvas.minimumZoomScale = z
        canvas.maximumZoomScale = z
        canvas.zoomScale = z
        canvas.overrideUserInterfaceStyle = model.note.inkStyle
        canvas.contentSize = CGSize(width: size.width * z, height: size.height * z)
        canvas.contentOffset = CGPoint(x: box.minX * z, y: box.minY * z)
        sync()
        drawPaper(z)
        model.controller?.overlay.showZoomBox(box)
        model.controller?.reveal(box)
    }

    private func drawPaper(_ z: CGFloat) {
        let note = model.note, rects = model.cachedRects
        let theme = note.effectivePDFTheme
        paper.image = UIGraphicsImageRenderer(size: canvas.bounds.size).image { c in
            UIColor.secondarySystemBackground.setFill()
            c.fill(canvas.bounds)
            c.cgContext.scaleBy(x: z, y: z)
            c.cgContext.translateBy(x: -box.minX, y: -box.minY)
            if let range = InkPages.pageRange(yMin: box.minY, yMax: box.maxY, rects: rects) {
                for i in range where rects[i].intersects(box) {
                    let r = rects[i], p = note.pages[i]
                    let paperColor = note.effectivePaperColor(for: p)
                    let itemPaper: PaperColor = p.pdf == nil ? paperColor : (theme == .dark ? .dark : .white)
                    c.cgContext.saveGState()
                    c.cgContext.translateBy(x: r.minX, y: r.minY)
                    PaperRenderer.drawPaper(p, color: paperColor, pdfTheme: theme, dir: model.dir, in: c.cgContext)
                    for it in note.items where it.pageID == p.id {
                        PaperRenderer.drawItem(it, paper: itemPaper, scale: note.scale(on: it.pageID), dir: model.dir, ctx: c.cgContext)
                    }
                    c.cgContext.restoreGState()
                }
            }
        }
    }

    /// Ana tuvaldeki çizimi buraya alır
    func sync() {
        guard canvas.drawing != model.drawing else { return }
        syncing = true
        canvas.drawing = model.drawing
        syncing = false
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { timer?.invalidate() }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !syncing, let c = model.controller else { return }
        let before = model.cachedStrokes.count
        model.inkChanged(canvas.drawing)
        guard model.cachedStrokes.count != before || canvas.drawing != model.drawing else { return }
        c.showInk()
        guard model.cachedStrokes.count == before + 1, let s = model.cachedStrokes.last else { return }
        c.finished(s, held: 0)
        if model.tools.kind.isInk, s.renderBounds.maxX > box.minX + box.width * 0.8 {
            timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.advance(0.5) }
            }
        }
    }
}
