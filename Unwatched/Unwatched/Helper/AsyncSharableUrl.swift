//
//  AsyncSharableUrl.swift
//  Unwatched
//

import Foundation
import SwiftUI

#if os(iOS) || os(visionOS)
struct ActivityView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uvc: UIActivityViewController, context: Context) {}
}
#endif

struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}

#if os(iOS)
/// Presents over the menu sheet, where `ShareLink` and `.sheet` do nothing.
struct ShareSheetPresenter: UIViewRepresentable {
    let request: IdentifiableURL?

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ anchor: UIView, context: Context) {
        guard let request, request.id != context.coordinator.presentedId,
              var top = anchor.window?.rootViewController else { return }
        context.coordinator.presentedId = request.id
        while let presented = top.presentedViewController {
            if presented.isBeingDismissed { return }
            top = presented
        }
        guard !(top is UIActivityViewController) else { return }

        let controller = UIActivityViewController(activityItems: [request.url], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = anchor
        controller.popoverPresentationController?.sourceRect = anchor.bounds
        top.present(controller, animated: true)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var presentedId: UUID?
    }
}
#endif
