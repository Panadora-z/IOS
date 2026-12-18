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
    @State private var navPath: [UUID] = []
    @State private var showCamera = false
    @State private var initialCameraMode: CameraCaptureMode = .document
    @State private var showIDCardSheet = false
    @State private var showQRScanner = false
    @State private var showIDPhotoView = false
    @State private var showCounterView = false

    var body: some View {
        NavigationStack(path: $navPath) {
            VStack(spacing: 0) {
                Group {
                    switch activeTab {
                    case .home:
                        HomeView(
                            onOpenCamera: { mode in launchMode(mode) },
                            onOpenAllTools: { activeTab = .tools },
                            onOpenDocument: { docId in navPath.append(docId) }
                        )
                    case .docs:
                        LibraryView(
                            onOpenCamera: { launchMode(.document) },
                            onOpenDocument: { docId in navPath.append(docId) }
                        )
                    case .tools:
                        ToolsHubView(
                            onOpenCamera: { mode in launchMode(mode) }
                        )
                    case .settings:
                        SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                customBottomBar
            }
            .navigationDestination(for: UUID.self) { docId in
                PageEditorView(documentId: docId)
            }
        }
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
                        .frame(width: 56, height: 56)
                        .shadow(color: CSTheme.teal.opacity(0.4), radius: 8, y: 3)
                    Image(systemName: "camera.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .offset(y: -10)
            }
            .frame(maxWidth: .infinity)

            tabButton(tab: .tools, title: "Công cụ", icon: "square.grid.2x2.fill")
            tabButton(tab: .settings, title: "Tôi", icon: "person.fill")
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .background(
            Color(uiColor: .systemBackground)
                .shadow(color: .black.opacity(0.08), radius: 8, y: -2)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func tabButton(tab: MainTab, title: String, icon: String) -> some View {
        let selected = activeTab == tab
        return Button {
            activeTab = tab
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 19))
                Text(title)
                    .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? CSTheme.teal : .secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}
