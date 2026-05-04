import Cocoa

struct CandidateDisplayItem {
    let number: Int
    let primary: String
    let secondary: String?

    var displayText: String {
        if let secondary, secondary.isEmpty == false {
            return "\(number). \(primary)  \(secondary)"
        }

        return "\(number). \(primary)"
    }
}

final class CandidatePanel {
    private let panel: NSPanel
    private let panelView = CandidatePanelView()

    init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 42),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = panelView
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.acceptsMouseMovedEvents = true
    }

    func show(
        items: [CandidateDisplayItem],
        selectedIndex: Int?,
        near anchorRect: NSRect,
        onSelectionChanged: @escaping (Int) -> Void,
        onCommit: @escaping (Int) -> Void
    ) {
        guard items.isEmpty == false else {
            hide()
            return
        }

        panelView.configure(
            items: items,
            selectedIndex: selectedIndex,
            onSelectionChanged: onSelectionChanged,
            onCommit: onCommit
        )

        let size = panelView.preferredSize()
        panelView.frame = NSRect(origin: .zero, size: size)
        panel.setFrame(frame(for: size, near: anchorRect), display: true)
        panel.orderFrontRegardless()
    }

    func setSelectedIndex(_ index: Int?) {
        panelView.selectedIndex = index
    }

    func setWindowLevel(_ level: CGWindowLevel) {
        panel.level = NSWindow.Level(rawValue: Int(level) + 1)
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func frame(for size: NSSize, near anchorRect: NSRect) -> NSRect {
        let visibleFrame = screen(for: anchorRect)?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let gap: CGFloat = 4
        var origin = NSPoint(
            x: anchorRect.minX,
            y: anchorRect.minY - size.height - gap
        )

        if origin.y < visibleFrame.minY {
            origin.y = anchorRect.maxY + gap
        }

        origin.x = min(max(origin.x, visibleFrame.minX + gap), visibleFrame.maxX - size.width - gap)
        origin.y = min(max(origin.y, visibleFrame.minY + gap), visibleFrame.maxY - size.height - gap)

        return NSRect(origin: origin, size: size)
    }

    private func screen(for rect: NSRect) -> NSScreen? {
        NSScreen.screens.first { screen in
            screen.frame.intersects(rect)
        }
    }
}

private final class CandidatePanelView: NSView {
    private enum Metrics {
        static let rowHeight: CGFloat = 34
        static let verticalPadding: CGFloat = 6
        static let horizontalPadding: CGFloat = 12
        static let indexWidth: CGFloat = 28
        static let secondaryGap: CGFloat = 12
        static let minWidth: CGFloat = 190
        static let maxWidth: CGFloat = 460
        static let cornerRadius: CGFloat = 8
    }

    private var items: [CandidateDisplayItem] = []
    private var onSelectionChanged: ((Int) -> Void)?
    private var onCommit: ((Int) -> Void)?

    var selectedIndex: Int? {
        didSet {
            needsDisplay = true
        }
    }

    override var isFlipped: Bool {
        true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    func configure(
        items: [CandidateDisplayItem],
        selectedIndex: Int?,
        onSelectionChanged: @escaping (Int) -> Void,
        onCommit: @escaping (Int) -> Void
    ) {
        self.items = items
        self.selectedIndex = selectedIndex
        self.onSelectionChanged = onSelectionChanged
        self.onCommit = onCommit
        needsDisplay = true
    }

    func preferredSize() -> NSSize {
        let primaryAttributes = textAttributes(font: .systemFont(ofSize: 17), color: .labelColor)
        let secondaryAttributes = textAttributes(font: .systemFont(ofSize: 12), color: .secondaryLabelColor)
        let widest = items.reduce(Metrics.minWidth) { width, item in
            let primaryWidth = textWidth(item.primary, attributes: primaryAttributes)
            let secondaryWidth = item.secondary.map {
                min(textWidth($0, attributes: secondaryAttributes), 150)
            } ?? 0
            let rowWidth = Metrics.horizontalPadding * 2
                + Metrics.indexWidth
                + Metrics.secondaryGap
                + primaryWidth
                + secondaryWidth
            return max(width, rowWidth)
        }
        let clampedWidth = min(max(widest, Metrics.minWidth), Metrics.maxWidth)
        let height = Metrics.verticalPadding * 2 + CGFloat(items.count) * Metrics.rowHeight

        return NSSize(width: ceil(clampedWidth), height: ceil(height))
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        drawBackground()
        for index in items.indices {
            drawRow(at: index)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        updateSelection(from: event)
    }

    override func mouseDragged(with event: NSEvent) {
        updateSelection(from: event)
    }

    override func mouseDown(with event: NSEvent) {
        guard let index = rowIndex(for: convert(event.locationInWindow, from: nil)) else {
            return
        }

        selectedIndex = index
        onSelectionChanged?(index)
        onCommit?(index)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    private func drawBackground() {
        let bounds = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(
            roundedRect: bounds,
            xRadius: Metrics.cornerRadius,
            yRadius: Metrics.cornerRadius
        )

        NSColor.windowBackgroundColor.withAlphaComponent(0.98).setFill()
        path.fill()
        NSColor.separatorColor.withAlphaComponent(0.7).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    private func drawRow(at index: Int) {
        let item = items[index]
        let rowRect = NSRect(
            x: 0,
            y: Metrics.verticalPadding + CGFloat(index) * Metrics.rowHeight,
            width: bounds.width,
            height: Metrics.rowHeight
        )
        let selected = selectedIndex == index

        if selected {
            NSColor.selectedContentBackgroundColor.setFill()
            selectionPath(for: rowRect.insetBy(dx: 0, dy: 0.5), at: index).fill()
        } else if index > 0 {
            NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
            let separator = NSBezierPath()
            separator.move(to: NSPoint(x: Metrics.horizontalPadding, y: rowRect.minY))
            separator.line(to: NSPoint(x: bounds.width - Metrics.horizontalPadding, y: rowRect.minY))
            separator.lineWidth = 0.5
            separator.stroke()
        }

        let primaryColor: NSColor = selected ? .selectedMenuItemTextColor : .labelColor
        let secondaryColor: NSColor = selected ? .selectedMenuItemTextColor.withAlphaComponent(0.86) : .secondaryLabelColor
        let indexAttributes = textAttributes(font: .systemFont(ofSize: 16, weight: .semibold), color: primaryColor)
        let primaryAttributes = textAttributes(font: .systemFont(ofSize: 17), color: primaryColor)
        let secondaryAttributes = textAttributes(font: .systemFont(ofSize: 12), color: secondaryColor)

        let textY = rowRect.minY + 6
        let indexRect = NSRect(
            x: Metrics.horizontalPadding,
            y: textY,
            width: Metrics.indexWidth,
            height: 22
        )
        drawText("\(item.number).", in: indexRect, attributes: indexAttributes)

        let secondaryWidth = item.secondary.map {
            min(textWidth($0, attributes: secondaryAttributes), 150)
        } ?? 0
        let secondaryRect = NSRect(
            x: bounds.width - Metrics.horizontalPadding - secondaryWidth,
            y: rowRect.minY + 9,
            width: secondaryWidth,
            height: 18
        )
        let primaryMaxX = item.secondary == nil
            ? bounds.width - Metrics.horizontalPadding
            : secondaryRect.minX - Metrics.secondaryGap
        let primaryRect = NSRect(
            x: Metrics.horizontalPadding + Metrics.indexWidth,
            y: textY,
            width: max(20, primaryMaxX - Metrics.horizontalPadding - Metrics.indexWidth),
            height: 22
        )

        drawText(item.primary, in: primaryRect, attributes: primaryAttributes)
        if let secondary = item.secondary {
            drawText(secondary, in: secondaryRect, attributes: secondaryAttributes)
        }
    }

    private func selectionPath(for rowRect: NSRect, at index: Int) -> NSBezierPath {
        guard items.count == 1 else {
            if index == 0 {
                return NSBezierPath(
                    roundedRect: rowRect,
                    xRadius: Metrics.cornerRadius,
                    yRadius: Metrics.cornerRadius
                )
            }

            if index == items.count - 1 {
                return NSBezierPath(
                    roundedRect: rowRect,
                    xRadius: Metrics.cornerRadius,
                    yRadius: Metrics.cornerRadius
                )
            }

            return NSBezierPath(rect: rowRect)
        }

        return NSBezierPath(
            roundedRect: rowRect,
            xRadius: Metrics.cornerRadius,
            yRadius: Metrics.cornerRadius
        )
    }

    private func updateSelection(from event: NSEvent) {
        guard let index = rowIndex(for: convert(event.locationInWindow, from: nil)),
              index != selectedIndex else {
            return
        }

        selectedIndex = index
        onSelectionChanged?(index)
    }

    private func rowIndex(for point: NSPoint) -> Int? {
        let y = point.y - Metrics.verticalPadding
        guard y >= 0 else {
            return nil
        }

        let index = Int(y / Metrics.rowHeight)
        guard items.indices.contains(index) else {
            return nil
        }

        return index
    }

    private func drawText(_ text: String, in rect: NSRect, attributes: [NSAttributedString.Key: Any]) {
        (text as NSString).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: attributes
        )
    }

    private func textWidth(_ text: String, attributes: [NSAttributedString.Key: Any]) -> CGFloat {
        ceil((text as NSString).size(withAttributes: attributes).width)
    }

    private func textAttributes(font: NSFont, color: NSColor) -> [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: {
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                return style
            }(),
        ]
    }
}
