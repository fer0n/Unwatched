//
//  OnboardingView.swift
//  Unwatched
//

import SwiftUI
import OSLog
import UnwatchedShared

enum OnboardingLayout {
    /// shared by every onboarding page and bar, so the search bar lines up with the list it filters
    static let horizontalPadding: CGFloat = 20
    /// hand-matched to a `.large` bordered button, so search bar and continue button match
    static let controlHeight: CGFloat = 50
}

struct OnboardingView: View {
    @AppStorage(Const.onboardingCompleted) var onboardingCompleted = false
    @AppStorage(Const.onboardingStarted) var onboardingStarted = false
    @AppStorage(Const.settingsSplashShown) var settingsSplashShown = false

    @Environment(RefreshManager.self) var refresher
    @Environment(NavigationManager.self) var navManager
    @Environment(\.dismiss) var dismiss
    #if os(macOS)
    @Environment(\.openSettings) var openSettings
    #endif

    @Bindable var viewModel: OnboardingViewModel
    @State private var importSource: OnboardingImportPage.Source?
    @State private var showOpmlPicker = false
    @State private var usedImport: String?
    @State private var hasSubscriptions = false
    @State private var welcomeBack: WelcomeBack?
    @State private var recoverySearch: StoreRecoveryCard.Search?

    init(viewModel: OnboardingViewModel) {
        _viewModel = Bindable(viewModel)
        let isRecovering = viewModel.isFirstRun && StoreRecovery.pending == .syncOff
        _recoverySearch = State(initialValue: isRecovering ? .searching : nil)
    }

    var body: some View {
        NavigationStack {
            OnboardingChannelsPage(
                viewModel: viewModel,
                welcomeBack: $welcomeBack,
                recoverySearch: recoverySearch,
                onStartFresh: startFresh,
                onOpenBackupSettings: openBackupSettings
            ) {
                openImport(.youtube)
            } onImportPodcasts: {
                showOpmlPicker = true
            } onBackupRestored: {
                usedImport = "backupRestore"
                handleContinue()
            }
            .onboardingBottomBar(
                viewModel.continueTitle,
                prominent: !viewModel.isSelectionEmpty,
                onContinue: handleContinue
            ) {
                OnboardingSearchBar(text: $viewModel.searchText, isSearching: viewModel.isSearching)
            }
            .navigationTitle("onboardingChannelsTitle")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if showsCancel {
                    ToolbarItem(placement: .cancellationAction) {
                        DismissSheetButton()
                    }
                }
            }
            .navigationDestination(item: $importSource) { source in
                OnboardingImportPage(
                    viewModel: viewModel,
                    source: source,
                    onContinue: handleContinue
                )
            }
        }
        .onboardingSheetStyle(dismissable: hasSubscriptions)
        .task {
            hasSubscriptions = (await SubscriptionService.getActiveSubscriptionCount().value ?? 0) > 0
        }
        .task {
            guard viewModel.isFirstRun else { return }
            let isRecovering = recoverySearch != nil
            let found = await WelcomeBack.find()
            if isRecovering && recoverySearch == nil {
                if found != nil { WelcomeBack.isHandled = true }
                return
            }
            withAnimation {
                if isRecovering {
                    recoverySearch = found.map { .found($0) } ?? .noBackup
                } else {
                    welcomeBack = found
                }
            }
        }
        .fileImporter(isPresented: $showOpmlPicker, allowedContentTypes: [.opml, .xml]) { result in
            if let url = try? result.get() {
                openImport(.opml(url))
            }
        }
        .onAppear {
            guard viewModel.isFirstRun else { return }
            if !onboardingStarted {
                Signal.onboardingStep("started")
            }
            onboardingStarted = true
        }
    }

    private var showsCancel: Bool {
        #if os(macOS)
        hasSubscriptions && !viewModel.isSelectionEmpty
        #else
        hasSubscriptions
        #endif
    }

    func handleContinue() {
        if viewModel.isFirstRun {
            Signal.onboardingStep("channels", parameters: [
                "selected": Signal.bucket(viewModel.selected.count),
                "usedSearch": Signal.onOff(viewModel.didSearch)
            ])
            Signal.onboardingStep("finished", parameters: ["via": usedImport ?? "channels"])
            settingsSplashShown = true
            OnboardingInboxTip.onboardingFinished = true
        }
        viewModel.subscribeAndRefresh(refresher)
        finishStoreRecovery()
        onboardingCompleted = true
        navManager.navigateTo(.inbox)
        dismiss()
    }

    private func startFresh() {
        Signal.onboardingStep("storeRecovery", parameters: ["action": "startFresh"])
        dropStoreRecovery()
    }

    private func openBackupSettings() {
        Signal.onboardingStep("storeRecovery", parameters: ["action": "backupFile"])
        dropStoreRecovery()
        onboardingCompleted = true
        settingsSplashShown = true
        #if os(macOS)
        navManager.openSettings(.userData, openSettings)
        #else
        navManager.openSettings(.userData)
        #endif
        dismiss()
    }

    private func dropStoreRecovery() {
        if case .found = recoverySearch {
            WelcomeBack.isHandled = true
        }
        withAnimation { recoverySearch = nil }
        finishStoreRecovery()
    }

    private func finishStoreRecovery() {
        if StoreRecovery.pending == .syncOff {
            StoreRecovery.finish()
        }
    }

    func openImport(_ source: OnboardingImportPage.Source) {
        usedImport = source == .youtube ? "youtubeImport" : "podcastImport"
        if viewModel.isFirstRun {
            Signal.onboardingStep(source == .youtube ? "youtubeImportOpened" : "podcastImportOpened")
        }
        importSource = source
    }
}

extension OnboardingViewModel {
    var continueTitle: LocalizedStringKey {
        isSelectionEmpty ? "close" : "onboardingAdd\(selected.count)"
    }
}

extension View {
    func onboardingSheet(isPresented: Binding<Bool>, viewModel: OnboardingViewModel) -> some View {
        sheet(isPresented: isPresented) {
            OnboardingView(viewModel: viewModel)
                .onboardingSheetFrame()
        }
    }

    func onboardingSheetFrame() -> some View {
        #if os(macOS) || os(visionOS)
        self.frame(height: 650).frame(minWidth: 450)
        #else
        self
        #endif
    }
}

#Preview {
    Color.black
        .sheet(isPresented: .constant(true)) {
            OnboardingView(viewModel: OnboardingViewModel(isFirstRun: true))
        }
        .modelContainer(DataProvider.previewContainer)
        .environment(RefreshManager())
        .environment(NavigationManager())
        .environment(ImageCacheManager())
}
