import UIKit

/// Keeps foreground content inside the safe area and out of an active fold.
final class AdaptiveContentView: UIView {
    let primary = UILayoutGuide()
    let secondary = UILayoutGuide()
    var prioritizesControls = false {
        didSet {
            if oldValue != prioritizesControls { setNeedsUpdateConstraints() }
        }
    }

    private let splitsEditor: Bool
    private var primaryConstraints: [NSLayoutConstraint] = []
    private var secondaryConstraints: [NSLayoutConstraint] = []
    private var lastBounds = CGRect.null

    init(splitsEditor: Bool = false) {
        self.splitsEditor = splitsEditor
        super.init(frame: .zero)
        addLayoutGuide(primary)
        primaryConstraints = pinToBounds(primary)
        if splitsEditor {
            addLayoutGuide(secondary)
            secondaryConstraints = pinToBounds(secondary)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsUpdateConstraints()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if lastBounds != bounds {
            lastBounds = bounds
            setNeedsUpdateConstraints()
            updateConstraintsIfNeeded()
        }
    }

    override func updateConstraints() {
        let safeFrame = bounds.inset(by: safeAreaInsets)
        if !safeFrame.isEmpty {
            let occlusions: [CGRect]
            let divisions: [CGRect]
            if #available(iOS 27.1, *) {
                occlusions = reservedRegions(kind: .occlusion).map(\.frame)
                divisions = reservedRegions(kind: .division).map(\.frame)
            } else {
                occlusions = []
                divisions = []
            }
            let frames = contentFrames(in: safeFrame, occlusions: occlusions, divisions: divisions)
            position(primaryConstraints, in: frames.primary)
            if let secondary = frames.secondary {
                position(secondaryConstraints, in: secondary)
            }
        }
        super.updateConstraints()
    }

    func contentFrames(
        in safeFrame: CGRect, occlusions: [CGRect] = [], divisions: [CGRect] = []
    ) -> (primary: CGRect, secondary: CGRect?) {
        var content = safeFrame
        for occlusion in occlusions {
            let overlap = content.intersection(occlusion)
            guard !overlap.isEmpty else { continue }
            let horizontal = split(content, around: overlap, sideBySide: true)
            let vertical = split(content, around: overlap, sideBySide: false)
            if let largest = [horizontal.0, horizontal.1, vertical.0, vertical.1].max(by: { area($0) < area($1) }) {
                content = largest
            }
        }
        if let fold = divisions.first(where: { !content.intersection($0).isEmpty }) {
            let sideBySide = fold.height >= fold.width
            let (first, second) = split(content, around: content.intersection(fold), sideBySide: sideBySide)
            if splitsEditor, first.width >= 240, second.width >= 240,
               first.height >= 130, second.height >= 130 {
                // The software keyboard can occupy the lower half in tabletop mode.
                if sideBySide || !prioritizesControls {
                    return (first, second)
                }
                content = first
            } else {
                content = area(first) >= area(second) ? first : second
            }
        }

        guard splitsEditor, !content.isEmpty else { return (content, nil) }
        let sideBySide = content.width >= 600 && content.width >= content.height * 0.9
        let previewHeight = prioritizesControls
            ? min(96, content.height * 0.25)
            : min(content.height * 0.42, max(0, content.height - 108))
        let gap = sideBySide
            ? CGRect(x: content.minX + content.width * 0.55, y: content.minY, width: 12, height: content.height)
            : CGRect(x: content.minX, y: content.minY + previewHeight, width: content.width, height: min(8, content.height))
        let (preview, controls) = split(content, around: gap, sideBySide: sideBySide)
        return (preview, controls)
    }

    private func pinToBounds(_ guide: UILayoutGuide) -> [NSLayoutConstraint] {
        let constraints = [
            guide.leftAnchor.constraint(equalTo: leftAnchor),
            guide.topAnchor.constraint(equalTo: topAnchor),
            guide.widthAnchor.constraint(equalToConstant: 0),
            guide.heightAnchor.constraint(equalToConstant: 0)
        ]
        NSLayoutConstraint.activate(constraints)
        return constraints
    }

    private func position(_ constraints: [NSLayoutConstraint], in frame: CGRect) {
        for (constraint, value) in zip(constraints, [frame.minX, frame.minY, frame.width, frame.height])
            where constraint.constant != value {
            constraint.constant = value
        }
    }

    private func split(_ frame: CGRect, around gap: CGRect, sideBySide: Bool) -> (CGRect, CGRect) {
        if sideBySide {
            return (
                CGRect(x: frame.minX, y: frame.minY, width: max(0, gap.minX - frame.minX), height: frame.height),
                CGRect(x: gap.maxX, y: frame.minY, width: max(0, frame.maxX - gap.maxX), height: frame.height)
            )
        }
        return (
            CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: max(0, gap.minY - frame.minY)),
            CGRect(x: frame.minX, y: gap.maxY, width: frame.width, height: max(0, frame.maxY - gap.maxY))
        )
    }

    private func area(_ frame: CGRect) -> CGFloat { frame.width * frame.height }

    func addCenteredScrollContent(_ stack: UIStackView) {
        let scroll = UIScrollView()
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let body = UIView()
        body.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        scroll.addSubview(body)
        body.addSubview(stack)

        let fittedHeight = body.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        fittedHeight.priority = .defaultLow
        let preferredWidth = stack.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -40)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: primary.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: primary.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: primary.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: primary.bottomAnchor),
            body.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            body.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            body.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            body.heightAnchor.constraint(greaterThanOrEqualTo: scroll.frameLayoutGuide.heightAnchor),
            fittedHeight,
            stack.topAnchor.constraint(greaterThanOrEqualTo: body.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: body.bottomAnchor, constant: -16),
            stack.centerXAnchor.constraint(equalTo: body.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: body.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 460),
            stack.widthAnchor.constraint(lessThanOrEqualTo: body.widthAnchor, constant: -40),
            preferredWidth
        ])
    }
}
