import SwiftUI
import UniformTypeIdentifiers

struct ImportPlaylistSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: LibraryStore

    enum ImportMode: String, CaseIterable, Identifiable {
        case file = "File"
        case url = "URL"
        case paste = "Paste"
        case direct = "Stream"
        var id: String { rawValue }
    }

    @State private var mode: ImportMode = .file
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
                    .onChange(of: mode) { _, _ in
                        localError = nil
                        library.clearStatus()
                    }
                }

                switch mode {
                case .file:
                    Section("Upload M3U / M3U8 File") {
                        Button {
                            localError = nil
                            library.clearStatus()
                            showFileImporter = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "doc.badge.plus")
                                    .font(.title2)
                                    .foregroundStyle(CarTheme.accent)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Choose .m3u / .m3u8 File")
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text("Select from Files, iCloud Drive, or Downloads")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if library.isImporting {
                                    ProgressView()
                                } else {
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                        .disabled(library.isImporting)

                        Text("Tip: You can also tap an .m3u file in Files, Telegram, or WhatsApp and choose Share → Car2TV.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                case .url:
                    Section("Playlist URL (M3U / M3U8 / Xtream)") {
                        TextField("Playlist Name (optional)", text: $playlistName)
                        TextField("http:// or https://example.com/playlist.m3u", text: $urlText)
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
                        TextField("http:// or https://example.com/live.m3u8", text: $urlText)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                if let error = localError ?? library.lastErrorMessage {
                    Section("Import Error") {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(CarTheme.liveRed)
                    }
                }

                if let success = library.lastSuccessMessage {
                    Section {
                        Label(success, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(CarTheme.success)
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
                        Button(mode == .file ? "Browse" : "Import") {
                            performImport()
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .onAppear {
                localError = nil
                library.clearStatus()
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let fileURL = urls.first else { return }
                    localError = nil
                    Task {
                        let ok = await library.importPlaylist(fileURL: fileURL)
                        if ok {
                            dismiss()
                        } else {
                            localError = library.lastErrorMessage
                        }
                    }
                case .failure(let error):
                    localError = "File picker error: \(error.localizedDescription)"
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func performImport() {
        localError = nil
        library.clearStatus()

        switch mode {
        case .file:
            showFileImporter = true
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
            Task {
                let ok = await library.importPlaylistAsync(rawText: pastedText, name: playlistName)
                if ok {
                    dismiss()
                } else {
                    localError = library.lastErrorMessage
                }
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
