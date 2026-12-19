//
//  StoreErrorView.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared
#if os(macOS)
import AppKit
#endif

struct StoreErrorView: View {
    @Environment(\.scenePhase) private var scenePhase

    @State private var failure: StoreRecovery.Failure

    @State private var isChecking = false
    @State private var stillFailing = false
    @State private var startOverFailure: String?
    @State private var showStartOver = false
    @State private var showReopen = false
    @State private var showReport = false

    init(failure: StoreRecovery.Failure) {
        _failure = State(initialValue: failure)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.orange)

                Text("storeRecoveryTitle")
                    .font(.title2.bold())

                Text("storeErrorBody")
                    .foregroundStyle(.secondary)

                errorDetails

                buttons
            }
            .frame(maxWidth: 500, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .myTint()
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                retry(quietly: true)
            }
        }
        .confirmationDialog("storeErrorStartOverTitle", isPresented: $showStartOver, titleVisibility: .visible) {
            Button("storeErrorStartOver", role: .destructive, action: startOver)
            Button("cancel", role: .cancel) { }
        } message: {
            Text("storeErrorStartOverMessage")
        }
        .alert("storeErrorReopenTitle", isPresented: $showReopen) {
            Button("storeErrorClose") { exit(0) }
        } message: {
            Text("storeErrorReopenMessage")
        }
        .sheet(isPresented: $showReport) {
            ReportIssueView(initialMessage: String(localized: "storeErrorReportMessage"))
        }
    }

    private var errorDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            if stillFailing {
                Text("storeErrorStillFailing")
                    .font(.subheadline.bold())
            }
            Text(verbatim: startOverFailure ?? failure.error)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            Button {
                retry()
            } label: {
                Group {
                    if isChecking {
                        ProgressView()
                    } else {
                        Text("retry")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                showReport = true
            } label: {
                Text("reportIssue")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button(role: .destructive) {
                showStartOver = true
            } label: {
                Text("storeErrorStartOver")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(.red)
        }
        .controlSize(.large)
        .disabled(isChecking)
    }

    private func retry(quietly: Bool = false) {
        guard !isChecking else { return }
        isChecking = true
        Task {
            let newFailure = await Task.detached { DataProvider.probeStore() }.value
            isChecking = false
            guard let newFailure else {
                restart()
                return
            }
            if !quietly {
                failure = newFailure
                startOverFailure = nil
                stillFailing = true
            }
        }
    }

    private func startOver() {
        do {
            try DataProvider.setStoreAside()
            restart()
        } catch {
            startOverFailure = StoreRecovery.describe(error)
        }
    }

    private func restart() {
        #if os(macOS)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            Task { @MainActor in
                if error == nil {
                    NSApp.terminate(nil)
                } else {
                    showReopen = true
                }
            }
        }
        #else
        showReopen = true
        #endif
    }
}

#Preview {
    StoreErrorView(failure: .init(
        error: "SwiftData.SwiftDataError 1: SwiftDataError(_error: .loadIssueModelContainer)",
        store: .knownSchema
    ))
}
