import SwiftUI
import AppKit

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

// MARK: - Smart Indentation NSTextView Subclass

final class CodeNSTextView: NSTextView {
    override func insertTab(_ sender: Any?) {
        insertText("    ", replacementRange: selectedRange())
    }

    override func insertNewline(_ sender: Any?) {
        let nsText = string as NSString
        let sel = selectedRange()
        let lineRange = nsText.lineRange(for: NSRange(location: sel.location, length: 0))
        let currentLine = nsText.substring(with: NSRange(location: lineRange.location, length: sel.location - lineRange.location))

        let leadingSpaces = currentLine.prefix { $0 == " " || $0 == "\t" }
        let trimmed = currentLine.trimmingCharacters(in: .whitespaces)
        let extraIndent = (trimmed.hasSuffix("{") || trimmed.hasSuffix(":")) ? "    " : ""

        insertText("\n" + leadingSpaces + extraIndent, replacementRange: sel)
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
