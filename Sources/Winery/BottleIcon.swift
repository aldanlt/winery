import SwiftUI

/// The icon a bottle shows in the sidebar and its header, chosen from presets so bottles
/// are easy to tell apart (games, work, tools…). Stored by name in winery.json.
enum BottleIcon {
    static let symbols = [
        "wineglass.fill", "gamecontroller.fill", "briefcase.fill", "hammer.fill",
        "paintbrush.pointed.fill", "music.note", "film.fill", "book.fill",
        "graduationcap.fill", "chart.bar.fill", "globe", "cube.fill",
        "puzzlepiece.fill", "flask.fill", "star.fill", "heart.fill",
    ]

    static let colors: [(key: String, color: Color)] = [
        ("wine", .winery), ("red", .red), ("orange", .orange), ("yellow", .yellow),
        ("green", .green), ("teal", .teal), ("blue", .blue), ("indigo", .indigo),
        ("purple", .purple), ("pink", .pink), ("gray", .gray),
    ]

    static func symbol(_ config: BottleConfig) -> String {
        config.icon.flatMap { symbols.contains($0) ? $0 : nil } ?? symbols[0]
    }

    static func color(_ config: BottleConfig) -> Color {
        colors.first { $0.key == config.iconColor }?.color ?? .winery
    }
}

/// The bottle's icon in its colour.
struct BottleIconView: View {
    let config: BottleConfig
    var size: CGFloat = 14

    var body: some View {
        Image(systemName: BottleIcon.symbol(config))
            .font(.system(size: size))
            .foregroundStyle(BottleIcon.color(config).gradient)
            .frame(width: size * 1.35)
    }
}

/// The bottle's icon in white on a tile of its colour, for the sidebar.
struct BottleIconTile: View {
    let config: BottleConfig
    var side: CGFloat = 30

    var body: some View {
        Image(systemName: BottleIcon.symbol(config))
            .font(.system(size: side * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(RoundedRectangle(cornerRadius: side * 0.26, style: .continuous)
                .fill(BottleIcon.color(config).gradient))
    }
}

/// Grid of preset icons and colours, shown when the bottle's icon is clicked.
struct BottleIconPicker: View {
    @EnvironmentObject var store: BottleStore
    let bottle: Bottle

    private var config: BottleConfig { store.bottle(bottle.id)?.config ?? bottle.config }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Icon").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(38), spacing: 8), count: 4), spacing: 8) {
                ForEach(BottleIcon.symbols, id: \.self) { s in
                    let selected = BottleIcon.symbol(config) == s
                    Button { store.setIcon(s, color: nil, in: bottle) } label: {
                        Image(systemName: s)
                            .font(.system(size: 17))
                            .foregroundStyle(selected ? .white : BottleIcon.color(config))
                            .frame(width: 38, height: 38)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(selected ? AnyShapeStyle(BottleIcon.color(config).gradient)
                                               : AnyShapeStyle(Color.primary.opacity(0.06))))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Colour").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 8), count: 6), alignment: .leading, spacing: 8) {
                ForEach(BottleIcon.colors, id: \.key) { c in
                    let selected = (config.iconColor ?? "wine") == c.key
                    Button { store.setIcon(nil, color: c.key, in: bottle) } label: {
                        Circle().fill(c.color.gradient)
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(.white, lineWidth: selected ? 2.5 : 0))
                            .overlay(Circle().strokeBorder(c.color, lineWidth: selected ? 1 : 0).padding(-2))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
    }
}
