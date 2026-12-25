//
//  WatchAudioQualitySection.swift
//  UnwatchedWatch
//

import SwiftUI
import UnwatchedShared

struct WatchAudioQualitySection: View {
    @AppStorage(Const.watchAudioQualityWifi) private var wifi = WatchAudioQuality.defaultWifi
    @AppStorage(Const.watchAudioQualityCellular) private var cellular = WatchAudioQuality.defaultCellular

    var body: some View {
        Section {
            picker("watchAudioQualityWifi", selection: $wifi)
            picker("watchAudioQualityCellular", selection: $cellular)
        } header: {
            Text("watchAudioQuality")
        } footer: {
            Text("watchAudioQualityFooter")
        }
    }

    private func picker(_ title: LocalizedStringKey, selection: Binding<WatchAudioQuality>) -> some View {
        Picker(title, selection: selection) {
            Text("watchAudioQualityHigh").tag(WatchAudioQuality.high)
            Text("watchAudioQualityLow").tag(WatchAudioQuality.low)
        }
        .pickerStyle(.navigationLink)
    }
}
