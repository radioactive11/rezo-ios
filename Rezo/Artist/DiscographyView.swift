import SwiftUI

// Every release (Discography's header): All / Albums / Singles & EPs over a grid of covers,
// newest first. Each opens its album page. Starts with the releases the page that opened it had;
// if those weren't all of them yet, it loads the full list.
struct DiscographyView: View {
    let artistId: String
    let name: String

    @State private var releases: [Release]
    // Whether the full list is here, and whether loading it failed.
    @State private var complete: Bool
    @State private var failed = false
    @State private var filter = Filter.all

    init(route: DiscographyRoute) {
        artistId = route.artistId
        name = route.name
        _releases = State(initialValue: route.releases)
        _complete = State(initialValue: route.complete)
    }

    enum Filter: String, CaseIterable {
        case all = "All"
        case albums = "Albums"
        case singles = "Singles & EPs"

        func matches(_ release: Release) -> Bool {
            switch self {
            case .all: true
            case .albums: release.kind == .album
            case .singles: release.kind != .album
            }
        }
    }

    var body: some View {
        let shown = releases.filter(filter.matches)

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 8) {
                    ForEach(Filter.allCases, id: \.self) { option in
                        let selected = option == filter
                        Button(option.rawValue) {
                            Haptics.select()
                            withAnimation(.rezo(0.25)) { filter = option }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(selected ? .black : .white)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(selected ? .white : .clear, in: .capsule)
                        .overlay(Capsule().strokeBorder(selected ? .white : .white.opacity(0.14)))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                if releases.isEmpty {
                    if !complete, !failed {
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else {
                        Text(failed ? "Releases didn’t load. Go back and try again." : "No releases yet.")
                            .font(.subheadline)
                            .foregroundStyle(.gray400)
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], alignment: .leading, spacing: 20) {
                        ForEach(shown) { release in
                            NavigationLink(value: AlbumRoute(id: release.id)) {
                                ReleaseTile(release: release, size: nil)
                            }
                            .buttonStyle(PressScale())
                            .itemMenu(.album(MenuAlbum(id: release.id, title: release.title, artist: name, image: release.image)), showsArtist: false)
                        }
                    }
                    .id(filter)
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(.black)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadRest() }
    }

    // The full list, when the page that opened this one didn't have it all yet. Runs again each
    // time the page shows until it has arrived.
    private func loadRest() async {
        guard !complete else { return }
        failed = false
        var latest: [ArtistAlbum] = []
        let done = await ArtistReleases.load(of: artistId) { all in
            latest = all
            // The list starts again from page 1: it isn't shown until it's caught up with what's
            // already here.
            if all.count >= releases.count { releases = Release.newestFirst(all.map(Release.init)) }
        }
        if done {
            releases = Release.newestFirst(latest.map(Release.init))
            complete = true
        } else if !Task.isCancelled {
            failed = true
        }
    }
}
