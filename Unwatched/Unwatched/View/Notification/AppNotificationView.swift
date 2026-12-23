//
//  AppNotificationView.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct AppNotificationView: View {
    @AppStorage(Const.themeColor) var theme = ThemeColor()

    let notification: AppNotificationData?
    let onDismiss: () -> Void
    var onHold: (Bool) -> Void = { _ in }

    @GestureState private var isTouched = false

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                if notification?.isLoading == true || notification?.icon != nil {
                    Image(systemName: notification?.isLoading == true
                            ? "progress.indicator"
                            : notification?.icon ?? ""
                    )
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text(notification?.title ?? "")
                        .foregroundStyle(.primary)
                        .fontWeight(.semibold)
                        .multilineTextAlignment(.leading)

                    if let subtitle = notification?.subtitle {
                        Text(verbatim: subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if let action = notification?.action {
                    Button {
                        action.perform()
                        withAnimation {
                            onDismiss()
                        }
                    } label: {
                        Text(action.label)
                            .fontWeight(.semibold)
                            .foregroundStyle(theme.readableContrastColor)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.color)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .padding(.leading, 5)
                }
            }

            if let error = notification?.error {
                Text(verbatim: error.localizedDescription)
                    .foregroundStyle(.secondary)
                    .frame(idealWidth: 250, maxWidth: 250)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 10)
        #if os(visionOS)
        .regularViewBackground(hasError)
        #else
        .foregroundStyle(hasError ? .white : .primary)
        .glassEffect(
        .regular.tint(hasError ? .red : .clear).interactive(),
        in: AppNotificationView.clipShape
        )
        #endif
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .updating($isTouched) { _, isTouched, _ in
                    isTouched = true
                }
                .onEnded { value in
                    if value.translation.height < -20 {
                        withAnimation {
                            onDismiss()
                        }
                    }
                }
        )
        .onChange(of: isTouched) {
            onHold(isTouched)
        }
    }

    var hasError: Bool {
        notification?.isError == true
    }

    static var clipShape: some Shape {
        RoundedRectangle(cornerRadius: 25, style: .continuous)
    }

    var color: Color {
        notification?.error != nil
            ? .red
            : .black.opacity(0.2)
    }
}

private extension View {
    func regularViewBackground(_ hasError: Bool) -> some View {
        self
            .foregroundStyle(.white)
            .background(
                hasError
                    ? .red
                    : .black.opacity(0.2)
            )
            .background(.regularMaterial)
            .clipShape(AppNotificationView.clipShape)
    }
}

struct PreviewableAppNotificationView: View {
    @Environment(AppNotificationVM.self) var appNotificationVM

    var body: some View {

        VStack {
            Button {
                appNotificationVM.show(AppNotificationData(
                    title: "success",
                    icon: "checkmark",
                    timeout: 2.0
                ))
            } label: {
                Text(verbatim: "Simple")
            }

            Button {
                appNotificationVM.show("Some error", isError: true)
            } label: {
                Text(verbatim: "Error")
            }

            Button {
                appNotificationVM.show(.error(VideoError.emptyYoutubeId))
            } label: {
                Text(verbatim: "Error")
            }

            Button {
                appNotificationVM.show(AppNotificationData(
                    title: "loading",
                    icon: "arrow.clockwise",
                    isLoading: true,
                    timeout: 0
                ))
            } label: {
                Text(verbatim: "Loading")
            }

            Button {
                fullTest()
            } label: {
                Text(verbatim: "full test")
            }
        }
        .onAppear {
            fullTest()
        }
        .frame(maxHeight: .infinity)
    }

    func fullTest() {
        appNotificationVM.show(.addingVideo)
        Task {
            do {
                try await Task.sleep(for: .seconds(0.1))
                appNotificationVM.show(.addedVideo)
            } catch { }
        }
    }
}

#Preview {
    ZStack {}
        .sheet(isPresented: .constant(true)) {
            PreviewableAppNotificationView()
                .appNotificationOverlay(topPadding: 20)
        }
}
