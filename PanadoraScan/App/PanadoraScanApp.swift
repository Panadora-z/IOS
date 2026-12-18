import SwiftUI

@main
struct PanadoraScanApp: App {
    @StateObject private var store = DocumentStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var isUnlocked = false
    @State private var incomingAlert: String?
    @State private var pendingLockedURL: URL?
    @State private var pdfPasswordInput: String = ""
    @State private var pdfPasswordPromptMessage: String = "Nhập mật khẩu để mở file PDF này."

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
            .onOpenURL { url in
                importIncomingURL(url, password: nil)
            }
            .alert("PDF có mật khẩu", isPresented: Binding(
                get: { pendingLockedURL != nil },
                set: { if !$0 { pendingLockedURL = nil; pdfPasswordInput = "" } }
            )) {
                SecureField("Mật khẩu PDF", text: $pdfPasswordInput)
                Button("Mở khóa") {
                    if let url = pendingLockedURL {
                        let pwd = pdfPasswordInput
                        pendingLockedURL = nil
                        pdfPasswordInput = ""
                        importIncomingURL(url, password: pwd)
                    }
                }
                Button("Hủy", role: .cancel) {
                    pendingLockedURL = nil
                    pdfPasswordInput = ""
                }
            } message: {
                Text(pdfPasswordPromptMessage)
            }
            .alert("PanadoraScan", isPresented: Binding(
                get: { incomingAlert != nil },
                set: { if !$0 { incomingAlert = nil } }
            )) {
                Button("OK") { incomingAlert = nil }
            } message: {
                Text(incomingAlert ?? "")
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

    private func importIncomingURL(_ url: URL, password: String?) {
        Task {
            do {
                let imported = try await PDFService.importFileAsync(from: url, password: password)
                store.createDocument(title: imported.title, images: imported.images, filter: .original)
                incomingAlert = "Đã nhập '\(imported.title)' (\(imported.images.count) trang) từ Tệp."
            } catch PDFImportError.passwordRequired {
                pdfPasswordPromptMessage = "File PDF này đang được khóa mật khẩu. Nhập mật khẩu để nhập."
                pendingLockedURL = url
            } catch PDFImportError.wrongPassword {
                pdfPasswordPromptMessage = "Mật khẩu không đúng. Nhập lại mật khẩu PDF."
                pendingLockedURL = url
            } catch {
                incomingAlert = error.localizedDescription
            }
        }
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
