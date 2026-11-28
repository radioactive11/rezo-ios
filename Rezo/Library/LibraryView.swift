import SwiftUI

// The Library tab (iOS Library handoff 38b "Grid"): a large title with + for a new playlist, the
// filter chips, a sort row with a grid/list switch, then everything you've saved as a two-up grid
// of covers (or a list). Tap an item to open it; long-press it for its menu. Pull down to refresh.
// Not here until rezo-srv has them: albums, downloads, public playlists, listen-only roles and
// invites sent to you (people join with the invite link instead).
struct LibraryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.dynamicTypeSize) private var typeSize
    // Grid or list, kept between launches.
    @AppStorage("library.layout") private var layout = LibraryLayout.grid
    @State private var filter: LibraryFilter?
    @State private var sort = LibrarySort.recents
    @State private var sheet: LibrarySheet?

    var body: some View {
        ScrollView {
            switch library.phase {
            case .loading:
                LibrarySkeleton()
            case .failed:
                failure
            case .loaded:
                content
            }
        }
        .scrollIndicators(.hidden)
        .background(.black)
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    sheet = .newPlaylist
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New playlist")
            }
        }
        .task { await library.load() }
        .refreshable { await library.load() }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .newPlaylist:
                NewPlaylistSheet { playlist, collaborative in
                    if collaborative { self.sheet = .invite(playlist.id) }
                }
            case .sort:
                SortSheet(sort: $sort)
            case .invite(let id):
                InviteSheet(playlistId: id)
            }
        }
    }

    // Big text sizes get the list, so names have room.
    private var showsGrid: Bool { layout == .grid && typeSize <= .xLarge }

    private var content: some View {
        let items = library.items(filter: filter, sort: sort)
        return VStack(alignment: .leading, spacing: 0) {
            chips
                .padding(.top, 14)
            sortRow
                .padding(.top, 8)
            if items.isEmpty {
                empty
            } else if showsGrid {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 20) {
                    ForEach(items) { item in
                        link(to: item) { LibraryTile(item: item) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        link(to: item) { LibraryRow(item: item) }
                    }
                }
            }
        }
        .padding(.bottom, 40)
        .animation(.rezo(0.3), value: items.map(\.id))
        .animation(.rezo(0.3), value: showsGrid)
    }

    // Playlists, and Shared, Artists. When one is on, the others hide behind an ✕ that clears it.
    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if filter != nil {
                    LibraryChip(on: true) {
                        withAnimation(.rezo(0.2)) { filter = nil }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .accessibilityLabel("Show everything")
                }
                ForEach(LibraryFilter.allCases.filter { filter == nil || $0 == filter }) { option in
                    LibraryChip(on: filter == option) {
                        Haptics.select()
                        withAnimation(.rezo(0.2)) { filter = filter == option ? nil : option }
                    } label: {
                        Text(option.rawValue)
                    }
                }
            }
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Filter")
    }

    private var sortRow: some View {
        HStack {
            Button {
                sheet = .sort
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 14, weight: .semibold))
                    Text(sort.rawValue)
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(minHeight: 40)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sort by \(sort.rawValue)")
            Spacer()
            if typeSize <= .xLarge {
                Button {
                    Haptics.select()
                    layout = layout == .grid ? .list : .grid
                } label: {
                    Image(systemName: showsGrid ? "list.bullet" : "square.grid.2x2")
                        .font(.system(size: 18))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showsGrid ? "Show as list" : "Show as grid")
            }
        }
        .frame(height: 40)
        .padding(.horizontal, 20)
    }

    // Opens the item: a playlist's page (Liked songs too) or an artist's.
    @ViewBuilder
    private func link(to item: LibraryItem, @ViewBuilder label: () -> some View) -> some View {
        Group {
            if let playlist = item.playlist {
                NavigationLink(value: PlaylistRoute(id: playlist.id), label: label)
            } else if let artist = item.artist {
                NavigationLink(value: ArtistRoute(id: artist.amId), label: label)
            }
        }
        .buttonStyle(PressScale())
        .itemMenu(ifAny: item.playlist.map(MenuSubject.playlist) ?? item.artist.map(MenuSubject.artist))
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Text("Nothing here yet.")
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.6))
            if filter != nil {
                Button("Show everything") {
                    withAnimation(.rezo(0.2)) { filter = nil }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(.white.opacity(0.06), in: .capsule)
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.top, 40)
    }

    private var failure: some View {
        VStack(spacing: 12) {
            Text("Your library didn’t load")
                .font(.headline)
            Text("Check your connection and try again.")
                .font(.subheadline)
                .foregroundStyle(.gray400)
            Button("Try again") {
                Task { await library.load() }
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

enum LibraryLayout: String {
    case grid
    case list
}

private enum LibrarySheet: Identifiable {
    case newPlaylist
    case sort
    case invite(String)

    var id: String {
        switch self {
        case .newPlaylist: "new"
        case .sort: "sort"
        case .invite(let id): "invite:\(id)"
        }
    }
}

// Grey tiles in the places of the covers while the library loads.
private struct LibrarySkeleton: View {
    var body: some View {
        let shade = Color.white.opacity(0.06)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ForEach([92, 80, 76], id: \.self) { width in
                    shade.frame(width: CGFloat(width), height: 34).clipShape(.capsule)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            shade.frame(width: 110, height: 18).clipShape(.capsule)
                .padding(.horizontal, 20)
                .padding(.vertical, 19)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 20) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        shade.aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 12))
                        shade.frame(width: 110, height: 14).clipShape(.capsule)
                        shade.frame(width: 80, height: 12).clipShape(.capsule)
                    }
                }
            }
            .padding(.horizontal, 20)
        }
        .accessibilityLabel("Loading your library")
    }
}
