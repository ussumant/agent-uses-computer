//
//  RunningPillView.swift
//  AgentUsesComputer
//
//  Peripheral running indicator: small stadium pill with an animated progress
//  ring tracing the perimeter clockwise from 12 o'clock. Click to expand a
//  Truth Strip above.
//

import SwiftUI

struct RunningPillView: View {
    let stage: Int
    let totalStages: Int
    let stageLabels: [String]
    let elapsedSeconds: Double
    var onCancel: () -> Void = {}

    @State private var expanded = false
    @State private var pulseScale: CGFloat = 1
    @State private var pulseOpacity: Double = 1
    @State private var haloScale: CGFloat = 0.5
    @State private var haloOpacity: Double = 0.6

    private let pillWidth:  CGFloat = 220
    private let pillHeight: CGFloat = 32

    private var progress: CGFloat {
        guard totalStages > 0 else { return 0 }
        return CGFloat(stage + 1) / CGFloat(totalStages)
    }

    private var currentLabel: String {
        guard stage < stageLabels.count else { return "Working..." }
        return "\(stageLabels[stage])..."
    }

    var body: some View {
        VStack(alignment: .center, spacing: expanded ? 10 : 0) {
            if expanded {
                expandedPanel
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            ZStack {
                // Background pill
                RoundedRectangle(cornerRadius: pillHeight / 2)
                    .fill(DesignTokens.Colors.backgroundElevated.opacity(0.78))
                    .background(
                        RoundedRectangle(cornerRadius: pillHeight / 2)
                            .fill(.ultraThinMaterial)
                    )
                    .overlay(
                        // The ring is drawn ON TOP of the pill border
                        ZStack {
                            RingTrackShape()
                                .stroke(
                                    DesignTokens.Colors.primary.opacity(0.10),
                                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                                )
                            RingShape(progress: progress)
                                .stroke(
                                    DesignTokens.Colors.primary,
                                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                                )
                                .shadow(color: DesignTokens.Colors.glowVioletStrong, radius: 4)
                                .animation(
                                    .timingCurve(0.34, 1.2, 0.64, 1, duration: 0.75),
                                    value: progress
                                )
                        }
                    )

                // Pill content
                HStack(spacing: 10) {
                    // Pulse dot with halo
                    ZStack {
                        Circle()
                            .fill(DesignTokens.Colors.glowViolet)
                            .frame(width: 12, height: 12)
                            .scaleEffect(haloScale)
                            .opacity(haloOpacity)
                        Circle()
                            .fill(DesignTokens.Colors.primary)
                            .frame(width: 6, height: 6)
                            .scaleEffect(pulseScale)
                            .opacity(pulseOpacity)
                    }
                    .frame(width: 14, height: 14)

                    Text(currentLabel)
                        .font(DesignTokens.Typography.body(12))
                        .foregroundStyle(DesignTokens.Colors.n800)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .id(stage) // forces transition when stage changes
                        .transition(
                            .asymmetric(
                                insertion: .opacity.combined(with: .offset(y: 4)),
                                removal:   .opacity.combined(with: .offset(y: -4))
                            )
                        )

                    Spacer(minLength: 0)

                    Text(String(format: "%.1fs", elapsedSeconds))
                        .font(DesignTokens.Typography.mono(10.5))
                        .foregroundStyle(DesignTokens.Colors.primaryLight.opacity(0.85))
                        .monospacedDigit()

                    Button {
                        onCancel()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(DesignTokens.Colors.warning)
                    .background(DesignTokens.Colors.warning.opacity(0.12), in: Circle())
                    .help("Cancel current task")
                }
                .padding(.leading, 12)
                .padding(.trailing, 8)
            }
            .frame(width: pillWidth, height: pillHeight)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(DesignTokens.AnimationToken.spring) {
                    expanded.toggle()
                }
            }

        }
        .onAppear { startPulse() }
        .animation(DesignTokens.AnimationToken.easeOut, value: stage)
    }

    @ViewBuilder
    private var expandedPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(stageLabels.enumerated()), id: \.offset) { index, label in
                    stepRow(index: index, label: label)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()
                .background(DesignTokens.Colors.borderSubtle)

            HStack {
                Text("Running...")
                    .font(DesignTokens.Typography.body(10.5).smallCaps())
                    .foregroundStyle(DesignTokens.Colors.n500)
                Spacer()
                Button("Stop") {
                    onCancel()
                }
                .buttonStyle(.plain)
                .font(DesignTokens.Typography.body(10.5, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.warning)
                .textCase(.uppercase)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .frame(width: pillWidth)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .fill(DesignTokens.Colors.backgroundElevated.opacity(0.92))
        )
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .stroke(DesignTokens.Colors.borderMedium, lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private func stepRow(index: Int, label: String) -> some View {
        HStack(spacing: 10) {
            stepMarker(index: index)
            Text(label)
                .font(DesignTokens.Typography.body(12))
                .foregroundStyle(rowColor(index: index))
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func stepMarker(index: Int) -> some View {
        ZStack {
            Circle()
                .stroke(
                    index < stage ? DesignTokens.Colors.success
                    : (index == stage ? DesignTokens.Colors.primary : DesignTokens.Colors.borderMedium),
                    lineWidth: 1
                )
                .frame(width: 12, height: 12)
            if index < stage {
                Circle()
                    .fill(DesignTokens.Colors.success)
                    .frame(width: 12, height: 12)
                Image(systemName: "checkmark")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.backgroundVoid)
            } else if index == stage {
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(DesignTokens.Colors.primary, lineWidth: 1.5)
                    .frame(width: 10, height: 10)
                    .rotationEffect(.degrees(haloScale * 360))
            }
        }
    }

    private func rowColor(index: Int) -> Color {
        if index < stage      { return DesignTokens.Colors.n800 }
        if index == stage     { return DesignTokens.Colors.n900 }
        return DesignTokens.Colors.n500
    }

    private func startPulse() {
        withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
            pulseScale   = 0.85
            pulseOpacity = 0.7
        }
        withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
            haloScale   = 2.4
            haloOpacity = 0
        }
    }
}
