//
//  DesignTokens.swift
//  AgentUsesComputer
//
//  Shared Agent Uses Computer visual system.
//  Used by both the full panel and the floating command bar so they read as one
//  product surface instead of two stitched-together prototypes.
//

import CoreText
import SwiftUI

enum DesignTokens {

    // MARK: - Colors

    enum Colors {
        // Primary (Violet)
        static let primary       = Color(hex: "#8B5CF6")
        static let primaryDark   = Color(hex: "#7C3AED")
        static let primaryLight  = Color(hex: "#A78BFA")
        static let primaryVLight = Color(hex: "#C4B5FD")

        // Backgrounds (Void)
        static let backgroundVoid     = Color(hex: "#000000")
        static let backgroundSurface  = Color(hex: "#0A0A0A")
        static let backgroundElevated = Color(hex: "#111111")

        // Neutrals (inverted for dark mode — higher = lighter)
        static let n900 = Color(hex: "#FAFAFA")  // Primary text
        static let n800 = Color(hex: "#E4E4E7")  // Secondary text
        static let n700 = Color(hex: "#D4D4D8")
        static let n600 = Color(hex: "#A1A1AA")
        static let n500 = Color(hex: "#71717A")  // Muted text
        static let n400 = Color(hex: "#52525B")  // Disabled
        static let n300 = Color(hex: "#3F3F46")  // Borders
        static let n200 = Color(hex: "#27272A")
        static let n100 = Color(hex: "#18181B")  // Elevated surface
        static let n50  = Color(hex: "#0A0A0A")  // Surface

        // Semantic
        static let success = Color(hex: "#10B981")
        static let warning = Color(hex: "#F59E0B")
        static let error   = Color(hex: "#EF4444")

        // Glow effects (use as Color in shadow modifier)
        static let glowViolet       = Color(hex: "#8B5CF6").opacity(0.40)
        static let glowVioletStrong = Color(hex: "#8B5CF6").opacity(0.60)
        static let glowGreen        = Color(hex: "#10B981").opacity(0.45)
        static let glowAmber        = Color(hex: "#F59E0B").opacity(0.40)

        // Borders
        static let borderSubtle = Color.white.opacity(0.08)
        static let borderMedium = Color.white.opacity(0.15)
        static let borderChrome = Color.white.opacity(0.20)
    }

    // MARK: - Spacing (px)

    enum Spacing {
        static let xs:  CGFloat = 4
        static let sm:  CGFloat = 8
        static let md:  CGFloat = 16
        static let lg:  CGFloat = 24
        static let xl:  CGFloat = 32
        static let xxl: CGFloat = 48
    }

    // MARK: - Radius

    enum Radius {
        static let xs:   CGFloat = 4
        static let sm:   CGFloat = 6
        static let md:   CGFloat = 12
        static let lg:   CGFloat = 20
        static let xl:   CGFloat = 24
        static let full: CGFloat = 9999
    }

    // MARK: - Animation

    enum AnimationToken {
        static let fast:    Double = 0.15
        static let normal:  Double = 0.25
        static let slow:    Double = 0.40
        static let vslow:   Double = 0.60

        static let springResponse: Double = 0.5
        static let springDamping:  Double = 0.8

        // Pre-built SwiftUI animations
        static var spring:    Animation { .spring(response: springResponse, dampingFraction: springDamping) }
        static var barMorph:  Animation { .spring(response: 0.32, dampingFraction: 0.88) }
        static var easeOut:   Animation { .timingCurve(0.16, 1, 0.3, 1, duration: slow) }
        static var easeFirm:  Animation { .timingCurve(0.4, 0, 0.2, 1, duration: normal) }
        static var easeFast:  Animation { .timingCurve(0.4, 0, 0.2, 1, duration: fast) }
    }

    // MARK: - Typography

    enum Typography {
        // Agent Uses Computer ships Space Grotesk + Instrument Serif via the app bundle.
        // FontRegistrar registers them at launch so local builds do not depend on
        // Xcode preserving a specific bundle subdirectory.

        static let spaceGrotesk         = "SpaceGrotesk-Regular"
        static let spaceGroteskMedium   = "SpaceGrotesk-Medium"
        static let spaceGroteskSemibold = "SpaceGrotesk-SemiBold"
        static let spaceGroteskBold     = "SpaceGrotesk-Bold"

        static let instrumentSerif       = "InstrumentSerif-Regular"
        static let instrumentSerifItalic = "InstrumentSerif-Italic"

        // Body — Space Grotesk family
        static func body(_ size: CGFloat, weight: Weight = .regular) -> Font {
            switch weight {
            case .regular:  return .custom(spaceGrotesk,         size: size)
            case .medium:   return .custom(spaceGroteskMedium,   size: size)
            case .semibold: return .custom(spaceGroteskSemibold, size: size)
            case .bold:     return .custom(spaceGroteskBold,     size: size)
            }
        }

        // Mono — system mono for timers, paths, and compact proofs.
        static func mono(_ size: CGFloat) -> Font {
            .system(size: size, design: .monospaced)
        }

        // Display — Instrument Serif (regular/italic). Use sparingly for editorial accents.
        static func displaySerif(_ size: CGFloat, italic: Bool = false) -> Font {
            .custom(italic ? instrumentSerifItalic : instrumentSerif, size: size)
        }

        enum Weight {
            case regular, medium, semibold, bold
        }
    }
}

// MARK: - Bundled font registration

enum FontRegistrar {
    private static let bundledFontNames = [
        "SpaceGrotesk-Regular",
        "SpaceGrotesk-Medium",
        "SpaceGrotesk-SemiBold",
        "SpaceGrotesk-Bold",
        "InstrumentSerif-Regular",
        "InstrumentSerif-Italic"
    ]

    static func registerBundledFonts(bundle: Bundle = .main) {
        for url in bundledFontURLs(bundle: bundle) {
            _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    private static func bundledFontURLs(bundle: Bundle) -> [URL] {
        var urls: [URL] = []
        var seen = Set<URL>()

        for name in bundledFontNames {
            let candidates = [
                bundle.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts"),
                bundle.url(forResource: name, withExtension: "ttf", subdirectory: "Resources/Fonts"),
                bundle.url(forResource: name, withExtension: "ttf")
            ].compactMap { $0 }

            for url in candidates where seen.insert(url).inserted {
                urls.append(url)
            }
        }

        return urls
    }
}

// MARK: - Color hex helper

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (1, 1, 1, 0)
        }
        self.init(
            .sRGB,
            red:   Double(r) / 255,
            green: Double(g) / 255,
            blue:  Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
