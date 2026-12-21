//
//  BlockedMediaHostsView.swift
//  Unwatched
//

import SwiftUI

struct BlockedMediaHostsView: View {
    private let hosts = DeadMediaHosts.shared

    var body: some View {
        let expiries = hosts.list.expiries
        if expiries.isEmpty {
            Text("noBlockedMediaHosts")
                .foregroundStyle(.secondary)
        } else {
            ForEach(expiries, id: \.host) { entry in
                HStack {
                    Text(entry.host.replacingOccurrences(of: ".googlevideo.com", with: ""))
                        .font(.callout.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(entry.expiresAt, style: .relative)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Button(role: .destructive) {
                hosts.clear()
            } label: {
                Text("clearBlockedMediaHosts")
            }
        }
    }
}
