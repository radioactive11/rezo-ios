import SwiftUI

// Every release (Discography's header): All / Albums / Singles & EPs over a grid of covers,
// newest first. Each opens its album page.
struct DiscographyView: View {
    let name: String
    let releases: [Release]

    @State private var filter = Filter.all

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
                    Text("No releases yet.")
                        .font(.subheadline)
                        .foregroundStyle(.gray400)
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
    }
}
