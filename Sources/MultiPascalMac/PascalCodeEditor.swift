// Created by Amirali Yazdani on 10/16/26.
#if canImport(AppKit) && canImport(SwiftUI)
import AppKit
import SwiftUI

/// A native AppKit source editor. The line-number gutter is an NSRulerView
/// attached to the very same NSScrollView as the text view, so its vertical
/// position is driven by the editor's scroll position rather than a separate
/// SwiftUI ScrollView.
struct PascalCodeEditor: NSViewRepresentable {
    @Binding var text: String
    /// Source lines (1-based) that carry a breakpoint; drawn as red dots in the gutter.
    var breakpoints: Set<Int> = []
    /// Lines where a live process is stopped (soft highlight).
    var activeLines: Set<Int> = []
    /// The line to emphasise and keep in view while stepping.
    var focusLine: Int? = nil
    /// The source line associated with the current compiler/runtime diagnostic.
    var diagnosticLine: Int? = nil
    /// Scrolls to and selects a line whenever a new request arrives.
    var revealRequest: LineRevealRequest? = nil
    var editorTheme: MPPreferences.EditorTheme = .xcodeDark
    var editorFontFamily: MPPreferences.EditorFontFamily = .sfMono
    var editorFontSize: Double = MPPreferences.defaultEditorFontSize
    /// Called with a 1-based line number when the gutter is clicked.
    var onToggleBreakpoint: (Int) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView(frame: .zero)
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false

        let textView = PascalNSTextView(
            frame: NSRect(x: 0, y: 0, width: 900, height: 600)
        )
        // Accessing `layoutManager` lazily sets up AppKit's properly-wired TextKit 1
        // stack so the ruler's line-fragment geometry works across macOS versions.
        _ = textView.layoutManager
        textView.delegate = context.coordinator
        textView.string = text
        textView.editorTheme = editorTheme
        textView.editorFontFamily = editorFontFamily
        textView.editorFontSize = CGFloat(editorFontSize)
        textView.applyEditorTheme()
        // Keep the theme's solid editor surface and insertion color; do not
        // replace them with AppKit's dynamic default text/background colors.
        textView.drawsBackground = true
        textView.isRichText = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width, .height]
        if let container = textView.textContainer {
            container.widthTracksTextView = false
            container.containerSize = NSSize(width: CGFloat(1600), height: CGFloat.greatestFiniteMagnitude)
            container.lineFragmentPadding = 0
        }

        textView.refreshSyntaxHighlighting()
        if let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
        }
        textView.sizeToFit()
        scrollView.documentView = textView
        let clipView = scrollView.contentView
        clipView.postsBoundsChangedNotifications = true
        context.coordinator.scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: clipView,
            queue: .main
        ) { [weak scrollView] _ in
            // This observer is explicitly delivered on the main queue. Tell
            // Swift 6 that the AppKit operation is safe on the main actor.
            MainActor.assumeIsolated {
                scrollView?.verticalRulerView?.needsDisplay = true
            }
        }

        let ruler = PascalLineNumberRuler(textView: textView, scrollView: scrollView)
        ruler.editorTheme = editorTheme
        ruler.breakpoints = breakpoints
        ruler.focusLine = focusLine
        ruler.diagnosticLine = diagnosticLine
        context.coordinator.lastRevealID = revealRequest?.id
        ruler.onToggleBreakpoint = onToggleBreakpoint
        textView.activeLines = activeLines
        textView.focusLine = focusLine
        textView.diagnosticLine = diagnosticLine
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        context.coordinator.ruler = ruler
        ruler.refreshLineCount()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? PascalNSTextView else { return }
        context.coordinator.parent = self
        let themeChanged = textView.editorTheme != editorTheme
        let fontChanged = textView.editorFontFamily != editorFontFamily
            || abs(textView.editorFontSize - CGFloat(editorFontSize)) > 0.01
        if themeChanged || fontChanged {
            textView.editorTheme = editorTheme
            textView.editorFontFamily = editorFontFamily
            textView.editorFontSize = CGFloat(editorFontSize)
            textView.applyEditorTheme()
            if let ruler = scrollView.verticalRulerView as? PascalLineNumberRuler {
                ruler.editorTheme = editorTheme
                ruler.needsDisplay = true
            }
        }
        if textView.string != text {
            let selection = textView.selectedRanges
            textView.string = text
            textView.refreshSyntaxHighlighting()
            // Preserve the caret/selection as much as possible during external updates.
            textView.selectedRanges = selection.map { range in
                let safeLocation = min(range.rangeValue.location, (text as NSString).length)
                let safeLength = min(range.rangeValue.length, (text as NSString).length - safeLocation)
                return NSValue(range: NSRange(location: safeLocation, length: safeLength))
            }
        }
        let contentSize = scrollView.contentSize
        if contentSize.width > 0 || contentSize.height > 0 {
            textView.minSize = contentSize
            if let container = textView.textContainer {
                textView.layoutManager?.ensureLayout(for: container)
                let used = textView.layoutManager?.usedRect(for: container) ?? .zero
                let targetWidth = max(contentSize.width, used.width + textView.textContainerInset.width * 2 + 24)
                let targetHeight = max(contentSize.height, used.height + textView.textContainerInset.height * 2 + 24)
                if abs(textView.frame.width - targetWidth) > 1 || abs(textView.frame.height - targetHeight) > 1 {
                    textView.setFrameSize(NSSize(width: targetWidth, height: targetHeight))
                }
            }
        }
        (scrollView.verticalRulerView as? PascalLineNumberRuler)?.refreshLineCount()

        // Debugger markers: only redraw when something actually changed.
        textView.activeLines = activeLines
        textView.focusLine = focusLine
        textView.diagnosticLine = diagnosticLine
        if let ruler = scrollView.verticalRulerView as? PascalLineNumberRuler {
            ruler.onToggleBreakpoint = onToggleBreakpoint
            ruler.update(breakpoints: breakpoints, focusLine: focusLine, diagnosticLine: diagnosticLine)
        }
        if let focusLine, focusLine != context.coordinator.lastFocusLine {
            textView.show(line: focusLine, select: false)
        }
        context.coordinator.lastFocusLine = focusLine
        if let diagnosticLine, diagnosticLine != context.coordinator.lastDiagnosticLine {
            textView.show(line: diagnosticLine, select: false)
        }
        context.coordinator.lastDiagnosticLine = diagnosticLine
        if let request = revealRequest, request.id != context.coordinator.lastRevealID {
            context.coordinator.lastRevealID = request.id
            textView.show(line: request.line, select: true)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PascalCodeEditor
        fileprivate weak var ruler: PascalLineNumberRuler?
        var scrollObserver: NSObjectProtocol?
        var lastFocusLine: Int?
        var lastDiagnosticLine: Int?
        var lastRevealID: UUID?

        init(_ parent: PascalCodeEditor) { self.parent = parent }

        deinit {
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? PascalNSTextView else { return }
            parent.text = textView.string
            textView.refreshSyntaxHighlighting()
            ruler?.refreshLineCount()
        }
    }
}

private final class PascalNSTextView: NSTextView {
    /// Retains the explicit TextKit 1 storage when constructed via `init(frame:textContainer:)`.
    var ownedTextStorage: NSTextStorage?
    var editorTheme: MPPreferences.EditorTheme = .xcodeDark
    var editorFontFamily: MPPreferences.EditorFontFamily = .sfMono
    var editorFontSize: CGFloat = CGFloat(MPPreferences.defaultEditorFontSize)
    var editorPalette: MPCodePalette { MPCodePalette(theme: editorTheme) }
    var configuredCodeFont: NSFont {
        NSFont(name: editorFontFamily.postScriptName, size: editorFontSize)
            ?? NSFont.monospacedSystemFont(ofSize: editorFontSize, weight: .regular)
    }

    func applyEditorTheme() {
        let palette = editorPalette
        backgroundColor = palette.background
        font = configuredCodeFont
        textColor = palette.foreground
        insertionPointColor = palette.keyword
        drawsBackground = true
        refreshSyntaxHighlighting()
        needsDisplay = true
    }

    /// Lines where some live process is stopped (soft tint).
    var activeLines: Set<Int> = [] {
        didSet { if oldValue != activeLines { needsDisplay = true } }
    }
    /// The emphasised line (stronger tint).
    var focusLine: Int? {
        didSet { if oldValue != focusLine { needsDisplay = true } }
    }
    /// The line currently reported by the compiler/runtime. Kept separate from the
    /// debugger focus so diagnostics cannot be mistaken for a paused process.
    var diagnosticLine: Int? {
        didSet { if oldValue != diagnosticLine { needsDisplay = true } }
    }

    /// The character range of a 1-based line, including its line break.
    private func range(ofLine line: Int) -> NSRange? {
        let source = string as NSString
        guard line >= 1 else { return nil }
        if source.length == 0 { return line == 1 ? NSRange(location: 0, length: 0) : nil }
        var lineStart = 0
        var current = 1
        while lineStart < source.length {
            var lineEnd = 0
            source.getLineStart(nil, end: &lineEnd, contentsEnd: nil,
                                for: NSRange(location: lineStart, length: 0))
            if current == line { return NSRange(location: lineStart, length: max(0, lineEnd - lineStart)) }
            if lineEnd <= lineStart { break }
            lineStart = lineEnd
            current += 1
        }
        return nil
    }

    /// Scrolls a line into view, optionally selecting it and taking keyboard focus.
    func show(line: Int, select: Bool) {
        // Deferred: this can be called while SwiftUI is updating the view.
        DispatchQueue.main.async { [weak self] in
            guard let self, let lineRange = self.range(ofLine: line) else { return }
            if select {
                self.setSelectedRange(lineRange)
                self.window?.makeFirstResponder(self)
            }
            self.scrollRangeToVisible(lineRange)
        }
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let layoutManager,
              !(activeLines.isEmpty && focusLine == nil && diagnosticLine == nil) else { return }
        var lines = activeLines
        if let focusLine { lines.insert(focusLine) }
        if let diagnosticLine { lines.insert(diagnosticLine) }
        for line in lines {
            guard let lineRange = range(ofLine: line), (string as NSString).length > 0 else { continue }
            let glyphRange = layoutManager.glyphRange(
                forCharacterRange: NSRange(location: lineRange.location, length: max(1, lineRange.length)),
                actualCharacterRange: nil)
            guard glyphRange.location < layoutManager.numberOfGlyphs else { continue }
            let tint: NSColor
            if line == diagnosticLine {
                tint = editorPalette.diagnosticLine.withAlphaComponent(0.16)
            } else if line == focusLine {
                tint = editorPalette.focusLine.withAlphaComponent(0.28)
            } else {
                tint = editorPalette.activeLine.withAlphaComponent(0.12)
            }
            tint.setFill()
            var glyph = glyphRange.location
            let glyphEnd = NSMaxRange(glyphRange)
            while glyph < glyphEnd {
                var fragmentRange = NSRange(location: 0, length: 0)
                var fragment = layoutManager.lineFragmentRect(
                    forGlyphAt: glyph,
                    effectiveRange: &fragmentRange,
                    withoutAdditionalLayout: false
                )
                if fragmentRange.length == 0 { break }
                fragment.origin.x = 0
                fragment.size.width = bounds.width
                fragment.origin.y += textContainerOrigin.y
                if fragment.intersects(rect) {
                    NSBezierPath(rect: fragment).fill()
                }
                glyph = max(glyph + 1, NSMaxRange(fragmentRange))
            }
        }
    }

    /// Lightweight lexical coloring for the MPWin/Pascal dialect. Parsing and
    /// diagnostics remain owned by MPWinCore; this is editor presentation only.
    func refreshSyntaxHighlighting() {
        guard let storage = textStorage else { return }
        let fullRange = NSRange(location: 0, length: (string as NSString).length)
        let codeFont = configuredCodeFont
        let palette = editorPalette
        typingAttributes = [.font: codeFont, .foregroundColor: palette.foreground]
        guard fullRange.length > 0 else { return }

        storage.beginEditing()
        storage.addAttributes([.font: codeFont, .foregroundColor: palette.foreground], range: fullRange)

        func paint(_ pattern: String, color: NSColor,
                   options: NSRegularExpression.Options = []) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            regex.enumerateMatches(in: string, range: fullRange) { match, _, _ in
                if let range = match?.range, range.length > 0 {
                    storage.addAttribute(.foregroundColor, value: color, range: range)
                }
            }
        }

        let words: NSRegularExpression.Options = [.caseInsensitive]
        paint("\\b(program|architecture|const|type|var|shared|procedure|function|begin|end|if|then|else|case|of|while|do|repeat|until|for|to|downto|forall|grouping|fork|join|port|with|array|record|channel|spinlock|integer|real|boolean|char|nil|true|false)\\b",
              color: palette.keyword, options: words)
        paint("\\b(abs|sqr|odd|chr|ord|succ|pred|round|trunc|sin|cos|exp|ln|sqrt|arctan|eof|eoln|read|readln|write|writeln|new|dispose|lock|unlock|duration|seqtime|clock)\\b",
              color: palette.builtin, options: words)
        paint("%[A-Za-z][A-Za-z0-9]*", color: palette.directive, options: [.caseInsensitive])
        paint("\\b[0-9]+(?:\\.[0-9]+)?\\b", color: palette.number)
        paint("'(?:''|[^'])*'", color: palette.string)
        paint("\\{[\\s\\S]*?\\}|\\(\\*[\\s\\S]*?\\*\\)|//[^\\r\\n]*",
              color: palette.comment)
        storage.endEditing()
        typingAttributes = [.font: codeFont, .foregroundColor: palette.foreground]
    }

    override func keyDown(with event: NSEvent) {
        // Standard editor shortcuts are left to AppKit.
        super.keyDown(with: event)
    }
}

struct MPCodePalette {
    let theme: MPPreferences.EditorTheme
    private func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor {
        NSColor(calibratedRed: red, green: green, blue: blue, alpha: 1)
    }
    var isLight: Bool {
        theme == .xcodeLight || theme == .solarizedLight
    }
    var background: NSColor {
        switch theme {
        case .xcodeDark: return color(0.12, 0.13, 0.16)
        case .xcodeLight: return color(0.99, 0.99, 1.00)
        case .midnightGlass: return color(0.08, 0.10, 0.15)
        case .nord: return color(0.18, 0.20, 0.25)
        case .dracula: return color(0.16, 0.16, 0.21)
        case .monokai: return color(0.16, 0.16, 0.14)
        case .solarizedDark: return color(0.00, 0.17, 0.21)
        case .solarizedLight: return color(0.99, 0.96, 0.89)
        }
    }
    var foreground: NSColor {
        switch theme {
        case .xcodeDark: return color(0.88, 0.89, 0.92)
        case .xcodeLight: return color(0.16, 0.17, 0.20)
        case .midnightGlass: return color(0.88, 0.92, 0.97)
        case .nord: return color(0.85, 0.87, 0.91)
        case .dracula: return color(0.97, 0.97, 0.95)
        case .monokai: return color(0.97, 0.96, 0.90)
        case .solarizedDark: return color(0.51, 0.58, 0.59)
        case .solarizedLight: return color(0.39, 0.48, 0.51)
        }
    }
    var keyword: NSColor {
        switch theme {
        case .xcodeDark: return color(0.99, 0.37, 0.64)
        case .xcodeLight: return color(0.61, 0.14, 0.58)
        case .midnightGlass: return color(0.49, 0.72, 1.00)
        case .nord: return color(0.51, 0.63, 0.76)
        case .dracula: return color(1.00, 0.47, 0.78)
        case .monokai: return color(0.98, 0.15, 0.39)
        case .solarizedDark, .solarizedLight: return color(0.52, 0.60, 0.00)
        }
    }
    var builtin: NSColor {
        switch theme {
        case .xcodeDark: return color(0.42, 0.73, 0.98)
        case .xcodeLight: return color(0.11, 0.42, 0.72)
        case .midnightGlass: return color(0.38, 0.86, 0.86)
        case .nord: return color(0.53, 0.75, 0.82)
        case .dracula: return color(0.55, 0.91, 0.99)
        case .monokai: return color(0.40, 0.82, 0.90)
        case .solarizedDark, .solarizedLight: return color(0.15, 0.55, 0.82)
        }
    }
    var directive: NSColor {
        switch theme {
        case .midnightGlass: return color(0.75, 0.58, 0.98)
        case .nord: return color(0.71, 0.56, 0.68)
        case .dracula: return color(0.74, 0.58, 0.98)
        case .monokai: return color(0.68, 0.51, 0.95)
        case .solarizedDark, .solarizedLight: return color(0.83, 0.20, 0.45)
        default: return color(0.83, 0.40, 0.65)
        }
    }
    var number: NSColor {
        switch theme {
        case .midnightGlass: return color(0.98, 0.72, 0.38)
        case .nord: return color(0.71, 0.56, 0.68)
        case .dracula: return color(0.74, 0.58, 0.98)
        case .monokai: return color(0.99, 0.59, 0.25)
        case .solarizedDark, .solarizedLight: return color(0.80, 0.29, 0.09)
        default: return color(0.84, 0.54, 0.22)
        }
    }
    var string: NSColor {
        switch theme {
        case .xcodeDark: return color(0.99, 0.42, 0.36)
        case .xcodeLight: return color(0.77, 0.10, 0.09)
        case .midnightGlass: return color(0.44, 0.85, 0.62)
        case .nord: return color(0.64, 0.75, 0.55)
        case .dracula: return color(0.95, 0.98, 0.55)
        case .monokai: return color(0.90, 0.86, 0.45)
        case .solarizedDark, .solarizedLight: return color(0.16, 0.63, 0.60)
        }
    }
    var comment: NSColor {
        switch theme {
        case .xcodeDark: return color(0.48, 0.52, 0.57)
        case .xcodeLight: return color(0.45, 0.49, 0.54)
        case .midnightGlass: return color(0.42, 0.49, 0.60)
        case .nord: return color(0.38, 0.43, 0.53)
        case .dracula: return color(0.38, 0.45, 0.64)
        case .monokai: return color(0.52, 0.52, 0.47)
        case .solarizedDark: return color(0.39, 0.48, 0.48)
        case .solarizedLight: return color(0.58, 0.63, 0.63)
        }
    }
    var activeLine: NSColor {
        isLight ? color(0.20, 0.44, 0.90) : color(0.35, 0.55, 0.95)
    }
    var focusLine: NSColor { color(0.96, 0.68, 0.20) }
    var diagnosticLine: NSColor { color(0.91, 0.22, 0.25) }
}

private final class PascalLineNumberRuler: NSRulerView {
    private weak var textView: NSTextView?
    var editorTheme: MPPreferences.EditorTheme = .xcodeDark
    var breakpoints: Set<Int> = []
    var focusLine: Int?
    var diagnosticLine: Int?
    var onToggleBreakpoint: (Int) -> Void = { _ in }

    func update(breakpoints newBreakpoints: Set<Int>, focusLine newFocus: Int?, diagnosticLine newDiagnosticLine: Int?) {
        guard newBreakpoints != breakpoints || newFocus != focusLine || newDiagnosticLine != diagnosticLine else { return }
        breakpoints = newBreakpoints
        focusLine = newFocus
        diagnosticLine = newDiagnosticLine
        needsDisplay = true
    }

    /// Clicking the gutter toggles a breakpoint on the clicked source line.
    override func mouseDown(with event: NSEvent) {
        guard let textView, let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return }
        let pointInText = textView.convert(convert(event.locationInWindow, from: nil), from: self)
        let y = pointInText.y - textView.textContainerOrigin.y
        let used = layoutManager.usedRect(for: container)
        guard y >= 0, y <= used.maxY else { return }
        let index = layoutManager.characterIndex(
            for: NSPoint(x: 1, y: y), in: container,
            fractionOfDistanceBetweenInsertionPoints: nil)
        let source = textView.string as NSString
        var line = 1
        var position = 0
        let limit = min(index, source.length)
        while position < limit {
            if source.character(at: position) == 10 { line += 1 }
            position += 1
        }
        onToggleBreakpoint(line)
    }

    init(textView: NSTextView, scrollView: NSScrollView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 44
        clipsToBounds = true
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
    }

    func refreshLineCount() {
        guard let textView else { return }
        let lineCount = max(1, (textView.string as NSString).components(separatedBy: "\n").count)
        let digits = max(2, String(lineCount).count)
        let desiredThickness = CGFloat(digits) * 8.5 + 29
        if abs(ruleThickness - desiredThickness) > 0.5 {
            ruleThickness = desiredThickness
        }
        needsDisplay = true
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        let palette = MPCodePalette(theme: editorTheme)
        let gutterBackground = palette.background.blended(withFraction: 0.03, of: palette.foreground) ?? palette.background
        let clipped = NSRect(x: 0, y: rect.minY, width: ruleThickness, height: rect.height).intersection(bounds)
        gutterBackground.setFill()
        clipped.fill()

        let dividerRect = NSRect(x: ruleThickness - 1, y: clipped.minY, width: 1, height: clipped.height)
        palette.foreground.withAlphaComponent(0.09).setFill()
        dividerRect.fill()

        guard let textView,
              let layoutManager = textView.layoutManager else { return }

        let source = textView.string as NSString
        let lineHeight = max(1, textView.font?.boundingRectForFont.height ?? 16)
        let font = NSFont.monospacedDigitSystemFont(ofSize: max(9, lineHeight - 2), weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: palette.foreground.withAlphaComponent(0.45)
        ]
        let textOrigin = textView.textContainerOrigin
        // NSRulerView is only as tall as the viewport, not the whole document.
        // Convert from text-view coordinates to ruler coordinates so scrolling,
        // flipped coordinate systems, and text insets are handled by AppKit.
        var lineStart = 0
        var lineNumber = 1

        // Draw logical line numbers against the text layout, not against a
        // second independently scrolling view. Wrapped source lines therefore
        // retain one number and the gutter tracks the editor automatically.
        while lineStart < source.length {
            var lineEnd = 0
            var contentsEnd = 0
            source.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd,
                                for: NSRange(location: lineStart, length: 0))
            let characterIndex = min(lineStart, max(0, source.length - 1))
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: characterIndex)
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil,
                                                          withoutAdditionalLayout: false)
            let textY = fragment.minY + textOrigin.y
                + max(0, (fragment.height - lineHeight) / 2)
            let y = convert(NSPoint(x: 0, y: textY), from: textView).y
            if y + lineHeight >= rect.minY && y <= rect.maxY {
                var lineAttributes = attributes
                if lineNumber == diagnosticLine {
                    lineAttributes[.foregroundColor] = NSColor.systemRed
                    let errorStripe = NSRect(x: 0, y: y + 1, width: 3, height: max(2, lineHeight - 2))
                    NSColor.systemRed.setFill()
                    NSBezierPath(roundedRect: errorStripe, xRadius: 1.5, yRadius: 1.5).fill()
                }
                let label = NSAttributedString(string: String(lineNumber), attributes: lineAttributes)
                let labelSize = label.size()
                label.draw(at: NSPoint(x: ruleThickness - labelSize.width - 9,
                                       y: y + (lineHeight - labelSize.height) / 2))
                let marker: CGFloat = 9
                let markerRect = NSRect(x: 5, y: y + (lineHeight - marker) / 2,
                                        width: marker, height: marker)
                if breakpoints.contains(lineNumber) {
                    NSColor.systemRed.setFill()
                    NSBezierPath(ovalIn: markerRect).fill()
                }
                if lineNumber == focusLine {
                    // A small arrow beside the dot marks where execution is paused.
                    let arrow = NSBezierPath()
                    arrow.move(to: NSPoint(x: markerRect.minX + 11, y: markerRect.midY))
                    arrow.line(to: NSPoint(x: markerRect.minX + 4, y: markerRect.minY - 1))
                    arrow.line(to: NSPoint(x: markerRect.minX + 4, y: markerRect.maxY + 1))
                    arrow.close()
                    NSColor.systemOrange.setFill()
                    arrow.fill()
                }
            }
            lineNumber += 1
            if lineEnd <= lineStart { break }
            lineStart = lineEnd
        }

        // NSTextView has an extra fragment for the empty line after a final newline.
        if source.length == 0 || (source.length > 0 && source.character(at: source.length - 1) == 10) {
            let extraRect = layoutManager.extraLineFragmentRect
            if !extraRect.isEmpty {
                let y = convert(NSPoint(x: 0, y: extraRect.minY + textOrigin.y),
                                from: textView).y
                if y + lineHeight >= rect.minY && y <= rect.maxY {
                    let label = NSAttributedString(string: String(lineNumber), attributes: attributes)
                    let labelSize = label.size()
                    label.draw(at: NSPoint(x: ruleThickness - labelSize.width - 9,
                                           y: y + (lineHeight - labelSize.height) / 2))
                }
            }
        }
    }
}

#endif

