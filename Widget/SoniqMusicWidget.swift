import WidgetKit
import SwiftUI
import UIKit

struct SMWidgetTrackItem: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let format: String
    let path: String
    let coverFile: String?
    let colorHex: String
    let isFavorite: Bool

    var playURL: URL {
        var comps = URLComponents()
        comps.scheme = "soniqmusic"
        comps.host = "play"
        comps.queryItems = [URLQueryItem(name: "path", value: path)]
        return comps.url ?? URL(string: "soniqmusic://open")!
    }
}

struct SMWidgetEntry: TimelineEntry {
    let date: Date
    let isPlaying: Bool
    let current: SMWidgetTrackItem?
    let favorites: [SMWidgetTrackItem]
    let baseDir: URL?
}

enum SMWidgetStore {
    static let fallbackDir = URL(fileURLWithPath: "/var/mobile/Media/.soniqmusic_widget", isDirectory: true)
    static let appGroupID = "group.com.zeroahmed.soniqmusic"

    static func resolveStateDir() -> URL? {
        let fm = FileManager.default
        if let grp = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            let state = grp.appendingPathComponent("state.json")
            if fm.fileExists(atPath: state.path) {
                return grp
            }
        }
        let fbState = fallbackDir.appendingPathComponent("state.json")
        if fm.fileExists(atPath: fbState.path) {
            return fallbackDir
        }
        return nil
    }

    static func loadEntry(for date: Date = Date()) -> SMWidgetEntry {
        guard let dir = resolveStateDir(),
              let data = try? Data(contentsOf: dir.appendingPathComponent("state.json")),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return SMWidgetEntry(date: date, isPlaying: false, current: nil, favorites: [], baseDir: nil)
        }

        let isPlaying = (raw["isPlaying"] as? Bool) ?? false
        let current = parseTrack(raw["current"] as? [String: Any], fallbackID: "current")
        var favs: [SMWidgetTrackItem] = []
        if let arr = raw["favorites"] as? [[String: Any]] {
            for (idx, dict) in arr.enumerated() {
                if let item = parseTrack(dict, fallbackID: "fav_\(idx)") {
                    favs.append(item)
                }
            }
        }
        return SMWidgetEntry(date: date, isPlaying: isPlaying, current: current, favorites: favs, baseDir: dir)
    }

    static func parseTrack(_ dict: [String: Any]?, fallbackID: String) -> SMWidgetTrackItem? {
        guard let d = dict else { return nil }
        let title = (d["title"] as? String) ?? "Unknown"
        let artist = (d["artist"] as? String) ?? "Offline Library"
        let format = (d["format"] as? String) ?? "AUDIO"
        let path = (d["path"] as? String) ?? ""
        let coverFile = d["coverFile"] as? String
        let hex = (d["color"] as? String) ?? "#FF2D55"
        let isFav = (d["isFavorite"] as? Bool) ?? true
        return SMWidgetTrackItem(
            id: path.isEmpty ? fallbackID : path,
            title: title,
            artist: artist,
            format: format,
            path: path,
            coverFile: coverFile,
            colorHex: hex,
            isFavorite: isFav
        )
    }

    static func loadImage(coverFile: String?, dir: URL?) -> UIImage? {
        guard let file = coverFile, let dir = dir else { return nil }
        let url = dir.appendingPathComponent(file)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
}

func colorFromHex(_ hex: String) -> Color {
    var clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    if clean.count != 6 { clean = "FF2D55" }
    var rgb: UInt64 = 0
    Scanner(string: clean).scanHexInt64(&rgb)
    let r = Double((rgb >> 16) & 0xFF) / 255.0
    let g = Double((rgb >> 8) & 0xFF) / 255.0
    let b = Double(rgb & 0xFF) / 255.0
    return Color(red: r, green: g, blue: b)
}

struct SMWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> SMWidgetEntry {
        let sample = SMWidgetTrackItem(
            id: "sample",
            title: "Soniq Music",
            artist: "Offline Hi-Res Player",
            format: "FLAC",
            path: "",
            coverFile: nil,
            colorHex: "#FF2D55",
            isFavorite: true
        )
        return SMWidgetEntry(date: Date(), isPlaying: false, current: sample, favorites: [sample], baseDir: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (SMWidgetEntry) -> Void) {
        completion(SMWidgetStore.loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SMWidgetEntry>) -> Void) {
        let entry = SMWidgetStore.loadEntry()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

struct SMArtworkThumb: View {
    let coverFile: String?
    let dir: URL?
    let accent: Color
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        if let uiImg = SMWidgetStore.loadImage(coverFile: coverFile, dir: dir) {
            Image(uiImage: uiImg)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(accent.opacity(0.32))
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
            }
            .frame(width: size, height: size)
        }
    }
}

struct SoniqWidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    var entry: SMWidgetEntry

    var primaryTrack: SMWidgetTrackItem? {
        entry.current ?? entry.favorites.first
    }

    var accentColor: Color {
        colorFromHex(primaryTrack?.colorHex ?? "#FF2D55")
    }

    var backdrop: some View {
        LinearGradient(
            colors: [
                accentColor.opacity(0.85),
                Color(red: 0.08, green: 0.08, blue: 0.11)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallView
            case .systemMedium:
                mediumView
            case .systemLarge:
                largeView
            default:
                if #available(iOS 16.0, *) {
                    switch family {
                    case .accessoryCircular:
                        accessoryCircularView
                    case .accessoryRectangular:
                        accessoryRectangularView
                    default:
                        mediumView
                    }
                } else {
                    mediumView
                }
            }
        }
    }

    var smallView: some View {
        let target = primaryTrack
        let tapURL = target?.playURL ?? URL(string: "soniqmusic://open")!
        return ZStack(alignment: .bottomLeading) {
            backdrop
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SMArtworkThumb(
                        coverFile: target?.coverFile,
                        dir: entry.baseDir,
                        accent: accentColor,
                        size: 54,
                        corner: 12
                    )
                    Spacer()
                    Image(systemName: entry.isPlaying ? "waveform" : "play.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)
                }
                Spacer(minLength: 2)
                Text(target?.title ?? "Soniq Music")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                Text(target?.artist ?? "Tap to play music")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.78))
                    .lineLimit(1)
            }
            .padding(14)
        }
        .widgetURL(tapURL)
    }

    var mediumView: some View {
        let active = primaryTrack
        let favSlice = Array(entry.favorites.prefix(3))
        return ZStack {
            backdrop
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Link(destination: active?.playURL ?? URL(string: "soniqmusic://open")!) {
                        HStack(spacing: 10) {
                            SMArtworkThumb(
                                coverFile: active?.coverFile,
                                dir: entry.baseDir,
                                accent: accentColor,
                                size: 48,
                                corner: 10
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(active?.title ?? "Soniq Music")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Text(active?.artist ?? "Open to play")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.white.opacity(0.78))
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 12) {
                        Link(destination: URL(string: "soniqmusic://control/prev")!) {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 28, height: 28)
                        }
                        Link(destination: URL(string: "soniqmusic://control/playpause")!) {
                            Image(systemName: entry.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.black)
                                .frame(width: 34, height: 34)
                                .background(Color.white)
                                .clipShape(Circle())
                        }
                        Link(destination: URL(string: "soniqmusic://control/next")!) {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 28, height: 28)
                        }
                    }
                }

                if favSlice.isEmpty {
                    HStack {
                        Image(systemName: "heart")
                            .font(.system(size: 12))
                        Text("Star favorites in Soniq Music for quick play")
                            .font(.system(size: 11, weight: .medium))
                        Spacer()
                    }
                    .foregroundColor(.white.opacity(0.72))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    HStack(spacing: 8) {
                        ForEach(favSlice) { fav in
                            Link(destination: fav.playURL) {
                                HStack(spacing: 6) {
                                    SMArtworkThumb(
                                        coverFile: fav.coverFile,
                                        dir: entry.baseDir,
                                        accent: colorFromHex(fav.colorHex),
                                        size: 26,
                                        corner: 6
                                    )
                                    Text(fav.title)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(6)
                                .background(Color.white.opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    var largeView: some View {
        let active = primaryTrack
        let favSlice = Array(entry.favorites.prefix(5))
        return ZStack {
            backdrop
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    SMArtworkThumb(
                        coverFile: active?.coverFile,
                        dir: entry.baseDir,
                        accent: accentColor,
                        size: 58,
                        corner: 12
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(active?.title ?? "Soniq Music")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text(active?.artist ?? "Offline Player")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.8))
                            .lineLimit(1)
                    }
                    Spacer()
                    HStack(spacing: 10) {
                        Link(destination: URL(string: "soniqmusic://control/prev")!) {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 16))
                                .foregroundColor(.white)
                        }
                        Link(destination: URL(string: "soniqmusic://control/playpause")!) {
                            Image(systemName: entry.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(.black)
                                .frame(width: 34, height: 34)
                                .background(Color.white)
                                .clipShape(Circle())
                        }
                        Link(destination: URL(string: "soniqmusic://control/next")!) {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 16))
                                .foregroundColor(.white)
                        }
                    }
                }

                Divider().background(Color.white.opacity(0.25))

                Text("FAVORITES & QUICK PLAY")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white.opacity(0.7))

                if favSlice.isEmpty {
                    Spacer()
                    Text("Tap the heart icon on any track to pin favorites here.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.75))
                    Spacer()
                } else {
                    VStack(spacing: 6) {
                        ForEach(favSlice) { fav in
                            Link(destination: fav.playURL) {
                                HStack(spacing: 10) {
                                    SMArtworkThumb(
                                        coverFile: fav.coverFile,
                                        dir: entry.baseDir,
                                        accent: colorFromHex(fav.colorHex),
                                        size: 34,
                                        corner: 8
                                    )
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(fav.title)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Text(fav.artist)
                                            .font(.system(size: 11))
                                            .foregroundColor(.white.opacity(0.72))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "play.circle.fill")
                                        .font(.system(size: 18))
                                        .foregroundColor(.white.opacity(0.85))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(14)
        }
    }

    @available(iOS 16.0, *)
    var accessoryCircularView: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: entry.isPlaying ? "waveform" : "music.note")
                .font(.system(size: 20, weight: .semibold))
        }
        .widgetURL(primaryTrack?.playURL ?? URL(string: "soniqmusic://control/playpause")!)
    }

    @available(iOS 16.0, *)
    var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: entry.isPlaying ? "waveform" : "play.fill")
                Text("SONIQ MUSIC")
                    .font(.system(size: 10, weight: .bold))
            }
            Text(primaryTrack?.title ?? "Tap to Play")
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            Text(primaryTrack?.artist ?? "Favorites Ready")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .widgetURL(primaryTrack?.playURL ?? URL(string: "soniqmusic://control/playpause")!)
    }
}

@main
struct SoniqMusicWidget: Widget {
    let kind: String = "SoniqMusicWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SMWidgetProvider()) { entry in
            SoniqWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Soniq Music")
        .description("Control playback and start playing your favorite tracks.")
        .supportedFamilies(supportedFamilies)
    }

    private var supportedFamilies: [WidgetFamily] {
        if #available(iOS 16.0, *) {
            return [.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular]
        }
        return [.systemSmall, .systemMedium, .systemLarge]
    }
}
