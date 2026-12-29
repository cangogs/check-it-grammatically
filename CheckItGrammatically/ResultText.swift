import SwiftUI

/// TextKit measures the same lines that it draws, including wrapped and blank lines.
struct ResultText: NSViewRepresentable {
    let text: NSAttributedString

    func makeNSView(context: Context) -> ResultViewport { ResultViewport() }

    func updateNSView(_ view: ResultViewport, context: Context) {
        view.display(text)
    }
}

final class ResultViewport: NSView {
    static let lineHeight: CGFloat = 24
    private let scroll = NSScrollView()
    private let reader = NSTextView(usingTextLayoutManager: false)
    private var source: NSAttributedString?
    private var needsFit = false
    private var lastWidth: CGFloat = 0
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.verticalLineScroll = Self.lineHeight
        reader.drawsBackground = false
        reader.isEditable = false
        reader.isSelectable = true
        reader.isVerticallyResizable = false
        reader.isHorizontallyResizable = false
        reader.textContainerInset = .zero
        reader.textContainer?.lineFragmentPadding = 0
        reader.textContainer?.widthTracksTextView = false
        reader.textContainer?.heightTracksTextView = false
        reader.setAccessibilityLabel("Proofreading preview")
        scroll.documentView = reader
        addSubview(scroll)
    }

    required init?(coder: NSCoder) { nil }

    func display(_ text: NSAttributedString) {
        guard source != text else { return }
        source = text
        let formatted = NSMutableAttributedString(attributedString: text)
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = Self.lineHeight
        style.maximumLineHeight = Self.lineHeight
        formatted.addAttributes([.font: NSFont.systemFont(ofSize: 16), .paragraphStyle: style],
                                range: NSRange(location: 0, length: formatted.length))
        reader.textStorage?.setAttributedString(formatted)
        reader.setSelectedRange(NSRange(location: 0, length: 0))
        scroll.contentView.scroll(to: .zero)
        needsFit = true
        needsLayout = true
    }

    static func wholeLines(in height: CGFloat) -> CGFloat {
        floor(max(0, height) / lineHeight) * lineHeight
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0,
              let container = reader.textContainer, let manager = reader.layoutManager else { return }

        // Leave any fraction of a line below the scroll view, clear of the buttons.
        scroll.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Self.wholeLines(in: bounds.height))
        let width = max(1, scroll.contentSize.width - 8)
        if width != lastWidth || needsFit {
            lastWidth = width
            container.containerSize = CGSize(width: width, height: .greatestFiniteMagnitude)
            manager.ensureLayout(for: container)
            let used = manager.usedRect(for: container).maxY
            let height = ceil(used / Self.lineHeight) * Self.lineHeight
            reader.frame = CGRect(x: 0, y: 0, width: width, height: height)
        }
        if needsFit, let panel = window as? ReadingPanel {
            needsFit = false
            // Wait until the stack has laid out the buttons and the preview header.
            DispatchQueue.main.async { [weak self, weak panel] in
                guard let self, let panel, self.window === panel, self.bounds.height > 0 else { return }
                let controls = panel.frame.height - self.bounds.height
                panel.fit(height: controls + self.reader.frame.height + 2)
            }
        }
    }
}
