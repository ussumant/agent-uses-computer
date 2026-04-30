//
//  DoneBarView.swift
//  AgentUsesComputer
//
//  Celebration moment: green check (animated stroke), "Verified" headline in
//  Space Grotesk Bold, sub-text, artifact filename + Reveal button.
//

import SwiftUI

struct DoneBarView: View {
    let summary: TaskRunSummary
    var onReveal: (URL) -> Void
    var onDismiss: () -> Void

    @State private var checkScale: CGFloat = 0
    @State private var checkOpacity: Double = 0
    @State private var checkProgress: CGFloat = 0
    @State private var glowOpacity: Double = 0

    private let pillWidth: CGFloat = 480

    private var primaryArtifact: URL? {
        summary.artifactPaths.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if primaryArtifact != nil {
                Divider()
                    .background(DesignTokens.Colors.borderSubtle)
                artifactRow
            }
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
                .stroke(statusColor.opacity(0.30), lineWidth: 0.5)
        )
        .onAppear { animateIn() }
    }

    @ViewBuilder
    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            checkIcon

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.custom(DesignTokens.Typography.spaceGroteskBold, size: 19))
                    .foregroundStyle(DesignTokens.Colors.n900)

                Text("\(summary.recipeName) · \(summary.verifierMessage)")
                    .font(DesignTokens.Typography.body(12.5))
                    .foregroundStyle(DesignTokens.Colors.n600)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            Text(String(format: "%.1fs", summary.elapsedSeconds))
                .font(DesignTokens.Typography.mono(13))
                .foregroundStyle(DesignTokens.Colors.n600)
                .monospacedDigit()
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, 18)
    }

    @ViewBuilder
    private var checkIcon: some View {
        ZStack {
            Circle()
                .fill(statusColor.opacity(0.18))
                .frame(width: 30, height: 30)
            Circle()
                .stroke(statusColor.opacity(0.45), lineWidth: 0.5)
                .frame(width: 30, height: 30)
            if summary.verificationStatus == .cancelled {
                Image(systemName: "stop.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(statusColor)
            } else {
                Path { p in
                    p.move(to:    CGPoint(x: 6, y: 14.4))
                    p.addLine(to: CGPoint(x: 12, y: 20))
                    p.addLine(to: CGPoint(x: 22, y: 8.8))
                }
                .trim(from: 0, to: checkProgress)
                .stroke(
                    statusColor,
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 28, height: 28)
            }
        }
        .scaleEffect(checkScale)
        .opacity(checkOpacity)
    }

    private var title: String {
        switch summary.verificationStatus {
        case .passed:
            "Verified"
        case .cancelled:
            "Cancelled"
        case .failed, .notRun:
            "Needs attention"
        }
    }

    private var statusColor: Color {
        switch summary.verificationStatus {
        case .passed:
            DesignTokens.Colors.success
        case .cancelled:
            DesignTokens.Colors.warning
        case .failed, .notRun:
            DesignTokens.Colors.warning
        }
    }

    @ViewBuilder
    private var artifactRow: some View {
        HStack(spacing: 12) {
            if let url = primaryArtifact {
                VStack(alignment: .leading, spacing: 3) {
                    Text(url.lastPathComponent)
                        .font(DesignTokens.Typography.mono(11.5))
                        .foregroundStyle(DesignTokens.Colors.n700)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(DesignTokens.Typography.mono(10.5))
                        .foregroundStyle(DesignTokens.Colors.n500)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                revealButton(for: url)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private func revealButton(for url: URL) -> some View {
        Button {
            onReveal(url)
        } label: {
            HStack(spacing: 8) {
                Text("Reveal")
                    .font(DesignTokens.Typography.body(12, weight: .medium))
                Text("open")
                    .font(DesignTokens.Typography.mono(10))
                    .foregroundStyle(DesignTokens.Colors.success.opacity(0.85))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 3.5)
                            .fill(DesignTokens.Colors.success.opacity(0.10))
                    )
            }
            .foregroundStyle(Color(hex: "#34D399"))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .fill(DesignTokens.Colors.success.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .stroke(DesignTokens.Colors.success.opacity(0.32), lineWidth: 0.5)
        )
    }

    private func animateIn() {
        // Check icon scale-pop
        withAnimation(.timingCurve(0.34, 1.6, 0.64, 1, duration: 0.52).delay(0.12)) {
            checkScale = 1
            checkOpacity = 1
        }
        // Check stroke-draw
        withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: 0.48).delay(0.32)) {
            checkProgress = 1
        }
        // Green-wash glow
        withAnimation(.easeOut(duration: 1.2).delay(0.1)) {
            glowOpacity = 0.6
        }
        withAnimation(.easeOut(duration: 0.8).delay(1.0)) {
            glowOpacity = 0.25
        }
    }
}
