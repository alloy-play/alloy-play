import AppKit
import SwiftUI
import AlloyPlayCore

/// High-contrast adaptive color palette so text, icons, and badges remain crisp
/// over transparent Liquid Glass in both Dark Mode and Light Mode.
public struct AlloyPlayPalette: Sendable {
    public let colorScheme: ColorScheme

    public init(_ colorScheme: ColorScheme) {
        self.colorScheme = colorScheme
    }

    public var isDark: Bool { colorScheme == .dark }

    public var primaryText: Color {
        isDark ? .white : Color(red: 0.07, green: 0.09, blue: 0.13)
    }

    public var secondaryText: Color {
        isDark ? Color.white.opacity(0.76) : Color(red: 0.15, green: 0.18, blue: 0.24).opacity(0.84)
    }

    public var tertiaryText: Color {
        isDark ? Color.white.opacity(0.56) : Color(red: 0.20, green: 0.24, blue: 0.30).opacity(0.72)
    }

    public var accent: Color {
        isDark ? Color(red: 0.30, green: 0.86, blue: 0.99) : Color(red: 0.00, green: 0.42, blue: 0.72)
    }

    public var info: Color {
        isDark ? Color(red: 0.42, green: 0.72, blue: 1.0) : Color(red: 0.08, green: 0.36, blue: 0.76)
    }

    public var positive: Color {
        isDark ? Color(red: 0.28, green: 0.90, blue: 0.50) : Color(red: 0.03, green: 0.48, blue: 0.18)
    }

    public var warning: Color {
        isDark ? Color(red: 1.0, green: 0.70, blue: 0.22) : Color(red: 0.70, green: 0.33, blue: 0.00)
    }

    public var danger: Color {
        isDark ? Color(red: 1.0, green: 0.38, blue: 0.38) : Color(red: 0.76, green: 0.09, blue: 0.14)
    }

    public var hairlineBorder: Color {
        isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.14)
    }

    public var subtleFill: Color {
        isDark ? Color.white.opacity(0.05) : Color.white.opacity(0.12)
    }
}

@MainActor
public func nsAppearance(for appearance: AppAppearance) -> NSAppearance? {
    switch appearance {
    case .dark:
        return NSAppearance(named: .darkAqua)
    case .light:
        return NSAppearance(named: .aqua)
    case .system:
        return nil
    }
}

@MainActor
func applyNSApplicationAppearance(_ appearance: AppAppearance) {
    guard let app = NSApp else { return }
    app.appearance = nsAppearance(for: appearance)
}

/// Configures the hosting `NSWindow` to be genuinely transparent (`isOpaque = false`, `.clear`
/// background, transparent titlebar) and synced to the selected Dark/Light/System appearance.
public struct WindowTransparencyConfigurator: NSViewRepresentable {
    public let appearance: AppAppearance

    public init(appearance: AppAppearance) {
        self.appearance = appearance
    }

    public func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            apply(to: view.window)
        }
        return view
    }

    public func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            apply(to: nsView.window)
        }
    }

    @MainActor
    private func apply(to window: NSWindow?) {
        guard let window else { return }
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titlebarAppearsTransparent = true
        window.appearance = nsAppearance(for: appearance)
    }
}

/// Transparent behind-window blur material so the desktop/wallpaper shows softly blurred through.
struct BehindWindowBlurView: NSViewRepresentable {
    let appearance: AppAppearance
    let alpha: CGFloat

    init(appearance: AppAppearance, alpha: CGFloat = 0.88) {
        self.appearance = appearance
        self.alpha = alpha
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .hudWindow
        view.state = .active
        view.alphaValue = alpha
        view.appearance = nsAppearance(for: appearance)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.blendingMode = .behindWindow
        nsView.material = .hudWindow
        nsView.state = .active
        nsView.alphaValue = alpha
        nsView.appearance = nsAppearance(for: appearance)
    }
}

/// Frosted translucent Liquid Glass window backdrop: softly blurs behind-window content
/// with moderate opacity so text stays sharp in both Dark Mode and Light Mode.
struct LiquidGlassBackdrop: View {
    let appearance: AppAppearance
    @Environment(\.colorScheme) private var colorScheme

    init(appearance: AppAppearance = .dark) {
        self.appearance = appearance
    }

    var body: some View {
        ZStack {
            BehindWindowBlurView(appearance: appearance)

            if colorScheme == .dark {
                Color.black.opacity(0.24)
            } else {
                Color.white.opacity(0.26)
            }
        }
        .ignoresSafeArea()
    }
}

/// Transparent Liquid Glass button style (`Glass.clear` on macOS 26+, translucent hairline pill on 14-15)
/// so buttons never turn into solid opaque blocks while keeping clear tactile feedback.
public struct TransparentGlassButtonStyle: ButtonStyle {
    public let tint: Color?
    public let cornerRadius: CGFloat?

    @Environment(\.colorScheme) private var colorScheme

    public init(tint: Color? = nil, cornerRadius: CGFloat? = nil) {
        self.tint = tint
        self.cornerRadius = cornerRadius
    }

    public func makeBody(configuration: Configuration) -> some View {
        let shapeRadius = cornerRadius
        let tintColor = tint
        let fillOpacity: Double = configuration.isPressed
            ? (colorScheme == .dark ? 0.30 : 0.34)
            : (colorScheme == .dark ? 0.16 : 0.22)
        let defaultTint = colorScheme == .dark
            ? Color.white.opacity(fillOpacity)
            : Color.white.opacity(fillOpacity + 0.12)
        let appliedTint = (tintColor ?? defaultTint).opacity(tintColor != nil ? fillOpacity + 0.10 : 1.0)

        configuration.label
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Capsule())
            .modifier(
                ClearGlassShapeModifier(
                    cornerRadius: shapeRadius,
                    tint: appliedTint,
                    interactive: true,
                    borderColor: tintColor?.opacity(colorScheme == .dark ? 0.45 : 0.42)
                        ?? (colorScheme == .dark ? Color.white.opacity(0.24) : Color.black.opacity(0.16))
                )
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct ClearGlassShapeModifier: ViewModifier {
    let cornerRadius: CGFloat?
    let tint: Color?
    let interactive: Bool
    let borderColor: Color

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            let base: Glass = {
                var g = Glass.regular
                if let tint {
                    g = g.tint(tint)
                }
                if interactive {
                    g = g.interactive()
                }
                return g
            }()
            if let cornerRadius {
                content
                    .glassEffect(base, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(borderColor, lineWidth: 0.75)
                    )
            } else {
                content
                    .glassEffect(base, in: .capsule)
                    .overlay(
                        Capsule().strokeBorder(borderColor, lineWidth: 0.75)
                    )
            }
        } else {
            if let cornerRadius {
                content
                    .background(tint ?? Color.clear, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(borderColor, lineWidth: 0.9)
                    )
            } else {
                content
                    .background(tint ?? Color.clear, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(borderColor, lineWidth: 0.9)
                    )
            }
        }
    }
}

/// Native Apple transparent Liquid Glass (`Glass.clear`) styling helpers for macOS 26/27+
/// with translucent glass fallback on macOS 14–15.
public extension View {
    @ViewBuilder
    func liquidGlassSurface(
        cornerRadius: CGFloat = 24,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        self.modifier(TransparentGlassSurfaceModifier(cornerRadius: cornerRadius, tint: tint, interactive: interactive))
    }

    @ViewBuilder
    func liquidGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        self.modifier(TransparentGlassCapsuleModifier(tint: tint, interactive: interactive))
    }

    @ViewBuilder
    func liquidGlassProminentButtonStyle(tint: Color) -> some View {
        self.buttonStyle(TransparentGlassButtonStyle(tint: tint))
    }

    @ViewBuilder
    func liquidGlassSecondaryButtonStyle(tint: Color? = nil) -> some View {
        self.buttonStyle(TransparentGlassButtonStyle(tint: tint))
    }

    @ViewBuilder
    func applyAppAppearance(_ appearance: AppAppearance) -> some View {
        switch appearance {
        case .dark:
            self.preferredColorScheme(.dark)
        case .light:
            self.preferredColorScheme(.light)
        case .system:
            self.preferredColorScheme(nil)
        }
    }
}

private struct TransparentGlassSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?
    let interactive: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let fallbackTint = colorScheme == .dark
            ? Color.black.opacity(0.24)
            : Color.white.opacity(0.32)
        let border = colorScheme == .dark
            ? Color.white.opacity(0.22)
            : Color.black.opacity(0.14)

        if #available(macOS 26.0, *) {
            let base: Glass = {
                var g = Glass.regular.tint(tint ?? fallbackTint)
                if interactive {
                    g = g.interactive()
                }
                return g
            }()
            content
                .glassEffect(base, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(border, lineWidth: 0.75)
                )
        } else {
            content
                .background(tint ?? fallbackTint, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(border, lineWidth: 1)
                )
        }
    }
}

private struct TransparentGlassCapsuleModifier: ViewModifier {
    let tint: Color?
    let interactive: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let fallbackTint = colorScheme == .dark
            ? Color.white.opacity(0.08)
            : Color.white.opacity(0.22)
        let border = colorScheme == .dark
            ? Color.white.opacity(0.20)
            : Color.black.opacity(0.14)

        if #available(macOS 26.0, *) {
            let base: Glass = {
                var g = Glass.regular.tint(tint ?? fallbackTint)
                if interactive {
                    g = g.interactive()
                }
                return g
            }()
            content
                .glassEffect(base, in: .capsule)
                .overlay(
                    Capsule().strokeBorder(border, lineWidth: 0.65)
                )
        } else {
            content
                .background(tint ?? fallbackTint, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(border, lineWidth: 0.8)
                )
        }
    }
}

/// Groups multiple Liquid Glass elements into a shared Apple Liquid Glass container
/// on macOS 26+ so adjacent capsules/buttons blend & morph smoothly.
struct LiquidGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    init(spacing: CGFloat = 10, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                HStack(spacing: spacing) {
                    content
                }
            }
        } else {
            HStack(spacing: spacing) {
                content
            }
        }
    }
}

/// Shared logo & app icon loader that works both inside a packaged `.app` bundle
/// (`Contents/Resources/`) and when launched directly from a local build directory.
public enum AlloyPlayBranding {
    private static func findResource(named name: String, ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext) {
            return url
        }
        let fm = FileManager.default
        if let execURL = Bundle.main.executableURL {
            var dir = execURL.deletingLastPathComponent()
            for _ in 0..<5 {
                let candidate = dir
                    .appendingPathComponent("Assets", isDirectory: true)
                    .appendingPathComponent("\(name).\(ext)")
                if fm.fileExists(atPath: candidate.path) {
                    return candidate
                }
                dir.deleteLastPathComponent()
            }
        }
        let cwdCandidate = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("Assets", isDirectory: true)
            .appendingPathComponent("\(name).\(ext)")
        if fm.fileExists(atPath: cwdCandidate.path) {
            return cwdCandidate
        }
        return nil
    }

    public static func loadLogoImage() -> NSImage? {
        if let url = findResource(named: "AlloyPlayLogo", ext: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return nil
    }

    public static func loadAppIconImage() -> NSImage? {
        if let url = findResource(named: "AppIcon", ext: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        if let url = findResource(named: "AppIcon", ext: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return loadLogoImage()
    }
}

/// Crisp brand mark view that renders AlloyPlay's adaptive dark/light logo icon.
public struct AlloyPlayLogoView: View {
    public let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public init(size: CGFloat = 26) {
        self.size = size
    }

    public var body: some View {
        let p = AlloyPlayPalette(colorScheme)
        if let nsImage = AlloyPlayBranding.loadLogoImage() {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .antialiased(true)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .shadow(
                    color: p.isDark ? Color.black.opacity(0.35) : Color.black.opacity(0.16),
                    radius: size > 40 ? 8 : 2,
                    y: size > 40 ? 4 : 1
                )
        } else {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: size * 0.78, weight: .semibold))
                .foregroundStyle(p.accent)
                .frame(width: size, height: size)
        }
    }
}
