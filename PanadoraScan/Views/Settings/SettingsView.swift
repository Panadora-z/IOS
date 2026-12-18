import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var backupURL: URL?
    @State private var alertMessage: String?

    var body: some View {
        Form {
            Section("Quét & Xử lý ảnh") {
                    Picker("Bộ lọc mặc định", selection: Binding(
                        get: { store.settings.defaultFilter },
                        set: { store.settings.defaultFilter = $0; store.save() }
                    )) {
                        ForEach(ScanFilterType.allCases) { f in
                            Text(f.title).tag(f)
                        }
                    }

                    Toggle("Tự chạy OCR sau khi quét", isOn: Binding(
                        get: { store.settings.autoRunOCR },
                        set: { store.settings.autoRunOCR = $0; store.save() }
                    ))

                    Picker("Ngôn ngữ OCR", selection: Binding(
                        get: { store.settings.defaultOCRLanguage },
                        set: { store.settings.defaultOCRLanguage = $0; store.save() }
                    )) {
                        ForEach(OCRLanguageOption.allCases) { l in
                            Text(l.title).tag(l)
                        }
                    }
                }

                Section("Xuất PDF mặc định") {
                    Picker("Khổ giấy", selection: Binding(
                        get: { store.settings.defaultPaperSize },
                        set: { store.settings.defaultPaperSize = $0; store.save() }
                    )) {
                        ForEach(PDFPaperSize.allCases) { s in
                            Text(s.title).tag(s)
                        }
                    }

                    Picker("Chất lượng nén", selection: Binding(
                        get: { store.settings.defaultPDFQuality },
                        set: { store.settings.defaultPDFQuality = $0; store.save() }
                    )) {
                        ForEach(PDFQuality.allCases) { q in
                            Text(q.title).tag(q)
                        }
                    }
                }

                Section("Bảo mật & Quyền riêng tư") {
                    Toggle("Khóa ứng dụng bằng Face ID / Mật mã", isOn: Binding(
                        get: { store.settings.appLockEnabled },
                        set: { newVal in
                            Task {
                                let ok = await BiometricAuthService.authenticate(reason: "Xác nhận bật/tắt khóa ứng dụng")
                                if ok {
                                    store.settings.appLockEnabled = newVal
                                    store.save()
                                }
                            }
                        }
                    ))
                }

                Section("Dữ liệu & Sao lưu Offline") {
                    HStack {
                        Text("Dung lượng thư viện")
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: store.totalStorageBytes(), countStyle: .file))
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("Tổng tài liệu / trang")
                        Spacer()
                        let totalPages = store.documents.reduce(0) { $0 + $1.pages.count }
                        Text("\(store.documents.count) bộ / \(totalPages) trang")
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        exportBackup()
                    } label: {
                        Label("Xuất file sao lưu (.ZIP)", systemImage: "archivebox")
                    }
                }

                Section("Thông tin") {
                    LabeledContent("Phiên bản", value: appVersionDisplay)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Chế độ hoạt động")
                        Text("100% Offline • Không quảng cáo • Không watermark")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .sheet(isPresented: .init(
                get: { backupURL != nil },
                set: { if !$0 { backupURL = nil } }
            )) {
                if let backupURL {
                    ShareSheet(items: [backupURL])
                }
            }
            .alert("Thông báo", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("OK") { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
    }

    private var appVersionDisplay: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.1"
        let bld = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(ver) (Build \(bld))"
    }

    private func exportBackup() {
        do {
            backupURL = try store.exportBackupArchive()
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}
