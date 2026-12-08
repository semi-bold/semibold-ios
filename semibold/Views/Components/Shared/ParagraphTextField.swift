import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A growing, multi-line text input for a single paragraph block.
///
/// SwiftUI's `TextField`/`TextEditor` don't expose the cursor position or
/// let Return be intercepted before it inserts a newline, both of which
/// `Planning_4_BlockCreateFlow`'s Enter-to-create behavior needs
/// (PLANNING §5.4, §13.1: "Enter → 현재 블록 뒤에 새 paragraph block
/// 생성"). This wraps a `UITextView` to provide that, while still
/// reporting plain text back to SwiftUI via a binding.
struct ParagraphTextField: UIViewRepresentable {
    let blockId: String

    @Binding var text: String

    /// The typography this block's text is shown in — `AppTheme.Typography
    /// .body` for a plain paragraph, or `.heading1`/`.heading2`/`.heading3`
    /// for a `.heading` block (§7.1/§7.3's `# `/`## `/`### ` conversions).
    /// Defaults to `.body` so existing call sites don't need to change.
    var textStyle: TextStyleToken = AppTheme.Typography.body

    /// The text color this block's content is shown in —
    /// `AppTheme.Colors.Content.primary` for most blocks, or `.text2` for a
    /// `.blockquote` block's dimmed quote text (§7.1/§7.3's `> quote`
    /// syntax). Defaults to `.text1` so existing call sites don't need to
    /// change.
    var textColor: Color = AppTheme.Colors.Content.primary

    /// Whether this block's text is shown in a monospaced font — `true`
    /// for a `.codeBlock` block's code (§7.1/§7.3's ` ```lang ` syntax), so
    /// code reads distinctly from prose. Defaults to `false` so existing
    /// call sites don't need to change.
    var isMonospaced: Bool = false

    /// Called as the user edits this block's text, so the document
    /// editor can save the change.
    var onTextChange: (String) -> Void

    /// Called when the user presses Return, with the cursor's character
    /// offset into `text` at the time of the press — everything after
    /// that offset moves into the new block created right below this one.
    var onEnter: (_ cursorOffset: Int) -> Void

    /// Called when the user presses Backspace with the cursor at the very
    /// start of this block's text (offset 0), so the editor can merge this
    /// block into the previous one or delete it
    /// (`Planning_4_BlockCreateFlow`, PLANNING §13.1 "Backspace at empty
    /// block: 이전 블록과 병합 또는 현재 블록 삭제").
    var onBackspaceAtStart: () -> Void

    /// Called on a hardware Tab press (`tasks/NO-009.md` §2.1/§3.3), so a
    /// focused list item can nest one level under its previous sibling.
    /// `nil` for every non-list block — see `IndentableTextView.keyCommands`
    /// for why leaving this `nil` also leaves Tab's default behavior
    /// (inserting a tab character) untouched. Only used for the *hardware*
    /// Tab path — the on-screen keyboard toolbar's indent button is wired
    /// independently, by `DetailScreen` configuring
    /// `AccessoryToolbarCoordinator.shared` directly off `focusedBlockId`,
    /// not through this per-row property (see that coordinator's doc
    /// comment for why).
    var onIndent: (() -> Void)? = nil

    /// Called on a hardware Shift+Tab press (`tasks/NO-009.md` §2.1/§3.3),
    /// so a focused nested list item can be promoted back under its
    /// grandparent. `nil` for every non-list block, same as `onIndent` —
    /// same hardware-only scope as `onIndent`'s doc comment explains.
    var onOutdent: (() -> Void)? = nil

    /// A one-shot selection to apply once this block becomes focused: a
    /// caret (zero length) at e.g. the merge point after a Backspace-at-start,
    /// or the range that keeps the same text selected after an inline format
    /// toggle. Cleared back to `nil` once it's been applied.
    @Binding var selectionToApply: NSRange?

    /// Monospaced for code blocks, otherwise the system font at `textStyle`'s size/weight.
    var baseFont: UIFont {
        if isMonospaced {
            return UIFont.monospacedSystemFont(ofSize: textStyle.size, weight: textStyle.weight.uiFontWeight)
        }
        return UIFont.systemFont(ofSize: textStyle.size, weight: textStyle.weight.uiFontWeight)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = IndentableTextView()
        textView.delegate = context.coordinator
        textView.font = baseFont
        textView.backgroundColor = .clear
        textView.textColor = UIColor(textColor)
        textView.isScrollEnabled = false
        textView.allowsEditingTextAttributes = false
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.text = text
        restyle(textView)
        textView.onIndent = onIndent
        textView.onOutdent = onOutdent
        BlockTextViewRegistry.shared.register(blockId: blockId, textView: textView)
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        // `Coordinator.parent` is only set once, in `makeCoordinator()` —
        // refresh it on every update so `onEnter`/`onBackspaceAtStart`
        // (which close over this call's `text`/`content`, not a value
        // handed to them at call time the way `onTextChange`'s `String`
        // argument is) run against this render's callbacks and captured
        // state instead of whatever was current the first time this row
        // appeared. Without this, a stale capture of e.g. `content
        // .plainText` from that first (often-empty) render would silently
        // stand in for the text actually on screen.
        context.coordinator.parent = self

        BlockTextViewRegistry.shared.register(blockId: blockId, textView: uiView)

        // Same rationale as `context.coordinator.parent` above — refresh
        // these on every update so a hardware Tab/Shift+Tab press always
        // calls this render's `onIndent`/`onOutdent` (closing over the
        // right block id) rather than whatever closure happened to be
        // current the first time this row appeared.
        if let indentableTextView = uiView as? IndentableTextView {
            indentableTextView.onIndent = onIndent
            indentableTextView.onOutdent = onOutdent
        }

        var needsRestyle = false
        if uiView.text != text {
            replaceText(in: uiView, coordinator: context.coordinator)
            needsRestyle = true
        }

        // UITextView.font/textColor read index 0, which may be a dimmed delimiter.
        let color = UIColor(textColor)
        if context.coordinator.appliedFont != baseFont || context.coordinator.appliedColor != color {
            context.coordinator.appliedFont = baseFont
            context.coordinator.appliedColor = color
            needsRestyle = true
        }

        if needsRestyle {
            restyle(uiView)
        }

        if let requested = selectionToApply {
            applyRequestedSelection(requested, to: uiView, coordinator: context.coordinator)
            DispatchQueue.main.async {
                selectionToApply = nil
            }
        }
    }

    /// Waits for a deferred external text push so the range lands on the new text.
    func applyRequestedSelection(_ range: NSRange, to textView: UITextView, coordinator: Coordinator) {
        if coordinator.deferredExternalText != nil {
            coordinator.deferredSelection = range
        } else {
            Self.applySelection(range, to: textView)
        }
    }

    static func applySelection(_ range: NSRange, to textView: UITextView) {
        let length = textView.text.utf16.count
        let location = min(max(range.location, 0), length)
        textView.selectedRange = NSRange(location: location, length: min(max(range.length, 0), length - location))
    }

    /// Assigning text moves the caret to the end; keep it where the user was.
    func replaceText(in textView: UITextView, coordinator: Coordinator? = nil) {
        // Assigning text would cancel composition; hold the push until it ends.
        guard textView.markedTextRange == nil else {
            coordinator?.deferredExternalText = text
            return
        }
        coordinator?.deferredExternalText = nil
        let selection = textView.selectedRange
        textView.text = text
        let length = textView.text.utf16.count
        let location = min(selection.location, length)
        textView.selectedRange = NSRange(location: location, length: min(selection.length, length - location))
    }

    /// Code blocks are literal text, so they skip inline styling.
    func restyle(_ textView: UITextView) {
        guard textView.markedTextRange == nil else { return }
        let base = InlineMarkdownStyler.baseAttributes(font: baseFont, color: UIColor(textColor))
        let spans = isMonospaced ? [] : InlineMarkdownParser.parse(textView.text)
        textView.textStorage.beginEditing()
        InlineMarkdownStyler.apply(
            to: textView.textStorage, baseFont: baseFont, baseColor: UIColor(textColor), spans: spans
        )
        textView.textStorage.endEditing()
        textView.typingAttributes = base
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    static func dismantleUIView(_ uiView: UITextView, coordinator: Coordinator) {
        BlockTextViewRegistry.shared.unregister(blockId: coordinator.parent.blockId)
    }

    /// Without this override, SwiftUI falls back to `UITextView`'s own
    /// sizing, which — since `isScrollEnabled = false` gives it no fixed
    /// width to wrap against — hugs the width of its *text content*
    /// instead of filling `proposal.width` (the row's full width, per the
    /// call sites' `.frame(maxWidth: .infinity)`). The row's background
    /// still visually spans the full width regardless (that's painted by
    /// an ancestor view), but the `UITextView`'s actual bounds — and so
    /// its tappable area — end up only as wide as the text, leaving
    /// everything past it in the row untappable. Explicitly returning the
    /// proposed width (falling back to the view's current width if none
    /// is proposed) fixes that, while height still comes from the text
    /// content, preserving the auto-growing multi-line behavior.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.bounds.width
        let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: height)
    }

    /// Forwards `UITextView` editing events back to SwiftUI, and turns a
    /// plain Return keypress into "create a new block here" instead of
    /// letting it insert a newline.
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ParagraphTextField
        var appliedFont: UIFont?
        var appliedColor: UIColor?

        init(_ parent: ParagraphTextField) {
            self.parent = parent
        }

        /// An empty menu suppresses the system menu; the app's own menu is shown by `TextSelectionMenuPresenter`.
        /// Shortcuts (Cmd+C/X/V/A) bypass the menu and still reach `copy`/`cut`/`paste`.
        func textView(
            _ textView: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            UIMenu(children: [])
        }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            if text.isEmpty && range.location == 0 && range.length == 0 {
                // Backspace pressed with the caret at the very start of the
                // block's text — let the editor decide whether to merge
                // this block into the previous one or delete it.
                parent.onBackspaceAtStart()
                return false
            }

            guard text == "\n" else { return true }

            let cursorOffset = range.location
            parent.onEnter(cursorOffset)
            return false
        }

        var deferredExternalText: String?
        var deferredSelection: NSRange?

        /// Styling is skipped while composing; catch up once the syllable commits.
        func compositionDidEnd(_ textView: UITextView) {
            guard textView.markedTextRange == nil else { return }
            if let deferred = deferredExternalText {
                deferredExternalText = nil
                // Binding was overwritten by the composing text; the external value wins.
                parent.text = deferred
                parent.replaceText(in: textView, coordinator: self)
                parent.onTextChange(deferred)
                if let selection = deferredSelection {
                    deferredSelection = nil
                    ParagraphTextField.applySelection(selection, to: textView)
                }
            }
            parent.restyle(textView)
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            compositionDidEnd(textView)
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.restyle(textView)
            parent.text = textView.text
            parent.onTextChange(textView.text)
        }
    }
}

/// A `UITextView` subclass that turns a hardware Tab/Shift+Tab press into
/// `onIndent`/`onOutdent`, rather than the character `UITextViewDelegate
/// .shouldChangeTextIn` sees on every other keypress
/// (`05-onscreen-keyboard-indent-toolbar` brief, `tasks/NO-009.md` §3.3).
///
/// `shouldChangeTextIn` (used for Enter/Backspace above) only fires when a
/// keypress actually changes the text — Shift+Tab typically inserts no
/// character at all, so it never reaches that delegate method
/// (`tasks/NO-009.md` §3.3). `UIKeyCommand`s registered via this
/// `UIResponder` override, by contrast, are consulted directly against a
/// hardware key event before any text insertion happens, so they can catch
/// Tab and Shift+Tab regardless of whether either would otherwise insert a
/// character.
///
/// `keyCommands` only advertises the Tab/Shift+Tab commands while the
/// matching `onIndent`/`onOutdent` closure is non-`nil` — when both are
/// `nil` (every non-list block), this returns `nil` and Tab falls through
/// to `UITextView`'s own default handling (inserting a tab character),
/// unchanged from before this type existed. This is the *only* thing this
/// type is responsible for — unlike an earlier version of this file, it
/// knows nothing about the on-screen keyboard toolbar at all. That's
/// `AccessoryToolbarCoordinator`'s job, driven entirely from
/// `DetailScreen` observing `focusedBlockId`, independent of any
/// particular block's view — see that coordinator's doc comment for why.
/// `inputAccessoryView` unconditionally returns the shared toolbar; this
/// type has no per-instance opinion on what it shows.
final class IndentableTextView: UITextView {
    var onIndent: (() -> Void)?
    var onOutdent: (() -> Void)?

    var pasteboard: UIPasteboard = .general

    /// Broadcasts via notification instead of the delegate so SwiftUI never observes selection changes.
    override var selectedTextRange: UITextRange? {
        didSet {
            let range = selectedRange
            guard range != lastBroadcastSelection else { return }
            lastBroadcastSelection = range
            NotificationCenter.default.post(name: .blockTextSelectionDidChange, object: self)
        }
    }

    private var lastBroadcastSelection: NSRange?

    override var text: String! {
        didSet { lastBroadcastSelection = nil }
    }

    override var attributedText: NSAttributedString! {
        didSet { lastBroadcastSelection = nil }
    }

    override func copy(_ sender: Any?) {
        writeSelectionAsPlainText()
    }

    override func cut(_ sender: Any?) {
        guard let range = selectedTextRange, !range.isEmpty else { return }
        writeSelectionAsPlainText()
        deleteBackward()
    }

    override func paste(_ sender: Any?) {
        guard let string = pasteboard.string, !string.isEmpty else {
            super.paste(sender)
            return
        }
        insertText(string)
    }

    private func writeSelectionAsPlainText() {
        guard selectedRange.length > 0 else { return }
        let selected = (text as NSString).substring(with: selectedRange)
        pasteboard.setItems([[UTType.utf8PlainText.identifier: selected]])
    }

    override func unmarkText() {
        super.unmarkText()
        (delegate as? ParagraphTextField.Coordinator)?.compositionDidEnd(self)
    }

    override var keyCommands: [UIKeyCommand]? {
        var commands: [UIKeyCommand] = []
        if onIndent != nil {
            commands.append(
                UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(handleIndentKeyCommand))
            )
        }
        if onOutdent != nil {
            commands.append(
                UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(handleOutdentKeyCommand))
            )
        }
        return commands.isEmpty ? nil : commands
    }

    /// Always the shared toolbar — every block gets at least its
    /// keyboard-dismiss button, and `AccessoryToolbarCoordinator` (not
    /// this type) decides what else it shows. `UITextView
    /// .inputAccessoryView` is read-write (`{ get set }`) on
    /// `UIResponder`, so overriding it needs a `set` too, even though
    /// nothing outside this type ever assigns it.
    override var inputAccessoryView: UIView? {
        get { AccessoryToolbarCoordinator.shared.accessoryView }
        set { /* Always the shared toolbar — intentionally ignored. */ }
    }

    /// The `UIKeyCommand` target-action for a plain Tab press — a thin
    /// `@objc` forwarder to `onIndent` so tests can also call it directly,
    /// the same way a real Tab press would, without needing to simulate an
    /// actual hardware key event.
    @objc func handleIndentKeyCommand() {
        onIndent?()
    }

    /// The `UIKeyCommand` target-action for a Shift+Tab press — see
    /// `handleIndentKeyCommand`.
    @objc func handleOutdentKeyCommand() {
        onOutdent?()
    }
}

/// Coordinates the single keyboard accessory toolbar shared by every block
/// in the document, instead of each block's `IndentableTextView` building
/// (or even just deciding whether to show) its own — a document with N
/// blocks only ever has one focused block at a time, so per-block toolbar
/// logic was both wasteful (measurable main-thread cost reconstructing
/// `UIToolbar`/`UIButton`s on every keystroke, for every row, regardless
/// of focus — see this file's git history for the incident) and tangled
/// three unrelated concerns into one `UITextView` subclass: changing which
/// block is focused, the OS bringing up the keyboard for it, and this
/// toolbar's content.
///
/// This type owns none of that entanglement — it doesn't know about
/// `IndentableTextView`, `becomeFirstResponder`, or SwiftUI focus at all.
/// It's configured from exactly one place, `DetailScreen`'s
/// `.onChange(of: focusedBlockId)`, which independently observes
/// `@FocusState` (the actual ground truth for "what's focused right now,"
/// covering both a programmatic focus move like Enter *and* the user
/// directly tapping a different block — `viewModel.focusedBlockId` only
/// ever reflects the former) and looks up that block's kind/capabilities
/// to call `configure(...)`. Whatever caused the focus change, and
/// whatever the OS does to actually show the keyboard, are separate
/// concerns this type has no dependency on.
final class AccessoryToolbarCoordinator: NSObject {
    static let shared = AccessoryToolbarCoordinator()

    private override init() {}

    private var onIndent: (() -> Void)?
    private var onOutdent: (() -> Void)?
    private var onFormat: ((InlineFormatKind) -> Void)?
    private var onDismissKeyboard: (() -> Void)?

    // 툴바와 키보드 사이 간격.
    static let keyboardGap: CGFloat = AppTheme.Spacing.sm
    // HIG 최소 터치 영역. 보이는 배경(32pt)보다 넓게 잡아 탭이 빗나가지 않게 한다.
    static let buttonTouchSize: CGFloat = 44
    static let barHeight: CGFloat = AppTheme.Spacing.xxxl
    static let buttonVisualSize: CGFloat = AppTheme.Spacing.xl
    static let buttonVisualGap: CGFloat = AppTheme.Spacing.sm
    // 버튼 배경 간 간격 8pt → 피치 40pt. 터치 영역(44pt)은 4pt씩 겹친다.
    static let buttonPitch: CGFloat = buttonVisualSize + buttonVisualGap
    static let buttonSpacing: CGFloat = buttonPitch - buttonTouchSize
    static let hairline: CGFloat = 1
    static let separatorWidth: CGFloat = hairline
    static let separatorHeight: CGFloat = AppTheme.Spacing.lg
    // 아이콘 고유 크기(스페이싱 아님).
    static let iconPointSize: CGFloat = 20
    static let iconBoxSize: CGFloat = 20
    // 구분선 양옆도 버튼 배경과 같은 간격이 되도록 터치 여백을 뺀 값.
    static let separatorSpacing: CGFloat = buttonVisualGap - (buttonTouchSize - buttonVisualSize) / 2

    lazy var accessoryView: UIView = {
        let container = UIView(frame: CGRect(
            x: 0, y: 0, width: 0, height: Self.barHeight + Self.keyboardGap
        ))
        container.autoresizingMask = [.flexibleWidth]
        container.backgroundColor = .clear
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(toolbar)
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: container.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: Self.barHeight)
        ])
        return container
    }()

    lazy var toolbar: AccessoryToolbarView = AccessoryToolbarView(dismissButton: dismissButton)

    lazy var boldButton = makeButton(
        systemName: "bold", label: "굵게", action: #selector(handleBoldTap)
    )
    lazy var italicButton = makeButton(
        systemName: "italic", label: "기울임", action: #selector(handleItalicTap)
    )
    lazy var codeButton = makeButton(
        systemName: "chevron.left.forwardslash.chevron.right", label: "코드", action: #selector(handleCodeTap)
    )
    lazy var outdentButton = makeButton(
        systemName: "decrease.indent", label: "내어쓰기", action: #selector(handleOutdentTap)
    )
    lazy var indentButton = makeButton(
        systemName: "increase.indent", label: "들여쓰기", action: #selector(handleIndentTap)
    )
    /// Uses the same custom `IconKeyboardHide` asset (a template-rendered
    /// SVG in `Assets.xcassets`) as the Figma `KeyboardToolbar_States`
    /// frame's dismiss icon, instead of the system `"keyboard"` SF Symbol —
    /// matches `BackButtonIcon`'s `IconHome` asset's rationale for going
    /// custom over a system glyph.
    lazy var dismissButton = makeButton(
        image: UIImage(named: "IconKeyboardHide")?.withRenderingMode(.alwaysTemplate),
        label: "키보드 내리기",
        tint: UIColor(AppTheme.Colors.Content.primary),
        action: #selector(handleDismissTap)
    )

    private func makeButton(systemName: String, label: String, action: Selector) -> AccessoryToolbarButton {
        let config = UIImage.SymbolConfiguration(pointSize: Self.iconPointSize)
        let symbol = UIImage(systemName: systemName, withConfiguration: config)?.withRenderingMode(.alwaysTemplate)
        return makeButton(image: symbol.map(Self.fittedToIconBox), label: label, action: action)
    }

    /// Scales a symbol down so it fits the Figma 20x20 icon box.
    static func fittedToIconBox(_ image: UIImage) -> UIImage {
        let box = iconBoxSize
        let scale = min(1, box / image.size.width, box / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }.withRenderingMode(.alwaysTemplate)
    }

    private func makeButton(
        image: UIImage?, label: String, tint: UIColor = UIColor(AppTheme.Colors.Content.secondary), action: Selector
    ) -> AccessoryToolbarButton {
        let button = AccessoryToolbarButton(type: .system)
        button.setImage(image, for: .normal)
        button.tintColor = tint
        button.accessibilityLabel = label
        button.addTarget(self, action: action, for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: Self.buttonTouchSize),
            button.heightAnchor.constraint(equalToConstant: Self.buttonTouchSize)
        ])
        return button
    }

    /// The entire configuration surface for the shared toolbar — called
    /// once per focus change from `DetailScreen`, never per block/row.
    /// Bold/italic/code are always shown. `onIndent` non-`nil` is what
    /// decides whether the outdent/indent buttons follow a separator (`nil`
    /// for a non-list block); `canIndent`/`canOutdent` only matter then.
    func configure(
        canIndent: Bool,
        canOutdent: Bool,
        onIndent: (() -> Void)?,
        onOutdent: (() -> Void)?,
        onFormat: ((InlineFormatKind) -> Void)? = nil,
        onDismissKeyboard: (() -> Void)?
    ) {
        self.onIndent = onIndent
        self.onOutdent = onOutdent
        self.onFormat = onFormat
        self.onDismissKeyboard = onDismissKeyboard
        var leading: [UIView] = [boldButton, italicButton, codeButton]
        if onIndent != nil {
            // outdent (내어쓰기, 왼쪽 방향) → indent (들여쓰기, 오른쪽 방향)
            leading += [toolbar.separator, outdentButton, indentButton]
        }
        toolbar.setLeadingViews(leading)
        indentButton.isEnabled = canIndent
        indentButton.alpha = canIndent ? 1.0 : 0.35
        outdentButton.isEnabled = canOutdent
        outdentButton.alpha = canOutdent ? 1.0 : 0.35
    }

    @objc private func handleBoldTap() { onFormat?(.bold) }
    @objc private func handleItalicTap() { onFormat?(.italic) }
    @objc private func handleCodeTap() { onFormat?(.inlineCode) }

    /// The toolbar's indent button tap — only calls `onIndent` while
    /// `indentButton` is enabled, so a not-currently-indentable item's
    /// dimmed indent button stays inert even if it somehow still receives
    /// a tap (belt and suspenders alongside `configure(...)` disabling the
    /// button itself) — mirrors `handleOutdentTap()`.
    @objc private func handleIndentTap() {
        guard indentButton.isEnabled else { return }
        onIndent?()
    }

    /// The toolbar's outdent button tap — only calls `onOutdent` while
    /// `outdentButton` is enabled, so a top-level item's dimmed outdent
    /// button stays inert even if it somehow still receives a tap (belt
    /// and suspenders alongside `configure(...)` disabling the button
    /// itself).
    @objc private func handleOutdentTap() {
        guard outdentButton.isEnabled else { return }
        onOutdent?()
    }

    /// The toolbar's keyboard-dismiss button tap.
    @objc private func handleDismissTap() {
        onDismissKeyboard?()
    }
}

/// 44pt touch area with a centered 32pt rounded background.
final class AccessoryToolbarButton: UIButton {
    private let backgroundPlate = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        let side = AccessoryToolbarCoordinator.buttonVisualSize
        backgroundPlate.isUserInteractionEnabled = false
        backgroundPlate.backgroundColor = UIColor(AppTheme.Colors.Neutral.n700)
        backgroundPlate.layer.cornerRadius = AppTheme.Radius.md
        backgroundPlate.translatesAutoresizingMaskIntoConstraints = false
        insertSubview(backgroundPlate, at: 0)
        NSLayoutConstraint.activate([
            backgroundPlate.widthAnchor.constraint(equalToConstant: side),
            backgroundPlate.heightAnchor.constraint(equalToConstant: side),
            backgroundPlate.centerXAnchor.constraint(equalTo: centerXAnchor),
            backgroundPlate.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// UIButton adds/reorders its image view lazily, which can put it behind the plate.
    override func layoutSubviews() {
        super.layoutSubviews()
        sendSubviewToBack(backgroundPlate)
    }

    var plateIsBehindImage: Bool {
        guard let imageView, let plateIndex = subviews.firstIndex(of: backgroundPlate),
              let imageIndex = subviews.firstIndex(of: imageView) else { return false }
        return plateIndex < imageIndex
    }
}

/// Bar from `KeyboardToolbar_States`: left-aligned button group, dismiss
/// pinned right. Buttons are 44pt wide but their 32pt plates sit 8pt apart,
/// so neighbouring hit areas overlap; `hitTest` splits the overlap evenly.
final class AccessoryToolbarView: UIView {
    let separator = UIView()
    private let leadingStack = UIStackView()

    /// Left group (in order) followed by dismiss.
    var orderedViews: [UIView] { leadingStack.arrangedSubviews + [dismissButton] }

    private let dismissButton: UIView

    init(dismissButton: UIView) {
        self.dismissButton = dismissButton
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: AccessoryToolbarCoordinator.barHeight))
        autoresizingMask = [.flexibleWidth]
        backgroundColor = UIColor(AppTheme.Colors.Neutral.n800)

        let line = UIView()
        line.backgroundColor = UIColor(AppTheme.Colors.Stroke.divider)
        separator.backgroundColor = UIColor(AppTheme.Colors.Stroke.divider)
        separator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            separator.widthAnchor.constraint(equalToConstant: AccessoryToolbarCoordinator.separatorWidth),
            separator.heightAnchor.constraint(equalToConstant: AccessoryToolbarCoordinator.separatorHeight)
        ])

        leadingStack.axis = .horizontal
        leadingStack.alignment = .center
        leadingStack.spacing = AccessoryToolbarCoordinator.buttonSpacing
        let inset = (AccessoryToolbarCoordinator.buttonTouchSize - AccessoryToolbarCoordinator.buttonVisualSize) / 2
        [line, leadingStack, dismissButton].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.heightAnchor.constraint(equalToConstant: AccessoryToolbarCoordinator.hairline),
            leadingStack.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: AppTheme.Spacing.sm - inset),
            leadingStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            dismissButton.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -(AppTheme.Spacing.sm - inset)),
            dismissButton.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Splits the overlapping touch areas evenly: the nearest button center wins.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard let hit, hit.isDescendant(of: leadingStack) else { return hit }
        let buttons = leadingStack.arrangedSubviews.filter { $0 is AccessoryToolbarButton }
        let covering = buttons.filter { convert($0.bounds, from: $0).contains(point) }
        return covering.min { abs(convert($0.center, from: leadingStack).x - point.x)
            < abs(convert($1.center, from: leadingStack).x - point.x) } ?? hit
    }

    func setLeadingViews(_ views: [UIView]) {
        leadingStack.arrangedSubviews.forEach { leadingStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        views.forEach { leadingStack.addArrangedSubview($0) }
        if let index = views.firstIndex(of: separator) {
            leadingStack.setCustomSpacing(AccessoryToolbarCoordinator.separatorSpacing, after: views[index - 1])
            leadingStack.setCustomSpacing(AccessoryToolbarCoordinator.separatorSpacing, after: separator)
        }
    }
}

private extension Font.Weight {
    /// Maps a SwiftUI font weight to its `UIFont.Weight` equivalent, so
    /// `ParagraphTextField`'s `UITextView` can match an `AppTheme`
    /// typography token's weight exactly.
    var uiFontWeight: UIFont.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        default: return .regular
        }
    }
}
