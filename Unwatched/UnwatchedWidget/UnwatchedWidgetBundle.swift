//
//  UnwatchedWidgetBundle.swift
//  UnwatchedWidget
//

import WidgetKit
import SwiftUI

@main
struct UnwatchedWidgetBundle: WidgetBundle {
    var body: some Widget {
        #if os(iOS)
        NowPlayingWidget()
        #endif
        OpenAppWidget()
    }
}
