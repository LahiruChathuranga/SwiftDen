import SwiftUI
import AppKit

public extension Notification.Name {
    static let swiftPaneToggleComment = Notification.Name("SwiftPaneToggleComment")
}

struct SwiftCodeEditorView: NSViewRepresentable {
    @Binding var text: String
    let diagnostics: [SwiftDiagnostic]
    let inlineResults: [Int: InlineLineResult]
    let showInlineResults: Bool
    let fontSize: CGFloat
    let isDark: Bool
    @Binding var jumpToLine: Int?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSView {
        let container = EditorContainerNSView(
            initialText: text,
            fontSize: fontSize,
            isDark: isDark,
            delegate: context.coordinator
        )
        context.coordinator.containerView = container
        container.updateDiagnostics(diagnostics)
        container.updateInlineResults(inlineResults, visible: showInlineResults)
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.parent = self
        guard let container = nsView as? EditorContainerNSView else { return }

        if !context.coordinator.isUpdatingFromTextChange, container.textView.string != text {
            container.setExternalText(text)
        }
        container.updateAppearance(fontSize: fontSize, isDark: isDark)
        container.updateDiagnostics(diagnostics)
        container.updateInlineResults(inlineResults, visible: showInlineResults)

        if let targetLine = jumpToLine {
            container.scrollToLine(targetLine)
            Task { @MainActor in
                self.jumpToLine = nil
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SwiftCodeEditorView
        weak var containerView: EditorContainerNSView?
        var isUpdatingFromTextChange = false

        init(parent: SwiftCodeEditorView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            isUpdatingFromTextChange = true
            parent.text = tv.string
            containerView?.rehighlightAndRefreshGutter()
            isUpdatingFromTextChange = false
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            containerView?.textView.needsDisplay = true
        }
    }
}

// MARK: - Container Hosting Gutter + NSScrollView + CodeNSTextView

@MainActor
final class EditorContainerNSView: NSView {
    let scrollView = NSScrollView()
    let textView: CodeNSTextView
    let gutterView: LineNumberGutterNSView
    let resultsMarginView: InlineResultsMarginNSView
    private var resultsWidthConstraint: NSLayoutConstraint?

    private var currentFontSize: CGFloat
    private var currentIsDark: Bool
    private let highlighter = SwiftSyntaxHighlighter()

    init(initialText: String, fontSize: CGFloat, isDark: Bool, delegate: NSTextViewDelegate) {
        self.currentFontSize = fontSize
        self.currentIsDark = isDark

        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(containerSize: NSSize(width: 800, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        self.textView = CodeNSTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), textContainer: textContainer)
        self.gutterView = LineNumberGutterNSView(textView: textView)
        self.resultsMarginView = InlineResultsMarginNSView(textView: textView)

        super.init(frame: .zero)

        configureTextView(delegate: delegate)
        configureLayout()

        textView.string = initialText
        rehighlightAndRefreshGutter()

        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollBoundsDidChange),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollBoundsDidChange),
            name: NSScrollView.didLiveScrollNotification,
            object: scrollView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollBoundsDidChange),
            name: NSScrollView.didEndLiveScrollNotification,
            object: scrollView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleToggleComment),
            name: .swiftPaneToggleComment,
            object: nil
        )
    }

    @objc private func handleToggleComment(_ notification: Notification) {
        guard window?.firstResponder === textView || window?.isKeyWindow == true else { return }
        textView.toggleCommentSelection()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func layout() {
        super.layout()
        let contentSize = scrollView.contentSize
        if contentSize.width > 1 {
            if abs(textView.frame.width - contentSize.width) > 0.5 {
                textView.frame.size.width = contentSize.width
            }
            textView.minSize = NSSize(width: 0, height: max(contentSize.height, 1))
            textView.textContainer?.containerSize = NSSize(width: contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        }
        gutterView.needsDisplay = true
        resultsMarginView.needsDisplay = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureTextView(delegate: NSTextViewDelegate) {
        textView.delegate = delegate
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true

        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false

        textView.textContainerInset = NSSize(width: 12, height: 16)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.insertionPointColor = .labelColor
    }

    private func configureLayout() {
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.documentView = textView

        gutterView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        resultsMarginView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(gutterView)
        addSubview(scrollView)
        addSubview(resultsMarginView)

        let widthConstraint = resultsMarginView.widthAnchor.constraint(equalToConstant: 0)
        self.resultsWidthConstraint = widthConstraint

        NSLayoutConstraint.activate([
            gutterView.leadingAnchor.constraint(equalTo: leadingAnchor),
            gutterView.topAnchor.constraint(equalTo: topAnchor),
            gutterView.bottomAnchor.constraint(equalTo: bottomAnchor),
            gutterView.widthAnchor.constraint(equalToConstant: 48),

            scrollView.leadingAnchor.constraint(equalTo: gutterView.trailingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: resultsMarginView.leadingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            resultsMarginView.trailingAnchor.constraint(equalTo: trailingAnchor),
            resultsMarginView.topAnchor.constraint(equalTo: topAnchor),
            resultsMarginView.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthConstraint
        ])
    }

    @objc private func scrollBoundsDidChange(_ notification: Notification) {
        gutterView.needsDisplay = true
        resultsMarginView.needsDisplay = true
    }

    func setExternalText(_ newText: String) {
        textView.string = newText
        rehighlightAndRefreshGutter()
        if let tc = textView.textContainer, let lm = textView.layoutManager {
            lm.ensureLayout(for: tc)
        }
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        gutterView.needsDisplay = true
    }

    func updateAppearance(fontSize: CGFloat, isDark: Bool) {
        guard fontSize != currentFontSize || isDark != currentIsDark else { return }
        currentFontSize = fontSize
        currentIsDark = isDark
        textView.isDark = isDark
        textView.editorFontSize = fontSize
        gutterView.isDark = isDark
        gutterView.fontSize = fontSize
        resultsMarginView.isDark = isDark
        resultsMarginView.fontSize = fontSize
        rehighlightAndRefreshGutter()
    }

    func updateDiagnostics(_ diagnostics: [SwiftDiagnostic]) {
        guard gutterView.diagnostics != diagnostics else { return }
        gutterView.diagnostics = diagnostics
        gutterView.needsDisplay = true
        textView.diagnostics = diagnostics
        textView.needsDisplay = true
    }

    func updateInlineResults(_ results: [Int: InlineLineResult], visible: Bool) {
        let shouldShow = visible && !results.isEmpty
        let targetWidth: CGFloat = shouldShow ? 168 : 0
        if resultsWidthConstraint?.constant != targetWidth {
            resultsWidthConstraint?.constant = targetWidth
            needsLayout = true
        }
        if resultsMarginView.results != results {
            resultsMarginView.results = results
            resultsMarginView.needsDisplay = true
        }
    }

    func rehighlightAndRefreshGutter() {
        guard let storage = textView.textStorage else { return }
        let selected = textView.selectedRanges
        highlighter.highlight(storage: storage, fontSize: currentFontSize, isDark: currentIsDark)
        textView.selectedRanges = selected
        textView.typingAttributes = [
            .font: NSFont.monospacedSystemFont(ofSize: currentFontSize, weight: .regular),
            .foregroundColor: highlighter.baseTextColor(isDark: currentIsDark)
        ]
        textView.isDark = currentIsDark
        textView.editorFontSize = currentFontSize
        textView.needsDisplay = true
        gutterView.isDark = currentIsDark
        gutterView.fontSize = currentFontSize
        gutterView.needsDisplay = true
        resultsMarginView.isDark = currentIsDark
        resultsMarginView.fontSize = currentFontSize
        resultsMarginView.needsDisplay = true
    }

    func scrollToLine(_ targetLine: Int) {
        let nsString = textView.string as NSString
        var currentLine = 1
        var index = 0
        while index < nsString.length && currentLine < targetLine {
            let lineRange = nsString.lineRange(for: NSRange(location: index, length: 0))
            index = NSMaxRange(lineRange)
            currentLine += 1
        }
        if index <= nsString.length {
            let targetRange = nsString.lineRange(for: NSRange(location: min(index, max(0, nsString.length - 1)), length: 0))
            textView.scrollRangeToVisible(targetRange)
            textView.setSelectedRange(targetRange)
            window?.makeFirstResponder(textView)
        }
    }
}

// MARK: - Smart Indentation & Inline Diagnostics NSTextView Subclass

final class CodeNSTextView: NSTextView {
    var diagnostics: [SwiftDiagnostic] = [] {
        didSet {
            rebuildDiagnosticIndex()
            needsDisplay = true
        }
    }
    var isDark: Bool = true
    var editorFontSize: CGFloat = 13.5

    private var diagnosticsByLine: [Int: [SwiftDiagnostic]] = [:]
    private var inlineBannerHitTargets: [(rect: NSRect, diagnostics: [SwiftDiagnostic])] = []
    private var diagnosticPopover: NSPopover?

    private func rebuildDiagnosticIndex() {
        var grouped: [Int: [SwiftDiagnostic]] = [:]
        for diag in diagnostics {
            grouped[diag.line, default: []].append(diag)
        }
        // Sort errors before warnings on the same line
        for (line, list) in grouped {
            grouped[line] = list.sorted { lhs, rhs in
                if lhs.severity == rhs.severity { return lhs.column < rhs.column }
                return lhs.severity == .error
            }
        }
        diagnosticsByLine = grouped
    }

    private static let autoPairs: [String: String] = [
        "(": ")",
        "{": "}",
        "[": "]",
        "\"": "\""
    ]
    private static let closingDelimiters: Set<String> = [")", "}", "]", "\""]

    override func insertTab(_ sender: Any?) {
        insertText("    ", replacementRange: selectedRange())
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        guard let str = string as? String, str.count == 1 else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }

        let sel = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
        let nsText = self.string as NSString

        // Skip over an already-present closing delimiter when typing it directly
        if sel.length == 0,
           Self.closingDelimiters.contains(str),
           sel.location < nsText.length,
           nsText.substring(with: NSRange(location: sel.location, length: 1)) == str {
            // For quotes, only skip if not preceded by backslash
            let isEscaped = str == "\"" && sel.location > 0 && nsText.substring(with: NSRange(location: sel.location - 1, length: 1)) == "\\"
            if !isEscaped {
                setSelectedRange(NSRange(location: sel.location + 1, length: 0))
                return
            }
        }

        // Auto-pair opening delimiter (wraps selected text if selection is non-empty)
        if let closer = Self.autoPairs[str] {
            if sel.length > 0 {
                let selectedText = nsText.substring(with: sel)
                let wrapped = str + selectedText + closer
                super.insertText(wrapped, replacementRange: sel)
                setSelectedRange(NSRange(location: sel.location + 1, length: sel.length))
                return
            } else {
                let nextChar = sel.location < nsText.length ? nsText.substring(with: NSRange(location: sel.location, length: 1)) : ""
                var shouldPair = nextChar.isEmpty || nextChar.rangeOfCharacter(from: .alphanumerics) == nil
                // For quotes, only auto-pair when opening a new string (even number of unescaped quotes before caret on this line)
                if str == "\"", shouldPair {
                    let lineRange = nsText.lineRange(for: NSRange(location: sel.location, length: 0))
                    let prefix = nsText.substring(with: NSRange(location: lineRange.location, length: sel.location - lineRange.location))
                    var quoteCount = 0
                    var escaped = false
                    for ch in prefix {
                        if escaped { escaped = false; continue }
                        if ch == "\\" { escaped = true; continue }
                        if ch == "\"" { quoteCount += 1 }
                    }
                    shouldPair = (quoteCount % 2 == 0)
                }
                if shouldPair {
                    super.insertText(str + closer, replacementRange: sel)
                    setSelectedRange(NSRange(location: sel.location + 1, length: 0))
                    return
                }
            }
        }

        super.insertText(string, replacementRange: replacementRange)
    }

    override func deleteBackward(_ sender: Any?) {
        let sel = selectedRange()
        let nsText = self.string as NSString
        if sel.length == 0, sel.location > 0, sel.location < nsText.length {
            let prev = nsText.substring(with: NSRange(location: sel.location - 1, length: 1))
            let next = nsText.substring(with: NSRange(location: sel.location, length: 1))
            if Self.autoPairs[prev] == next {
                let pairRange = NSRange(location: sel.location - 1, length: 2)
                if shouldChangeText(in: pairRange, replacementString: "") {
                    textStorage?.replaceCharacters(in: pairRange, with: "")
                    didChangeText()
                    setSelectedRange(NSRange(location: sel.location - 1, length: 0))
                }
                return
            }
        }
        super.deleteBackward(sender)
    }

    /// Toggles `// ` line comments across the current line or multi-line selection (⌘/).
    func toggleCommentSelection() {
        let nsText = self.string as NSString
        let sel = selectedRange()
        let affectedRange = nsText.lineRange(for: sel)
        let block = nsText.substring(with: affectedRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        let nonEmptyLines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let allCommented = !nonEmptyLines.isEmpty && nonEmptyLines.allSatisfy {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
        }

        let transformed: [String] = lines.map { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return line }
            let indent = String(line.prefix { $0 == " " || $0 == "\t" })
            let rest = String(line.dropFirst(indent.count))
            if allCommented {
                if rest.hasPrefix("// ") {
                    return indent + String(rest.dropFirst(3))
                } else if rest.hasPrefix("//") {
                    return indent + String(rest.dropFirst(2))
                }
                return line
            } else {
                return indent + "// " + rest
            }
        }

        let replacement = transformed.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
        if shouldChangeText(in: affectedRange, replacementString: replacement) {
            textStorage?.replaceCharacters(in: affectedRange, with: replacement)
            didChangeText()
            let newEnd = min(affectedRange.location + (replacement as NSString).length, (self.string as NSString).length)
            if sel.length == 0 {
                let delta = (replacement as NSString).length - affectedRange.length
                let newCaret = max(affectedRange.location, min(newEnd, sel.location + delta))
                setSelectedRange(NSRange(location: newCaret, length: 0))
            } else {
                setSelectedRange(NSRange(location: affectedRange.location, length: max(0, newEnd - affectedRange.location)))
            }
        }
    }

    override func insertNewline(_ sender: Any?) {
        let nsText = string as NSString
        let sel = selectedRange()
        let lineRange = nsText.lineRange(for: NSRange(location: sel.location, length: 0))
        let currentLine = nsText.substring(with: NSRange(location: lineRange.location, length: sel.location - lineRange.location))

        let leadingSpaces = currentLine.prefix { $0 == " " || $0 == "\t" }
        let trimmed = currentLine.trimmingCharacters(in: .whitespaces)
        let extraIndent = (trimmed.hasSuffix("{") || trimmed.hasSuffix(":")) ? "    " : ""

        // If pressing Enter between `{` and `}`, split nicely across 3 lines
        if sel.length == 0,
           trimmed.hasSuffix("{"),
           sel.location < nsText.length,
           nsText.substring(with: NSRange(location: sel.location, length: 1)) == "}" {
            let block = "\n" + leadingSpaces + "    " + "\n" + leadingSpaces
            super.insertText(block, replacementRange: sel)
            setSelectedRange(NSRange(location: sel.location + 1 + leadingSpaces.count + 4, length: 0))
            return
        }

        super.insertText("\n" + leadingSpaces + extraIndent, replacementRange: sel)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let layoutManager, let textContainer else { return }

        let nsString = string as NSString
        let origin = textContainerOrigin

        // 1. Subtle Active Cursor Line Highlight
        let sel = selectedRange()
        if sel.length == 0, nsString.length > 0 {
            let clamped = min(sel.location, nsString.length)
            let lineRange = nsString.lineRange(for: NSRange(location: min(clamped, max(0, nsString.length - 1)), length: 0))
            if let activeRect = visualLineRect(for: lineRange, layoutManager: layoutManager, textContainer: textContainer, origin: origin) {
                let fullRect = NSRect(x: 0, y: activeRect.minY, width: bounds.width, height: activeRect.height)
                if fullRect.intersects(rect) {
                    let activeWash = isDark
                        ? NSColor.white.withAlphaComponent(0.042)
                        : NSColor.black.withAlphaComponent(0.032)
                    activeWash.setFill()
                    fullRect.fill()
                }
            }
        }

        // 2. Matching Bracket Pair Highlight
        if sel.length == 0, let pair = matchingBracketLocations(around: sel.location, in: nsString) {
            let bracketFill = isDark
                ? NSColor.white.withAlphaComponent(0.14)
                : NSColor.black.withAlphaComponent(0.10)
            let bracketStroke = isDark
                ? NSColor.white.withAlphaComponent(0.28)
                : NSColor.black.withAlphaComponent(0.22)
            for idx in [pair.0, pair.1] {
                let glyphIdx = layoutManager.glyphIndexForCharacter(at: idx)
                guard glyphIdx < layoutManager.numberOfGlyphs else { continue }
                var bRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIdx, length: 1), in: textContainer)
                bRect.origin.x += origin.x
                bRect.origin.y += origin.y
                let pill = bRect.insetBy(dx: -1.5, dy: -0.5)
                guard pill.intersects(rect) else { continue }
                let path = NSBezierPath(roundedRect: pill, xRadius: 3, yRadius: 3)
                bracketFill.setFill()
                path.fill()
                bracketStroke.setStroke()
                path.lineWidth = 0.75
                path.stroke()
            }
        }

        // 3. Inline Diagnostic Line Washes
        guard !diagnosticsByLine.isEmpty, nsString.length > 0 else { return }
        for (lineNumber, list) in diagnosticsByLine {
            guard let lineRange = characterRange(forLine: lineNumber, in: nsString),
                  let lineRect = visualLineRect(for: lineRange, layoutManager: layoutManager, textContainer: textContainer, origin: origin) else {
                continue
            }
            let fullWidthRect = NSRect(x: 0, y: lineRect.minY, width: bounds.width, height: lineRect.height)
            guard fullWidthRect.intersects(rect) else { continue }

            let isError = list.contains { $0.severity == .error }
            let wash: NSColor = isError
                ? NSColor.systemRed.withAlphaComponent(isDark ? 0.16 : 0.11)
                : NSColor.systemOrange.withAlphaComponent(isDark ? 0.15 : 0.11)
            wash.setFill()
            fullWidthRect.fill()
        }
    }

    private func matchingBracketLocations(around caret: Int, in nsString: NSString) -> (Int, Int)? {
        guard nsString.length >= 2 else { return nil }
        let openToClose: [unichar: unichar] = [0x28: 0x29, 0x7B: 0x7D, 0x5B: 0x5D] // (), {}, []
        let closeToOpen: [unichar: unichar] = [0x29: 0x28, 0x7D: 0x7B, 0x5D: 0x5B]

        let candidates = [caret - 1, caret].filter { $0 >= 0 && $0 < nsString.length }
        for pos in candidates {
            let ch = nsString.character(at: pos)
            if let target = openToClose[ch] {
                var depth = 0
                var i = pos + 1
                while i < nsString.length {
                    let c = nsString.character(at: i)
                    if c == ch { depth += 1 }
                    else if c == target {
                        if depth == 0 { return (pos, i) }
                        depth -= 1
                    }
                    i += 1
                }
            } else if let target = closeToOpen[ch] {
                var depth = 0
                var i = pos - 1
                while i >= 0 {
                    let c = nsString.character(at: i)
                    if c == ch { depth += 1 }
                    else if c == target {
                        if depth == 0 { return (i, pos) }
                        depth -= 1
                    }
                    i -= 1
                }
            }
        }
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        inlineBannerHitTargets.removeAll()
        guard !diagnosticsByLine.isEmpty,
              let layoutManager,
              let textContainer else { return }

        let nsString = string as NSString
        guard nsString.length > 0 else { return }

        let origin = textContainerOrigin
        let badgeFont = NSFont.systemFont(ofSize: max(10.5, editorFontSize - 2.2), weight: .semibold)
        let msgFont = NSFont.systemFont(ofSize: max(10.5, editorFontSize - 2.2), weight: .medium)

        for (lineNumber, list) in diagnosticsByLine.sorted(by: { $0.key < $1.key }) {
            guard let primary = list.first,
                  let lineRange = characterRange(forLine: lineNumber, in: nsString),
                  let lineRect = visualLineRect(for: lineRange, layoutManager: layoutManager, textContainer: textContainer, origin: origin),
                  let usedRect = usedLineRect(for: lineRange, layoutManager: layoutManager, origin: origin) else {
                continue
            }

            let isError = primary.severity == .error
            let accent = isError ? NSColor.systemRed : NSColor.systemOrange
            let pillFill = isError
                ? (isDark ? NSColor(calibratedRed: 0.42, green: 0.10, blue: 0.12, alpha: 0.92) : NSColor(calibratedRed: 0.99, green: 0.88, blue: 0.88, alpha: 0.96))
                : (isDark ? NSColor(calibratedRed: 0.42, green: 0.25, blue: 0.06, alpha: 0.92) : NSColor(calibratedRed: 0.99, green: 0.93, blue: 0.84, alpha: 0.96))
            let textColor = isDark ? NSColor.white.withAlphaComponent(0.95) : (isError ? NSColor(calibratedRed: 0.58, green: 0.08, blue: 0.10, alpha: 1.0) : NSColor(calibratedRed: 0.56, green: 0.30, blue: 0.02, alpha: 1.0))

            let suffix = list.count > 1 ? " (+\(list.count - 1))" : ""
            let messageText = (primary.message + suffix) as NSString
            let msgAttrs: [NSAttributedString.Key: Any] = [.font: msgFont, .foregroundColor: textColor]
            let measuredMsg = messageText.size(withAttributes: msgAttrs)

            let badgeWidth: CGFloat = 15
            let pillPaddingH: CGFloat = 8
            let gapAfterCode: CGFloat = 18
            let trailingMargin: CGFloat = 10
            let minStartX = usedRect.maxX + gapAfterCode
            let maxRightX = bounds.width - trailingMargin

            // Position right after the line's code when space allows; otherwise anchor neatly on the right edge
            let idealPillWidth = badgeWidth + 5 + measuredMsg.width + pillPaddingH * 2
            let availableAfterCode = maxRightX - minStartX
            let pillWidth: CGFloat
            let pillX: CGFloat

            if availableAfterCode >= 110 {
                pillWidth = min(idealPillWidth, availableAfterCode)
                pillX = maxRightX - pillWidth
            } else {
                let compactMax = max(90, min(260, bounds.width * 0.42))
                pillWidth = min(idealPillWidth, compactMax)
                pillX = max(origin.x + 8, maxRightX - pillWidth)
            }

            let pillHeight = max(17, min(lineRect.height - 1, measuredMsg.height + 5))
            let pillY = lineRect.minY + (lineRect.height - pillHeight) * 0.5
            let pillRect = NSRect(x: pillX, y: pillY, width: pillWidth, height: pillHeight)
            guard pillRect.intersects(dirtyRect) else {
                inlineBannerHitTargets.append((pillRect, list))
                continue
            }

            // Rounded pill fill + crisp border
            let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 5, yRadius: 5)
            pillFill.setFill()
            pillPath.fill()
            accent.withAlphaComponent(isDark ? 0.55 : 0.45).setStroke()
            pillPath.lineWidth = 0.75
            pillPath.stroke()

            // Severity badge circle ("!" or "▲")
            let badgeSize: CGFloat = 12
            let badgeRect = NSRect(
                x: pillRect.minX + 6,
                y: pillRect.midY - badgeSize * 0.5,
                width: badgeSize,
                height: badgeSize
            )
            accent.setFill()
            NSBezierPath(ovalIn: badgeRect).fill()

            let symbol = (isError ? "×" : "!") as NSString
            let symAttrs: [NSAttributedString.Key: Any] = [.font: badgeFont, .foregroundColor: NSColor.white]
            let symSize = symbol.size(withAttributes: symAttrs)
            symbol.draw(
                at: NSPoint(x: badgeRect.midX - symSize.width * 0.5, y: badgeRect.midY - symSize.height * 0.5 - 0.5),
                withAttributes: symAttrs
            )

            // Message text (truncated cleanly with ellipsis if narrow)
            let textRect = NSRect(
                x: badgeRect.maxX + 5,
                y: pillRect.midY - measuredMsg.height * 0.5 - 0.5,
                width: max(10, pillRect.maxX - (badgeRect.maxX + 5) - 7),
                height: measuredMsg.height + 2
            )
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            var drawAttrs = msgAttrs
            drawAttrs[.paragraphStyle] = paragraph
            messageText.draw(in: textRect, withAttributes: drawAttrs)

            inlineBannerHitTargets.append((pillRect, list))
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let hit = inlineBannerHitTargets.first(where: { $0.rect.contains(point) }) {
            showDiagnosticPopover(for: hit.diagnostics, relativeTo: hit.rect)
            return
        }
        diagnosticPopover?.close()
        super.mouseDown(with: event)
    }

    private func showDiagnosticPopover(for list: [SwiftDiagnostic], relativeTo rect: NSRect) {
        diagnosticPopover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: InlineDiagnosticPopoverView(diagnostics: list))
        popover.show(relativeTo: rect, of: self, preferredEdge: .maxY)
        diagnosticPopover = popover
    }

    private func characterRange(forLine targetLine: Int, in nsString: NSString) -> NSRange? {
        guard targetLine >= 1, nsString.length > 0 else { return nil }
        var currentLine = 1
        var index = 0
        while index < nsString.length {
            let range = nsString.lineRange(for: NSRange(location: index, length: 0))
            if currentLine == targetLine {
                return range
            }
            index = NSMaxRange(range)
            currentLine += 1
        }
        // Clamp to last line if compiler reports line past EOF
        let lastIdx = max(0, nsString.length - 1)
        return nsString.lineRange(for: NSRange(location: lastIdx, length: 0))
    }

    private func visualLineRect(
        for charRange: NSRange,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        origin: NSPoint
    ) -> NSRect? {
        let glyphIndex = layoutManager.glyphIndexForCharacter(at: min(charRange.location, max(0, (string as NSString).length - 1)))
        guard glyphIndex < layoutManager.numberOfGlyphs else { return nil }
        var rect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
        rect.origin.x += origin.x
        rect.origin.y += origin.y
        return rect
    }

    private func usedLineRect(
        for charRange: NSRange,
        layoutManager: NSLayoutManager,
        origin: NSPoint
    ) -> NSRect? {
        let glyphIndex = layoutManager.glyphIndexForCharacter(at: min(charRange.location, max(0, (string as NSString).length - 1)))
        guard glyphIndex < layoutManager.numberOfGlyphs else { return nil }
        var rect = layoutManager.lineFragmentUsedRect(forGlyphAt: glyphIndex, effectiveRange: nil)
        rect.origin.x += origin.x
        rect.origin.y += origin.y
        return rect
    }
}

private struct InlineDiagnosticPopoverView: View {
    let diagnostics: [SwiftDiagnostic]
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(diagnostics) { diag in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: diag.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(diag.severity == .error ? .red : .orange)
                        .font(.subheadline)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(diag.severity == .error ? "Error" : "Warning") • Line \(diag.line):\(diag.column)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                        Text(diag.message)
                            .font(.system(size: 12, weight: .medium))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if diag.id != diagnostics.last?.id {
                    Divider().opacity(0.25)
                }
            }

            HStack {
                Spacer()
                Button {
                    let all = diagnostics.map { "Line \($0.line):\($0.column) [\($0.severity.rawValue)] \($0.message)" }.joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(all, forType: .string)
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(SurfacePillButtonStyle(isActive: copied, horizontalPadding: 9, verticalPadding: 4))
            }
        }
        .padding(12)
        .frame(minWidth: 240, maxWidth: 380)
    }
}

// MARK: - Synchronized Line Number & Compiler Diagnostic Gutter

final class LineNumberGutterNSView: NSView {
    weak var textView: NSTextView?
    var diagnostics: [SwiftDiagnostic] = []
    var isDark: Bool = true
    var fontSize: CGFloat = 13.5

    init(textView: NSTextView) {
        self.textView = textView
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        // Subtle separator line on trailing edge
        let borderColor = isDark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.08)
        borderColor.setFill()
        NSRect(x: bounds.maxX - 1, y: dirtyRect.minY, width: 1, height: dirtyRect.height).fill()

        guard let textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

        let visibleRect = textView.visibleRect
        let inset = textView.textContainerInset
        let nsString = textView.string as NSString

        var diagByLine: [Int: SwiftDiagnostic.Severity] = [:]
        for d in diagnostics {
            if diagByLine[d.line] != .error {
                diagByLine[d.line] = d.severity
            }
        }

        let font = NSFont.monospacedDigitSystemFont(ofSize: max(10.5, fontSize - 2.0), weight: .regular)
        let normalColor = isDark ? NSColor.white.withAlphaComponent(0.34) : NSColor.black.withAlphaComponent(0.38)

        if nsString.length == 0 {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: normalColor]
            ("1" as NSString).draw(at: NSPoint(x: 22, y: inset.height), withAttributes: attrs)
            return
        }

        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)

        // Count starting line number up to charRange.location
        var lineNumber = 1
        var scanIdx = 0
        while scanIdx < charRange.location && scanIdx < nsString.length {
            let lr = nsString.lineRange(for: NSRange(location: scanIdx, length: 0))
            scanIdx = NSMaxRange(lr)
            lineNumber += 1
        }

        var idx = charRange.location
        while idx < NSMaxRange(charRange) && idx < nsString.length {
            let lineCharRange = nsString.lineRange(for: NSRange(location: idx, length: 0))
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineCharRange.location)
            var lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            lineRect.origin.y += inset.height - visibleRect.origin.y

            let severity = diagByLine[lineNumber]
            let numColor: NSColor
            if severity == .error {
                numColor = .systemRed
                let dotRect = NSRect(x: 6, y: lineRect.midY - 3.5, width: 7, height: 7)
                NSColor.systemRed.setFill()
                NSBezierPath(ovalIn: dotRect).fill()
            } else if severity == .warning {
                numColor = .systemOrange
                let dotRect = NSRect(x: 6, y: lineRect.midY - 3.5, width: 7, height: 7)
                NSColor.systemOrange.setFill()
                NSBezierPath(ovalIn: dotRect).fill()
            } else {
                numColor = normalColor
            }

            let label = "\(lineNumber)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: numColor]
            let size = label.size(withAttributes: attrs)
            let drawPoint = NSPoint(
                x: bounds.width - size.width - 8,
                y: lineRect.origin.y + (lineRect.height - size.height) * 0.5
            )
            label.draw(at: drawPoint, withAttributes: attrs)

            idx = NSMaxRange(lineCharRange)
            lineNumber += 1
        }
    }
}

// MARK: - Synchronized Right-Hand Inline Results Margin (Xcode Playground Style)

final class InlineResultsMarginNSView: NSView {
    weak var textView: NSTextView?
    var results: [Int: InlineLineResult] = [:]
    var isDark: Bool = true
    var fontSize: CGFloat = 13.5

    private var hitTargets: [(rect: NSRect, value: String)] = []

    init(textView: NSTextView) {
        self.textView = textView
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let hit = hitTargets.first(where: { $0.rect.contains(point) }) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hit.value, forType: .string)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        hitTargets.removeAll()
        guard bounds.width > 10, !results.isEmpty else { return }

        // Subtle left divider hairline
        let borderColor = isDark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.08)
        borderColor.setFill()
        NSRect(x: 0, y: dirtyRect.minY, width: 1, height: dirtyRect.height).fill()

        guard let textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

        let visibleRect = textView.visibleRect
        let inset = textView.textContainerInset
        let nsString = textView.string as NSString
        guard nsString.length > 0 else { return }

        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)

        var lineNumber = 1
        var scanIdx = 0
        while scanIdx < charRange.location && scanIdx < nsString.length {
            let lr = nsString.lineRange(for: NSRange(location: scanIdx, length: 0))
            scanIdx = NSMaxRange(lr)
            lineNumber += 1
        }

        let font = NSFont.monospacedSystemFont(ofSize: max(10.0, fontSize - 2.5), weight: .regular)
        let textColor = isDark ? NSColor.white.withAlphaComponent(0.72) : NSColor.black.withAlphaComponent(0.72)
        let pillFill = isDark ? NSColor.white.withAlphaComponent(0.07) : NSColor.black.withAlphaComponent(0.06)

        var idx = charRange.location
        while idx < NSMaxRange(charRange) && idx < nsString.length {
            let lineCharRange = nsString.lineRange(for: NSRange(location: idx, length: 0))
            if let item = results[lineNumber] {
                let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineCharRange.location)
                var lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
                lineRect.origin.y += inset.height - visibleRect.origin.y

                let display = item.displayLabel as NSString
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
                let pillRect = NSRect(x: 7, y: lineRect.origin.y + 1, width: bounds.width - 14, height: max(16, lineRect.height - 2))
                pillFill.setFill()
                NSBezierPath(roundedRect: pillRect, xRadius: 5, yRadius: 5).fill()

                let textRect = NSRect(x: pillRect.minX + 6, y: pillRect.minY + 1, width: pillRect.width - 12, height: pillRect.height - 2)
                display.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
                hitTargets.append((pillRect, item.latestValue))
            }

            idx = NSMaxRange(lineCharRange)
            lineNumber += 1
        }
    }
}

// MARK: - Fast Regex Swift 6 Syntax Highlighter

@MainActor
public final class SwiftSyntaxHighlighter {
    private let typeRegex = try! NSRegularExpression(pattern: #"\b[A-Z][A-Za-z0-9_]*\b"#)
    private let memberRegex = try! NSRegularExpression(pattern: #"\.[a-z_][A-Za-z0-9_]*"#)
    private let numberRegex = try! NSRegularExpression(pattern: #"\b\d+(\.\d+)?\b"#)
    private let attributeRegex = try! NSRegularExpression(pattern: #"@[A-Za-z_][A-Za-z0-9_]*"#)
    private let keywordRegex = try! NSRegularExpression(
        pattern: #"\b(import|struct|class|actor|enum|protocol|extension|func|init|deinit|var|let|if|else|guard|switch|case|default|for|in|while|repeat|return|break|continue|async|await|try|catch|throw|throws|rethrows|some|any|private|fileprivate|internal|public|open|static|final|mutating|nonisolated|isolated|true|false|nil|self|Self|super|where|as|is|inout|defer|Task)\b"#
    )
    private let stringRegex = try! NSRegularExpression(pattern: #""([^"\\]|\\.)*""#)
    private let multilineStringRegex = try! NSRegularExpression(pattern: #""""[\s\S]*?""""#)
    private let lineCommentRegex = try! NSRegularExpression(pattern: #"//.*"#)
    private let blockCommentRegex = try! NSRegularExpression(pattern: #"/\*[\s\S]*?\*/"#)

    public init() {}

    public func baseTextColor(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(calibratedRed: 0.92, green: 0.95, blue: 0.99, alpha: 1.0)
            : NSColor(calibratedRed: 0.10, green: 0.12, blue: 0.18, alpha: 1.0)
    }

    public func highlight(storage: NSTextStorage, fontSize: CGFloat, isDark: Bool) {
        let fullRange = NSRange(location: 0, length: storage.length)
        guard fullRange.length > 0 else { return }

        let regularFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let boldFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .semibold)

        let typeColor = isDark
            ? NSColor(calibratedRed: 0.36, green: 0.86, blue: 0.98, alpha: 1.0)
            : NSColor(calibratedRed: 0.04, green: 0.46, blue: 0.68, alpha: 1.0)
        let memberColor = isDark
            ? NSColor(calibratedRed: 0.68, green: 0.76, blue: 1.00, alpha: 1.0)
            : NSColor(calibratedRed: 0.28, green: 0.32, blue: 0.76, alpha: 1.0)
        let keywordColor = isDark
            ? NSColor(calibratedRed: 1.00, green: 0.44, blue: 0.68, alpha: 1.0)
            : NSColor(calibratedRed: 0.76, green: 0.12, blue: 0.44, alpha: 1.0)
        let attrColor = isDark
            ? NSColor(calibratedRed: 0.98, green: 0.68, blue: 0.34, alpha: 1.0)
            : NSColor(calibratedRed: 0.74, green: 0.38, blue: 0.04, alpha: 1.0)
        let numberColor = isDark
            ? NSColor(calibratedRed: 0.44, green: 0.94, blue: 0.74, alpha: 1.0)
            : NSColor(calibratedRed: 0.06, green: 0.54, blue: 0.38, alpha: 1.0)
        let stringColor = isDark
            ? NSColor(calibratedRed: 1.00, green: 0.62, blue: 0.46, alpha: 1.0)
            : NSColor(calibratedRed: 0.78, green: 0.24, blue: 0.12, alpha: 1.0)
        let commentColor = isDark
            ? NSColor(calibratedRed: 0.50, green: 0.58, blue: 0.68, alpha: 1.0)
            : NSColor(calibratedRed: 0.42, green: 0.48, blue: 0.56, alpha: 1.0)

        storage.beginEditing()
        storage.setAttributes([
            .font: regularFont,
            .foregroundColor: baseTextColor(isDark: isDark)
        ], range: fullRange)

        let text = storage.string

        applyRule(memberRegex, in: text, range: fullRange, storage: storage, color: memberColor, font: regularFont)
        applyRule(typeRegex, in: text, range: fullRange, storage: storage, color: typeColor, font: regularFont)
        applyRule(numberRegex, in: text, range: fullRange, storage: storage, color: numberColor, font: regularFont)
        applyRule(attributeRegex, in: text, range: fullRange, storage: storage, color: attrColor, font: boldFont)
        applyRule(keywordRegex, in: text, range: fullRange, storage: storage, color: keywordColor, font: boldFont)
        applyRule(stringRegex, in: text, range: fullRange, storage: storage, color: stringColor, font: regularFont)
        applyRule(multilineStringRegex, in: text, range: fullRange, storage: storage, color: stringColor, font: regularFont)
        applyRule(lineCommentRegex, in: text, range: fullRange, storage: storage, color: commentColor, font: regularFont)
        applyRule(blockCommentRegex, in: text, range: fullRange, storage: storage, color: commentColor, font: regularFont)

        storage.endEditing()
    }

    private func applyRule(
        _ regex: NSRegularExpression,
        in text: String,
        range: NSRange,
        storage: NSTextStorage,
        color: NSColor,
        font: NSFont
    ) {
        regex.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
            guard let r = match?.range else { return }
            storage.addAttributes([
                .foregroundColor: color,
                .font: font
            ], range: r)
        }
    }
}
