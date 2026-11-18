import Observation
import SwiftUI

// Every genre's tile, grouped by parent (genre handoff 23e, as rezo-web's AllGenresScreen builds
// it): Music, Indian and Regional Indian, each A–Z, two to a row. Each opens its genre.
struct AllGenresView: View {
    @State private var model = AllGenresModel()

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Charts from India, refreshed every 6 hours")
                    .font(.subheadline)
                    .foregroundStyle(.gray400)
                    .padding(.horizontal, 20)
                content
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(.black)
        .navigationTitle("All genres")
        .navigationBarTitleDisplayMode(.large)
        .task { await model.load() }
        .refreshable { await model.load(again: true) }
    }

    @ViewBuilder
    private var content: some View {
        switch model.groups {
        case .loading:
            ProgressView()
                .tint(.white)
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
        case .failed:
            VStack(spacing: 16) {
                Text("Genres aren’t available right now")
                    .font(.title3.weight(.semibold))
                Button("Try again") {
                    Task { await model.load(again: true) }
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
        case .loaded(let groups) where groups.isEmpty:
            Text("No genre charts yet. They refresh every 6 hours.")
                .font(.subheadline)
                .foregroundStyle(.gray400)
                .padding(.horizontal, 20)
                .padding(.top, 32)
        case .loaded(let groups):
            ForEach(groups, id: \.name) { group in
                VStack(alignment: .leading, spacing: 12) {
                    Text(group.name)
                        .font(.system(size: 21, weight: .bold))
                        .tracking(-0.42)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(group.genres) { genre in
                            NavigationLink(value: GenreRoute(genre: genre)) {
                                GenreTile(genre: genre, fills: true)
                            }
                            .buttonStyle(PressScale())
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, 26)
            }
        }
    }
}

@Observable
final class AllGenresModel {
    struct Group {
        let name: String
        let genres: [Genre]
    }

    // The sections, in this order.
    private static let names = ["Music", "Indian", "Regional Indian"]

    private(set) var groups: Loadable<[Group]> = .loading
    private var loaded = false

    func load(again: Bool = false) async {
        guard again || !loaded else { return }
        loaded = true
        do {
            let genres: [Genre]? = try await API.get("/api/v1/genres")
            groups = .loaded(Self.group(genres ?? []))
        } catch {
            // A failed refresh keeps what's showing.
            if groups.value == nil { groups = .failed }
        }
    }

    // Only genres with a chart get a tile (their image is the chart's #1 cover; "Music", the
    // whole catalogue, has none). A genre under another genre (K-Pop under Pop) goes in that
    // genre's section.
    static func group(_ genres: [Genre]) -> [Group] {
        let byId = Dictionary(genres.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        func section(of genre: Genre) -> String {
            var seen = Set<String>()
            var at: Genre? = genre
            while let current = at {
                if let parent = current.parentName, names.contains(parent) { return parent }
                guard seen.insert(current.id).inserted else { break }
                at = current.parentId.flatMap { byId[$0] }
            }
            return genre.parentName ?? names[0]
        }

        var members: [String: [Genre]] = [:]
        var order = names
        for genre in genres where genre.image?.isEmpty == false {
            let name = section(of: genre)
            if !order.contains(name) { order.append(name) }
            members[name, default: []].append(genre)
        }
        return order.compactMap { name in
            guard let list = members[name], !list.isEmpty else { return nil }
            return Group(name: name, genres: list.sorted { $0.name.localizedCompare($1.name) == .orderedAscending })
        }
    }
}
