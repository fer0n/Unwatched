//
//  WatchChapterRow.swift
//  UnwatchedWatch
//

import SwiftUI
import UnwatchedShared

struct WatchChapterRow: View {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    let display: WatchPlayerDisplay
    let perform: (WatchPlayerAction) -> Void
    let showChapters: () -> Void

    @State private var tapped = false

    var body: some View {
        HStack(spacing: 2) {
            if display.hasChapters {
                stepButton(isNext: false)
            }
            titleButton
            if display.hasChapters {
                stepButton(isNext: true)
            }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact, trigger: tapped)
    }

    private var title: String {
        display.chapterTitle ?? display.title ?? ""
    }

    private var titleButton: some View {
        Button(action: showChapters) {
            twoLinePlaceholder
                .overlay {
                    Text(title)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.9)
                        .transaction(value: title) { $0.animation = nil }
                }
                .font(.system(size: 15, weight: .medium))
                .tracking(-0.4)
                .lineLimit(2)
                .contentShape(.rect)
        }
        // disabled would grey it out
        .allowsHitTesting(display.hasChapters)
    }

    private var twoLinePlaceholder: some View {
        Text(verbatim: "\n")
            .hidden()
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private func stepButton(isNext: Bool) -> some View {
        Button {
            tapped.toggle()
            perform(isNext ? .nextChapter : .previousChapter)
        } label: {
            Image(systemName: isNext ? Const.nextChapterSF : Const.previousChapterSF)
                .font(.system(size: 16, weight: .bold))
                .frame(width: 22, height: 36)
                .overlay(alignment: .bottom) {
                    if isNext && !isLuminanceReduced {
                        remainingText
                            .fixedSize()
                            .offset(y: 2)
                    }
                }
                .contentShape(.rect.inset(by: -5))
        }
        .opacity(isNext && !display.hasNextChapter ? 0.5 : 1)
        .disabled(isNext && !display.hasNextChapter)
    }

    private var remainingText: some View {
        CarriedTime(
            timeline: display.timeline,
            step: { display.timeline.secondsUntilRemainingChanges(at: $0) },
            content: { date in
                if let remaining = display.timeline.remaining(at: date) {
                    Text(Duration.seconds(remaining).formatted(
                        .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 1)
                            .locale(Locale(identifier: "en_US_POSIX"))
                    ))
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        )
    }
}
