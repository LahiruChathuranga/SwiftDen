import SwiftUI
import AppKit

public enum EditorCommandAction: String, Sendable {
    case toggleComment
    case duplicateLine
    case moveLineUp
    case moveLineDown
    case deleteLine
    case indentLines
    case outdentLines
    case insertLineBelow
    case insertLineAbove
    case selectLine
    case addNextOccurrence
    case addCursorAbove
    case addCursorBelow
    case showQuickHelp
}

public extension Notification.Name {
    static let swiftDenToggleComment = Notification.Name("SwiftDenToggleComment")
    static let swiftDenEditorAction = Notification.Name("SwiftDenEditorAction")
}

struct SwiftCodeEditorView: NSViewRepresentable {
    @Binding var text: String
    let diagnostics: [SwiftDiagnostic]
    let inlineResults: [Int: InlineLineResult]
    let showInlineResults: Bool
    let fontSize: CGFloat
    let isDark: Bool
    let editorTheme: EditorColorTheme
    @Binding var jumpToLine: Int?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSView {
        let container = EditorContainerNSView(
            initialText: text,
            fontSize: fontSize,
            isDark: isDark,
            editorTheme: editorTheme,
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
        container.updateAppearance(fontSize: fontSize, isDark: isDark, editorTheme: editorTheme)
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
    private var currentEditorTheme: EditorColorTheme
    private let highlighter = SwiftSyntaxHighlighter()

    init(
        initialText: String,
        fontSize: CGFloat,
        isDark: Bool,
        editorTheme: EditorColorTheme = .swiftDenDefault,
        delegate: NSTextViewDelegate
    ) {
        self.currentFontSize = fontSize
        self.currentIsDark = isDark
        self.currentEditorTheme = editorTheme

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
            name: .swiftDenToggleComment,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleEditorAction),
            name: .swiftDenEditorAction,
            object: nil
        )
    }

    @objc private func handleToggleComment(_ notification: Notification) {
        let forceFocus = (notification.userInfo?["focusEditor"] as? Bool) == true
        if forceFocus, window?.isKeyWindow == true {
            window?.makeFirstResponder(textView)
        }
        guard window?.firstResponder === textView else { return }
        textView.toggleCommentSelection()
    }

    @objc private func handleEditorAction(_ notification: Notification) {
        let forceFocus = (notification.userInfo?["focusEditor"] as? Bool) == true
        if forceFocus, window?.isKeyWindow == true {
            window?.makeFirstResponder(textView)
        }
        guard window?.firstResponder === textView else { return }
        guard let raw = notification.object as? String,
              let action = EditorCommandAction(rawValue: raw) else { return }
        textView.performEditorAction(action)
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
        textView.dismissCompletions()
        textView.clearMultiCursors()
        textView.string = newText
        rehighlightAndRefreshGutter()
        if let tc = textView.textContainer, let lm = textView.layoutManager {
            lm.ensureLayout(for: tc)
        }
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        gutterView.needsDisplay = true
    }

    func updateAppearance(fontSize: CGFloat, isDark: Bool, editorTheme: EditorColorTheme = .swiftDenDefault) {
        guard fontSize != currentFontSize || isDark != currentIsDark || editorTheme != currentEditorTheme else { return }
        currentFontSize = fontSize
        currentIsDark = isDark
        currentEditorTheme = editorTheme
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
        let palette = currentEditorTheme.palette(forSystemDark: currentIsDark)
        let selected = textView.selectedRanges
        highlighter.highlight(storage: storage, fontSize: currentFontSize, isDark: currentIsDark, theme: currentEditorTheme)
        textView.selectedRanges = selected
        textView.typingAttributes = [
            .font: NSFont.monospacedSystemFont(ofSize: currentFontSize, weight: .regular),
            .foregroundColor: palette.baseText
        ]
        textView.insertionPointColor = palette.insertionPoint
        textView.isDark = palette.isDarkCanvas
        textView.editorFontSize = currentFontSize
        textView.needsDisplay = true
        gutterView.isDark = palette.isDarkCanvas
        gutterView.fontSize = currentFontSize
        gutterView.needsDisplay = true
        resultsMarginView.isDark = palette.isDarkCanvas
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

    // SourceKit-LSP Autocomplete State
    private var completionPopover: NSPopover?
    private var completionState = CompletionPopupModel()
    private var completionTask: Task<Void, Never>?
    private var quickHelpPopover: NSPopover?
    private var quickHelpTask: Task<Void, Never>?

    /// Explicit multi-cursor ranges (AppKit's `NSTextView.selectedRanges` collapses multiple zero-length carets).
    /// Empty when in normal single-cursor mode; contains 2+ sorted ranges when multi-cursor is active.
    private(set) var multiCursorRanges: [NSRange] = []

    var activeCursorRanges: [NSRange] {
        multiCursorRanges.count > 1 ? multiCursorRanges : [selectedRange()]
    }

    func clearMultiCursors() {
        guard !multiCursorRanges.isEmpty else { return }
        let primary = multiCursorRanges.first ?? selectedRange()
        multiCursorRanges = []
        setSelectedRange(primary)
        needsDisplay = true
    }
    private var completionPrefixRange: NSRange = NSRange(location: 0, length: 0)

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

    override func keyDown(with event: NSEvent) {
        // Ctrl+Space triggers SourceKit-LSP autocomplete anywhere
        if event.modifierFlags.contains(.control), event.charactersIgnoringModifiers == " " {
            requestCompletions(explicit: true)
            return
        }

        if let popover = completionPopover, popover.isShown, !completionState.items.isEmpty {
            switch event.keyCode {
            case 125: // Down arrow
                completionState.selectedIndex = (completionState.selectedIndex + 1) % completionState.items.count
                return
            case 126: // Up arrow
                completionState.selectedIndex = (completionState.selectedIndex - 1 + completionState.items.count) % completionState.items.count
                return
            case 36, 48: // Return or Tab
                acceptSelectedCompletion()
                return
            case 53: // Escape
                dismissCompletions()
                return
            default:
                break
            }
        }

        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // Escape collapses multi-cursor back to primary cursor
        if event.keyCode == 53, multiCursorRanges.count > 1 {
            clearMultiCursors()
            return
        }
        // Plain navigation arrows exit multi-cursor mode
        if mods.isEmpty, [123, 124, 125, 126].contains(event.keyCode), multiCursorRanges.count > 1 {
            clearMultiCursors()
        }
        // ⌃⇧↑ / ⌃⇧↓ (Add cursor above / below)
        if mods == [.control, .shift], event.keyCode == 126 {
            addCursor(above: true)
            return
        }
        if mods == [.control, .shift], event.keyCode == 125 {
            addCursor(above: false)
            return
        }
        // ⇧⌥↓ (VS Code duplicate line down)
        if mods == [.shift, .option], event.keyCode == 125 {
            duplicateSelectionOrLine()
            return
        }
        // ⌥↑ / ⌥↓ (Move line(s) up / down)
        if mods == [.option], event.keyCode == 126 {
            moveSelectedLines(up: true)
            return
        }
        if mods == [.option], event.keyCode == 125 {
            moveSelectedLines(up: false)
            return
        }
        // ⌘↩ / ⇧⌘↩ (Insert line below / above)
        if mods == [.command], event.keyCode == 36 {
            insertLineBelow()
            return
        }
        if mods == [.command, .shift], event.keyCode == 36 {
            insertLineAbove()
            return
        }

        super.keyDown(with: event)
    }

    override func resignFirstResponder() -> Bool {
        dismissCompletions()
        quickHelpTask?.cancel()
        quickHelpTask = nil
        quickHelpPopover?.close()
        quickHelpPopover = nil
        return super.resignFirstResponder()
    }

    override func complete(_ sender: Any?) {
        requestCompletions(explicit: true)
    }

    func dismissCompletions() {
        completionTask?.cancel()
        completionTask = nil
        completionPopover?.close()
        completionPopover = nil
        completionState.items = []
        completionState.selectedIndex = 0
    }

    private func acceptSelectedCompletion() {
        guard completionState.items.indices.contains(completionState.selectedIndex) else {
            dismissCompletions()
            return
        }
        let item = completionState.items[completionState.selectedIndex]
        applyCompletion(item)
    }

    private func applyCompletion(_ item: LSPCompletionItem) {
        let insertion = item.cleanInsertText
        let nsText = self.string as NSString
        let replaceRange = NSRange(
            location: min(completionPrefixRange.location, nsText.length),
            length: min(completionPrefixRange.length, max(0, nsText.length - completionPrefixRange.location))
        )
        dismissCompletions()
        if shouldChangeText(in: replaceRange, replacementString: insertion) {
            textStorage?.replaceCharacters(in: replaceRange, with: insertion)
            didChangeText()
            let newCaret = replaceRange.location + (insertion as NSString).length
            setSelectedRange(NSRange(location: newCaret, length: 0))
        }
    }

    private func requestCompletions(explicit: Bool) {
        completionTask?.cancel()
        let textSnapshot = self.string
        let sel = selectedRange()
        guard sel.length == 0 else {
            dismissCompletions()
            return
        }

        let nsText = textSnapshot as NSString
        let caret = min(sel.location, nsText.length)
        let (lineIdx, colIdx, prefix, prefixRange) = completionContext(at: caret, in: nsText)

        // Auto-trigger only after `.` or when popup is already open and user is filtering an identifier
        if !explicit {
            let charBeforePrefix = prefixRange.location > 0
                ? nsText.substring(with: NSRange(location: prefixRange.location - 1, length: 1))
                : ""
            let isAfterDot = (charBeforePrefix == ".")
            let isFilteringOpen = (completionPopover?.isShown == true) && !prefix.isEmpty
            guard isAfterDot || isFilteringOpen else {
                dismissCompletions()
                return
            }
        }

        self.completionPrefixRange = prefixRange
        let delayMs = explicit ? 10 : 120

        completionTask = Task { @MainActor [weak self] in
            if delayMs > 0 {
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            guard !Task.isCancelled, let self, self.string == textSnapshot else { return }

            let items = await SourceKitLSPService.shared.completions(
                for: textSnapshot,
                line: lineIdx,
                character: colIdx,
                prefix: prefix,
                maxResults: 12
            )
            guard !Task.isCancelled, self.string == textSnapshot, self.selectedRange().location == caret else { return }

            if items.isEmpty {
                self.dismissCompletions()
            } else {
                self.showCompletions(items, at: caret)
            }
        }
    }

    private func showCompletions(_ items: [LSPCompletionItem], at caret: Int) {
        completionState.items = items
        completionState.selectedIndex = 0
        completionState.onSelect = { [weak self] item in
            self?.applyCompletion(item)
        }

        guard let layoutManager, let textContainer else { return }
        let nsText = self.string as NSString
        let glyphIndex = nsText.length > 0
            ? layoutManager.glyphIndexForCharacter(at: min(max(0, caret - 1), nsText.length - 1))
            : 0
        var anchorRect: NSRect
        if glyphIndex < layoutManager.numberOfGlyphs {
            anchorRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: textContainer)
            anchorRect.origin.x += textContainerOrigin.x
            anchorRect.origin.y += textContainerOrigin.y
        } else {
            anchorRect = NSRect(x: textContainerOrigin.x + 8, y: textContainerOrigin.y + 8, width: 8, height: 18)
        }

        if let existing = completionPopover, existing.isShown {
            return
        }

        let popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView: CompletionPopupView(model: completionState))
        popover.show(relativeTo: anchorRect, of: self, preferredEdge: .maxY)
        completionPopover = popover
    }

    private func completionContext(at caret: Int, in nsText: NSString) -> (line: Int, col: Int, prefix: String, prefixRange: NSRange) {
        var line = 0
        var lineStart = 0
        var idx = 0
        while idx < caret && idx < nsText.length {
            let lr = nsText.lineRange(for: NSRange(location: idx, length: 0))
            if NSMaxRange(lr) <= caret && nsText.substring(with: lr).hasSuffix("\n") {
                line += 1
                lineStart = NSMaxRange(lr)
                idx = NSMaxRange(lr)
            } else {
                lineStart = lr.location
                break
            }
        }
        let col = max(0, caret - lineStart)

        var prefixStart = caret
        while prefixStart > lineStart {
            let ch = nsText.character(at: prefixStart - 1)
            let isIdent = (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || (ch >= 48 && ch <= 57) || ch == 95
            if isIdent {
                prefixStart -= 1
            } else {
                break
            }
        }
        let prefixRange = NSRange(location: prefixStart, length: caret - prefixStart)
        let prefix = prefixRange.length > 0 ? nsText.substring(with: prefixRange) : ""
        return (line, col, prefix, prefixRange)
    }

    override func insertTab(_ sender: Any?) {
        if multiCursorRanges.count > 1 {
            applyMultiCursorInsert("    ")
            return
        }
        let sel = selectedRange()
        if sel.length > 0 {
            let nsText = self.string as NSString
            let selected = nsText.substring(with: sel)
            if selected.contains("\n") {
                indentSelectedLines()
                return
            }
        }
        insertText("    ", replacementRange: sel)
    }

    override func insertBacktab(_ sender: Any?) {
        outdentSelectedLines()
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if multiCursorRanges.count > 1, let str = string as? String {
            applyMultiCursorInsert(str)
            return
        }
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
        if str == "." || str.rangeOfCharacter(from: .alphanumerics) != nil || str == "_" {
            requestCompletions(explicit: false)
        } else {
            dismissCompletions()
        }
    }

    override func deleteBackward(_ sender: Any?) {
        if multiCursorRanges.count > 1 {
            applyMultiCursorDeleteBackward()
            return
        }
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
        if completionPopover?.isShown == true {
            requestCompletions(explicit: false)
        }
    }

    func performEditorAction(_ action: EditorCommandAction) {
        dismissCompletions()
        switch action {
        case .toggleComment:
            toggleCommentSelection()
        case .duplicateLine:
            duplicateSelectionOrLine()
        case .moveLineUp:
            moveSelectedLines(up: true)
        case .moveLineDown:
            moveSelectedLines(up: false)
        case .deleteLine:
            deleteSelectedLines()
        case .indentLines:
            indentSelectedLines()
        case .outdentLines:
            outdentSelectedLines()
        case .insertLineBelow:
            insertLineBelow()
        case .insertLineAbove:
            insertLineAbove()
        case .selectLine:
            selectCurrentLine()
        case .addNextOccurrence:
            addNextOccurrence()
        case .addCursorAbove:
            addCursor(above: true)
        case .addCursorBelow:
            addCursor(above: false)
        case .showQuickHelp:
            requestQuickHelp(at: selectedRange().location)
        }
    }

    /// Computes the line range covering the selection without accidentally pulling in a trailing line
    /// when the selection ends right at column 0 after a newline.
    private func effectiveLineRange(for sel: NSRange, in nsText: NSString) -> NSRange {
        guard nsText.length > 0 else { return NSRange(location: 0, length: 0) }
        var adjusted = sel
        if adjusted.length > 0,
           NSMaxRange(adjusted) <= nsText.length,
           nsText.character(at: NSMaxRange(adjusted) - 1) == 10 /* \n */ {
            adjusted.length -= 1
        }
        let clampedLocation = min(adjusted.location, nsText.length)
        let clampedLength = min(adjusted.length, max(0, nsText.length - clampedLocation))
        return nsText.lineRange(for: NSRange(location: clampedLocation, length: clampedLength))
    }

    /// Toggles `// ` line comments across the current line or multi-line selection (⌘/).
    func toggleCommentSelection() {
        let nsText = self.string as NSString
        let sel = selectedRange()
        let affectedRange = effectiveLineRange(for: sel, in: nsText)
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

    /// Duplicates the current line(s) below, or duplicates an inline single-line selection (⌘D / ⇧⌥↓).
    func duplicateSelectionOrLine() {
        let nsText = self.string as NSString
        let sel = selectedRange()

        // Inline single-line partial selection: duplicate inline right after selection
        if sel.length > 0 {
            let selectedText = nsText.substring(with: sel)
            let affectedLine = effectiveLineRange(for: sel, in: nsText)
            let isWholeLineSelection = sel.location == affectedLine.location && NSMaxRange(sel) >= NSMaxRange(affectedLine) - (nsText.substring(with: affectedLine).hasSuffix("\n") ? 1 : 0)
            if !selectedText.contains("\n") && !isWholeLineSelection {
                let insertPoint = NSRange(location: NSMaxRange(sel), length: 0)
                if shouldChangeText(in: insertPoint, replacementString: selectedText) {
                    textStorage?.replaceCharacters(in: insertPoint, with: selectedText)
                    didChangeText()
                    setSelectedRange(NSRange(location: NSMaxRange(sel), length: sel.length))
                }
                return
            }
        }

        // Duplicate full line(s) below
        let affectedRange = effectiveLineRange(for: sel, in: nsText)
        let block = nsText.substring(with: affectedRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        let insertLocation = NSMaxRange(affectedRange)
        let insertion = hasTrailingNewline ? block : "\n" + block
        let insertRange = NSRange(location: insertLocation, length: 0)

        if shouldChangeText(in: insertRange, replacementString: insertion) {
            textStorage?.replaceCharacters(in: insertRange, with: insertion)
            didChangeText()
            let shift = (insertion as NSString).length
            let maxLen = (self.string as NSString).length
            if sel.length == 0 {
                let newCaret = min(maxLen, sel.location + shift)
                setSelectedRange(NSRange(location: newCaret, length: 0))
            } else {
                let newStart = min(maxLen, insertLocation + (hasTrailingNewline ? 0 : 1))
                let newLen = min(maxLen - newStart, (block as NSString).length)
                setSelectedRange(NSRange(location: newStart, length: max(0, newLen)))
            }
        }
    }

    /// Moves the current line or multi-line selection up or down by one line (⌥↑ / ⌥↓).
    func moveSelectedLines(up: Bool) {
        let nsText = self.string as NSString
        guard nsText.length > 0 else { return }
        let sel = selectedRange()
        let affectedRange = effectiveLineRange(for: sel, in: nsText)

        if up {
            guard affectedRange.location > 0 else { return }
            let prevRange = nsText.lineRange(for: NSRange(location: affectedRange.location - 1, length: 0))
            let prevText = nsText.substring(with: prevRange)
            let blockText = nsText.substring(with: affectedRange)

            let blockHadNL = blockText.hasSuffix("\n")
            let prevNoNL = prevText.hasSuffix("\n") ? String(prevText.dropLast()) : prevText
            let blockNoNL = blockHadNL ? String(blockText.dropLast()) : blockText

            let combinedRange = NSRange(location: prevRange.location, length: prevRange.length + affectedRange.length)
            let replacement = blockNoNL + "\n" + prevNoNL + (blockHadNL ? "\n" : "")

            if shouldChangeText(in: combinedRange, replacementString: replacement) {
                textStorage?.replaceCharacters(in: combinedRange, with: replacement)
                didChangeText()
                let newLoc = max(0, sel.location - prevRange.length)
                let maxLen = (self.string as NSString).length
                let clampedLoc = min(newLoc, maxLen)
                let clampedLen = min(sel.length, max(0, maxLen - clampedLoc))
                setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
            }
        } else {
            let blockEnd = NSMaxRange(affectedRange)
            guard blockEnd < nsText.length else { return }
            let nextRange = nsText.lineRange(for: NSRange(location: blockEnd, length: 0))
            let blockText = nsText.substring(with: affectedRange)
            let nextText = nsText.substring(with: nextRange)

            let nextHadNL = nextText.hasSuffix("\n")
            let blockNoNL = blockText.hasSuffix("\n") ? String(blockText.dropLast()) : blockText
            let nextNoNL = nextHadNL ? String(nextText.dropLast()) : nextText

            let combinedRange = NSRange(location: affectedRange.location, length: affectedRange.length + nextRange.length)
            let replacement = nextNoNL + "\n" + blockNoNL + (nextHadNL ? "\n" : "")

            if shouldChangeText(in: combinedRange, replacementString: replacement) {
                textStorage?.replaceCharacters(in: combinedRange, with: replacement)
                didChangeText()
                let shift = (nextNoNL as NSString).length + 1
                let maxLen = (self.string as NSString).length
                let clampedLoc = min(sel.location + shift, maxLen)
                let clampedLen = min(sel.length, max(0, maxLen - clampedLoc))
                setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
            }
        }
    }

    /// Deletes the entire current line or all lines in the selection (⇧⌘K).
    func deleteSelectedLines() {
        let nsText = self.string as NSString
        guard nsText.length > 0 else { return }
        let sel = selectedRange()
        var deleteRange = effectiveLineRange(for: sel, in: nsText)

        // If deleting the final line (no trailing newline) and there is a preceding newline, remove it too
        let block = nsText.substring(with: deleteRange)
        if !block.hasSuffix("\n"), deleteRange.location > 0 {
            deleteRange.location -= 1
            deleteRange.length += 1
        }

        if shouldChangeText(in: deleteRange, replacementString: "") {
            textStorage?.replaceCharacters(in: deleteRange, with: "")
            didChangeText()
            let newLen = (self.string as NSString).length
            let newCaret = min(deleteRange.location, newLen)
            setSelectedRange(NSRange(location: newCaret, length: 0))
        }
    }

    /// Indents the current line or selected lines by 4 spaces (⌘] / multi-line Tab).
    func indentSelectedLines() {
        let nsText = self.string as NSString
        let sel = selectedRange()
        let affectedRange = effectiveLineRange(for: sel, in: nsText)
        let block = nsText.substring(with: affectedRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        let isMultiLine = lines.count > 1
        let indented = lines.map { line -> String in
            if isMultiLine && line.isEmpty { return line }
            return "    " + line
        }
        let replacement = indented.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")

        if shouldChangeText(in: affectedRange, replacementString: replacement) {
            textStorage?.replaceCharacters(in: affectedRange, with: replacement)
            didChangeText()
            let repLen = (replacement as NSString).length
            let maxLen = (self.string as NSString).length
            if sel.length == 0 {
                setSelectedRange(NSRange(location: min(maxLen, sel.location + 4), length: 0))
            } else {
                let end = min(maxLen, affectedRange.location + repLen)
                setSelectedRange(NSRange(location: affectedRange.location, length: max(0, end - affectedRange.location)))
            }
        }
    }

    /// Outdents the current line or selected lines by up to 4 spaces or 1 tab (⌘[ / ⇧Tab).
    func outdentSelectedLines() {
        let nsText = self.string as NSString
        let sel = selectedRange()
        let affectedRange = effectiveLineRange(for: sel, in: nsText)
        let block = nsText.substring(with: affectedRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        var firstLineRemoved = 0
        let outdented = lines.enumerated().map { idx, line -> String in
            if line.hasPrefix("\t") {
                if idx == 0 { firstLineRemoved = 1 }
                return String(line.dropFirst(1))
            }
            let leadingSpaces = line.prefix(4).prefix { $0 == " " }.count
            if idx == 0 { firstLineRemoved = leadingSpaces }
            return String(line.dropFirst(leadingSpaces))
        }
        let replacement = outdented.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
        guard replacement != block else { return }

        if shouldChangeText(in: affectedRange, replacementString: replacement) {
            textStorage?.replaceCharacters(in: affectedRange, with: replacement)
            didChangeText()
            let repLen = (replacement as NSString).length
            let maxLen = (self.string as NSString).length
            if sel.length == 0 {
                let newCaret = max(affectedRange.location, min(maxLen, sel.location - firstLineRemoved))
                setSelectedRange(NSRange(location: newCaret, length: 0))
            } else {
                let end = min(maxLen, affectedRange.location + repLen)
                setSelectedRange(NSRange(location: affectedRange.location, length: max(0, end - affectedRange.location)))
            }
        }
    }

    /// Opens a new indented line directly below the current line from anywhere on the line (⌘↩).
    func insertLineBelow() {
        let nsText = self.string as NSString
        let sel = selectedRange()
        let lineRange = nsText.lineRange(for: NSRange(location: min(NSMaxRange(sel), nsText.length), length: 0))
        let lineText = nsText.substring(with: lineRange)
        let hasNL = lineText.hasSuffix("\n")
        let cleanLine = hasNL ? String(lineText.dropLast()) : lineText

        let leadingSpaces = String(cleanLine.prefix { $0 == " " || $0 == "\t" })
        let trimmed = cleanLine.trimmingCharacters(in: .whitespaces)
        let extraIndent = (trimmed.hasSuffix("{") || trimmed.hasSuffix(":")) ? "    " : ""
        let indent = leadingSpaces + extraIndent

        let insertLocation = hasNL ? NSMaxRange(lineRange) - 1 : NSMaxRange(lineRange)
        let insertion = "\n" + indent
        let insertRange = NSRange(location: insertLocation, length: 0)

        if shouldChangeText(in: insertRange, replacementString: insertion) {
            textStorage?.replaceCharacters(in: insertRange, with: insertion)
            didChangeText()
            setSelectedRange(NSRange(location: insertLocation + (insertion as NSString).length, length: 0))
        }
    }

    /// Opens a new indented line directly above the current line (⇧⌘↩).
    func insertLineAbove() {
        let nsText = self.string as NSString
        let sel = selectedRange()
        let lineRange = nsText.lineRange(for: NSRange(location: min(sel.location, nsText.length), length: 0))
        let lineText = nsText.substring(with: lineRange)
        let leadingSpaces = String(lineText.prefix { $0 == " " || $0 == "\t" })

        let insertion = leadingSpaces + "\n"
        let insertRange = NSRange(location: lineRange.location, length: 0)

        if shouldChangeText(in: insertRange, replacementString: insertion) {
            textStorage?.replaceCharacters(in: insertRange, with: insertion)
            didChangeText()
            setSelectedRange(NSRange(location: lineRange.location + (leadingSpaces as NSString).length, length: 0))
        }
    }

    /// Selects the current line, or extends selection to include the next line on repeated presses (⌘L).
    func selectCurrentLine() {
        let nsText = self.string as NSString
        guard nsText.length > 0 else { return }
        let sel = selectedRange()
        if sel.length == 0 {
            let lineRange = nsText.lineRange(for: sel)
            setSelectedRange(lineRange)
        } else {
            let currentEnd = NSMaxRange(sel)
            if currentEnd < nsText.length {
                let nextLine = nsText.lineRange(for: NSRange(location: currentEnd, length: 0))
                let combinedStart = nsText.lineRange(for: NSRange(location: sel.location, length: 0)).location
                setSelectedRange(NSRange(location: combinedStart, length: NSMaxRange(nextLine) - combinedStart))
            } else {
                let lineRange = nsText.lineRange(for: sel)
                setSelectedRange(lineRange)
            }
        }
    }

    override func insertNewline(_ sender: Any?) {
        if multiCursorRanges.count > 1 {
            applyMultiCursorInsert("\n")
            return
        }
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

        // 2b. Multi-Cursor Secondary Selection Highlights & Caret Bars
        if multiCursorRanges.count > 1 {
            let selColor = NSColor.selectedTextBackgroundColor.withAlphaComponent(isDark ? 0.55 : 0.45)
            let caretColor = insertionPointColor ?? .labelColor
            for (idx, range) in multiCursorRanges.enumerated() {
                if idx == 0 { continue } // Primary range is drawn by NSTextView itself
                guard range.location >= 0 && NSMaxRange(range) <= nsString.length else { continue }
                if range.length > 0 {
                    let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                    var selRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                    selRect.origin.x += origin.x
                    selRect.origin.y += origin.y
                    if selRect.intersects(rect) {
                        selColor.setFill()
                        NSBezierPath(roundedRect: selRect, xRadius: 2, yRadius: 2).fill()
                    }
                } else {
                    let caretRect = caretVisualRect(at: range.location, layoutManager: layoutManager, textContainer: textContainer, origin: origin)
                    if caretRect.intersects(rect) {
                        caretColor.setFill()
                        caretRect.fill()
                    }
                }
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
        quickHelpPopover?.close()
        dismissCompletions()

        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // ⌥-click triggers SourceKit-LSP Quick Help (Xcode muscle memory)
        if mods == [.option] {
            let charIdx = characterIndexForInsertion(at: point)
            requestQuickHelp(at: charIdx)
            return
        }
        // ⌃⇧-click (Xcode) or ⌥⌘-click toggles/adds a multi-cursor at clicked position
        if mods == [.control, .shift] || mods == [.option, .command] {
            let charIdx = characterIndexForInsertion(at: point)
            toggleMultiCursor(at: charIdx)
            return
        }

        clearMultiCursors()
        super.mouseDown(with: event)
    }

    // MARK: - Multi-Cursor Editing

    private func caretVisualRect(
        at charIndex: Int,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        origin: NSPoint
    ) -> NSRect {
        let nsText = self.string as NSString
        if nsText.length == 0 {
            return NSRect(x: origin.x, y: origin.y, width: 1.5, height: max(16, editorFontSize * 1.25))
        }
        let isAtEnd = charIndex >= nsText.length
        if isAtEnd, self.string.hasSuffix("\n") {
            let extra = layoutManager.extraLineFragmentRect
            if extra.height > 0 {
                return NSRect(x: origin.x + extra.minX, y: origin.y + extra.minY, width: 1.5, height: max(14, extra.height))
            }
        }
        let probeIdx = isAtEnd ? nsText.length - 1 : max(0, charIndex)
        let glyphIdx = layoutManager.glyphIndexForCharacter(at: probeIdx)
        guard glyphIdx < layoutManager.numberOfGlyphs else {
            return NSRect(x: origin.x, y: origin.y, width: 1.5, height: max(16, editorFontSize * 1.25))
        }
        var glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIdx, length: 1), in: textContainer)
        glyphRect.origin.x += origin.x
        glyphRect.origin.y += origin.y
        let x = isAtEnd ? glyphRect.maxX : glyphRect.minX
        return NSRect(x: x, y: glyphRect.minY, width: 1.5, height: max(14, glyphRect.height))
    }

    private func setMultiCursors(_ ranges: [NSRange]) {
        let sorted = ranges.sorted {
            $0.location == $1.location ? $0.length < $1.length : $0.location < $1.location
        }
        var deduped: [NSRange] = []
        for r in sorted {
            if deduped.last != r {
                deduped.append(r)
            }
        }
        if deduped.count > 1 {
            multiCursorRanges = deduped
            setSelectedRange(deduped[0])
        } else {
            multiCursorRanges = []
            if let only = deduped.first {
                setSelectedRange(only)
            }
        }
        needsDisplay = true
    }

    func toggleMultiCursor(at charIndex: Int) {
        let clamped = max(0, min(charIndex, (self.string as NSString).length))
        var ranges = activeCursorRanges
        if let existingIdx = ranges.firstIndex(where: { $0.location == clamped && $0.length == 0 }), ranges.count > 1 {
            ranges.remove(at: existingIdx)
        } else if !ranges.contains(where: { $0.location == clamped && $0.length == 0 }) {
            ranges.append(NSRange(location: clamped, length: 0))
        }
        setMultiCursors(ranges)
    }

    /// Selects the word under the caret, or adds the next occurrence of the current selection as a multi-cursor (⌥⌘E).
    func addNextOccurrence() {
        let nsText = self.string as NSString
        guard nsText.length > 0 else { return }

        var ranges = activeCursorRanges
        let primary = ranges.first ?? selectedRange()

        // If nothing is selected yet, select the identifier word under the caret
        if primary.length == 0 {
            let wordRange = identifierWordRange(at: primary.location, in: nsText)
            if wordRange.length > 0 {
                setMultiCursors([wordRange])
            }
            return
        }

        let needle = nsText.substring(with: primary)
        guard !needle.isEmpty else { return }

        // Collect all non-overlapping matches in the document so wrap-around never skips middle matches
        var allMatches: [NSRange] = []
        var cursor = 0
        while cursor < nsText.length {
            let found = nsText.range(
                of: needle,
                options: [],
                range: NSRange(location: cursor, length: nsText.length - cursor)
            )
            guard found.location != NSNotFound else { break }
            allMatches.append(found)
            cursor = max(NSMaxRange(found), cursor + 1)
        }

        let lastEnd = NSMaxRange(ranges.last ?? primary)
        let nextMatch =
            allMatches.first(where: { $0.location >= lastEnd && !ranges.contains($0) }) ??
            allMatches.first(where: { !ranges.contains($0) })

        guard let nextMatch else { return }
        ranges.append(nextMatch)
        setMultiCursors(ranges)
        scrollRangeToVisible(nextMatch)
    }

    /// Adds a cursor on the line directly above or below the outermost current cursor (⌃⇧↑ / ⌃⇧↓).
    func addCursor(above: Bool) {
        let nsText = self.string as NSString
        guard nsText.length > 0 else { return }
        var ranges = activeCursorRanges
        guard let anchor = above ? ranges.first : ranges.last else { return }

        let anchorLine = nsText.lineRange(for: NSRange(location: min(anchor.location, nsText.length), length: 0))
        let column = anchor.location - anchorLine.location

        let targetLine: NSRange
        if above {
            guard anchorLine.location > 0 else { return }
            targetLine = nsText.lineRange(for: NSRange(location: anchorLine.location - 1, length: 0))
        } else {
            let nextStart = NSMaxRange(anchorLine)
            guard nextStart < nsText.length else { return }
            targetLine = nsText.lineRange(for: NSRange(location: nextStart, length: 0))
        }

        let targetText = nsText.substring(with: targetLine)
        let maxCol = targetText.hasSuffix("\n") ? max(0, targetLine.length - 1) : targetLine.length
        let newLoc = targetLine.location + min(column, maxCol)
        let newRange = NSRange(location: newLoc, length: 0)

        guard !ranges.contains(newRange) else { return }
        ranges.append(newRange)
        setMultiCursors(ranges)
        scrollRangeToVisible(newRange)
    }

    override func didChangeText() {
        // Clear any stale multi-cursor ranges after undo/redo/paste/cut or other single-cursor edits.
        // Multi-cursor helpers re-establish updated ranges immediately after calling didChangeText().
        if !multiCursorRanges.isEmpty {
            multiCursorRanges.removeAll()
        }
        super.didChangeText()
    }

    private func applyMultiCursorInsert(_ text: String) {
        let initialLength = (self.string as NSString).length
        let ranges = activeCursorRanges.filter { $0.location >= 0 && NSMaxRange($0) <= initialLength }
        guard ranges.count > 1 else { return }

        let insertLen = (text as NSString).length
        undoManager?.beginUndoGrouping()
        var deltas: [Int] = Array(repeating: 0, count: ranges.count)
        for idx in ranges.indices.reversed() {
            let range = ranges[idx]
            let currentLen = (self.string as NSString).length
            guard range.location >= 0 && NSMaxRange(range) <= currentLen else { continue }
            if shouldChangeText(in: range, replacementString: text) {
                textStorage?.replaceCharacters(in: range, with: text)
                deltas[idx] = insertLen - range.length
            }
        }
        didChangeText()
        undoManager?.endUndoGrouping()

        var cumulativeShift = 0
        var updatedRanges: [NSRange] = []
        let maxLen = (self.string as NSString).length
        for idx in ranges.indices {
            let newCaret = min(maxLen, max(0, ranges[idx].location + cumulativeShift + insertLen))
            updatedRanges.append(NSRange(location: newCaret, length: 0))
            cumulativeShift += deltas[idx]
        }
        setMultiCursors(updatedRanges)
    }

    private func applyMultiCursorDeleteBackward() {
        let initialLength = (self.string as NSString).length
        let ranges = activeCursorRanges.filter { $0.location >= 0 && NSMaxRange($0) <= initialLength }
        guard ranges.count > 1 else { return }

        undoManager?.beginUndoGrouping()
        var deletedRanges: [NSRange] = []
        for range in ranges.reversed() {
            let nsText = self.string as NSString
            guard range.location >= 0 && NSMaxRange(range) <= nsText.length else {
                deletedRanges.append(NSRange(location: min(range.location, nsText.length), length: 0))
                continue
            }
            let target: NSRange
            if range.length > 0 {
                target = range
            } else if range.location > 0 {
                // Respect UTF-16 surrogate pairs / composed character sequences (e.g., emoji)
                target = nsText.rangeOfComposedCharacterSequence(at: range.location - 1)
            } else {
                deletedRanges.append(NSRange(location: 0, length: 0))
                continue
            }
            if shouldChangeText(in: target, replacementString: "") {
                textStorage?.replaceCharacters(in: target, with: "")
                deletedRanges.append(target)
            } else {
                deletedRanges.append(NSRange(location: range.location, length: 0))
            }
        }
        didChangeText()
        undoManager?.endUndoGrouping()

        let forwardDeleted = Array(deletedRanges.reversed())
        var cumulativeRemoved = 0
        var updatedRanges: [NSRange] = []
        let maxLen = (self.string as NSString).length
        for target in forwardDeleted {
            let newCaret = min(maxLen, max(0, target.location - cumulativeRemoved))
            updatedRanges.append(NSRange(location: newCaret, length: 0))
            cumulativeRemoved += target.length
        }
        setMultiCursors(updatedRanges)
    }

    private func identifierWordRange(at location: Int, in nsText: NSString) -> NSRange {
        guard nsText.length > 0 else { return NSRange(location: 0, length: 0) }
        let idx = min(location, nsText.length - 1)
        func isIdent(_ ch: unichar) -> Bool {
            (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || (ch >= 48 && ch <= 57) || ch == 95
        }
        var start = idx
        if !isIdent(nsText.character(at: start)) {
            if start > 0 && isIdent(nsText.character(at: start - 1)) {
                start -= 1
            } else {
                return NSRange(location: location, length: 0)
            }
        }
        var end = start + 1
        while start > 0 && isIdent(nsText.character(at: start - 1)) { start -= 1 }
        while end < nsText.length && isIdent(nsText.character(at: end)) { end += 1 }
        return NSRange(location: start, length: end - start)
    }

    // MARK: - SourceKit-LSP Quick Help (⌥-Click / ⌃⌘?)

    func requestQuickHelp(at charIndex: Int) {
        quickHelpTask?.cancel()
        quickHelpPopover?.close()

        let textSnapshot = self.string
        let nsText = textSnapshot as NSString
        guard nsText.length > 0 else { return }
        let clamped = max(0, min(charIndex, nsText.length - 1))
        let (lineIdx, colIdx, _, _) = completionContext(at: clamped, in: nsText)

        quickHelpTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let info = await SourceKitLSPService.shared.hover(
                for: textSnapshot,
                line: lineIdx,
                character: colIdx
            )
            guard !Task.isCancelled, let info, self.string == textSnapshot else { return }
            self.showQuickHelpPopover(info, at: clamped)
        }
    }

    private func showQuickHelpPopover(_ info: LSPHoverInfo, at charIndex: Int) {
        guard let layoutManager, let textContainer else { return }
        let nsText = self.string as NSString
        let glyphIndex = nsText.length > 0
            ? layoutManager.glyphIndexForCharacter(at: min(max(0, charIndex), nsText.length - 1))
            : 0
        var anchorRect: NSRect
        if glyphIndex < layoutManager.numberOfGlyphs {
            anchorRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: textContainer)
            anchorRect.origin.x += textContainerOrigin.x
            anchorRect.origin.y += textContainerOrigin.y
        } else {
            anchorRect = NSRect(x: textContainerOrigin.x + 8, y: textContainerOrigin.y + 8, width: 8, height: 18)
        }

        quickHelpPopover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: QuickHelpPopoverView(info: info))
        popover.show(relativeTo: anchorRect, of: self, preferredEdge: .maxY)
        quickHelpPopover = popover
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

@MainActor
@Observable
private final class CompletionPopupModel {
    var items: [LSPCompletionItem] = []
    var selectedIndex: Int = 0
    var onSelect: ((LSPCompletionItem) -> Void)?
}

private struct CompletionPopupView: View {
    var model: CompletionPopupModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { idx, item in
                        let selected = idx == model.selectedIndex
                        HStack(spacing: 8) {
                            Text(item.kind.badgeLetter)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .frame(width: 18, height: 18)
                                .background(kindColor(item.kind), in: .rect(cornerRadius: 4))

                            Text(item.label)
                                .font(.system(size: 12, weight: selected ? .semibold : .regular, design: .monospaced))
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            if !item.detail.isEmpty {
                                Text(item.detail)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(selected ? Color.accentColor.opacity(0.22) : Color.clear)
                        )
                        .contentShape(.rect(cornerRadius: 7))
                        .id(idx)
                        .onTapGesture {
                            model.onSelect?(item)
                        }
                    }
                }
                .padding(6)
            }
            .onChange(of: model.selectedIndex) { _, newIdx in
                proxy.scrollTo(newIdx, anchor: .center)
            }
        }
        .frame(width: 340, height: min(260, CGFloat(max(1, model.items.count)) * 30 + 14))
    }

    private func kindColor(_ kind: LSPCompletionItem.Kind) -> Color {
        switch kind {
        case .method, .function: return .purple
        case .property, .variable: return .teal
        case .type: return .cyan
        case .enumCase: return .orange
        case .keyword: return .pink
        case .module: return .blue
        case .other: return .gray
        }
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
            guard glyphIndex < layoutManager.numberOfGlyphs else { break }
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
                guard glyphIndex < layoutManager.numberOfGlyphs else { break }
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

    public func baseTextColor(isDark: Bool, theme: EditorColorTheme = .swiftDenDefault) -> NSColor {
        theme.palette(forSystemDark: isDark).baseText
    }

    public func highlight(
        storage: NSTextStorage,
        fontSize: CGFloat,
        isDark: Bool,
        theme: EditorColorTheme = .swiftDenDefault
    ) {
        let fullRange = NSRange(location: 0, length: storage.length)
        guard fullRange.length > 0 else { return }

        let palette = theme.palette(forSystemDark: isDark)
        let regularFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let boldFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .semibold)

        storage.beginEditing()
        storage.setAttributes([
            .font: regularFont,
            .foregroundColor: palette.baseText
        ], range: fullRange)

        let text = storage.string

        applyRule(memberRegex, in: text, range: fullRange, storage: storage, color: palette.member, font: regularFont)
        applyRule(typeRegex, in: text, range: fullRange, storage: storage, color: palette.type, font: regularFont)
        applyRule(numberRegex, in: text, range: fullRange, storage: storage, color: palette.number, font: regularFont)
        applyRule(attributeRegex, in: text, range: fullRange, storage: storage, color: palette.attribute, font: boldFont)
        applyRule(keywordRegex, in: text, range: fullRange, storage: storage, color: palette.keyword, font: boldFont)
        applyRule(stringRegex, in: text, range: fullRange, storage: storage, color: palette.string, font: regularFont)
        applyRule(multilineStringRegex, in: text, range: fullRange, storage: storage, color: palette.string, font: regularFont)
        applyRule(lineCommentRegex, in: text, range: fullRange, storage: storage, color: palette.comment, font: regularFont)
        applyRule(blockCommentRegex, in: text, range: fullRange, storage: storage, color: palette.comment, font: regularFont)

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

// MARK: - SourceKit-LSP Quick Help Popover

private struct QuickHelpPopoverView: View {
    let info: LSPHoverInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "questionmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                Text("Quick Help")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("sourcekit-lsp")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                Text(info.declaration)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(.primary.opacity(0.06), in: .rect(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(.primary.opacity(0.10), lineWidth: 1)
            )

            if !info.documentation.isEmpty {
                ScrollView {
                    Text(info.documentation)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 200)
            }
        }
        .padding(14)
        .frame(width: 400)
    }
}
