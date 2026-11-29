import ClerkKit
import SwiftUI

// The Search tab: Explore and search in one page. A large title with the search bar under it.
// While nothing's typed it shows your recent searches (if any) and then Explore; as you type, live
// results take their place. Scrolling puts the keyboard away. Pull down to refresh Explore.
struct SearchView: View {
    @State private var explore = ExploreModel()
    @State private var search = SearchModel()
    @State private var recents = RecentSearches()
    // The search bar is active (its Cancel button showing).
    @State private var searching = false
    @FocusState private var searchFocused: Bool
    @Environment(Router.self) private var router
    @Environment(Clerk.self) private var clerk

    var body: some View {
        ScrollView {
            SearchContent(model: search, recents: recents) {
                ExploreFeed(model: explore)
            }
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background(.black)
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.large)
        .searchable(
            text: $search.query,
            isPresented: $searching,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Artists, songs, albums"
        )
        .searchFocused($searchFocused)
        .onSubmit(of: .search) {
            // Search on the keyboard: the query goes into Recent.
            let text = search.trimmed
            if !text.isEmpty { recents.add(.query(text)) }
        }
        .task { await explore.load() }
        .refreshable {
            // Only Explore reloads; results keep themselves up to date as you type.
            if search.trimmed.isEmpty { await explore.load(again: true) }
        }
        .onAppear {
            recents.use(account: clerk.user?.id)
            focusIfAsked()
        }
        .onChange(of: clerk.user?.id) { _, account in recents.use(account: account) }
        .onChange(of: router.searchFocusRequested) { _, _ in focusIfAsked() }
    }

    // The tab bar's Search button asked for the cursor in the search bar.
    private func focusIfAsked() {
        guard router.searchFocusRequested else { return }
        router.searchFocusRequested = false
        searching = true
        searchFocused = true
    }
}
