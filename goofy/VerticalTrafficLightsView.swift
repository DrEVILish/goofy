//
//  VerticalTrafficLightsView.swift
//  goofy
//
//  Classic iTunes-style vertically arranged macOS window control buttons.
//

import Cocoa

final class VerticalTrafficLightsView: NSView {
    static let viewWidth: CGFloat = 36
    static let viewHeight: CGFloat = 52
    private static let buttonDiameter: CGFloat = 12
    private static let buttonX: CGFloat = 12
    private static let buttonYs: [CGFloat] = [7, 22, 37]

    enum ButtonKind: CaseIterable {
        case close
        case minimize
        case zoom
    }

    final class TrafficLightButton: NSButton {
        let kind: ButtonKind
        var showsGlyph = false {
            didSet {
                if oldValue != showsGlyph { needsDisplay = true }
            }
        }
        var isOptionPressed = false {
            didSet {
                if oldValue != isOptionPressed { needsDisplay = true }
            }
        }
        var isWindowActive = true {
            didSet {
                if oldValue != isWindowActive { needsDisplay = true }
            }
        }
        var isDarkSurface = false {
            didSet {
                if oldValue != isDarkSurface { needsDisplay = true }
            }
        }

        override var isHighlighted: Bool {
            didSet {
                if oldValue != isHighlighted { needsDisplay = true }
            }
        }

        override var mouseDownCanMoveWindow: Bool { false }

        init(kind: ButtonKind, frame: NSRect, target: AnyObject?, action: Selector?) {
            self.kind = kind
            super.init(frame: frame)
            title = ""
            isBordered = false
            setButtonType(.momentaryChange)
            focusRingType = .none
            self.target = target
            self.action = action
            setAccessibilityRole(.button)
            switch kind {
            case .close:
                setAccessibilityLabel("Close")
            case .minimize:
                setAccessibilityLabel("Minimize")
            case .zoom:
                setAccessibilityLabel("Full Screen")
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func draw(_ dirtyRect: NSRect) {
            let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
            let path = NSBezierPath(ovalIn: rect)

            let fillColor: NSColor
            let strokeColor: NSColor
            if !isWindowActive && !showsGlyph {
                if isDarkSurface {
                    fillColor = NSColor(srgbRed: 0.35, green: 0.35, blue: 0.36, alpha: 1.0)
                    strokeColor = NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.08)
                } else {
                    fillColor = NSColor(srgbRed: 0.80, green: 0.80, blue: 0.81, alpha: 1.0)
                    strokeColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.12)
                }
            } else {
                switch kind {
                case .close:
                    fillColor =
                        isHighlighted
                        ? NSColor(srgbRed: 224 / 255, green: 68 / 255, blue: 62 / 255, alpha: 1.0)
                        : NSColor(srgbRed: 255 / 255, green: 95 / 255, blue: 87 / 255, alpha: 1.0)
                    strokeColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.18)
                case .minimize:
                    fillColor =
                        isHighlighted
                        ? NSColor(srgbRed: 223 / 255, green: 160 / 255, blue: 35 / 255, alpha: 1.0)
                        : NSColor(srgbRed: 254 / 255, green: 188 / 255, blue: 46 / 255, alpha: 1.0)
                    strokeColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.18)
                case .zoom:
                    fillColor =
                        isHighlighted
                        ? NSColor(srgbRed: 31 / 255, green: 166 / 255, blue: 52 / 255, alpha: 1.0)
                        : NSColor(srgbRed: 40 / 255, green: 200 / 255, blue: 64 / 255, alpha: 1.0)
                    strokeColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.18)
                }
            }

            fillColor.setFill()
            path.fill()
            path.lineWidth = 0.5
            strokeColor.setStroke()
            path.stroke()

            if showsGlyph {
                drawGlyph(in: bounds)
            }
        }

        private func drawGlyph(in bounds: NSRect) {
            let cx = bounds.midX
            let cy = bounds.midY

            switch kind {
            case .close:
                let glyph = NSBezierPath()
                let d: CGFloat = 2.5
                glyph.move(to: NSPoint(x: cx - d, y: cy - d))
                glyph.line(to: NSPoint(x: cx + d, y: cy + d))
                glyph.move(to: NSPoint(x: cx + d, y: cy - d))
                glyph.line(to: NSPoint(x: cx - d, y: cy + d))
                glyph.lineWidth = 1.2
                glyph.lineCapStyle = .round
                NSColor(srgbRed: 77 / 255, green: 0.0, blue: 0.0, alpha: 0.85).setStroke()
                glyph.stroke()

            case .minimize:
                let glyph = NSBezierPath()
                let halfW: CGFloat = 3.2
                glyph.move(to: NSPoint(x: cx - halfW, y: cy))
                glyph.line(to: NSPoint(x: cx + halfW, y: cy))
                glyph.lineWidth = 1.2
                glyph.lineCapStyle = .round
                NSColor(srgbRed: 153 / 255, green: 87 / 255, blue: 0.0, alpha: 0.85).setStroke()
                glyph.stroke()

            case .zoom:
                let glyphColor = NSColor(srgbRed: 0.0, green: 101 / 255, blue: 0.0, alpha: 0.85)
                if isOptionPressed {
                    let glyph = NSBezierPath()
                    let d: CGFloat = 3.0
                    glyph.move(to: NSPoint(x: cx - d, y: cy))
                    glyph.line(to: NSPoint(x: cx + d, y: cy))
                    glyph.move(to: NSPoint(x: cx, y: cy - d))
                    glyph.line(to: NSPoint(x: cx, y: cy + d))
                    glyph.lineWidth = 1.2
                    glyph.lineCapStyle = .round
                    glyphColor.setStroke()
                    glyph.stroke()
                } else {
                    glyphColor.setFill()
                    let topLeft = NSBezierPath()
                    topLeft.move(to: NSPoint(x: cx - 3.0, y: cy - 3.0))
                    topLeft.line(to: NSPoint(x: cx + 1.0, y: cy - 3.0))
                    topLeft.line(to: NSPoint(x: cx - 3.0, y: cy + 1.0))
                    topLeft.close()
                    topLeft.fill()

                    let bottomRight = NSBezierPath()
                    bottomRight.move(to: NSPoint(x: cx + 3.0, y: cy + 3.0))
                    bottomRight.line(to: NSPoint(x: cx - 1.0, y: cy + 3.0))
                    bottomRight.line(to: NSPoint(x: cx + 3.0, y: cy - 1.0))
                    bottomRight.close()
                    bottomRight.fill()
                }
            }
        }
    }

    private(set) var closeButton: TrafficLightButton!
    private(set) var minimizeButton: TrafficLightButton!
    private(set) var zoomButton: TrafficLightButton!

    var isDarkSurface: Bool = false {
        didSet {
            guard oldValue != isDarkSurface else { return }
            updateButtonAppearance()
        }
    }

    private var isHovering = false
    private var isOptionPressed = false
    private var isWindowActive = true
    private var trackingArea: NSTrackingArea?
    nonisolated(unsafe) private var flagsMonitor: Any?
    private weak var observedWindow: NSWindow?

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.viewWidth, height: Self.viewHeight)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupButtons()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let monitor = flagsMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private var allButtons: [TrafficLightButton] {
        [closeButton, minimizeButton, zoomButton]
    }

    private func setupButtons() {
        let size = Self.buttonDiameter
        closeButton = TrafficLightButton(
            kind: .close,
            frame: NSRect(x: Self.buttonX, y: Self.buttonYs[0], width: size, height: size),
            target: self,
            action: #selector(handleClose(_:))
        )
        minimizeButton = TrafficLightButton(
            kind: .minimize,
            frame: NSRect(x: Self.buttonX, y: Self.buttonYs[1], width: size, height: size),
            target: self,
            action: #selector(handleMinimize(_:))
        )
        zoomButton = TrafficLightButton(
            kind: .zoom,
            frame: NSRect(x: Self.buttonX, y: Self.buttonYs[2], width: size, height: size),
            target: self,
            action: #selector(handleZoom(_:))
        )

        for button in allButtons {
            addSubview(button)
        }
        updateButtonAppearance()
    }

    private func updateButtonAppearance() {
        for button in allButtons {
            button.showsGlyph = isHovering
            button.isOptionPressed = isOptionPressed
            button.isWindowActive = isWindowActive
            button.isDarkSurface = isDarkSurface
        }
    }

    private func installFlagsMonitor() {
        guard flagsMonitor == nil else { return }
        isOptionPressed = NSEvent.modifierFlags.contains(.option)
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) {
            [weak self] event in
            guard let self else { return event }
            let pressed = event.modifierFlags.contains(.option)
            if pressed != self.isOptionPressed {
                self.isOptionPressed = pressed
                self.updateButtonAppearance()
            }
            return event
        }
    }

    private func removeFlagsMonitor() {
        if let monitor = flagsMonitor {
            NSEvent.removeMonitor(monitor)
            flagsMonitor = nil
        }
        isOptionPressed = false
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: NSRect(x: 6, y: 2, width: 24, height: 48),
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovering = true
        installFlagsMonitor()
        updateButtonAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovering = false
        removeFlagsMonitor()
        updateButtonAppearance()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let oldWindow = observedWindow {
            NotificationCenter.default.removeObserver(
                self, name: NSWindow.didBecomeMainNotification, object: oldWindow)
            NotificationCenter.default.removeObserver(
                self, name: NSWindow.didResignMainNotification, object: oldWindow)
            NotificationCenter.default.removeObserver(
                self, name: NSWindow.didBecomeKeyNotification, object: oldWindow)
            NotificationCenter.default.removeObserver(
                self, name: NSWindow.didResignKeyNotification, object: oldWindow)
            observedWindow = nil
        }
        if newWindow == nil {
            removeFlagsMonitor()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        observedWindow = window
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(windowActiveStateDidChange(_:)),
            name: NSWindow.didBecomeMainNotification, object: window)
        center.addObserver(
            self, selector: #selector(windowActiveStateDidChange(_:)),
            name: NSWindow.didResignMainNotification, object: window)
        center.addObserver(
            self, selector: #selector(windowActiveStateDidChange(_:)),
            name: NSWindow.didBecomeKeyNotification, object: window)
        center.addObserver(
            self, selector: #selector(windowActiveStateDidChange(_:)),
            name: NSWindow.didResignKeyNotification, object: window)
        isWindowActive = window.isMainWindow || window.isKeyWindow
        updateButtonAppearance()
    }

    @objc private func windowActiveStateDidChange(_ notification: Notification) {
        guard let window else { return }
        isWindowActive = window.isMainWindow || window.isKeyWindow
        updateButtonAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.performZoom(self)
        } else {
            window?.performDrag(with: event)
        }
    }

    @objc private func handleClose(_ sender: Any?) {
        window?.performClose(sender)
    }

    @objc private func handleMinimize(_ sender: Any?) {
        window?.performMiniaturize(sender)
    }

    @objc private func handleZoom(_ sender: Any?) {
        let optionHeld =
            NSApp.currentEvent?.modifierFlags.contains(.option) == true || isOptionPressed
        if optionHeld {
            window?.performZoom(sender)
        } else {
            window?.toggleFullScreen(sender)
        }
    }

    static func hideStandardTrafficLights(in window: NSWindow) {
        for buttonType: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(buttonType)?.isHidden = true
        }
    }
}
