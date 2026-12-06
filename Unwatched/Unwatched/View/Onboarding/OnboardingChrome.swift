//
//  OnboardingChrome.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

extension View {
    /// Apply to the page's `ScrollView` itself, or the soft edge effect falls back to a default height
    func onboardingBottomBar<Accessory: View>(
        _ continueTitle: LocalizedStringKey,
        prominent: Bool = true,
        detail: String? = nil,
        onContinue: @escaping () -> Void,
        @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }
    ) -> some View {
        softSafeAreaBar(edge: .bottom) {
            VStack(spacing: 0) {
                accessory()
                OnboardingContinueButton(
                    continueTitle,
                    prominent: prominent,
                    detail: detail,
                    action: onContinue
                )
            }
            .padding(.bottom, 8)
            #if os(visionOS)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
            #endif
        }
    }

    func onboardingSheetStyle(dismissable: Bool = false) -> some View {
        modifier(OnboardingSheetStyle(dismissable: dismissable))
    }

    func onboardingCard(failure: Binding<String?>) -> some View {
        self
            .padding(16)
            #if os(visionOS)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 22))
            #else
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
            #endif
            .padding(.bottom, 16)
            .alert("errorOccured", isPresented: Binding(
                get: { failure.wrappedValue != nil },
                set: { if !$0 { failure.wrappedValue = nil } }
            )) {
                Button("ok", role: .cancel) { }
            } message: {
                Text(verbatim: failure.wrappedValue ?? "")
            }
    }
}

struct OnboardingCardButton: View {
    enum Style {
        case prominent, bordered, plain
    }

    @AppStorage(Const.themeColor) var theme = ThemeColor()

    let title: LocalizedStringKey
    var style = Style.prominent
    let action: () -> Void

    init(_ title: LocalizedStringKey, style: Style = .prominent, action: @escaping () -> Void) {
        self.title = title
        self.style = style
        self.action = action
    }

    var body: some View {
        switch style {
        case .prominent:
            Button(action: action) {
                Text(title).frame(maxWidth: .infinity)
            }
            .themeProminentButton(theme, capsule: true)
            .controlSize(.large)
        case .bordered:
            Button(action: action) {
                Text(title).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        case .plain:
            Button(action: action) {
                Text(title)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.top, 2)
        }
    }
}

private struct OnboardingSheetStyle: ViewModifier {
    @AppStorage(Const.themeColor) var theme = ThemeColor()

    let dismissable: Bool

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .setColorScheme()
            // visionOS puts the sheet on glass, an opaque plate on top of it would hide that
            .background { MyBackgroundColor(macOS: false) }
            .tint(theme.color)
            .interactiveDismissDisabled(!dismissable)
    }
}

struct OnboardingCardIcon: View {
    let systemName: String
    let color: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.title2)
            .foregroundStyle(.white)
            .frame(width: 42, height: 42)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct RestartNowButton: View {
    @AppStorage(Const.onboardingCompleted) var onboardingCompleted = false
    @AppStorage(Const.settingsSplashShown) var settingsSplashShown = false

    var body: some View {
        OnboardingCardButton("restartNow") {
            onboardingCompleted = true
            settingsSplashShown = true
            exit(0)
        }
    }
}

struct OnboardingHeader: View {
    let title: LocalizedStringKey
    var description: LocalizedStringKey?

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.title)
                .fontWeight(.bold)
                .multilineTextAlignment(.center)

            if let description {
                Text(description)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 30)
        .padding(.top, 28)
        .padding(.bottom, 12)
    }
}

struct OnboardingContinueButton: View {
    @AppStorage(Const.themeColor) var theme = ThemeColor()

    let title: LocalizedStringKey
    /// Off for a neutral, gray button, e.g. closing without a selection
    let prominent: Bool
    let detail: String?
    let action: () -> Void

    init(_ title: LocalizedStringKey, prominent: Bool = true, detail: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.prominent = prominent
        self.detail = detail
        self.action = action
    }

    var body: some View {
        Group {
            if prominent {
                button
                    .buttonStyle(.borderedProminent)
                    .tint(theme.color)
                    .foregroundStyle(theme.readableContrastColor)
            } else {
                button
                    .buttonStyle(.bordered)
                    .tint(.gray)
                    .foregroundStyle(.primary)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, OnboardingLayout.horizontalPadding)
        .padding(.top, 8)
    }

    var button: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(title)
                    .fontWeight(.semibold)
                if let detail {
                    Text(verbatim: detail)
                        .font(.footnote)
                        .opacity(0.75)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct OnboardingSearchBar: View {
    @Binding var text: String
    var prompt: LocalizedStringKey = "onboardingSearchChannels"
    var isSearching = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .symbolEffect(.pulse, isActive: isSearching)

            TextField(prompt, text: $text)
                .autocorrectionDisabled(true)
                #if os(iOS)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.search)
                .textFieldStyle(.plain)

            TextFieldClearButton(text: $text)
        }
        .padding(.horizontal, 14)
        .frame(height: OnboardingLayout.controlHeight)
        // the bar behind it is already a material on visionOS; an opaque fill reads as a dark blob
        #if os(visionOS)
        .background(.quaternary, in: Capsule())
        #else
        .background(Color.insetBackgroundColor, in: Capsule())
        #endif
        .padding(.horizontal, OnboardingLayout.horizontalPadding)
        .padding(.top, 8)
    }
}
