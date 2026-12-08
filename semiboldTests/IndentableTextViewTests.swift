import Testing
import UIKit

@testable import semibold

/// Tests for `IndentableTextView` and `AccessoryToolbarCoordinator`
/// (`Views/Components/Shared/ParagraphTextField.swift`).
///
/// `IndentableTextView` is now responsible for exactly one thing: turning
/// a hardware Tab/Shift+Tab press into `onIndent`/`onOutdent`
/// (`tasks/NO-009.md` §2.1/§3.3). It has no opinion on the on-screen
/// keyboard toolbar at all — `inputAccessoryView` unconditionally returns
/// `AccessoryToolbarCoordinator.shared.toolbar`, and that coordinator is
/// configured entirely independently by `DetailScreen` observing
/// `focusedBlockId`, not by anything on this type. Simulating an actual
/// hardware key event, or mounting a real window to test focus-driven
/// behavior, isn't practical in this test target — so these instead check
/// the things that make both correct without either.
@MainActor
struct IndentableTextViewTests {
    @Test("keyCommands is nil when neither onIndent nor onOutdent is set — Tab keeps its default behavior")
    func keyCommandsIsNilWithNoHandlers() {
        let textView = IndentableTextView()

        #expect(textView.keyCommands == nil)
    }

    @Test("keyCommands advertises only a plain-Tab command when onIndent is set but onOutdent isn't")
    func keyCommandsAdvertisesOnlyTabWhenOnlyOnIndentSet() throws {
        let textView = IndentableTextView()
        textView.onIndent = {}

        let commands = try #require(textView.keyCommands)

        #expect(commands.count == 1)
        #expect(commands[0].input == "\t")
        #expect(commands[0].modifierFlags == [])
    }

    @Test("keyCommands advertises only a Shift+Tab command when onOutdent is set but onIndent isn't")
    func keyCommandsAdvertisesOnlyShiftTabWhenOnlyOnOutdentSet() throws {
        let textView = IndentableTextView()
        textView.onOutdent = {}

        let commands = try #require(textView.keyCommands)

        #expect(commands.count == 1)
        #expect(commands[0].input == "\t")
        #expect(commands[0].modifierFlags == .shift)
    }

    @Test("keyCommands advertises both Tab and Shift+Tab when both handlers are set")
    func keyCommandsAdvertisesBothWhenBothHandlersSet() throws {
        let textView = IndentableTextView()
        textView.onIndent = {}
        textView.onOutdent = {}

        let commands = try #require(textView.keyCommands)

        #expect(commands.count == 2)
        #expect(commands.contains { $0.input == "\t" && $0.modifierFlags == [] })
        #expect(commands.contains { $0.input == "\t" && $0.modifierFlags == .shift })
    }

    @Test("The plain-Tab key command's target-action calls onIndent, not onOutdent")
    func handleIndentKeyCommandCallsOnlyOnIndent() {
        let textView = IndentableTextView()
        var indentCallCount = 0
        var outdentCallCount = 0
        textView.onIndent = { indentCallCount += 1 }
        textView.onOutdent = { outdentCallCount += 1 }

        textView.handleIndentKeyCommand()

        #expect(indentCallCount == 1)
        #expect(outdentCallCount == 0)
    }

    @Test("The Shift+Tab key command's target-action calls onOutdent, not onIndent")
    func handleOutdentKeyCommandCallsOnlyOnOutdent() {
        let textView = IndentableTextView()
        var indentCallCount = 0
        var outdentCallCount = 0
        textView.onIndent = { indentCallCount += 1 }
        textView.onOutdent = { outdentCallCount += 1 }

        textView.handleOutdentKeyCommand()

        #expect(indentCallCount == 0)
        #expect(outdentCallCount == 1)
    }

    // MARK: - `inputAccessoryView` — always the shared toolbar

    @Test("inputAccessoryView is always the shared coordinator's toolbar — IndentableTextView has no opinion on it")
    func inputAccessoryViewIsAlwaysTheSharedToolbar() {
        let textView = IndentableTextView()

        #expect(textView.inputAccessoryView === AccessoryToolbarCoordinator.shared.accessoryView)
        #expect(AccessoryToolbarCoordinator.shared.toolbar.superview === AccessoryToolbarCoordinator.shared.accessoryView)
    }

    /// The whole point of the redesign: a document with many blocks must
    /// only ever have ONE toolbar, not one per block — verified directly
    /// by checking that two entirely separate `IndentableTextView`
    /// instances (as two different blocks would have) report the exact
    /// same `inputAccessoryView` object, with no configuration needed at
    /// all to make that true.
    @Test("inputAccessoryView is the SAME instance across different IndentableTextViews, not rebuilt per block")
    func inputAccessoryViewIsSharedAcrossDifferentTextViews() {
        let textViewA = IndentableTextView()
        let textViewB = IndentableTextView()

        #expect(textViewA.inputAccessoryView === textViewB.inputAccessoryView)
    }
}

/// Tests for `AccessoryToolbarCoordinator` itself — configured entirely
/// independently of any `IndentableTextView`, matching how `DetailScreen
/// .configureAccessoryToolbar(forBlockId:)` actually drives it (off
/// `focusedBlockId`, not off any particular block's view).
@MainActor
struct AccessoryToolbarCoordinatorTests {
    @Test("List block: bold, italic, code, separator, outdent, indent, then dismiss")
    func configureOrdersItemsForListKind() {
        let coordinator = AccessoryToolbarCoordinator.shared

        coordinator.configure(canIndent: true, canOutdent: true, onIndent: {}, onOutdent: {}, onDismissKeyboard: {})

        let views = coordinator.toolbar.orderedViews
        #expect(views.count == 7)
        #expect(views[0] === coordinator.boldButton)
        #expect(views[1] === coordinator.italicButton)
        #expect(views[2] === coordinator.codeButton)
        #expect(views[3] === coordinator.toolbar.separator)
        #expect(views[4] === coordinator.outdentButton)
        #expect(views[5] === coordinator.indentButton)
        #expect(views[6] === coordinator.dismissButton)
    }

    @Test("Non-list block: bold, italic, code, then dismiss — no separator or indent buttons")
    func configureOrdersItemsForNonListKind() {
        let coordinator = AccessoryToolbarCoordinator.shared

        coordinator.configure(canIndent: false, canOutdent: false, onIndent: nil, onOutdent: nil, onDismissKeyboard: {})

        let views = coordinator.toolbar.orderedViews
        #expect(views.count == 4)
        #expect(views[0] === coordinator.boldButton)
        #expect(views[1] === coordinator.italicButton)
        #expect(views[2] === coordinator.codeButton)
        #expect(views[3] === coordinator.dismissButton)
    }

    @Test("Every toolbar button has a 44pt touch area and an accessibility label; separator is 1x24")
    func buttonSizesAndLabels() {
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(canIndent: true, canOutdent: true, onIndent: {}, onOutdent: {}, onDismissKeyboard: {})
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 56))
        host.addSubview(coordinator.accessoryView)
        coordinator.accessoryView.frame = host.bounds
        host.layoutIfNeeded()

        let buttons = [
            coordinator.boldButton, coordinator.italicButton, coordinator.codeButton,
            coordinator.outdentButton, coordinator.indentButton, coordinator.dismissButton
        ]
        for button in buttons {
            #expect(button.bounds.size == CGSize(width: 44, height: 44))
            #expect(button.accessibilityLabel?.isEmpty == false)
        }
        #expect(coordinator.boldButton.accessibilityLabel == "굵게")
        #expect(coordinator.italicButton.accessibilityLabel == "기울임")
        #expect(coordinator.codeButton.accessibilityLabel == "코드")
        #expect(coordinator.toolbar.separator.bounds.size == CGSize(width: 1, height: 24))
        // Plates at x = 8, 48, 88 (44pt frames start 6pt earlier); separator 8pt after code's plate.
        let toolbar = coordinator.toolbar
        #expect(coordinator.boldButton.convert(CGPoint.zero, to: toolbar).x == 2)
        #expect(coordinator.italicButton.convert(CGPoint.zero, to: toolbar).x == 42)
        #expect(coordinator.codeButton.convert(CGPoint.zero, to: toolbar).x == 82)
        #expect(toolbar.separator.convert(CGPoint.zero, to: toolbar).x == 128)
        #expect(coordinator.outdentButton.convert(CGPoint(x: 6, y: 0), to: toolbar).x == 137)
        #expect(coordinator.indentButton.convert(CGPoint(x: 6, y: 0), to: toolbar).x == 177)
        #expect(coordinator.dismissButton.convert(CGPoint(x: 6, y: 0), to: toolbar).x == 350)
        #expect(coordinator.dismissButton.convert(CGPoint(x: 38, y: 0), to: toolbar).x == 390 - 8)
        #expect(toolbar.bounds.height == 48)
    }

    @Test("Hit-testing: plates map to their own button, overlaps split at the midpoint, edges keep 44pt")
    func hitTestSplitsOverlapAndKeepsPlates() {
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(canIndent: true, canOutdent: true, onIndent: {}, onOutdent: {}, onDismissKeyboard: {})
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 56))
        host.addSubview(coordinator.accessoryView)
        coordinator.accessoryView.frame = host.bounds
        host.layoutIfNeeded()
        let toolbar = coordinator.toolbar
        let y: CGFloat = 24

        let buttons = [
            coordinator.boldButton, coordinator.italicButton, coordinator.codeButton,
            coordinator.outdentButton, coordinator.indentButton, coordinator.dismissButton
        ]
        for button in buttons {
            let frame = button.convert(button.bounds, to: toolbar)
            let plateMinX = frame.minX + 6
            for x in [plateMinX + 0.5, frame.midX, plateMinX + 31.5] {
                #expect(toolbar.hitTest(CGPoint(x: x, y: y), with: nil) === button)
            }
        }

        // Adjacent overlaps (4pt) split at the midpoint.
        for (left, right) in [(buttons[0], buttons[1]), (buttons[1], buttons[2]), (buttons[3], buttons[4])] {
            let mid = left.convert(left.bounds, to: toolbar).maxX - 2
            #expect(toolbar.hitTest(CGPoint(x: mid - 0.5, y: y), with: nil) === left)
            #expect(toolbar.hitTest(CGPoint(x: mid + 0.5, y: y), with: nil) === right)
        }

        // Edge buttons keep the full 44pt.
        #expect(toolbar.hitTest(CGPoint(x: 2.5, y: y), with: nil) === coordinator.boldButton)
        #expect(toolbar.hitTest(CGPoint(x: 43.5, y: 2), with: nil) === coordinator.boldButton)
        let dismissFrame = coordinator.dismissButton.convert(coordinator.dismissButton.bounds, to: toolbar)
        #expect(toolbar.hitTest(CGPoint(x: dismissFrame.minX + 0.5, y: y), with: nil) === coordinator.dismissButton)
        #expect(toolbar.hitTest(CGPoint(x: dismissFrame.maxX - 0.5, y: y), with: nil) === coordinator.dismissButton)
    }

    @Test("Toolbar button glyphs are laid out in front of the background plate")
    func glyphsAreAbovePlate() {
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(canIndent: true, canOutdent: true, onIndent: {}, onOutdent: {}, onFormat: { _ in }, onDismissKeyboard: {})
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 48))
        host.addSubview(coordinator.accessoryView)
        coordinator.accessoryView.frame = host.bounds
        host.layoutIfNeeded()

        let symbolButtons = [coordinator.boldButton, coordinator.italicButton, coordinator.codeButton,
                             coordinator.outdentButton, coordinator.indentButton]
        for button in symbolButtons {
            button.layoutIfNeeded()
            let size = button.imageView?.bounds.size ?? .zero
            #expect(size.width <= AccessoryToolbarCoordinator.iconBoxSize && size.height <= AccessoryToolbarCoordinator.iconBoxSize,
                    "glyph \(size) exceeds 20x20 box")
            let imageView = try? #require(button.imageView)
            #expect(imageView?.image != nil)
            #expect(imageView?.isHidden == false)
            #expect((imageView?.bounds.width ?? 0) > 0)
            #expect(button.plateIsBehindImage)
        }
    }

    @Test("Format buttons report their kind through onFormat")
    func formatButtonsCallOnFormat() {
        var kinds: [InlineFormatKind] = []
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(
            canIndent: false, canOutdent: false, onIndent: nil, onOutdent: nil,
            onFormat: { kinds.append($0) }, onDismissKeyboard: {}
        )

        coordinator.boldButton.sendActions(for: .touchUpInside)
        coordinator.italicButton.sendActions(for: .touchUpInside)
        coordinator.codeButton.sendActions(for: .touchUpInside)

        #expect(kinds == [.bold, .italic, .inlineCode])
    }

    @Test("configure(...) leaves the indent button enabled at full opacity when canIndent is true")
    func configureEnablesIndentButtonAtFullOpacityWhenCanIndentTrue() {
        let coordinator = AccessoryToolbarCoordinator.shared

        coordinator.configure(canIndent: true, canOutdent: true, onIndent: {}, onOutdent: {}, onDismissKeyboard: {})

        #expect(coordinator.indentButton.isEnabled == true)
        #expect(coordinator.indentButton.alpha == 1.0)
    }

    @Test("configure(...) dims the indent button to ~35% opacity and disables it when canIndent is false")
    func configureDimsAndDisablesIndentButtonWhenCanIndentFalse() {
        let coordinator = AccessoryToolbarCoordinator.shared

        coordinator.configure(canIndent: false, canOutdent: true, onIndent: {}, onOutdent: {}, onDismissKeyboard: {})

        #expect(coordinator.indentButton.isEnabled == false)
        // `UIButton.alpha` is a `CGFloat` backed by a 32-bit `Float` on
        // this platform, so a `0.35` `Double` literal doesn't round-trip
        // bit-for-bit — compare within a small tolerance instead of exact
        // equality.
        #expect(abs(coordinator.indentButton.alpha - 0.35) < 0.001)
    }

    @Test("configure(...) leaves the outdent button enabled at full opacity when canOutdent is true")
    func configureEnablesOutdentButtonAtFullOpacityWhenCanOutdentTrue() {
        let coordinator = AccessoryToolbarCoordinator.shared

        coordinator.configure(canIndent: true, canOutdent: true, onIndent: {}, onOutdent: {}, onDismissKeyboard: {})

        #expect(coordinator.outdentButton.isEnabled == true)
        #expect(coordinator.outdentButton.alpha == 1.0)
    }

    @Test("configure(...) dims the outdent button to ~35% opacity and disables it when canOutdent is false")
    func configureDimsAndDisablesOutdentButtonWhenCanOutdentFalse() {
        let coordinator = AccessoryToolbarCoordinator.shared

        coordinator.configure(canIndent: true, canOutdent: false, onIndent: {}, onOutdent: {}, onDismissKeyboard: {})

        #expect(coordinator.outdentButton.isEnabled == false)
        #expect(abs(coordinator.outdentButton.alpha - 0.35) < 0.001)
    }

    @Test("The toolbar's indent button tap calls the configured onIndent when canIndent is true")
    func indentButtonTapCallsOnIndentWhenEnabled() {
        var indentCallCount = 0
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(
            canIndent: true, canOutdent: true, onIndent: { indentCallCount += 1 }, onOutdent: {}, onDismissKeyboard: {}
        )

        coordinator.indentButton.sendActions(for: .touchUpInside)

        #expect(indentCallCount == 1)
    }

    @Test("The toolbar's indent button tap does not call onIndent when canIndent is false")
    func indentButtonTapDoesNotCallOnIndentWhenDisabled() {
        var indentCallCount = 0
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(
            canIndent: false, canOutdent: true, onIndent: { indentCallCount += 1 }, onOutdent: {}, onDismissKeyboard: {}
        )

        coordinator.indentButton.sendActions(for: .touchUpInside)

        #expect(indentCallCount == 0)
    }

    @Test("The toolbar's outdent button tap calls the configured onOutdent when canOutdent is true")
    func outdentButtonTapCallsOnOutdentWhenEnabled() {
        var outdentCallCount = 0
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(
            canIndent: true, canOutdent: true, onIndent: {}, onOutdent: { outdentCallCount += 1 }, onDismissKeyboard: {}
        )

        coordinator.outdentButton.sendActions(for: .touchUpInside)

        #expect(outdentCallCount == 1)
    }

    @Test("The toolbar's outdent button tap does not call onOutdent when canOutdent is false")
    func outdentButtonTapDoesNotCallOnOutdentWhenDisabled() {
        var outdentCallCount = 0
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(
            canIndent: true, canOutdent: false, onIndent: {}, onOutdent: { outdentCallCount += 1 }, onDismissKeyboard: {}
        )

        coordinator.outdentButton.sendActions(for: .touchUpInside)

        #expect(outdentCallCount == 0)
    }

    @Test("The toolbar's keyboard-dismiss button tap calls the configured onDismissKeyboard")
    func dismissButtonTapCallsOnDismissKeyboard() {
        var dismissCallCount = 0
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(
            canIndent: true, canOutdent: true, onIndent: {}, onOutdent: {}, onDismissKeyboard: { dismissCallCount += 1 }
        )

        coordinator.dismissButton.sendActions(for: .touchUpInside)

        #expect(dismissCallCount == 1)
    }

    @Test("Re-configuring for a different block re-targets its buttons at the new closures, not the old ones")
    func reconfiguringForDifferentBlockRetargetsButtons() {
        var firstIndentCallCount = 0
        var secondIndentCallCount = 0
        let coordinator = AccessoryToolbarCoordinator.shared

        coordinator.configure(
            canIndent: true, canOutdent: true, onIndent: { firstIndentCallCount += 1 }, onOutdent: {}, onDismissKeyboard: {}
        )
        coordinator.configure(
            canIndent: true, canOutdent: true, onIndent: { secondIndentCallCount += 1 }, onOutdent: {}, onDismissKeyboard: {}
        )

        coordinator.indentButton.sendActions(for: .touchUpInside)

        #expect(firstIndentCallCount == 0)
        #expect(secondIndentCallCount == 1)
    }

    /// Re-configuring also has to refresh enabled/disabled state, not just
    /// which closures are targeted — this is what fixes the real bug
    /// (`DetailScreen.configureAccessoryToolbar`'s doc comment) where
    /// tapping indent left the outdent button showing its stale
    /// disabled/dimmed state until focus moved away and back.
    @Test("Re-configuring updates enabled/disabled state, not just the targeted closures")
    func reconfiguringUpdatesEnabledDisabledState() {
        let coordinator = AccessoryToolbarCoordinator.shared

        coordinator.configure(canIndent: true, canOutdent: false, onIndent: {}, onOutdent: {}, onDismissKeyboard: {})
        #expect(coordinator.outdentButton.isEnabled == false)

        coordinator.configure(canIndent: false, canOutdent: true, onIndent: {}, onOutdent: {}, onDismissKeyboard: {})
        #expect(coordinator.outdentButton.isEnabled == true)
        #expect(coordinator.indentButton.isEnabled == false)
    }

    private func mountToolbar(_ coordinator: AccessoryToolbarCoordinator) -> UIView {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 56))
        host.addSubview(coordinator.accessoryView)
        coordinator.accessoryView.frame = host.bounds
        host.layoutIfNeeded()
        return host
    }

    @Test("Moving from a list block to a paragraph drops outdent/indent and their callbacks")
    func switchingToNonListRemovesIndentButtonsAndCallbacks() {
        var indentCount = 0
        var outdentCount = 0
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(
            canIndent: true, canOutdent: true,
            onIndent: { indentCount += 1 }, onOutdent: { outdentCount += 1 }, onDismissKeyboard: {}
        )
        // Buttons stay enabled so only the nil-reset of the callbacks can keep them silent.
        coordinator.configure(canIndent: true, canOutdent: true, onIndent: nil, onOutdent: nil, onDismissKeyboard: {})

        let views = coordinator.toolbar.orderedViews
        #expect(coordinator.indentButton.isEnabled && coordinator.outdentButton.isEnabled)
        #expect(!views.contains(coordinator.outdentButton))
        #expect(!views.contains(coordinator.indentButton))
        #expect(!views.contains(coordinator.toolbar.separator))
        coordinator.indentButton.sendActions(for: .touchUpInside)
        coordinator.outdentButton.sendActions(for: .touchUpInside)
        #expect(indentCount == 0)
        #expect(outdentCount == 0)
    }

    @Test("Moving from a paragraph back to a list block restores the buttons and their states")
    func switchingBackToListRestoresButtons() {
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(canIndent: false, canOutdent: false, onIndent: nil, onOutdent: nil, onDismissKeyboard: {})
        coordinator.configure(canIndent: true, canOutdent: false, onIndent: {}, onOutdent: {}, onDismissKeyboard: {})

        #expect(coordinator.toolbar.orderedViews.count == 7)
        #expect(coordinator.indentButton.isEnabled)
        #expect(!coordinator.outdentButton.isEnabled)
        #expect(abs(coordinator.outdentButton.alpha - 0.35) < 0.001)
    }

    @Test("Dismiss is shown for both list and non-list blocks, and never dimmed")
    func dismissAlwaysShownAndEnabled() {
        let coordinator = AccessoryToolbarCoordinator.shared
        for isList in [true, false] {
            coordinator.configure(
                canIndent: false, canOutdent: false,
                onIndent: isList ? {} : nil, onOutdent: isList ? {} : nil, onDismissKeyboard: {}
            )
            #expect(coordinator.toolbar.orderedViews.last === coordinator.dismissButton)
            #expect(coordinator.dismissButton.isEnabled)
            #expect(coordinator.dismissButton.alpha == 1.0)
        }
    }

    @Test("A tap on a disabled outdent button's area, including the overlap with indent, never fires indent or outdent")
    func disabledButtonSwallowsOverlapTap() {
        var indentCount = 0
        var outdentCount = 0
        let coordinator = AccessoryToolbarCoordinator.shared
        coordinator.configure(
            canIndent: true, canOutdent: false,
            onIndent: { indentCount += 1 }, onOutdent: { outdentCount += 1 }, onDismissKeyboard: {}
        )
        let host = mountToolbar(coordinator)
        defer { withExtendedLifetime(host) {} }

        let outdentFrame = coordinator.outdentButton.convert(coordinator.outdentButton.bounds, to: coordinator.toolbar)
        let indentFrame = coordinator.indentButton.convert(coordinator.indentButton.bounds, to: coordinator.toolbar)
        let overlapMidX = (indentFrame.minX + outdentFrame.maxX) / 2
        let y = outdentFrame.midY
        // Nearer to outdent (disabled): must hit it, not fall through to indent.
        let disabledHit = coordinator.toolbar.hitTest(CGPoint(x: overlapMidX - 0.5, y: y), with: nil)
        #expect(disabledHit === coordinator.outdentButton)
        (disabledHit as? UIControl)?.sendActions(for: .touchUpInside)
        #expect(indentCount == 0)
        #expect(outdentCount == 0)
        // Nearer to indent (enabled): reaches indent.
        let enabledHit = coordinator.toolbar.hitTest(CGPoint(x: overlapMidX + 0.5, y: y), with: nil)
        #expect(enabledHit === coordinator.indentButton)
        (enabledHit as? UIControl)?.sendActions(for: .touchUpInside)
        #expect(indentCount == 1)
    }
}
