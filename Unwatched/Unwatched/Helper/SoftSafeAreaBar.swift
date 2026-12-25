//
//  SoftSafeAreaBar.swift
//  Unwatched
//

import SwiftUI

extension View {
    /// `safeAreaBar` with the soft scroll edge effect instead of the default hard cutoff.
    func softSafeAreaBar<Content: View>(
        edge: VerticalEdge,
        alignment: HorizontalAlignment = .center,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        self
            #if !os(visionOS)
            .scrollEdgeEffectStyle(.soft, for: Edge.Set(edge))
            #endif
            .safeAreaBar(edge: edge, alignment: alignment, content: content)
    }

    /// `safeAreaBar` shows no edge effect inside another `ScrollView`, so iOS links it through UIKit.
    func softSafeAreaBarSpacer(
        edge: VerticalEdge,
        padding: CGFloat = 0,
        link: EdgeEffectLink
    ) -> some View {
        #if os(iOS)
        self
            .scrollEdgeEffectStyle(.soft, for: Edge.Set(edge))
            .safeAreaInset(edge: edge, spacing: 0) {
                EdgeEffectAnchor(edge: edge, link: link)
                    .frame(height: 1)
                    .padding(Edge.Set(edge), padding)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        #else
        softSafeAreaBar(edge: edge) {
            // Color.clear gets optimized away
            Color.black.opacity(0.0000001)
                .frame(width: 1, height: 1)
                .padding(Edge.Set(edge), padding)
        }
        #endif
    }

    @ViewBuilder
    func linkEnclosingScrollView(to link: EdgeEffectLink?) -> some View {
        #if os(iOS)
        background {
            if let link {
                EnclosingScrollViewReader(link: link)
            }
        }
        #else
        self
        #endif
    }
}

@MainActor
final class EdgeEffectLink {
    #if os(iOS)
    fileprivate lazy var top = makeInteraction(.top)
    fileprivate lazy var bottom = makeInteraction(.bottom)

    fileprivate weak var scrollView: UIScrollView? {
        didSet {
            top.scrollView = scrollView
            bottom.scrollView = scrollView
        }
    }

    private func makeInteraction(_ edge: UIRectEdge) -> UIScrollEdgeElementContainerInteraction {
        let interaction = UIScrollEdgeElementContainerInteraction()
        interaction.edge = edge
        return interaction
    }
    #endif
}

#if os(iOS)
private struct EdgeEffectAnchor: UIViewRepresentable {
    let edge: VerticalEdge
    let link: EdgeEffectLink

    func makeUIView(context: Context) -> UILabel {
        // an empty view renders no effect
        let label = UILabel()
        label.text = " "
        label.addInteraction(edge == .top ? link.top : link.bottom)
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) { }
}

private struct EnclosingScrollViewReader: UIViewRepresentable {
    let link: EdgeEffectLink

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.link = link
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ReaderView, context: Context) { }

    final class ReaderView: UIView {
        var link: EdgeEffectLink?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            link?.scrollView = enclosingScrollView
        }
    }
}
#endif

private extension Edge.Set {
    init(_ edge: VerticalEdge) {
        self = edge == .top ? .top : .bottom
    }
}
