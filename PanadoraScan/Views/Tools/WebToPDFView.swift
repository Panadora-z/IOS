import SwiftUI
import WebKit

struct WebToPDFView: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    @State private var urlInput: String = "https://vi.wikipedia.org"
    @State private var webView = WKWebView()
    @State private var isLoading = false
    @State private var pageTitle = "Trang web"
    @State private var alertMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("Nhập địa chỉ web (https://...)", text: $urlInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                        .onSubmit { loadURL() }

                    Button("Mở") {
                        loadURL()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                ZStack {
                    WebViewContainer(webView: webView, isLoading: $isLoading, pageTitle: $pageTitle)
                    if isLoading {
                        ProgressView()
                            .padding(12)
                            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 10))
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        captureWebToLibrary(asLongImage: false)
                    } label: {
                        Label("Lưu thành PDF", systemImage: "doc.richtext")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        captureWebToLibrary(asLongImage: true)
                    } label: {
                        Label("Ảnh dài", systemImage: "rectangle.split.1x2")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(12)
                .background(.bar)
            }
            .navigationTitle("Web sang PDF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onAppear { loadURL() }
            .alert("Thông báo", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("OK") { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    private func loadURL() {
        var raw = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.lowercased().hasPrefix("http://") && !raw.lowercased().hasPrefix("https://") {
            raw = "https://" + raw
        }
        guard let url = URL(string: raw) else {
            alertMessage = "Địa chỉ web không hợp lệ."
            return
        }
        urlInput = raw
        webView.load(URLRequest(url: url))
    }

    private func captureWebToLibrary(asLongImage: Bool) {
        Task {
            do {
                let pdfData = try await webView.pdf()
                let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("Web_\(UUID().uuidString).pdf")
                try pdfData.write(to: tempURL, options: [.atomic])
                defer { try? FileManager.default.removeItem(at: tempURL) }

                let pages = try PDFService.importPDF(from: tempURL, renderScale: 2.0)
                guard !pages.isEmpty else {
                    alertMessage = "Trang web chưa tải xong nội dung."
                    return
                }

                let title = pageTitle.isEmpty ? "Trang web" : pageTitle
                if asLongImage, let longImg = ImageProcessor.stitchLongImage(pages: pages) {
                    store.createDocument(title: "\(title) (Web Ảnh dài)", tags: ["Web"], images: [longImg], filter: .original)
                } else {
                    store.createDocument(title: title, tags: ["Web"], images: pages, filter: .original)
                }
                dismiss()
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }
}

private struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    @Binding var isLoading: Bool
    @Binding var pageTitle: String

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, pageTitle: $pageTitle)
    }

    func makeUIView(context: Context) -> WKWebView {
        webView.navigationDelegate = context.coordinator
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding var isLoading: Bool
        @Binding var pageTitle: String

        init(isLoading: Binding<Bool>, pageTitle: Binding<String>) {
            _isLoading = isLoading
            _pageTitle = pageTitle
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            isLoading = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading = false
            pageTitle = webView.title ?? "Trang web"
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            isLoading = false
        }
    }
}
