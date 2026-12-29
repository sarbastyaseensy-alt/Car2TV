import SwiftUI
import WebKit

struct ShortcutsView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackController

    @State private var activeShortcut: WebShortcut?
    @State private var showAddShortcut = false

    private let columns = [
        GridItem(.adaptive(minimum: 165, maximum: 260), spacing: 14)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                CarTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ParkedSafetyBanner(isParkedConfirmed: $playback.isParkedConfirmed)

                        Text("Web & Video Shortcuts")
                            .font(.headline)
                            .foregroundStyle(.white)

                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(library.shortcuts) { shortcut in
                                ShortcutCard(shortcut: shortcut) {
                                    activeShortcut = shortcut
                                }
                                .contextMenu {
                                    if !shortcut.isBuiltIn {
                                        Button(role: .destructive) {
                                            library.deleteShortcut(shortcut)
                                        } label: {
                                            Label("Delete Shortcut", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }

                        infoCard
                    }
                    .padding(16)
                    .padding(.bottom, 100)
                }
            }
            .navigationTitle("Shortcuts")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddShortcut = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(CarTheme.accent)
                    }
                }
            }
            .fullScreenCover(item: $activeShortcut) { shortcut in
                WebBrowserSheet(shortcut: shortcut)
            }
            .sheet(isPresented: $showAddShortcut) {
                AddShortcutSheet()
                    .environmentObject(library)
            }
        }
    }

    private var infoCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(CarTheme.accent)
                .font(.title3)
            Text("Web shortcuts open in a car-friendly landscape browser on your iPhone (and can AirPlay HTML5 video to compatible TVs/displays). Apple does not permit embedded web browsers inside CarPlay templates on iOS 27.2+.")
                .font(.caption)
                .foregroundStyle(CarTheme.textSecondary)
        }
        .padding(14)
        .background(CarTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(CarTheme.border, lineWidth: 1))
    }
}

private struct ShortcutCard: View {
    let shortcut: WebShortcut
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(hex: shortcut.accentHex).opacity(0.18))
                        .frame(width: 48, height: 48)
                    Image(systemName: shortcut.systemImage)
                        .font(.title2)
                        .foregroundStyle(Color(hex: shortcut.accentHex))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(shortcut.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(shortcut.subtitle)
                        .font(.caption)
                        .foregroundStyle(CarTheme.textSecondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(CarTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(CarTheme.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct AddShortcutSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: LibraryStore

    @State private var title = ""
    @State private var subtitle = ""
    @State private var urlText = "https://"
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Shortcut Details") {
                    TextField("Name (e.g. Jellyfin Home)", text: $title)
                    TextField("Description (optional)", text: $subtitle)
                    TextField("https://example.com", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(CarTheme.liveRed)
                    }
                }
            }
            .navigationTitle("Add Shortcut")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if library.addShortcut(title: title, subtitle: subtitle, urlString: urlText) {
                            dismiss()
                        } else {
                            errorMessage = library.lastErrorMessage
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct WebBrowserSheet: View {
    @Environment(\.dismiss) private var dismiss
    let shortcut: WebShortcut

    @StateObject private var model = WebViewModel()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.85))
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(shortcut.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(model.currentURLString)
                        .font(.caption2)
                        .foregroundStyle(CarTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                AirPlayPickerButton()
                    .frame(width: 28, height: 28)

                Button {
                    model.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(CarTheme.surface)

            if model.isLoading {
                ProgressView(value: model.estimatedProgress)
                    .tint(CarTheme.accent)
            }

            CarWebView(url: shortcut.url, model: model)
                .ignoresSafeArea(edges: .horizontal)

            HStack(spacing: 40) {
                Button { model.goBack() } label: {
                    Image(systemName: "chevron.left").font(.title3)
                }
                .disabled(!model.canGoBack)
                .opacity(model.canGoBack ? 1 : 0.35)

                Button { model.goHome(shortcut.url) } label: {
                    Image(systemName: "house.fill").font(.title3)
                }

                Button { model.goForward() } label: {
                    Image(systemName: "chevron.right").font(.title3)
                }
                .disabled(!model.canGoForward)
                .opacity(model.canGoForward ? 1 : 0.35)
            }
            .foregroundStyle(.white)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(CarTheme.surface)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
    }
}

@MainActor
final class WebViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var estimatedProgress: Double = 0
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var currentURLString = ""

    weak var webView: WKWebView?

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }
    func goHome(_ url: URL) { webView?.load(URLRequest(url: url)) }
}

private struct CarWebView: UIViewRepresentable {
    let url: URL
    @ObservedObject var model: WebViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .black
        model.webView = webView
        model.currentURLString = url.absoluteString
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let model: WebViewModel

        init(model: WebViewModel) {
            self.model = model
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            Task { @MainActor in
                self.model.isLoading = true
                self.sync(webView)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                self.model.isLoading = false
                self.model.estimatedProgress = 1.0
                self.sync(webView)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            Task { @MainActor in
                self.model.isLoading = false
            }
        }

        @MainActor
        private func sync(_ webView: WKWebView) {
            model.canGoBack = webView.canGoBack
            model.canGoForward = webView.canGoForward
            model.currentURLString = webView.url?.absoluteString ?? ""
            model.estimatedProgress = webView.estimatedProgress
        }
    }
}
