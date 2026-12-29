import SwiftUI
import UniformTypeIdentifiers

struct ImportPlaylistSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: LibraryStore

    enum ImportMode: String, CaseIterable, Identifiable {
        case url = "URL"
        case paste = "Paste M3U"
        case direct = "Single Stream"
        var id: String { rawValue }
    }

    @State private var mode: ImportMode = .url
    @State private var playlistName = ""
    @State private var urlText = ""
    @State private var pastedText = ""
    @State private var categoryName = "Direct Streams"
    @State private var showFileImporter = false
    @State private var localError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Import Method", selection: $mode) {
                        ForEach(ImportMode.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                switch mode {
                case .url:
                    Section("Playlist URL (M3U / M3U8)") {
                        TextField("Playlist Name (optional)", text: $playlistName)
                        TextField("https://example.com/playlist.m3u", text: $urlText)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                case .paste:
                    Section("Paste M3U Content") {
                        TextField("Playlist Name", text: $playlistName)
                        TextEditor(text: $pastedText)
                            .font(.caption.monospaced())
                            .frame(minHeight: 160)
                    }
                case .direct:
                    Section("Direct Video / HLS Link") {
                        TextField("Channel Name", text: $playlistName)
                        TextField("Category", text: $categoryName)
                        TextField("https://example.com/live.m3u8", text: $urlText)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                Section {
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Choose Local .m3u / .m3u8 File", systemImage: "doc.badge.plus")
                    }
                }

                if let error = localError ?? library.lastErrorMessage {
                    Section {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(CarTheme.liveRed)
                    }
                }

                Section {
                    Text("Car2TV does not host or supply IPTV channels. Only import playlists and streams you own or are authorized to watch.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Add Media")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if library.isImporting {
                        ProgressView()
                    } else {
                        Button("Import") { performImport() }
                            .fontWeight(.semibold)
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [
                    UTType(filenameExtension: "m3u") ?? .plainText,
                    UTType(filenameExtension: "m3u8") ?? .plainText,
                    .plainText
                ],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let fileURL = urls.first else { return }
                    if library.importPlaylist(fileURL: fileURL) {
                        dismiss()
                    } else {
                        localError = library.lastErrorMessage
                    }
                case .failure(let error):
                    localError = error.localizedDescription
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func performImport() {
        localError = nil
        switch mode {
        case .url:
            Task {
                let ok = await library.importPlaylist(fromURLString: urlText, name: playlistName)
                if ok {
                    dismiss()
                } else {
                    localError = library.lastErrorMessage
                }
            }
        case .paste:
            if library.importPlaylist(rawText: pastedText, name: playlistName) {
                dismiss()
            } else {
                localError = library.lastErrorMessage
            }
        case .direct:
            if library.addDirectStream(name: playlistName, urlString: urlText, category: categoryName) {
                dismiss()
            } else {
                localError = library.lastErrorMessage
            }
        }
    }
}
