import SwiftUI

/// Liquid Glass on macOS 26 and later, translucent materials on earlier versions.
extension View {
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = 18) -> some View {
        if #available(macOS 26, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if prominent { self.buttonStyle(.glassProminent).tint(.barrica) } else { self.buttonStyle(.glass) }
        } else {
            if prominent { self.buttonStyle(.borderedProminent).tint(.barrica) } else { self.buttonStyle(.bordered) }
        }
    }
}

/// Groups glass elements so they blend together on macOS 26.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// Soft wine-coloured backdrop so the glass has something to refract.
struct BarricaBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            LinearGradient(colors: scheme == .dark
                           ? [Color(red: 0.16, green: 0.05, blue: 0.09), Color(red: 0.07, green: 0.06, blue: 0.10)]
                           : [Color(red: 0.98, green: 0.92, blue: 0.94), Color(red: 0.93, green: 0.93, blue: 0.98)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
                .fill(Color(red: 0.62, green: 0.14, blue: 0.27).opacity(scheme == .dark ? 0.35 : 0.18))
                .frame(width: 520, height: 520)
                .blur(radius: 120)
                .offset(x: 260, y: -220)
            Circle()
                .fill(Color(red: 0.35, green: 0.25, blue: 0.75).opacity(scheme == .dark ? 0.22 : 0.12))
                .frame(width: 460, height: 460)
                .blur(radius: 130)
                .offset(x: -280, y: 260)
        }
        .ignoresSafeArea()
    }
}

/// Accent colour used across the app.
extension Color {
    static let barrica = Color(red: 0.62, green: 0.14, blue: 0.27)
}
