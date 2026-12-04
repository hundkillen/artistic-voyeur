import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("Providers", systemImage: "key") {
                ProvidersSettingsView()
            }
            Tab("Targets", systemImage: "scope") {
                TargetsSettingsView()
            }
        }
        .scenePadding(.minimum)
        .frame(width: 720, height: 600)
    }
}
