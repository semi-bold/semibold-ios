import UIKit

@MainActor
final class TextSelectionMenuPresenter: NSObject, @preconcurrency UIEditMenuInteractionDelegate {
    var onSelect: (TextSelectionMenuItem) -> Void = { _ in }
    var onVisibilityChange: (Bool) -> Void = { _ in }

    private var interaction: UIEditMenuInteraction?
    private var items: [TextSelectionMenuItem] = []
    private var sourceRect: CGRect = .zero

    init(host: UIView) {
        super.init()
        let interaction = UIEditMenuInteraction(delegate: self)
        host.addInteraction(interaction)
        self.interaction = interaction
    }

    func present(_ configuration: TextSelectionMenuConfiguration, at rect: CGRect) {
        items = configuration.items
        sourceRect = rect
        let menu = UIEditMenuConfiguration(identifier: nil, sourcePoint: CGPoint(x: rect.midX, y: rect.midY))
        interaction?.presentEditMenu(with: menu)
    }

    func dismiss() {
        interaction?.dismissMenu()
    }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction,
        menuFor configuration: UIEditMenuConfiguration,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        UIMenu(children: items.map { item in
            UIAction(title: item.title, image: item.symbolName.flatMap { UIImage(systemName: $0) }) { [weak self] _ in self?.onSelect(item) }
        })
    }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction,
        willPresentMenuFor configuration: UIEditMenuConfiguration,
        animator: any UIEditMenuInteractionAnimating
    ) {
        onVisibilityChange(true)
    }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction,
        willDismissMenuFor configuration: UIEditMenuConfiguration,
        animator: any UIEditMenuInteractionAnimating
    ) {
        onVisibilityChange(false)
    }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction,
        targetRectFor configuration: UIEditMenuConfiguration
    ) -> CGRect {
        sourceRect
    }
}

extension TextSelectionMenuItem {
    var title: String {
        switch self {
        case .copy: "복사"
        case .cut: "잘라내기"
        case .paste: "붙여넣기"
        case .select: "선택"
        case .selectAll: "전체 선택"
        case .bold: "굵게"
        case .italic: "기울임"
        }
    }

    /// Figma shows Bold/Italic as glyphs; the edit menu renders an image-only item and keeps the title for VoiceOver.
    var symbolName: String? {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        default: nil
        }
    }
}
