import Observation
import SwiftUI
import Testing
import UIKit

@testable import semibold

@MainActor
struct SelectionChangeDoesNotInvalidateTests {
    private final class Counts {
        var textSets = 0
        var selectionSets = 0
        var onTextChange = 0
        var fired = false
    }

    private final class SelectionSpy: NSObject, UITextViewDelegate {
        var count = 0
        func textViewDidChangeSelection(_ textView: UITextView) { count += 1 }
    }

    private func makeViewModel() throws -> DetailViewModel {
        let store = try CoreDataTestStore()
        let document = try DocumentRepository(context: store.context).create(Document(title: "Diary"))
        return DetailViewModel(
            document: document,
            documentItemRepository: DocumentItemRepository(context: store.context),
            textItemRepository: TextItemRepository(context: store.context),
            textMarkRepository: TextMarkRepository(context: store.context),
            mediaItemRepository: MediaItemRepository(context: store.context),
            listGroupRepository: ListGroupRepository(context: store.context),
            folderRepository: FolderRepository(context: store.context)
        )
    }

    private func track(_ viewModel: DetailViewModel, _ tracker: CrossBlockSelectionTracker, _ counts: Counts) {
        withObservationTracking {
            _ = viewModel.items
            _ = viewModel.focusedBlockId
            _ = tracker.anchor
            _ = tracker.current
            _ = tracker.isDragging
            _ = tracker.isActive
        } onChange: {
            counts.fired = true
        }
    }

    private func makeTextView(counts: Counts) -> (IndentableTextView, ParagraphTextField.Coordinator) {
        let field = ParagraphTextField(
            blockId: "b",
            text: Binding(get: { "hello world" }, set: { _ in counts.textSets += 1 }),
            onTextChange: { _ in counts.onTextChange += 1 },
            onEnter: { _ in },
            onBackspaceAtStart: {},
            selectionToApply: Binding(get: { nil }, set: { _ in counts.selectionSets += 1 })
        )
        let coordinator = field.makeCoordinator()
        let textView = IndentableTextView()
        textView.delegate = coordinator
        textView.text = "hello world"
        return (textView, coordinator)
    }

    @Test("in-block selection changes write no binding and invalidate no observed state")
    func inBlockSelectionDoesNotInvalidate() throws {
        let viewModel = try makeViewModel()
        viewModel.load()
        let tracker = CrossBlockSelectionTracker()
        let counts = Counts()
        let (textView, coordinator) = makeTextView(counts: counts)
        defer { withExtendedLifetime(coordinator) {} }
        track(viewModel, tracker, counts)

        textView.selectedRange = NSRange(location: 2, length: 0)
        textView.selectedRange = NSRange(location: 1, length: 5)
        textView.selectedTextRange = textView.textRange(from: textView.beginningOfDocument, to: textView.endOfDocument)

        #expect(!counts.fired)
        #expect(counts.textSets == 0)
        #expect(counts.selectionSets == 0)
        #expect(counts.onTextChange == 0)
    }

    @Test("positive control: tracker and focus writes do fire observation")
    func observedWritesFire() throws {
        let viewModel = try makeViewModel()
        let tracker = CrossBlockSelectionTracker()

        let trackerCounts = Counts()
        track(viewModel, tracker, trackerCounts)
        tracker.beginSelection(at: DocumentTextLocation(blockId: "b", offset: 0))
        #expect(trackerCounts.fired)

        let focusCounts = Counts()
        track(viewModel, tracker, focusCounts)
        viewModel.load()
        #expect(focusCounts.fired)
    }

    @Test("positive control: selection changes do reach a text view delegate in this setup")
    func selectionReachesDelegate() {
        let spy = SelectionSpy()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        let textView = IndentableTextView(frame: window.bounds)
        textView.delegate = spy
        textView.text = "hello world"
        window.addSubview(textView)
        window.makeKeyAndVisible()
        _ = textView.becomeFirstResponder()
        textView.selectedRange = NSRange(location: 2, length: 0)
        textView.selectedRange = NSRange(location: 1, length: 5)
        #expect(spy.count > 0)
    }

    @Test("coordinator has no selection hook; selection is read on demand, a hook would re-render per change")
    func coordinatorHasNoSelectionHook() {
        #expect(!ParagraphTextField.Coordinator.instancesRespond(to: #selector(UITextViewDelegate.textViewDidChangeSelection(_:))))
    }
}
