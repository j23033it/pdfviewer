import SwiftUI
import PDFKit
import PdfShelfCore

struct PageJump {
    let id = UUID()
    let page: Int
    var range: NSRange?
}

final class ReaderPDFView: PDFView {
    var resized: (() -> Void)?
    private var lastSize = CGSize.zero

    override func layoutSubviews() {
        if lastSize != bounds.size {
            lastSize = bounds.size
            resized?()
        }
        super.layoutSubviews()
    }
}

struct PDFKitReaderView: UIViewRepresentable {
    let document: PDFDocument
    let book: BookRecord
    let spread: Bool
    let jump: PageJump?
    let changed: (Int, [Int]) -> Void
    let tapped: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PDFView {
        let view = ReaderPDFView()
        let coordinator = context.coordinator
        view.resized = { [weak view, weak coordinator] in
            guard let view, let coordinator else { return }
            coordinator.restore(view, target: coordinator.pending ?? PageJump(page: coordinator.parent.book.pageIndex))
        }
        view.document = document
        let double = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.doubleTapped))
        double.numberOfTapsRequired = 2
        double.cancelsTouchesInView = false
        double.delegate = coordinator
        view.addGestureRecognizer(double)
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tap(_:)))
        tap.cancelsTouchesInView = false
        tap.require(toFail: double)
        tap.delegate = coordinator
        view.addGestureRecognizer(tap)
        NotificationCenter.default.addObserver(coordinator, selector: #selector(Coordinator.moved(_:)),
                                               name: .PDFViewPageChanged, object: view)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard document.pageCount > 0 else { return }
        let rtl = book.direction == .rightToLeft
        let mode: PDFDisplayMode = spread ? .twoUp : .singlePage
        let configure = c.mode != mode || c.rtl != rtl
        let requested = jump?.id != c.lastJump
        guard configure || requested else { return }
        let index = requested ? (jump?.page ?? book.pageIndex) : book.pageIndex
        c.lastJump = jump?.id
        c.restore(view, target: PageJump(page: index, range: requested ? jump?.range : nil))
        if configure {
            if c.mode != nil { view.usePageViewController(false, withViewOptions: nil) }
            c.mode = mode
            c.rtl = rtl
            view.displayDirection = .horizontal
            view.displayMode = mode
            view.displaysAsBook = spread
            view.displaysRTL = rtl
            view.usePageViewController(true, withViewOptions: [UIPageViewController.OptionsKey.interPageSpacing: 16])
            view.autoScales = true
            view.layoutDocumentView()
        }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PDFKitReaderView
        var mode: PDFDisplayMode?
        var rtl = false
        var lastJump: UUID?
        var pending: PageJump?
        private var hadSelection = false
        private var generation = UUID()
        init(_ parent: PDFKitReaderView) { self.parent = parent }

        func restore(_ view: PDFView, target: PageJump) {
            pending = target
            let token = UUID()
            generation = token
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view, self.generation == token, !view.bounds.isEmpty,
                      let doc = view.document, (0..<doc.pageCount).contains(target.page),
                      let page = doc.page(at: target.page) else { return }
                view.layoutIfNeeded()
                guard self.generation == token else { return }
                view.go(to: page)
                view.highlightedSelections = []
                if let range = target.range, range.location >= 0, NSMaxRange(range) <= page.numberOfCharacters,
                   let selection = page.selection(for: range) {
                    selection.color = UIColor.systemYellow.withAlphaComponent(0.55)
                    view.highlightedSelections = [selection]
                }
                self.scheduleRead(view)
            }
        }

        @objc func moved(_ notification: Notification) {
            if let view = notification.object as? PDFView { scheduleRead(view) }
        }

        private func scheduleRead(_ view: PDFView) {
            let token = generation
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view, self.generation == token, !view.bounds.isEmpty,
                      let doc = view.document, let current = view.currentPage else { return }
                let index = doc.index(for: current)
                guard (0..<doc.pageCount).contains(index) else { return }
                let visible = self.parent.spread
                    ? view.visiblePages.map { doc.index(for: $0) }.filter { (0..<doc.pageCount).contains($0) }
                    : [index]
                let pages = visible.contains(index) ? visible : [index]
                let preferred = self.pending?.page ?? self.parent.book.pageIndex
                if self.pending != nil && !pages.contains(preferred) { return }
                guard let first = pages.first else { return }
                let selected = pages.contains(preferred) ? preferred : first
                self.pending = nil
                self.parent.changed(selected, pages)
            }
        }

        @objc func doubleTapped() {}

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if let tap = gestureRecognizer as? UITapGestureRecognizer, tap.numberOfTapsRequired == 1,
               let view = tap.view as? PDFView {
                hadSelection = view.currentSelection != nil
                return !view.areaOfInterest(for: touch.location(in: view)).contains(.linkArea)
            }
            return true
        }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? PDFView, !hadSelection, view.currentSelection == nil,
                  !view.areaOfInterest(for: gesture.location(in: view)).contains(.linkArea) else { return }
            parent.tapped()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
    }
}
