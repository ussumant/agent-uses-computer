//
//  RefusedBarView.swift
//  AgentUsesComputer
//
//  Honest refusal: amber theme, italic prompt, reason text, saved-to path.
//  Subtle horizontal shake on appearance.
//

import SwiftUI

struct RefusedBarView: View {
    let prompt: String
    let reason: String
    var savedTo: URL?

    @State private var shakeOffset: CGFloat = 0

    private let pillWidth: CGFloat = 540

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.warning)
                    .frame(width: 18)

                Text(quotedPrompt)
                    .font(.custom(DesignTokens.Typography.spaceGrotesk, size: 14).italic())
                    .foregroundStyle(DesignTokens.Colors.n700)
                    .lineLimit(2)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, DesignTokens.Spacing.lg)
            .padding(.vertical, 14)

            Divider()
                .background(DesignTokens.Colors.borderSubtle)

            VStack(alignment: .leading, spacing: 10) {
                Text(reason)
                    .font(DesignTokens.Typography.body(12.5))
                    .foregroundStyle(DesignTokens.Colors.warning.opacity(0.92))
                    .lineSpacing(4)

                if let savedTo {
                    HStack(spacing: 6) {
                        Text("->")
                            .font(DesignTokens.Typography.mono(11))
                            .foregroundStyle(DesignTokens.Colors.n500)
                        Text(savedTo.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .font(DesignTokens.Typography.mono(10.5))
                            .foregroundStyle(DesignTokens.Colors.n500)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.lg)
            .padding(.vertical, 14)
        }
        .frame(width: pillWidth)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                    .fill(DesignTokens.Colors.backgroundElevated.opacity(0.78))
                RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                    .fill(.ultraThinMaterial)
                    .opacity(0.85)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                .stroke(DesignTokens.Colors.warning.opacity(0.32), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.85), radius: 80, x: 0, y: 30)
        .shadow(color: DesignTokens.Colors.glowAmber.opacity(0.45), radius: 60, x: 0, y: 0)
        .offset(x: shakeOffset)
        .onAppear {
            // Trigger shake 200ms after entry
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 200_000_000)
                let durations: [Double] = [-4, 4, -3, 2, 0]
                for d in durations {
                    withAnimation(.timingCurve(0.36, 0, 0.66, -0.56, duration: 0.07)) {
                        shakeOffset = d
                    }
                    try? await Task.sleep(nanoseconds: 70_000_000)
                }
            }
        }
    }

    private var quotedPrompt: String {
        "\"\(prompt)\""
    }
}
