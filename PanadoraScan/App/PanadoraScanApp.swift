import SwiftUI

@main
struct PanadoraScanApp: App {
    @StateObject private var store = DocumentStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var isUnlocked = false

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootTabView()
                    .environmentObject(store)
                    .tint(CSTheme.teal)

                if store.settings.appLockEnabled && !isUnlocked {
                    lockOverlay
                }
            }
            .onAppear {
                if store.settings.appLockEnabled {
                    unlockApp()
                } else {
                    isUnlocked = true
                }
            }
            .onChange(of: scenePhase) { newPhase in
                if newPhase == .background && store.settings.appLockEnabled {
                    isUnlocked = false
                } else if newPhase == .active && store.settings.appLockEnabled && !isUnlocked {
                    unlockApp()
                }
            }
        }
    }

    private var lockOverlay: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 56))
                .foregroundStyle(CSTheme.teal)
            Text("PanadoraScan đang khóa")
                .font(.title2.bold())
            Button {
                unlockApp()
            } label: {
                Label("Mở khóa bằng Face ID / Mật mã", systemImage: "faceid")
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(CSTheme.teal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThickMaterial)
    }

    private func unlockApp() {
        Task {
            let ok = await BiometricAuthService.authenticate(reason: "Mở khóa PanadoraScan")
            if ok {
                isUnlocked = true
            }
        }
    }
}
