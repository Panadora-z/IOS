import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var store: DocumentStore

    var body: some View {
        TabView {
            LibraryView()
                .tabItem {
                    Label("Tài liệu", systemImage: "doc.text.fill")
                }

            ToolsHubView()
                .tabItem {
                    Label("Công cụ", systemImage: "square.grid.2x2.fill")
                }

            SettingsView()
                .tabItem {
                    Label("Cài đặt", systemImage: "gearshape.fill")
                }
        }
    }
}
