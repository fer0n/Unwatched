//
//  NowPlayingWidgetConfiguration.swift
//  UnwatchedWidget
//

#if os(iOS)
import AppIntents
import SwiftUI
import UnwatchedShared

enum NowPlayingSideButtons: String, AppEnum {
    case chapters
    case seek

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "sideButtons" }

    static var caseDisplayRepresentations: [NowPlayingSideButtons: DisplayRepresentation] {
        [
            .chapters: "sideButtonsChapters",
            .seek: "sideButtonsSeek"
        ]
    }
}

enum NowPlayingWidgetColor: String, AppEnum {
    case system
    case neutral
    case theme
    case channel
    case custom
    case red
    case orange
    case yellow
    case green
    case darkGreen
    case mint
    case teal
    case blue
    case purple
    case blackWhite

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "widgetColor" }

    static var caseDisplayRepresentations: [NowPlayingWidgetColor: DisplayRepresentation] {
        [
            .system: "system",
            .neutral: "neutral",
            .theme: "appTheme",
            .channel: "channel",
            .custom: "custom",
            .red: "red",
            .orange: "orange",
            .yellow: "yellow",
            .green: "green",
            .darkGreen: "darkGreen",
            .mint: "mint",
            .teal: "teal",
            .blue: "blue",
            .purple: "purple",
            .blackWhite: "blackWhite"
        ]
    }

    private static let themes: [NowPlayingWidgetColor: ThemeColor] = [
        .red: .red,
        .orange: .orange,
        .yellow: .yellow,
        .green: .green,
        .darkGreen: .darkGreen,
        .mint: .mint,
        .teal: .teal,
        .blue: .blue,
        .purple: .purple,
        .blackWhite: .blackWhite
    ]

    func color(for state: NowPlayingWidgetState?, code: String?, in colorScheme: ColorScheme) -> Color? {
        let theme = state?.themeColor ?? .defaultTheme
        return switch self {
        case .system, .neutral: nil
        case .theme: theme.color
        case .channel: state?.channelColor?.color(in: colorScheme) ?? theme.color
        case .custom: code.flatMap(Color.init(colorCode:))
        default: Self.themes[self]?.color
        }
    }
}

enum NowPlayingWidgetColorStyle: String, AppEnum {
    case background
    case accents

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "colorStyle" }

    static var caseDisplayRepresentations: [NowPlayingWidgetColorStyle: DisplayRepresentation] {
        [
            .background: "colorStyleBackground",
            .accents: "colorStyleAccents"
        ]
    }
}

struct NowPlayingWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "nowPlaying" }

    @Parameter(title: "sideButtons", default: .chapters)
    var sideButtons: NowPlayingSideButtons

    @Parameter(title: "widgetColor", default: .system)
    var color: NowPlayingWidgetColor

    @Parameter(
        title: "colorCode",
        default: "FF8800",
        inputOptions: String.IntentInputOptions(
            keyboardType: .asciiCapable,
            capitalizationType: .allCharacters,
            autocorrect: false
        )
    )
    var colorCode: String?

    @Parameter(title: "colorStyle", default: .background)
    var colorStyle: NowPlayingWidgetColorStyle

    static var parameterSummary: some ParameterSummary {
        // the larger ones show all buttons
        When(widgetFamily: .equalTo, .systemSmall) {
            When(\.$color, .oneOf, [.system, .neutral]) {
                Summary {
                    \.$sideButtons
                    \.$color
                }
            } otherwise: {
                When(\.$color, .equalTo, .custom) {
                    Summary {
                        \.$sideButtons
                        \.$color
                        \.$colorCode
                        \.$colorStyle
                    }
                } otherwise: {
                    Summary {
                        \.$sideButtons
                        \.$color
                        \.$colorStyle
                    }
                }
            }
        } otherwise: {
            When(\.$color, .oneOf, [.system, .neutral]) {
                Summary {
                    \.$color
                }
            } otherwise: {
                When(\.$color, .equalTo, .custom) {
                    Summary {
                        \.$color
                        \.$colorCode
                        \.$colorStyle
                    }
                } otherwise: {
                    Summary {
                        \.$color
                        \.$colorStyle
                    }
                }
            }
        }
    }
}
#endif
