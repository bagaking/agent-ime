import Cocoa

struct CandidateDisplayItem {
    let number: Int
    let primary: String
    let secondary: String?
    let badge: String?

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
    private let layoutDensity: CandidateLayoutDensity

    init(layoutDensity: CandidateLayoutDensity = .compact) {
        self.layoutDensity = layoutDensity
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
        composition: String,
        compositionCursorOffset: Int = Int.max,
        items: [CandidateDisplayItem],
        selectedIndex: Int?,
        defaultCommitIndex: Int?,
        near anchorRect: NSRect,
        onSelectionChanged: @escaping (Int) -> Void,
        onCommit: @escaping (Int) -> Void
    ) {
        guard composition.isEmpty == false else {
            hide()
            return
        }

        panelView.configure(
            composition: composition,
            compositionCursorOffset: compositionCursorOffset,
            items: items,
            layoutDensity: layoutDensity,
            selectedIndex: selectedIndex,
            defaultCommitIndex: defaultCommitIndex,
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
    private struct Metrics {
        let compositionHeight: CGFloat
        let rowHeight: CGFloat
        let verticalPadding: CGFloat
        let horizontalPadding: CGFloat
        let indexWidth: CGFloat
        let secondaryGap: CGFloat
        let minWidth: CGFloat
        let maxWidth: CGFloat
        let cornerRadius: CGFloat
        let compositionFontSize: CGFloat
        let primaryFontSize: CGFloat
        let secondaryFontSize: CGFloat
        let indexFontSize: CGFloat
        let secondaryMaxWidth: CGFloat
        let compositionTextYOffset: CGFloat
        let compositionLabelYOffset: CGFloat
        let rowTextYOffset: CGFloat
        let secondaryTextYOffset: CGFloat
        let rowTextHeight: CGFloat

        static func forDensity(_ density: CandidateLayoutDensity) -> Metrics {
            switch density {
            case .compact:
                return Metrics(
                    compositionHeight: 28,
                    rowHeight: 26,
                    verticalPadding: 4,
                    horizontalPadding: 10,
                    indexWidth: 24,
                    secondaryGap: 10,
                    minWidth: 180,
                    maxWidth: 420,
                    cornerRadius: 7,
                    compositionFontSize: 15,
                    primaryFontSize: 15,
                    secondaryFontSize: 11,
                    indexFontSize: 14,
                    secondaryMaxWidth: 126,
                    compositionTextYOffset: 5,
                    compositionLabelYOffset: 7,
                    rowTextYOffset: 4,
                    secondaryTextYOffset: 6,
                    rowTextHeight: 18
                )
            case .comfortable:
                return Metrics(
                    compositionHeight: 32,
                    rowHeight: 34,
                    verticalPadding: 6,
                    horizontalPadding: 12,
                    indexWidth: 28,
                    secondaryGap: 12,
                    minWidth: 190,
                    maxWidth: 460,
                    cornerRadius: 8,
                    compositionFontSize: 16,
                    primaryFontSize: 17,
                    secondaryFontSize: 12,
                    indexFontSize: 16,
                    secondaryMaxWidth: 150,
                    compositionTextYOffset: 6,
                    compositionLabelYOffset: 9,
                    rowTextYOffset: 6,
                    secondaryTextYOffset: 9,
                    rowTextHeight: 22
                )
            }
        }
    }

    private var metrics = Metrics.forDensity(.compact)
    private var composition = ""
    private var compositionCursorOffset = 0
    private var items: [CandidateDisplayItem] = []
    private var onSelectionChanged: ((Int) -> Void)?
    private var onCommit: ((Int) -> Void)?
    private var defaultCommitIndex: Int?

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
        composition: String,
        compositionCursorOffset: Int,
        items: [CandidateDisplayItem],
        layoutDensity: CandidateLayoutDensity,
        selectedIndex: Int?,
        defaultCommitIndex: Int?,
        onSelectionChanged: @escaping (Int) -> Void,
        onCommit: @escaping (Int) -> Void
    ) {
        self.composition = composition
        self.compositionCursorOffset = min(max(compositionCursorOffset, 0), composition.count)
        self.items = items
        self.metrics = Metrics.forDensity(layoutDensity)
        self.selectedIndex = selectedIndex
        self.defaultCommitIndex = defaultCommitIndex
        self.onSelectionChanged = onSelectionChanged
        self.onCommit = onCommit
        needsDisplay = true
    }

    func preferredSize() -> NSSize {
        let compositionAttributes = textAttributes(font: .systemFont(ofSize: metrics.compositionFontSize, weight: .semibold), color: .labelColor)
        let primaryAttributes = textAttributes(font: .systemFont(ofSize: metrics.primaryFontSize), color: .labelColor)
        let secondaryAttributes = textAttributes(font: .systemFont(ofSize: metrics.secondaryFontSize), color: .secondaryLabelColor)
        let compositionWidth = metrics.horizontalPadding * 2
            + textWidth(composition, attributes: compositionAttributes)
            + 48
        let widest = items.reduce(max(metrics.minWidth, compositionWidth)) { width, item in
            let primaryWidth = textWidth(item.primary, attributes: primaryAttributes)
            let secondaryWidth = item.secondary.map {
                min(textWidth($0, attributes: secondaryAttributes), metrics.secondaryMaxWidth)
            } ?? 0
            let badgeWidth = item.badge.map {
                textWidth($0, attributes: secondaryAttributes) + 12
            } ?? 0
            let rowWidth = metrics.horizontalPadding * 2
                + metrics.indexWidth
                + metrics.secondaryGap
                + primaryWidth
                + secondaryWidth
                + badgeWidth
            return max(width, rowWidth)
        }
        let clampedWidth = min(max(widest, metrics.minWidth), metrics.maxWidth)
        let height = metrics.verticalPadding * 2
            + metrics.compositionHeight
            + CGFloat(items.count) * metrics.rowHeight

        return NSSize(width: ceil(clampedWidth), height: ceil(height))
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        drawBackground()
        drawCompositionBar()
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
            xRadius: metrics.cornerRadius,
            yRadius: metrics.cornerRadius
        )

        NSColor.windowBackgroundColor.withAlphaComponent(0.98).setFill()
        path.fill()
        NSColor.separatorColor.withAlphaComponent(0.7).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    private func drawRow(at index: Int) {
        let item = items[index]
        let effectiveSelected = selectedIndex ?? defaultCommitIndex
        let rowRect = NSRect(
            x: 0,
            y: metrics.verticalPadding + metrics.compositionHeight + CGFloat(index) * metrics.rowHeight,
            width: bounds.width,
            height: metrics.rowHeight
        )
        let selected = effectiveSelected == index

        if selected {
            NSColor.selectedContentBackgroundColor.setFill()
            selectionPath(for: rowRect.insetBy(dx: 0, dy: 0.5), at: index).fill()
        } else if index > 0 {
            NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
            let separator = NSBezierPath()
            separator.move(to: NSPoint(x: metrics.horizontalPadding, y: rowRect.minY))
            separator.line(to: NSPoint(x: bounds.width - metrics.horizontalPadding, y: rowRect.minY))
            separator.lineWidth = 0.5
            separator.stroke()
        }

        let primaryColor: NSColor = selected ? .selectedMenuItemTextColor : .labelColor
        let secondaryColor: NSColor = selected ? .selectedMenuItemTextColor.withAlphaComponent(0.86) : .secondaryLabelColor
        let indexAttributes = textAttributes(font: .systemFont(ofSize: metrics.indexFontSize, weight: .semibold), color: primaryColor)
        let primaryAttributes = textAttributes(font: .systemFont(ofSize: metrics.primaryFontSize), color: primaryColor)
        let secondaryAttributes = textAttributes(font: .systemFont(ofSize: metrics.secondaryFontSize), color: secondaryColor)

        let textY = rowRect.minY + metrics.rowTextYOffset
        let indexRect = NSRect(
            x: metrics.horizontalPadding,
            y: textY,
            width: metrics.indexWidth,
            height: metrics.rowTextHeight
        )
        drawText("\(item.number).", in: indexRect, attributes: indexAttributes)

        let badgeWidth = item.badge.map {
            textWidth($0, attributes: secondaryAttributes) + 12
        } ?? 0
        let badgeRect = NSRect(
            x: bounds.width - metrics.horizontalPadding - badgeWidth,
            y: rowRect.minY + metrics.secondaryTextYOffset - 1,
            width: badgeWidth,
            height: metrics.rowTextHeight
        )
        let secondaryTrailingX = item.badge == nil
            ? bounds.width - metrics.horizontalPadding
            : badgeRect.minX - metrics.secondaryGap
        let secondaryWidth = item.secondary.map {
            min(textWidth($0, attributes: secondaryAttributes), metrics.secondaryMaxWidth)
        } ?? 0
        let secondaryRect = NSRect(
            x: secondaryTrailingX - secondaryWidth,
            y: rowRect.minY + metrics.secondaryTextYOffset,
            width: secondaryWidth,
            height: metrics.rowTextHeight
        )
        let primaryMaxX = item.secondary == nil
            ? bounds.width - metrics.horizontalPadding
            : secondaryRect.minX - metrics.secondaryGap
        let primaryRect = NSRect(
            x: metrics.horizontalPadding + metrics.indexWidth,
            y: textY,
            width: max(20, primaryMaxX - metrics.horizontalPadding - metrics.indexWidth),
            height: metrics.rowTextHeight
        )

        drawText(item.primary, in: primaryRect, attributes: primaryAttributes)
        if let secondary = item.secondary {
            drawText(secondary, in: secondaryRect, attributes: secondaryAttributes)
        }
        if let badge = item.badge {
            drawBadge(badge, in: badgeRect, selected: selected, attributes: secondaryAttributes)
        }
    }

    private func drawBadge(
        _ text: String,
        in rect: NSRect,
        selected: Bool,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let path = NSBezierPath(
            roundedRect: rect.insetBy(dx: 0, dy: 1),
            xRadius: 4,
            yRadius: 4
        )
        if selected {
            NSColor.selectedMenuItemTextColor.withAlphaComponent(0.18).setFill()
        } else {
            NSColor.controlAccentColor.withAlphaComponent(0.14).setFill()
        }
        path.fill()
        drawText(text, in: rect.insetBy(dx: 6, dy: 1), attributes: attributes)
    }

    private func drawCompositionBar() {
        let rowRect = NSRect(
            x: 0,
            y: metrics.verticalPadding,
            width: bounds.width,
            height: metrics.compositionHeight
        )
        let primaryAttributes = textAttributes(
            font: .systemFont(ofSize: metrics.compositionFontSize, weight: .semibold),
            color: .labelColor
        )
        let secondaryAttributes = textAttributes(
            font: .systemFont(ofSize: metrics.secondaryFontSize),
            color: .secondaryLabelColor
        )
        let label = "Enter"
        let labelWidth = textWidth(label, attributes: secondaryAttributes)
        let labelRect = NSRect(
            x: bounds.width - metrics.horizontalPadding - labelWidth,
            y: rowRect.minY + metrics.compositionLabelYOffset,
            width: labelWidth,
            height: 16
        )
        let compositionRect = NSRect(
            x: metrics.horizontalPadding,
            y: rowRect.minY + metrics.compositionTextYOffset,
            width: max(20, labelRect.minX - metrics.horizontalPadding - metrics.secondaryGap),
            height: metrics.rowTextHeight
        )

        drawText(composition, in: compositionRect, attributes: primaryAttributes)
        drawCompositionCursor(in: compositionRect, attributes: primaryAttributes)
        drawText(label, in: labelRect, attributes: secondaryAttributes)

        guard items.isEmpty == false else {
            return
        }

        NSColor.separatorColor.withAlphaComponent(0.55).setStroke()
        let separator = NSBezierPath()
        separator.move(to: NSPoint(x: metrics.horizontalPadding, y: rowRect.maxY))
        separator.line(to: NSPoint(x: bounds.width - metrics.horizontalPadding, y: rowRect.maxY))
        separator.lineWidth = 0.5
        separator.stroke()
    }

    private func drawCompositionCursor(
        in compositionRect: NSRect,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let offset = min(max(compositionCursorOffset, 0), composition.count)
        let cursorIndex = composition.index(composition.startIndex, offsetBy: offset)
        let prefix = String(composition[..<cursorIndex])
        let prefixWidth = textWidth(prefix, attributes: attributes)
        let cursorWidth: CGFloat = 1.5
        let cursorX = min(compositionRect.maxX - cursorWidth, compositionRect.minX + prefixWidth)
        let cursorRect = NSRect(
            x: cursorX,
            y: compositionRect.minY + 1,
            width: cursorWidth,
            height: max(10, compositionRect.height - 2)
        )

        NSColor.controlAccentColor.setFill()
        NSBezierPath(rect: cursorRect).fill()
    }

    private func selectionPath(for rowRect: NSRect, at index: Int) -> NSBezierPath {
        guard items.count == 1 else {
            if index == 0 {
                return NSBezierPath(
                    roundedRect: rowRect,
                    xRadius: metrics.cornerRadius,
                    yRadius: metrics.cornerRadius
                )
            }

            if index == items.count - 1 {
                return NSBezierPath(
                    roundedRect: rowRect,
                    xRadius: metrics.cornerRadius,
                    yRadius: metrics.cornerRadius
                )
            }

            return NSBezierPath(rect: rowRect)
        }

        return NSBezierPath(
            roundedRect: rowRect,
            xRadius: metrics.cornerRadius,
            yRadius: metrics.cornerRadius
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
        let y = point.y - metrics.verticalPadding - metrics.compositionHeight
        guard y >= 0 else {
            return nil
        }

        let index = Int(y / metrics.rowHeight)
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
