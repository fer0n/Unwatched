//
//  LicensesView.swift
//  Unwatched
//

#if os(visionOS)
import SwiftUI

/// The third-party code the app ships, each with its licence.
struct LicensesView: View {
    var body: some View {
        ZStack {
            MyBackgroundColor()

            MyForm {
                NavigationLink(value: LibraryDestination.dav1dLicense) {
                    Text(verbatim: Dav1dLicense.name)
                }
                .myListInsetBackground()
            }
            .myNavigationTitle("licenses")
        }
    }
}
#endif
