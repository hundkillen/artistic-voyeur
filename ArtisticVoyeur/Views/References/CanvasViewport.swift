import AppKit
import SwiftUI

/// Zoom and pan for the reference editor's image. Everything on the canvas is drawn through `rect`, so dots and
/// lines keep their size while the image grows.
@MainActor
@Observable
final class CanvasViewport {
    static let maxZoom: CGFloat = 8

    private(set) var zoom: CGFloat = 1
    private var pan: CGSize = .zero
    /// Where the pointer is on the canvas, nil outside it.
    @ObservationIgnored var pointer: CGPoint?
    @ObservationIgnored private(set) var container: CGSize = .zero
    @ObservationIgnored private var imageSize: CGSize = .zero

    var isZoomed: Bool { zoom > 1.001 }

    /// The image's frame on a canvas of this size.
    func rect(image: CGSize, in container: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0, container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let scale = min(container.width / image.width, container.height / image.height) * zoom
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        // The image can't be panned past its own edges.
        let room = CGSize(width: max(0, (size.width - container.width) / 2), height: max(0, (size.height - container.height) / 2))
        let x = min(max(pan.width, -room.width), room.width), y = min(max(pan.height, -room.height), room.height)
        return CGRect(x: (container.width - size.width) / 2 + x, y: (container.height - size.height) / 2 + y,
                      width: size.width, height: size.height)
    }

    func layout(image: CGSize, container: CGSize) {
        imageSize = image
        self.container = container
    }

    /// Zooms and keeps the spot under `anchor` (the pointer, or the middle) where it is.
    func zoom(by factor: CGFloat, at anchor: CGPoint? = nil) {
        let anchor = anchor ?? CGPoint(x: container.width / 2, y: container.height / 2)
        let before = rect(image: imageSize, in: container)
        guard before.width > 0, before.height > 0 else { return }
        let spot = CGPoint(x: (anchor.x - before.minX) / before.width, y: (anchor.y - before.minY) / before.height)
        let old = zoom
        zoom = min(max(zoom * factor, 1), Self.maxZoom)
        let width = before.width * zoom / old, height = before.height * zoom / old
        pan = CGSize(width: anchor.x - spot.x * width - (container.width - width) / 2,
                     height: anchor.y - spot.y * height - (container.height - height) / 2)
        settle()
    }

    func pan(by delta: CGSize) {
        pan = CGSize(width: pan.width + delta.width, height: pan.height + delta.height)
        settle()
    }

    func fit() {
        zoom = 1
        pan = .zero
    }

    /// Stores the pan that is really shown, so scrolling back answers at once.
    private func settle() {
        let shown = rect(image: imageSize, in: container)
        pan = CGSize(width: shown.midX - container.width / 2, height: shown.midY - container.height / 2)
    }
}

/// Connects the sheet to AppKit: follows the main window's size, and turns trackpad and wheel events over the
/// canvas into zoom and pan.
struct EditorWindowBridge: NSViewRepresentable {
    let viewport: CanvasViewport
    let onParentSize: (CGSize) -> Void

    func makeNSView(context: Context) -> BridgeView { BridgeView() }

    func updateNSView(_ view: BridgeView, context: Context) {
        view.viewport = viewport
        view.onParentSize = onParentSize
    }

    static func dismantleNSView(_ view: BridgeView, coordinator: ()) { view.stop() }

    final class BridgeView: NSView {
        weak var viewport: CanvasViewport?
        var onParentSize: ((CGSize) -> Void)?
        private var monitor: Any?
        private weak var parent: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
            }
            // The sheet is attached to its parent just after it gets its window.
            DispatchQueue.main.async { [weak self] in self?.followParent() }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            NotificationCenter.default.removeObserver(self)
            parent = nil
        }

        private func followParent() {
            guard let parent = window?.sheetParent else { return }
            self.parent = parent
            NotificationCenter.default.addObserver(self, selector: #selector(parentResized), name: NSWindow.didResizeNotification, object: parent)
            parentResized()
        }

        @objc private func parentResized() {
            guard let parent else { return }
            onParentSize?(parent.contentLayoutRect.size)
        }

        /// True when the event was used.
        private func handle(_ event: NSEvent) -> Bool {
            guard let viewport, event.window === window, let pointer = viewport.pointer else { return false }
            if event.type == .magnify {
                viewport.zoom(by: 1 + event.magnification, at: pointer)
                return true
            }
            let step: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
            if event.modifierFlags.contains(.command) {
                viewport.zoom(by: exp(event.scrollingDeltaY * step * 0.01), at: pointer)
                return true
            }
            guard viewport.isZoomed else { return false }
            viewport.pan(by: CGSize(width: event.scrollingDeltaX * step, height: event.scrollingDeltaY * step))
            return true
        }
    }
}
