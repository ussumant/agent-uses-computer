//
//  RingShape.swift
//  AgentUsesComputer
//
//  Stadium-perimeter path that starts at top-center and traces clockwise.
//  Used by RunningPillView to draw an animated progress ring around the
//  running pill's perimeter.
//
//  Why a custom Shape instead of `RoundedRectangle().trim(...)`:
//  - SwiftUI's RoundedRectangle's path starts at the top-left corner, not top-center
//  - We want the progress to start at 12 o'clock (top-center), going clockwise
//  - Using `.trim(from: 0, to: progress)` requires the path to start where we want
//

import SwiftUI

struct RingShape: Shape {
    /// Progress from 0 (empty) to 1 (full). Animatable.
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // Stadium pill: corner radius = height / 2
        let r = min(rect.width, rect.height) / 2
        let cx = rect.midX

        var p = Path()
        // Start at top-center
        p.move(to: CGPoint(x: cx, y: rect.minY))

        // Top-right segment to start of right arc
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))

        // Right cap (semicircle going down)
        p.addArc(
            center: CGPoint(x: rect.maxX - r, y: rect.midY),
            radius: r,
            startAngle: .degrees(-90),
            endAngle:   .degrees(90),
            clockwise: false
        )

        // Bottom segment from right-arc end to start of left arc
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))

        // Left cap (semicircle going up)
        p.addArc(
            center: CGPoint(x: rect.minX + r, y: rect.midY),
            radius: r,
            startAngle: .degrees(90),
            endAngle:   .degrees(270),
            clockwise: false
        )

        // Close back to start (top-left segment)
        p.addLine(to: CGPoint(x: cx, y: rect.minY))

        // Trim to current progress.
        // SwiftUI's trim respects the actual path direction we drew above.
        return p.trimmedPath(from: 0, to: max(0, min(1, progress)))
    }
}

/// Background "track" (full ring at low opacity).
struct RingTrackShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let cx = rect.midX
        var p = Path()
        p.move(to: CGPoint(x: cx, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addArc(
            center: CGPoint(x: rect.maxX - r, y: rect.midY),
            radius: r,
            startAngle: .degrees(-90),
            endAngle:   .degrees(90),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addArc(
            center: CGPoint(x: rect.minX + r, y: rect.midY),
            radius: r,
            startAngle: .degrees(90),
            endAngle:   .degrees(270),
            clockwise: false
        )
        p.closeSubpath()
        return p
    }
}
