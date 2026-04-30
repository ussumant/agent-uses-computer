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
    let suggestedPrompt: String?
    var savedTo: URL?
    var onEdit: () -> Void
    var onUseSuggestion: () -> Void
    var onDismiss: () -> Void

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

                HStack(spacing: 10) {
                    Button {
                        onEdit()
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    .buttonStyle(RefusedActionButtonStyle())

                    if suggestedPrompt != nil {
                        Button {
                            onUseSuggestion()
                        } label: {
                            Label("Use suggestion", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(RefusedActionButtonStyle(isPrimary: true))
                    }

                    Spacer(minLength: 0)

                    Button {
                        onDismiss()
                    } label: {
                        Text("esc")
                    }
                    .buttonStyle(RefusedKeyButtonStyle())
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

private struct RefusedActionButtonStyle: ButtonStyle {
    var isPrimary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DesignTokens.Typography.body(11.5, weight: .semibold))
            .foregroundStyle(isPrimary ? DesignTokens.Colors.backgroundVoid : DesignTokens.Colors.warning)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isPrimary ? DesignTokens.Colors.warning : DesignTokens.Colors.warning.opacity(0.12))
            )
            .overlay(
                Capsule()
                    .stroke(DesignTokens.Colors.warning.opacity(0.34), lineWidth: 0.5)
            )
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

private struct RefusedKeyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DesignTokens.Typography.mono(10))
            .foregroundStyle(DesignTokens.Colors.n700)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(DesignTokens.Colors.borderMedium, lineWidth: 0.5)
            )
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}
