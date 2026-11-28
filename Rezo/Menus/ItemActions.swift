import AVKit
import Observation
import SwiftUI
import UIKit

// What a long-press menu opens once it has closed: a sheet (New playlist, the full playlist picker,
// Invite people, the share sheet) or a "Delete “Late nights”?" confirmation. Shared by every
// screen through the environment. Whichever screen is on top shows them: the app itself, or the
// queue sheet while it's open (a sheet can't open behind another).
@Observable
final class ItemActions {
    enum Sheet: Identifiable {
        // New playlist, then the songs go in it.
        case newPlaylist(SongSource)
        // Every playlist you can add to (More… in Add to playlist).
        case pickPlaylist([Track])
        case invite(String)
        case share([Any])

        var id: String {
            switch self {
            case .newPlaylist: "new"
            case .pickPlaylist: "pick"
            case .invite(let id): "invite:\(id)"
            case .share: "share"
            }
        }
    }

    struct Confirmation: Identifiable {
        let id = UUID()
        let title: String
        let message: String?
        let button: String
        let action: () -> Void
    }

    var sheet: Sheet?
    var confirmation: Confirmation?
    // The screens that can show them, newest last; the newest shows them.
    private(set) var hosts: [UUID] = []

    func addHost(_ id: UUID) {
        hosts.removeAll { $0 == id }
        hosts.append(id)
    }

    func removeHost(_ id: UUID) {
        hosts.removeAll { $0 == id }
    }

    func isShowing(on host: UUID) -> Bool { hosts.last == host }

    func confirm(_ title: String, message: String? = nil, button: String, action: @escaping () -> Void) {
        confirmation = Confirmation(title: title, message: message, button: button, action: action)
    }

    // A lyric as an image to share: the line over the song's cover.
    func shareCard(_ line: LyricMenuLine, toaster: Toaster) {
        Task {
            var cover: UIImage?
            if let url = Artwork.url(line.track.image, pixels: 1200),
               let (data, _) = try? await URLSession.shared.data(from: url) {
                cover = UIImage(data: data)
            }
            let renderer = ImageRenderer(content: LyricCard(text: line.text, track: line.track, cover: cover))
            renderer.scale = 3
            guard let image = renderer.uiImage else {
                toaster.show("Couldn’t make the card. Try again.")
                return
            }
            sheet = .share([image])
        }
    }
}

// Shows ItemActions' sheets and confirmations from this screen. On the app and on the queue sheet.
struct ItemActionHost: ViewModifier {
    @Environment(ItemActions.self) private var actions
    @Environment(LibraryStore.self) private var library
    @Environment(Toaster.self) private var toaster
    @State private var id = UUID()

    func body(content: Content) -> some View {
        let showing = actions.isShowing(on: id)
        content
            .sheet(item: Binding(get: { showing ? actions.sheet : nil }, set: { if $0 == nil, showing { actions.sheet = nil } })) { sheet in
                switch sheet {
                case .newPlaylist(let source):
                    NewPlaylistSheet { playlist, collaborative in
                        Task {
                            if let tracks = try? await source.load() {
                                await PlaylistAdding.add(tracks, to: playlist, library: library, toaster: toaster)
                            }
                        }
                        if collaborative { actions.sheet = .invite(playlist.id) }
                    }
                case .pickPlaylist(let tracks):
                    AddToPlaylistSheet(tracks: tracks)
                case .invite(let id):
                    InviteSheet(playlistId: id)
                case .share(let items):
                    ShareSheet(items: items)
                        .presentationDetents([.medium, .large])
                }
            }
            .confirmationDialog(
                actions.confirmation?.title ?? "",
                isPresented: Binding(get: { showing && actions.confirmation != nil }, set: { if !$0, showing { actions.confirmation = nil } }),
                titleVisibility: .visible,
                presenting: actions.confirmation
            ) { confirmation in
                Button(confirmation.button, role: .destructive, action: confirmation.action)
                Button("Cancel", role: .cancel) {}
            } message: { confirmation in
                if let message = confirmation.message { Text(message) }
            }
            .onAppear { actions.addHost(id) }
            .onDisappear { actions.removeHost(id) }
    }
}

// The lyric card: the line big and bold over the blurred cover, with the cover, song and artist
// under it, and Rezo's name. 360×450pt, drawn at 3× (1080×1350, a portrait post).
private struct LyricCard: View {
    let text: String
    let track: Track
    let cover: UIImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let cover {
                    Image(uiImage: cover)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 30)
                        .saturation(1.5)
                } else {
                    Color(hex: 0x1C1C1E)
                }
            }
            .frame(width: 360, height: 450)
            .clipped()
            .overlay(LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))

            VStack(alignment: .leading, spacing: 0) {
                Text(text)
                    .font(.system(size: 30, weight: .bold))
                    .tracking(-0.6)
                    .lineSpacing(2)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                HStack(spacing: 10) {
                    Group {
                        if let cover {
                            Image(uiImage: cover).resizable().scaledToFill()
                        } else {
                            Color(hex: 0x2C2C2E)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(.rect(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(.system(size: 14, weight: .semibold))
                        Text(track.artist)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("Rezo")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(.top, 20)
            }
            .foregroundStyle(.white)
            .padding(28)
        }
        .frame(width: 360, height: 450)
        .environment(\.colorScheme, .dark)
    }
}

// "Play on…": iOS's own speaker and TV picker (the AirPlay button's), opened from a menu.
enum AirPlayPicker {
    private static var picker: AVRoutePickerView?

    static func show() {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard let window = scene?.keyWindow else { return }
        let view = picker ?? AVRoutePickerView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        picker = view
        if view.window !== window {
            view.alpha = 0.01
            window.addSubview(view)
        }
        // The picker's own button opens the list; there's no other way to open it.
        view.subviews.compactMap { $0 as? UIButton }.first?.sendActions(for: .touchUpInside)
    }
}
