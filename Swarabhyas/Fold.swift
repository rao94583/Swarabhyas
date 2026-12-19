import SwiftUI
import UIKit

/// The hinge of a foldable iPhone such as the iPhone Duo, when it runs across
/// the screen: the band from `minY` to `maxY`, in the coordinates of the
/// `FoldReader` that found it, where content shouldn't go.
struct Fold: Equatable {
    var minY: CGFloat
    var maxY: CGFloat
}

/// Passes its content the horizontal fold across it, or nil on a phone
/// without one, or with the iPhone Duo closed.
struct FoldReader<Content: View>: View {
    @ViewBuilder let content: (Fold?) -> Content
    @State private var fold: Fold?

    var body: some View {
        content(fold)
            .background {
                if #available(iOS 27.1, *) {
                    DivisionProbe(fold: $fold)
                }
            }
    }
}

/// Two panes, one above the fold and one below it, with the hinge left empty.
struct FoldPanes<Top: View, Bottom: View>: View {
    let fold: Fold
    @ViewBuilder let top: Top
    @ViewBuilder let bottom: Bottom

    var body: some View {
        VStack(spacing: 0) {
            top.frame(height: fold.minY)
            Color.clear.frame(height: fold.maxY - fold.minY)
            bottom.frame(maxHeight: .infinity)
        }
    }
}

/// SwiftUI doesn't report the fold, so an invisible UIKit view asks for it.
@available(iOS 27.1, *)
private struct DivisionProbe: UIViewRepresentable {
    @Binding var fold: Fold?

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.onChange = { fold = $0 }
    }
}

@available(iOS 27.1, *)
private final class ProbeView: UIView {
    var onChange: (Fold?) -> Void = { _ in }
    private var last: Fold?

    override func layoutSubviews() {
        super.layoutSubviews()
        // Asking from layoutSubviews makes UIKit call it again when the
        // regions change. A division wider than it is tall runs across.
        let fold = reservedRegions(kind: .division)
            .first { $0.isActive && $0.frame.width > $0.frame.height }
            .map { Fold(minY: $0.frame.minY, maxY: $0.frame.maxY) }
        guard fold != last else { return }
        last = fold
        // Not during SwiftUI's layout pass.
        DispatchQueue.main.async { [onChange] in onChange(fold) }
    }
}
