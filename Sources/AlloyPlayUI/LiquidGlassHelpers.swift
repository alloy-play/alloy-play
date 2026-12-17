import AppKit
import SwiftUI
import AlloyPlayCore

/// Native Apple Liquid Glass styling helpers for macOS 26/27+ with graceful
/// frosted-material glass fallback on macOS 14–15.
public extension View {
    @ViewBuilder
    func liquidGlassSurface(
        cornerRadius: CGFloat = 24,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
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
            self.glassEffect(base, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.32), .white.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
        }
    }

    @ViewBuilder
    func liquidGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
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
            self.glassEffect(base, in: .capsule)
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1)
                )
        }
    }

    @ViewBuilder
    func liquidGlassProminentButtonStyle(tint: Color) -> some View {
        if #available(macOS 26.0, *) {
            self
                .buttonStyle(.glassProminent)
                .tint(tint)
        } else {
            self
                .buttonStyle(.borderedProminent)
                .tint(tint)
        }
    }

    @ViewBuilder
    func liquidGlassSecondaryButtonStyle(tint: Color? = nil) -> some View {
        if #available(macOS 26.0, *) {
            if let tint {
                self.buttonStyle(.glass).tint(tint)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if let tint {
                self.buttonStyle(.bordered).tint(tint)
            } else {
                self.buttonStyle(.bordered)
            }
        }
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

@MainActor
func applyNSApplicationAppearance(_ appearance: AppAppearance) {
    guard let app = NSApp else { return }
    switch appearance {
    case .dark:
        app.appearance = NSAppearance(named: .darkAqua)
    case .light:
        app.appearance = NSAppearance(named: .aqua)
    case .system:
        app.appearance = nil
    }
}

/// Rich ambient Liquid Glass canvas that adapts seamlessly between Dark Mode and Light Mode
/// so native macOS Liquid Glass refraction pops with depth and specular highlights.
struct LiquidGlassBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if colorScheme == .dark {
                    LinearGradient(
                        colors: [
                            Color(red: 0.04, green: 0.07, blue: 0.14),
                            Color(red: 0.03, green: 0.04, blue: 0.09),
                            Color(red: 0.06, green: 0.04, blue: 0.12)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    Circle()
                        .fill(Color.cyan.opacity(0.22))
                        .frame(width: geo.size.width * 0.55)
                        .blur(radius: 110)
                        .offset(x: -geo.size.width * 0.28, y: -geo.size.height * 0.25)

                    Circle()
                        .fill(Color.indigo.opacity(0.26))
                        .frame(width: geo.size.width * 0.5)
                        .blur(radius: 120)
                        .offset(x: geo.size.width * 0.30, y: geo.size.height * 0.28)
                } else {
                    LinearGradient(
                        colors: [
                            Color(red: 0.89, green: 0.94, blue: 0.99),
                            Color(red: 0.95, green: 0.96, blue: 0.99),
                            Color(red: 0.91, green: 0.92, blue: 0.98)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    Circle()
                        .fill(Color.cyan.opacity(0.24))
                        .frame(width: geo.size.width * 0.55)
                        .blur(radius: 100)
                        .offset(x: -geo.size.width * 0.25, y: -geo.size.height * 0.22)

                    Circle()
                        .fill(Color.blue.opacity(0.18))
                        .frame(width: geo.size.width * 0.5)
                        .blur(radius: 110)
                        .offset(x: geo.size.width * 0.28, y: geo.size.height * 0.25)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
    }
}
