import AppKit
import SwiftUI

/// Pastille en haut de l'écran : étagère de fichiers, minuteur, morceau en cours.
final class IslandModel: ObservableObject {
    static let shared = IslandModel()
    @Published var files: [URL] = [] { didSet { if files != oldValue { Shelves.shared.saveSoon() } } }
    @Published var dragging = false
    @Published var targeted = false
    @Published var expanded = false
    var rect: CGRect = .zero          // zone visible, en coordonnées de la vue (origine en haut)

    func add(_ urls: [URL]) {
        withAnimation(Motion.spring(0.4, 0.3)) { files += urls.filter { !files.contains($0) } }
    }
    func remove(_ url: URL) {
        withAnimation(Motion.spring(0.3)) { files.removeAll { $0 == url }; if files.isEmpty { expanded = false } }
    }
    func clear() { withAnimation(Motion.spring(0.3)) { files = []; expanded = false } }
    func setDragging(_ on: Bool) {
        guard dragging != on else { return }
        withAnimation(Motion.spring(0.4, 0.3)) { dragging = on }
    }
}

struct IslandView: View {
    @ObservedObject var model = IslandModel.shared
    @ObservedObject var countdown = Countdown.shared
    @ObservedObject var media = Media.shared
    @ObservedObject var toast = Toast.shared
    @StateObject private var peek = Box(false)
    private var place: Alignment { [.top, .topLeading, .topTrailing, .bottomLeading, .bottomTrailing][safe: optI("msg.place")] ?? .top }

    var body: some View {
        VStack(spacing: 10) {
            if model.dragging || !model.files.isEmpty || opt("scr.notchDrop") { shelf.transition(.scale(scale: 0.6).combined(with: .opacity)) }
            if let t = toast.item { message(t).transition(.scale(scale: 0.6).combined(with: .opacity)) }
            if opt("msg.downloads") { TransfersView() }
            if !countdown.items.isEmpty || countdown.finished != nil { timer.transition(.scale(scale: 0.6).combined(with: .opacity)) }
            if media.flash { player.transition(.scale(scale: 0.6).combined(with: .opacity)) }
        }
        .foregroundStyle(Look.ink)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.rect = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place)
        .padding(8)
    }

    private var shelf: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return Group {
            if model.dragging {
                Label("Dépose ici pour garder sous la main", systemImage: "tray.and.arrow.down.fill")
                    .font(.bulle(size: 14, weight: .semibold)).frame(width: 320, height: 72)
            } else if model.expanded {
                VStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) { ForEach(model.files, id: \.self, content: file) }.padding(.horizontal, 4)
                    }
                    HStack {
                        pill("AirDrop", "dot.radiowaves.left.and.right") {
                            NSSharingService(named: .sendViaAirDrop)?.perform(withItems: model.files)
                        }
                        pill("Actions", "ellipsis.circle") { let m = Pop(); Shelves.shared.menu(m); m.popUp() }
                        Spacer()
                        pill("Vider", "xmark") { model.clear() }
                        pill("Réduire", "chevron.up") { withAnimation(Motion.spring(0.35)) { model.expanded = false } }
                    }
                }
                .padding(12).frame(width: 380)
            } else {
                HStack(spacing: 9) {
                    Image(nsImage: model.files.last.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage(systemSymbolName: "tray", accessibilityDescription: "Étagère vide")!).resizable().frame(width: 28, height: 28)
                    Text("\(model.files.count)").font(.bulle(size: 17, weight: .bold)).monospacedDigit().contentTransition(.numericText())
                }
                .padding(.horizontal, 20).frame(height: 48)
                .contentShape(.rect)
                .onTapGesture { withAnimation(Motion.spring(0.4, 0.2)) { model.expanded = true } }
            }
        }
        .bulleGlass(shape, tint: model.targeted ? 0.05 : 0.4)
        .scaleEffect(model.targeted ? 1.06 : 1)
        .animation(Motion.spring(0.25), value: model.targeted)
        .onDrop(of: [.fileURL, .image, .url, .plainText], isTargeted: $model.targeted) { p in Shelves.store(p); return true }
    }

    private func file(_ url: URL) -> some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 46, height: 46)
            Text(url.lastPathComponent).font(.bulle(size: 10)).lineLimit(1).truncationMode(.middle)
        }
        .frame(width: 76).padding(.vertical, 6).tile(14)
        .overlay(alignment: .topTrailing) {
            Button { model.remove(url) } label: { Image(systemName: "xmark.circle.fill").font(.bulle(size: 13)).padding(4) }.buttonStyle(PressStyle())
        }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .onTapGesture(count: opt("access.single") ? 1 : 2) { NSWorkspace.shared.open(url) }
        .help(url.path)
    }

    private func pill(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.bulle(size: 11, weight: .semibold)).padding(.horizontal, 11).frame(height: 26).tile(13)
        }
        .buttonStyle(PressStyle())
    }

    /// Volume, connexion, alerte de batterie…
    @ViewBuilder private func message(_ t: Toast.Item) -> some View {
        if opt("msg.thin"), t.level == nil, t.button == nil, !peek.v {
            Capsule().fill(Msg.kind(t.symbol).color).frame(width: 190, height: 5).padding(.vertical, 6).contentShape(.rect)
                .onHover { if $0 { peek.v = true } }.accessibilityLabel(t.text)
        } else { full(t).onHover { if !$0 { peek.v = false } } }
    }
    private func full(_ t: Toast.Item) -> some View {
        let k = optN("msg.size") / 100
        return HStack(spacing: 11) {
            Image(systemName: t.symbol).font(.bulle(size: 15 * k, weight: .semibold)).frame(width: 24 * k)
                .foregroundStyle(opt("msg.colors") ? Msg.kind(t.symbol).color : Look.ink)
            if let level = t.level {
                ZStack(alignment: .leading) {
                    Capsule().fill(Look.ink.opacity(0.2)).frame(width: 130, height: 7)
                    Capsule().fill(Look.ink).frame(width: 130 * CGFloat(level), height: 7)
                }
            }
            Text(t.text).font(.bulle(size: 13 * k, weight: .semibold)).monospacedDigit().lineLimit(3)
            if let b = t.button {
                Button { let run = toast.act; Toast.dismiss(); run() } label: { Text(tr(b)).font(.bulle(size: 12, weight: .semibold)).padding(.horizontal, 10).frame(height: 26).tile(13) }.buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 44).frame(maxWidth: 420).fixedSize(horizontal: false, vertical: true)
        .bulleGlass(Capsule(), tint: 0.4)
        .overlay(AltClick { Msg.menu(t) })
    }

    private var timer: some View {
        VStack(spacing: 7) {
            if let f = countdown.finished { capsule("bell.fill", "\(f) : terminé !") { withAnimation(Motion.spring(0.3)) { countdown.finished = nil } } }
            ForEach(countdown.items.prefix(3)) { i in capsule("timer", countdown.items.count > 1 || i.label != "Minuteur" ? "\(i.label)  \(countdown.left(i))" : countdown.left(i)) { countdown.cancel(i.id) } }
        }
    }

    private func capsule(_ symbol: String, _ text: String, _ close: @escaping () -> Void) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).font(.bulle(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 30, height: 30).background(.orange, in: .circle)
            Text(text).font(.bulle(size: 16, weight: .semibold)).monospacedDigit().lineLimit(1)
            Button(action: close) { Image(systemName: "xmark").font(.bulle(size: 11, weight: .bold)).frame(width: 26, height: 26).background(Look.ink.opacity(0.2), in: .circle) }
                .buttonStyle(PressStyle()).accessibilityLabel("Arrêter")
        }
        .padding(.horizontal, 10).frame(height: 48).bulleGlass(Capsule(), tint: 0.4)
    }

    private var player: some View {
        VStack(spacing: 8) {
            HStack(spacing: 11) {
                Artwork(size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(media.title).font(.bulle(size: 14, weight: .semibold)).lineLimit(1)
                    Text(media.artist).font(.bulle(size: 12)).opacity(0.75).lineLimit(1)
                }
                Spacer(minLength: 0)
                Bars(playing: media.playing)
            }
            Transport()
        }
        .padding(14).frame(width: 300).bulleGlass(RoundedRectangle(cornerRadius: 26, style: .continuous), tint: 0.4)
    }
}
