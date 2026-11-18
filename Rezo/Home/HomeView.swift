import SwiftUI

// The signed-in home (iOS home handoff "Artist pulse", as rezo-web's phone home builds it): Your
// artists, then Trending as three swipeable cards and a list to #10, then the genre tiles.
// Tapping an artist swaps Trending for their top songs; tapping them again, or the ✕, goes back.
// Pull down to refresh.
struct HomeView: View {
    @State private var model = HomeModel()
    @Environment(Toaster.self) private var toaster
    @Environment(Player.self) private var player

    var body: some View {
        ScrollView {
            switch model.phase {
            case .loading:
                HomeSkeleton()
            case .failed:
                failure
            case .loaded:
                content
            }
        }
        .scrollIndicators(.hidden)
        .background(.black)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    toaster.show("Activity is coming soon")
                } label: {
                    Image(systemName: "bell")
                }
                .accessibilityLabel("Activity")
            }
            ToolbarItem(placement: .topBarTrailing) {
                AccountButton()
            }
        }
        .task {
            if model.phase != .loaded { await model.load() }
        }
        .refreshable {
            await model.load()
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 32) {
            if model.artists.isEmpty {
                followSomeone
            } else {
                yourArtists
            }
            songsSection
            if !model.genreTiles.isEmpty {
                genresSection
            }
        }
        .padding(.top, 20)
        .padding(.bottom, 32)
    }

    private var yourArtists: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader("Your artists") {
                Button("See all") { toaster.show("Your following list is coming soon") }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.pulse500)
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(model.artists) { artist in
                        ArtistBubble(artist: artist, selected: model.selectedArtist?.id == artist.id) {
                            withAnimation(.rezo(0.3)) { model.select(artist) }
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
    }

    private var followSomeone: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("You’re not following anyone yet")
                .font(.body.weight(.semibold))
            Text("Pick a few artists and we’ll build your home around them.")
                .font(.subheadline)
                .foregroundStyle(.gray400)
            Button("Pick artists") { toaster.show("Picking artists is coming soon") }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .frame(minHeight: 40)
                .background(.white, in: .capsule)
                .padding(.top, 16)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x111113), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.08)))
        .padding(.horizontal, 20)
    }

    private var songsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(model.songsTitle) {
                if let artist = model.selectedArtist {
                    Button {
                        withAnimation(.rezo(0.3)) { model.clearSelection() }
                    } label: {
                        Label(artist.title, systemImage: "xmark")
                            .labelStyle(.titleAndIcon)
                            .lineLimit(1)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.gray400)
                    .frame(maxWidth: 200, alignment: .trailing)
                    .accessibilityLabel("Close \(artist.title)’s top songs and go back to Trending")
                }
            }

            switch model.songs {
            case .loading:
                SongsSkeleton()
            case .message(let text):
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.gray400)
                    .padding(.horizontal, 20)
            case .list(let songs):
                // Playing a song queues the rest of the list after it. Tapping the song that's on
                // pauses or resumes it.
                SongList(songs: songs, nowPlaying: player.track?.id, playing: player.isPlaying) { index in
                    player.play(songs.map(\.track), at: index, from: model.listName)
                }
                    // The new list fades and rises in.
                    .id(model.selectedArtist?.id ?? "trending")
                    .transition(.opacity.combined(with: .offset(y: 10)))
            }
        }
    }

    private var genresSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader("Genres") {
                NavigationLink("All genres", value: AllGenresRoute())
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.pulse500)
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(model.genreTiles) { genre in
                        NavigationLink(value: GenreRoute(genre: genre)) {
                            GenreTile(genre: genre)
                        }
                        .buttonStyle(PressScale())
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
    }

    private var failure: some View {
        VStack(spacing: 12) {
            Text("Home didn’t load")
                .font(.headline)
            Text("Check your connection and try again.")
                .font(.subheadline)
                .foregroundStyle(.gray400)
            Button("Try again") {
                Task { await model.load() }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 20)
            .frame(minHeight: 40)
            .background(.white, in: .capsule)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 160)
    }
}

// A section's title (22pt bold) with something on the right, such as "See all".
struct SectionHeader<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title2.weight(.bold))
                .tracking(-0.55)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 20)
    }
}
