import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

// Library's sheets (handoff 38b): New playlist, Sort, and Invite people (also opened from a
// playlist's page).

// MARK: - New playlist

// A name and who can edit it: Private (just you) or Collaborative (Create then opens Invite
// people). The server has no public playlists and no cover upload yet.
struct NewPlaylistSheet: View {
    // Called with the new playlist, and whether it's collaborative.
    let onCreated: (Playlist, Bool) -> Void

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var collaborative = false
    @State private var creating = false
    @FocusState private var nameFocused: Bool

    private var title: String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100)) }
    private var canCreate: Bool { !title.isEmpty && !creating }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "New playlist") {
                Button("Cancel") { dismiss() }
                    .font(.system(size: 17))
                    .foregroundStyle(.white.opacity(0.6))
            } trailing: {
                Button(action: create) {
                    if creating {
                        ProgressView().tint(.pulse500)
                    } else {
                        Text("Create")
                    }
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(canCreate ? Color.pulse500 : .white.opacity(0.25))
                .disabled(!canCreate)
            }

            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(hex: 0x2C2C2E))
                    .frame(width: 72, height: 72)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: 26))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .accessibilityHidden(true)
                TextField("Playlist name", text: $name)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit { if canCreate { create() } }
                    .frame(height: 52)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(.white.opacity(0.18)).frame(height: 1)
                    }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            SheetCaption("Who can see and edit")
            SheetGroup {
                ChoiceCell(icon: "lock", label: "Private", detail: "Only you can see it", chosen: !collaborative) {
                    collaborative = false
                }
                SheetDivider()
                ChoiceCell(icon: "person.3", label: "Collaborative", detail: "People you invite can add, remove and reorder songs", chosen: collaborative) {
                    collaborative = true
                }
            }
            Text(collaborative ? "You’ll invite people next." : "You can change this any time.")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.top, 12)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .presentationDetents([.height(470)])
        .presentationBackground(Color(hex: 0x1C1C1E))
        .presentationCornerRadius(34)
        .presentationDragIndicator(.visible)
        .onAppear { nameFocused = true }
    }

    private func create() {
        guard canCreate else { return }
        creating = true
        Task {
            if let playlist = await library.create(title: title, collaborative: collaborative) {
                // A collaborative one swaps this sheet for Invite people.
                if collaborative { onCreated(playlist, true) } else { dismiss(); onCreated(playlist, false) }
            }
            creating = false
        }
    }
}

// A radio row: icon, label and a line under it, then a check that fills in when chosen.
private struct ChoiceCell: View {
    let icon: String
    let label: String
    let detail: String
    let chosen: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.select()
            action()
        } label: {
            SheetCellLabel(icon: icon, label: label, detail: detail) {
                ZStack {
                    Circle()
                        .strokeBorder(.white.opacity(chosen ? 0 : 0.3), lineWidth: 1.5)
                    if chosen {
                        Circle().fill(.pulse500)
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.black)
                    }
                }
                .frame(width: 22, height: 22)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

// MARK: - Sort

struct SortSheet: View {
    @Binding var sort: LibrarySort
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Sort by") { EmptyView() } trailing: { SheetCloseButton() }
            SheetGroup {
                ForEach(LibrarySort.allCases) { option in
                    Button {
                        Haptics.select()
                        sort = option
                        dismiss()
                    } label: {
                        SheetCellLabel(label: option.rawValue) {
                            if sort == option {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.pulse500)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(sort == option ? .isSelected : [])
                    if option != LibrarySort.allCases.last { SheetDivider() }
                }
            }
            Text("Pinned items always stay on top.")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.top, 12)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .presentationDetents([.height(330)])
        .presentationBackground(Color(hex: 0x1C1C1E))
        .presentationCornerRadius(34)
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Invite people

// Your playlist's invite link (copy it, share it or show it as a QR code; anyone who opens it can
// join and add, remove and reorder songs), then everyone in it. You can take people out, make a
// new link (the old one stops working) or turn the link off (nobody new can join; the people in it
// stay). The link only turns on when you copy, share or show it.
struct InviteSheet: View {
    let playlistId: String

    @Environment(LibraryStore.self) private var library
    @Environment(Toaster.self) private var toaster
    @State private var sharing: SharedLink?
    @State private var qr: SharedLink?
    @State private var linkBusy = false

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Invite people") { EmptyView() } trailing: { SheetCloseButton() }
            ScrollView {
                if let playlist = library.playlist(playlistId) {
                    content(playlist)
                        .padding(.bottom, 40)
                }
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(.white)
        .presentationDetents([.large])
        .presentationBackground(Color(hex: 0x1C1C1E))
        .presentationCornerRadius(34)
        .presentationDragIndicator(.visible)
        .task { await library.loadMembers(of: playlistId) }
        .sheet(item: $sharing) { link in
            ShareSheet(items: [link.url])
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $qr) { link in
            QRSheet(link: link)
        }
        .modifier(SheetToasts())
    }

    private func content(_ playlist: Playlist) -> some View {
        let people = library.members[playlist.id]?.everyone ?? [playlist.owner]
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                PlaylistMosaic(covers: playlist.coverImages, size: 112, radius: 14)
                Text(playlist.title)
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.44)
                    .multilineTextAlignment(.center)
                    .padding(.top, 14)
                Text(playlist.isShared ? "Anyone you invite can add, remove and reorder songs." : "Inviting someone makes this playlist collaborative.")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 24)
            .padding(.top, 6)
            .padding(.bottom, 4)

            if playlist.isMine {
                SheetCaption("Invite link")
                SheetGroup {
                    linkRow(playlist)
                }
                HStack(spacing: 10) {
                    Button {
                        Task { if let url = await link(playlist) { sharing = SharedLink(url: url, title: playlist.title) } }
                    } label: {
                        Label("Share link", systemImage: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(.white, in: .capsule)
                    }
                    .buttonStyle(PressScale())
                    Button {
                        Task { if let url = await link(playlist) { qr = SharedLink(url: url, title: playlist.title) } }
                    } label: {
                        Image(systemName: "qrcode")
                            .font(.system(size: 20))
                            .foregroundStyle(.white)
                            .frame(width: 50, height: 50)
                            .background(.white.opacity(0.12), in: .circle)
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel("QR code")
                }
                .disabled(linkBusy)
                .padding(.horizontal, 16)
                .padding(.top, 14)
            }

            SheetCaption("In this playlist · \(people.count)")
            SheetGroup {
                ForEach(Array(people.enumerated()), id: \.element.id) { index, person in
                    personRow(person, owner: index == 0, playlist: playlist)
                    if index < people.count - 1 { SheetDivider(inset: 62) }
                }
            }

            if playlist.isMine, playlist.inviteCode != nil {
                SheetGroup {
                    Button {
                        Task { await library.resetInvite(playlist) }
                    } label: {
                        SheetCellLabel(icon: "arrow.counterclockwise", label: "Reset invite link", detail: "The old link stops working") { EmptyView() }
                    }
                    .buttonStyle(.plain)
                    SheetDivider()
                    Button {
                        Task { await library.turnOffInvite(playlist) }
                    } label: {
                        SheetCellLabel(icon: "lock", label: "Turn off invite link", detail: "Nobody new can join; the people in it stay") { EmptyView() }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 20)
            }
        }
    }

    private func linkRow(_ playlist: Playlist) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "link")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.pulse500)
                .frame(width: 36, height: 36)
                .background(Color.pulse500.opacity(0.18), in: .circle)
                .accessibilityHidden(true)
            Text(playlist.inviteURL.map(Self.shown) ?? "Copy or share to turn it on")
                .font(.system(size: 13.5, design: .monospaced))
                .foregroundStyle(playlist.inviteCode == nil ? .white.opacity(0.6) : .white)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Copy") {
                Task {
                    guard let url = await link(playlist) else { return }
                    UIPasteboard.general.url = url
                    Haptics.tap()
                    toaster.show("Link copied", seconds: 3.2)
                }
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(.white.opacity(0.12), in: .capsule)
            .buttonStyle(.plain)
            .disabled(linkBusy)
        }
        .padding(14)
    }

    private func personRow(_ person: PlaylistPerson, owner: Bool, playlist: Playlist) -> some View {
        HStack(spacing: 12) {
            Face(person: person, size: 36, ring: Color(hex: 0x2C2C2E))
            Text(person.name)
                .font(.system(size: 16))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if owner {
                Text("Owner")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.6))
            } else if playlist.isMine {
                Menu {
                    Button("Remove", systemImage: "person.badge.minus", role: .destructive) {
                        Task { await library.removeMember(person, from: playlist) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("Can edit")
                            .font(.system(size: 14))
                            .foregroundStyle(.white)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .frame(minHeight: 36)
                    .contentShape(.rect)
                }
                .accessibilityLabel("\(person.name), can edit")
            } else {
                Text("Can edit")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // The invite link, turning it on first if it's off.
    private func link(_ playlist: Playlist) async -> URL? {
        linkBusy = true
        defer { linkBusy = false }
        return await library.turnOnInvite(playlist).map(Playlist.inviteURL)
    }

    // "rezonance.in/join/…": the link without https://.
    private static func shown(_ url: URL) -> String {
        url.absoluteString.replacing("https://", with: "")
    }
}

// A link to hand to the share sheet or show as a QR code.
struct SharedLink: Identifiable {
    let url: URL
    let title: String

    var id: String { url.absoluteString }
}

// The invite link as a QR code, for someone next to you to scan.
private struct QRSheet: View {
    let link: SharedLink

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Scan to join") { EmptyView() } trailing: { SheetCloseButton() }
            Spacer(minLength: 0)
            if let image = Self.code(for: link.url) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 220, height: 220)
                    .padding(16)
                    .background(.white, in: .rect(cornerRadius: 20))
                    .accessibilityLabel("QR code for the invite link to \(link.title)")
            }
            Text(link.title)
                .font(.system(size: 17, weight: .semibold))
                .padding(.top, 18)
            Text("Point a phone’s camera at the code to join.")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .presentationDetents([.height(460)])
        .presentationBackground(Color(hex: 0x1C1C1E))
        .presentationCornerRadius(34)
        .presentationDragIndicator(.visible)
    }

    static func code(for url: URL) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}

// iOS's share sheet, for a link made on the spot (ShareLink needs its link up front).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Sheet parts

// Cancel / title / Create, or a title with a close button.
struct SheetHeader<Leading: View, Trailing: View>: View {
    let title: String
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        ZStack {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 80)
                .accessibilityAddTraits(.isHeader)
            HStack {
                leading
                Spacer()
                trailing
            }
        }
        .frame(height: 52)
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}

struct SheetCloseButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(.white.opacity(0.1), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}

// "WHO CAN SEE AND EDIT" over a group.
struct SheetCaption: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 13))
            .tracking(0.26)
            .foregroundStyle(.white.opacity(0.6))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.top, 20)
            .padding(.bottom, 8)
    }
}

// Rows on a rounded grey card, like Settings.
struct SheetGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(Color(hex: 0x2C2C2E), in: .rect(cornerRadius: 14))
            .padding(.horizontal, 16)
    }
}

struct SheetDivider: View {
    var inset: CGFloat = 14

    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.1))
            .frame(height: 0.5)
            .padding(.leading, inset)
    }
}

// A row's icon, label and the line under it, with something on the right.
struct SheetCellLabel<Trailing: View>: View {
    var icon: String?
    let label: String
    var detail: String?
    var destructive = false
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .frame(width: 24)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 16))
                if let detail {
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .foregroundStyle(destructive ? Color(hex: 0xFF453A) : .white)
        .frame(minHeight: 50)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .contentShape(.rect)
    }
}

// Notices over a sheet ("Link copied"), which would otherwise show behind it.
struct SheetToasts: ViewModifier {
    @Environment(Toaster.self) private var toaster

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message = toaster.message {
                    ToastView(message: message, undo: toaster.undo)
                        .padding(.bottom, 30)
                        .transition(.opacity.combined(with: .offset(y: 10)))
                }
            }
            .animation(.rezo(0.3), value: toaster.message)
    }
}
