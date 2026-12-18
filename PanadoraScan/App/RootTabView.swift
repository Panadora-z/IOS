import SwiftUI

enum MainTab: Int, CaseIterable {
    case home = 0
    case docs = 1
    case tools = 2
    case settings = 3
}

struct RootTabView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var activeTab: MainTab = .home
    @State private var showCamera = false
    @State private var initialCameraMode: CameraCaptureMode = .document
    @State private var showIDCardSheet = false
    @State private var showQRScanner = false
    @State private var showIDPhotoView = false
    @State private var showCounterView = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch activeTab {
                case .home:
                    HomeView(
                        onOpenCamera: { mode in launchMode(mode) },
                        onOpenAllTools: { activeTab = .tools }
                    )
                case .docs:
                    LibraryView(onOpenCamera: { launchMode(.document) })
                case .tools:
                    ToolsHubView(onOpenCamera: { mode in launchMode(mode) })
                case .settings:
                    SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: 68)
            }

            customBottomBar
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .fullScreenCover(isPresented: $showCamera) {
            CamScannerCameraView(initialMode: initialCameraMode)
        }
        .sheet(isPresented: $showIDCardSheet) {
            IDCardScanSheet()
        }
        .sheet(isPresented: $showQRScanner) {
            QRScannerView()
        }
        .sheet(isPresented: $showIDPhotoView) {
            IDPhotoView()
        }
        .sheet(isPresented: $showCounterView) {
            PhotoCounterView()
        }
    }

    private func launchMode(_ mode: CameraCaptureMode) {
        switch mode {
        case .idCard:
            showIDCardSheet = true
        case .qr:
            showQRScanner = true
        case .idPhoto:
            showIDPhotoView = true
        case .counter:
            showCounterView = true
        default:
            initialCameraMode = mode
            showCamera = true
        }
    }

    private var customBottomBar: some View {
        HStack(spacing: 0) {
            tabButton(tab: .home, title: "Trang chủ", icon: "house.fill")
            tabButton(tab: .docs, title: "Tài liệu", icon: "folder.fill")

            // Nút Camera nổi ở giữa kiểu CamScanner
            Button {
                launchMode(.document)
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [CSTheme.teal, CSTheme.tealDark],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 60, height: 60)
                        .shadow(color: CSTheme.teal.opacity(0.45), radius: 10, y: 4)
                    Image(systemName: "camera.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .offset(y: -14)
            }
            .frame(maxWidth: .infinity)

            tabButton(tab: .tools, title: "Công cụ", icon: "square.grid.2x2.fill")
            tabButton(tab: .settings, title: "Tôi", icon: "person.fill")
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(
            Color(uiColor: .systemBackground)
                .shadow(color: .black.opacity(0.08), radius: 10, y: -3)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func tabButton(tab: MainTab, title: String, icon: String) -> some View {
        let selected = activeTab == tab
        return Button {
            activeTab = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                Text(title)
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
            }
            .foregroundStyle(selected ? CSTheme.teal : .secondary)
            .frame(maxWidth: .infinity)
        }
    }
}
