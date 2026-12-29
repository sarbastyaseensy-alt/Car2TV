import SwiftUI

struct ChannelsView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackController

    @State private var searchText = ""
    @State private var selectedCategory = "All"
    @State private var showFavoritesOnly = false
    @State private var showImportSheet = false
    @State private var showParkedPrompt = false
    @State private var pendingChannel: Channel?

    let onOpenPlayer: () -> Void

    private var filteredChannels: [Channel] {
        let base = showFavoritesOnly
            ? library.favoriteChannels
            : library.channels(inCategory: selectedCategory, matching: searchText)
        guard showFavoritesOnly, !searchText.trimmingCharacters(in: .whitespaces).isEmpty else {
            return base
        }
        let q = searchText.lowercased()
        return base.filter {
            $0.name.lowercased().contains(q) || $0.groupTitle.lowercased().contains(q)
        }
    }

    private let columns = [
        GridItem(.adaptive(minimum: 260, maximum: 420), spacing: 14)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                CarTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ParkedSafetyBanner(isParkedConfirmed: $playback.isParkedConfirmed)

                        categoryStrip

                        if filteredChannels.isEmpty {
                            emptyState
                        } else {
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(filteredChannels) { channel in
                                    ChannelCard(
                                        channel: channel,
                                        isFavorite: library.isFavorite(channel),
                                        isPlaying: playback.currentChannel?.id == channel.id && playback.isPlaying,
                                        progress: library.progress(for: channel.id),
                                        onPlay: { requestPlay(channel) },
                                        onToggleFavorite: { library.toggleFavorite(channel) }
                                    )
                                }
                            }
                        }
                    }
                    .padding(16)
                    .padding(.bottom, 100)
                }
            }
            .navigationTitle("Car2TV")
            .searchable(text: $searchText, prompt: "Search channels or categories")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        withAnimation { showFavoritesOnly.toggle() }
                    } label: {
                        Image(systemName: showFavoritesOnly ? "heart.fill" : "heart")
                            .foregroundStyle(showFavoritesOnly ? CarTheme.liveRed : .white)
                    }
                    .accessibilityLabel("Toggle favorites filter")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    AirPlayPickerButton()
                        .frame(width: 28, height: 28)

                    Button {
                        showImportSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(CarTheme.accent)
                    }
                    .accessibilityLabel("Import playlist or stream")
                }
            }
            .sheet(isPresented: $showImportSheet) {
                ImportPlaylistSheet()
                    .environmentObject(library)
            }
            .alert("Confirm Vehicle Is Parked", isPresented: $showParkedPrompt) {
                Button("I'm Safely Parked") {
                    playback.isParkedConfirmed = true
                    if let channel = pendingChannel {
                        startPlaying(channel)
                    }
                }
                Button("Audio Only") {
                    if let channel = pendingChannel {
                        playback.play(channel, in: filteredChannels, videoAllowed: false)
                        onOpenPlayer()
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingChannel = nil
                }
            } message: {
                Text("For your safety, only watch video while parked. You can also continue in audio-only mode.")
            }
        }
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                categoryChip("All", count: library.allChannels.count)
                ForEach(library.categories, id: \.self) { category in
                    categoryChip(category, count: library.channels(inCategory: category).count)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func categoryChip(_ name: String, count: Int) -> some View {
        let isSelected = !showFavoritesOnly && selectedCategory == name
        return Button {
            showFavoritesOnly = false
            selectedCategory = name
        } label: {
            HStack(spacing: 6) {
                Text(name)
                    .font(.subheadline.weight(.semibold))
                Text("\(count)")
                    .font(.caption2.weight(.bold))
                    .opacity(0.75)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(isSelected ? CarTheme.accent : CarTheme.surface)
            .foregroundStyle(isSelected ? .white : CarTheme.textSecondary)
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(isSelected ? Color.clear : CarTheme.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: showFavoritesOnly ? "heart.slash" : "tv.slash")
                .font(.system(size: 42))
                .foregroundStyle(CarTheme.textSecondary)
            Text(showFavoritesOnly ? "No Favorite Channels" : "No Channels Found")
                .font(.headline)
                .foregroundStyle(.white)
            Text(showFavoritesOnly
                 ? "Tap the heart icon on any channel to pin it here and on CarPlay."
                 : "Import an M3U/M3U8 playlist or add a direct stream link to get started.")
                .font(.subheadline)
                .foregroundStyle(CarTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)

            if !showFavoritesOnly {
                Button {
                    showImportSheet = true
                } label: {
                    Label("Import M3U Playlist", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(CarTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private func requestPlay(_ channel: Channel) {
        if playback.isParkedConfirmed {
            startPlaying(channel)
        } else {
            pendingChannel = channel
            showParkedPrompt = true
        }
    }

    private func startPlaying(_ channel: Channel) {
        playback.play(channel, in: filteredChannels, videoAllowed: true)
        pendingChannel = nil
        onOpenPlayer()
    }
}

private struct ChannelCard: View {
    let channel: Channel
    let isFavorite: Bool
    let isPlaying: Bool
    let progress: PlaybackProgress?
    let onPlay: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        Button(action: onPlay) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(CarTheme.surfaceElevated)
                            .frame(width: 58, height: 58)

                        if let logoURL = channel.logoURL {
                            AsyncImage(url: logoURL) { phase in
                                if case .success(let image) = phase {
                                    image
                                        .resizable()
                                        .scaledToFit()
                                        .padding(6)
                                } else {
                                    placeholderIcon
                                }
                            }
                            .frame(width: 58, height: 58)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        } else {
                            placeholderIcon
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            LiveBadge(isLive: channel.isLive)
                            if isPlaying {
                                Text("PLAYING")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(CarTheme.success)
                            }
                        }

                        Text(channel.name)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text(channel.groupTitle)
                            .font(.caption)
                            .foregroundStyle(CarTheme.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button(action: onToggleFavorite) {
                        Image(systemName: isFavorite ? "heart.fill" : "heart")
                            .font(.title3)
                            .foregroundStyle(isFavorite ? CarTheme.liveRed : CarTheme.textSecondary)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
                }

                if let progress, progress.fraction > 0.02, !channel.isLive {
                    ProgressView(value: progress.fraction)
                        .tint(CarTheme.accent)
                }
            }
            .padding(14)
            .background(CarTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(isPlaying ? CarTheme.accent.opacity(0.7) : CarTheme.border, lineWidth: isPlaying ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var placeholderIcon: some View {
        Image(systemName: channel.isLive ? "tv.fill" : "film.fill")
            .font(.title2)
            .foregroundStyle(CarTheme.accent.opacity(0.85))
    }
}
