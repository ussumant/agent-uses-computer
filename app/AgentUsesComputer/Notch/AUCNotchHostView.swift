import AppKit
import SwiftUI

extension Notification.Name {
    static let expandAucNotch = Notification.Name("expandAucNotch")
    static let collapseAucNotchFromOutsideClick = Notification.Name("collapseAucNotchFromOutsideClick")
    static let focusAucNotchWindow = Notification.Name("focusAucNotchWindow")
}

struct AUCNotchHostView: View {
    @ObservedObject var bar: BarStateMachine
    var onReveal: (URL) -> Void = { _ in }
    var onOpenPanel: () -> Void = {}
    var onContentSizeChange: (CGSize) -> Void = { _ in }

    @State private var isExpanded = false
    @State private var isHovering = false
    @State private var indeterminatePhase: CGFloat = 0
    @State private var completedCollapseTask: Task<Void, Never>?
    @State private var followUpDraft = ""
    @State private var visibleSurfaceSize: CGSize = .zero
    @FocusState private var isFollowUpFocused: Bool

    private let expandedWidth: CGFloat = 720

    private var expandedSurfaceWidth: CGFloat {
        switch bar.state {
        case .done:
            return 660
        case .minimised, .idle:
            return 420
        default:
            return expandedWidth
        }
    }

    private var notchMetrics: AUCNotchGeometry.Metrics {
        AUCNotchGeometry.metrics(
            for: AUCNotchGeometry.screen(for: AUCNotchSettingsStore.displayMode())
                ?? NSScreen.main
                ?? NSScreen.screens.first
        )
    }

    private var compactSurfaceWidth: CGFloat {
        notchMetrics.coreSize.width
    }

    private var compactSurfaceHeight: CGFloat {
        notchMetrics.coreSize.height
    }

    private var compactHaloSize: CGSize {
        notchMetrics.haloSize
    }

    private var compactStatusWidth: CGFloat {
        if isAmbientLike {
            return min(340, max(notchMetrics.coreSize.width + 82, 270))
        }
        if case .done = bar.state {
            return max(520, min(expandedWidth, notchMetrics.coreSize.width + 300))
        }
        return max(620, min(expandedWidth, notchMetrics.coreSize.width + 420))
    }

    private var compactStatusHeight: CGFloat {
        if isAmbientLike {
            return min(44, max(34, notchMetrics.coreSize.height + 4))
        }
        return min(54, max(44, notchMetrics.coreSize.height + 12))
    }

    private var notchSafeGap: CGFloat {
        if isAmbientLike {
            return max(84, notchMetrics.coreSize.width * 0.46)
        }
        return max(notchMetrics.coreSize.width + 74, 320)
    }

    private var surfaceCornerRadius: CGFloat {
        notchMetrics.cornerRadius
    }

    private var stateIdentity: String {
        switch bar.state {
        case .minimised:
            return "minimised"
        case .idle:
            return "idle"
        case .understanding(let prompt):
            return "understanding-\(prompt)"
        case .planned(let task):
            return "planned-\(task.id)"
        case .needsReview(let task, let reason):
            return "needs-review-\(task.id)-\(reason)"
        case .permissionRequired(let task, let event):
            return "permission-\(task.id)-\(event.id)"
        case .running(let stage, let total, let labels, let events):
            return "running-\(stage)-\(total)-\(labels.joined(separator: "|"))-\(events.count)"
        case .previewReady(let preview):
            return "preview-\(preview.id)"
        case .done(let summary):
            return "done-\(summary.id)"
        case .refused(let prompt, let reason):
            return "refused-\(prompt)-\(reason)"
        }
    }

    private var shouldRender: Bool {
        switch bar.state {
        case .minimised, .idle, .planned, .needsReview, .understanding, .running, .permissionRequired, .previewReady, .done, .refused:
            return true
        }
    }

    private var forcesExpansion: Bool {
        if case .permissionRequired = bar.state { return true }
        return false
    }

    private var effectiveExpanded: Bool {
        forcesExpansion || isExpanded
    }

    var body: some View {
        ZStack(alignment: .top) {
            if shouldRender {
                notchSurface
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: AUCNotchVisibleSurfaceSizeKey.self,
                                value: proxy.size
                            )
                        }
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(
            width: AUCNotchGeometry.windowSize.width,
            height: AUCNotchGeometry.windowSize.height,
            alignment: .top
        )
        .onReceive(NotificationCenter.default.publisher(for: .expandAucNotch)) { _ in
            if shouldRender {
                isExpanded = true
                focusFollowUpIfAvailable()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .collapseAucNotchFromOutsideClick)) { _ in
            collapseFromOutsideClick()
        }
        .onPreferenceChange(AUCNotchVisibleSurfaceSizeKey.self) { size in
            visibleSurfaceSize = size
        }
        .overlay {
            AUCNotchOutsideClickCatcher(
                isEnabled: effectiveExpanded && canCollapseFromOutsideClick,
                visibleSurfaceSize: visibleSurfaceSize,
                onOutsideClick: collapseFromOutsideClick
            )
            .allowsHitTesting(effectiveExpanded && canCollapseFromOutsideClick)
        }
        .onChange(of: effectiveExpanded) { expanded in
            if expanded {
                focusFollowUpIfAvailable()
            }
        }
        .onChange(of: stateIdentity) { _ in
            handleStateChange()
        }
        .background(
            AUCNotchEscapeMonitor(
                isEnabled: effectiveExpanded,
                onEscape: {
                    if canCollapseOnEscape {
                        isExpanded = false
                    }
                }
            )
            .frame(width: 0, height: 0)
        )
        .onAppear(perform: startIndeterminateProgress)
        .onDisappear {
            completedCollapseTask?.cancel()
        }
        .animation(DesignTokens.AnimationToken.barMorph, value: stateIdentity)
        .animation(DesignTokens.AnimationToken.spring, value: effectiveExpanded)
    }

    private var notchSurface: some View {
        Group {
            if effectiveExpanded {
                expandedNotchSurface
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                compactNotchCore
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
            if hovering, canExpandFromPointer {
                isExpanded = true
                focusFollowUpIfAvailable()
            } else if canCollapseOnHoverOut {
                isExpanded = false
            }
        }
        .onTapGesture {
            if shouldRender, canExpandFromPointer {
                isExpanded = true
                focusFollowUpIfAvailable()
            }
        }
    }

    private var expandedNotchSurface: some View {
        expandedSheet
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, expandedTopPadding)
            .background(
                AUCStatusNotchShape(bottomCornerRadius: expandedSurfaceCornerRadius)
                    .fill(Color.black)
            )
            .shadow(color: Color.black.opacity(0.24), radius: 14, y: 7)
            .frame(width: expandedSurfaceWidth, alignment: .top)
    }

    private var expandedTopPadding: CGFloat {
        if case .done = bar.state { return 6 }
        return 16
    }

    private var expandedBottomPadding: CGFloat {
        if case .done = bar.state { return 10 }
        return 20
    }

    private var expandedSurfaceCornerRadius: CGFloat {
        if case .done = bar.state { return 26 }
        return 34
    }

    private var compactNotchCore: some View {
        ZStack {
            AUCStatusNotchShape(bottomCornerRadius: 24)
                .fill(Color.black)
                .frame(width: compactStatusWidth, height: compactStatusHeight)
                .shadow(color: Color.black.opacity(0.20), radius: 8, y: 3)

            notchProgressHalo
                .frame(width: compactStatusWidth - 4, height: compactStatusHeight - 4)

            HStack(spacing: 0) {
                compactLeadingStatus
                    .frame(maxWidth: .infinity, alignment: .leading)

                Color.clear
                    .frame(width: notchSafeGap)

                compactTrailingStatus
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 22)
            .frame(width: compactStatusWidth, height: compactStatusHeight)
        }
        .frame(width: compactStatusWidth, height: compactStatusHeight, alignment: .top)
    }

    private var notchProgressHalo: some View {
        let isIndeterminate = isIndeterminateProgress
        let start = isIndeterminate ? indeterminatePhase : 0
        let end = isIndeterminate ? min(indeterminatePhase + 0.32, 1) : (compactProgress ?? 0)

        return AUCNotchProgressHaloShape(
            start: start,
            end: end
        )
        .stroke(
            compactTint.opacity(isIndeterminate || end > 0 ? 0.90 : 0),
            style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)
        )
        .shadow(color: compactTint.opacity(0.36), radius: 5)
        .animation(.easeOut(duration: 0.45), value: compactProgress)
    }

    private var compactLeadingStatus: some View {
        HStack(spacing: 9) {
            compactStatusIcon
            if shouldShowCompactStatusTitle {
                Text(compactStatusTitle)
                    .font(DesignTokens.Typography.body(13, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private var shouldShowCompactStatusTitle: Bool {
        if isAmbientLike { return false }
        if case .done = bar.state { return false }
        return true
    }

    private var compactTrailingStatus: some View {
        HStack(spacing: 9) {
            if isRunningLike {
                Text(compactStageLabel)
                    .font(DesignTokens.Typography.body(11.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.50))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            if isAmbientLike {
                ambientOrb
            } else {
                Text(compactTrailingText)
                    .font(DesignTokens.Typography.mono(11))
                    .foregroundStyle(compactTint.opacity(0.92))
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
    }

    private var ambientOrb: some View {
        AUCNotchCubeAssetMark(size: 20, opacity: 0.98)
    }

    private var compactStatusIcon: some View {
        Group {
            switch bar.state {
            case .done, .previewReady:
                Image(systemName: "checkmark")
            case .permissionRequired, .refused:
                Image(systemName: "exclamationmark")
            case .minimised, .idle:
                EmptyView()
            case .planned:
                Image(systemName: "list.bullet.clipboard")
            case .needsReview:
                Image(systemName: "exclamationmark.circle.fill")
            case .understanding, .running:
                AUCNotchCubeAssetMark(size: 20)
            }
        }
        .frame(width: 20, height: 20)
    }

    private var compactStatusTitle: String {
        switch bar.state {
        case .minimised, .idle:
            return "AUC"
        case .planned:
            return "Ready"
        case .needsReview:
            return "Review"
        case .understanding:
            return "Thinking"
        case .running:
            return "Working"
        case .permissionRequired:
            return "Permission"
        case .done:
            return "Done"
        case .previewReady:
            return "Ready"
        case .refused:
            return "Blocked"
        }
    }

    private var compactStageLabel: String {
        switch bar.state {
        case .understanding(let prompt):
            return prompt.isEmpty ? "Understanding" : prompt
        case .running(let stage, let total, let labels, let events):
            return latestActionLabel(events: events)
                ?? safeLabel(at: stage, in: labels)
                ?? "\(min(stage + 1, total))/\(max(total, 1))"
        default:
            return ""
        }
    }

    private var compactTrailingText: String {
        switch bar.state {
        case .minimised, .idle:
            return ""
        case .planned:
            return "queued"
        case .needsReview:
            return "attention"
        case .running(let stage, let total, _, let events):
            return "\(Int((progress(stage: stage, total: total, events: events) * 100).rounded()))%"
        case .permissionRequired:
            return "review"
        case .done(let summary):
            return String(format: "%.1fs", summary.elapsedSeconds)
        case .previewReady:
            return "open"
        case .refused:
            return "attention"
        case .understanding:
            return "..."
        }
    }

    @ViewBuilder
    private var expandedSheet: some View {
        VStack(alignment: .leading, spacing: expandedSheetSpacing) {
            switch bar.state {
            case .understanding(let prompt):
                runningSheet(
                    title: prompt,
                    stage: 0,
                    total: 1,
                    labels: ["Understanding"],
                    events: []
                )
            case .running(let stage, let total, let labels, let events):
                runningSheet(
                    title: bar.activeTaskThread?.title ?? latestTaskTitle,
                    stage: stage,
                    total: total,
                    labels: labels,
                    events: events
                )
            case .permissionRequired(let task, let event):
                permissionSheet(task: task, event: event)
            case .done(let summary):
                resultSheet(summary: summary)
            case .previewReady(let preview):
                previewSheet(preview)
            case .refused(let prompt, let reason):
                refusedSheet(prompt: prompt, reason: reason)
            case .minimised, .idle:
                ambientSheet(title: "AUC ready", status: "ready", message: "Press Ctrl-Space to start a new task.")
            case .planned(let task):
                ambientSheet(title: task.prompt, status: "planned", message: "Open the launcher to run or adjust this task.")
            case .needsReview(let task, let reason):
                ambientSheet(title: task.prompt, status: "review", message: humanReadable(reason))
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, expandedBottomPadding)
        .frame(width: expandedSurfaceWidth, alignment: .leading)
    }

    private var expandedSheetSpacing: CGFloat {
        if case .done = bar.state { return 6 }
        return 12
    }

    private func runningSheet(title: String, stage: Int, total: Int, labels: [String], events: [TaskEvent]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow(title: title.isEmpty ? "Working" : title, status: "\(Int((progress(stage: stage, total: total, events: events) * 100).rounded()))%")

            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(stageStates(stage: stage, labels: labels, events: events).enumerated()), id: \.offset) { index, state in
                    stepRow(index: index, currentStage: stage, state: state, events: events)
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))

            HStack(spacing: 10) {
                Text(latestActionLabel(events: events) ?? "Resolving...")
                    .font(DesignTokens.Typography.body(11.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.50))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)

                Button("Cancel") {
                    bar.cancel()
                }
                .buttonStyle(.plain)
                .font(DesignTokens.Typography.body(11.5, weight: .bold))
                .foregroundStyle(DesignTokens.Colors.warning)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(DesignTokens.Colors.warning.opacity(0.14), in: Capsule())

                detailsButton
            }
        }
    }

    private func permissionSheet(task: PreparedTask, event: TaskEvent) -> some View {
        let recipient = event.metadata["local.recipient"] ?? "recipient"
        let app = event.metadata["local.targetApp"] ?? "Messages"
        let body = event.metadata["local.messageBody"] ?? event.message

        return VStack(alignment: .leading, spacing: 12) {
            headerRow(title: "Permission needed", status: app)

            VStack(alignment: .leading, spacing: 6) {
                Text("Send to \(recipient)?")
                    .font(DesignTokens.Typography.body(18, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.90))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(body)
                    .font(DesignTokens.Typography.body(13))
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(4)
                    .textSelection(.enabled)
                Text(task.prompt)
                    .font(DesignTokens.Typography.body(10.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.34))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))

            HStack(spacing: 10) {
                Button("Cancel") {
                    bar.cancelPermission()
                }
                .buttonStyle(.plain)
                .font(DesignTokens.Typography.body(12, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.72))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.08), in: Capsule())

                Spacer(minLength: 0)

                detailsButton

                Button {
                    bar.confirmPermission()
                } label: {
                    Label("Send", systemImage: "checkmark")
                        .font(DesignTokens.Typography.body(12, weight: .bold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.black)
                .background(DesignTokens.Colors.success, in: Capsule())
            }
        }
    }

    private func resultSheet(summary: TaskRunSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if summary.succeeded {
                doneHeaderRow(summary: summary)
            } else {
                headerRow(title: resultTitle(summary), status: String(format: "%.1fs", summary.elapsedSeconds))
            }

            Text(resultLine(summary))
                .font(DesignTokens.Typography.body(13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.68))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(.top, summary.succeeded ? 0 : 2)

            followUpField

            if let artifact = summary.primaryArtifactPaths.first {
                HStack(spacing: 10) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DesignTokens.Colors.success)
                    Text(artifact.lastPathComponent)
                        .font(DesignTokens.Typography.mono(11))
                        .foregroundStyle(Color.white.opacity(0.58))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    Button("Reveal") {
                        onReveal(artifact)
                    }
                    .buttonStyle(.plain)
                    .font(DesignTokens.Typography.body(11, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.success)
                }
                .padding(10)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            }

            HStack {
                Spacer(minLength: 0)
                detailsButton
            }
            .padding(.top, -4)
        }
    }

    private func doneHeaderRow(summary: TaskRunSummary) -> some View {
        HStack(spacing: 0) {
            receiptStatusBadge
                .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear
                .frame(width: min(notchSafeGap, 300))

            Text(String(format: "%.1fs", summary.elapsedSeconds))
                .font(DesignTokens.Typography.mono(11))
                .foregroundStyle(Color.white.opacity(0.46))
                .monospacedDigit()
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityLabel("Completed")
    }

    private var receiptStatusBadge: some View {
        ZStack {
            Circle()
                .fill(DesignTokens.Colors.success.opacity(0.12))
                .frame(width: 24, height: 24)
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(DesignTokens.Colors.success)
        }
        .frame(width: 24, height: 24)
    }

    private func previewSheet(_ preview: ExtractionPreview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow(title: "CSV preview ready", status: "\(preview.rows.count)/\(preview.requestedCount)")
            Text("Open details to review and save the extracted rows.")
                .font(DesignTokens.Typography.body(13))
                .foregroundStyle(Color.white.opacity(0.58))
            HStack {
                Spacer()
                detailsButton
            }
        }
    }

    private func refusedSheet(prompt: String, reason: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow(title: "Needs attention", status: "blocked")
            Text(humanReadable(reason))
                .font(DesignTokens.Typography.body(13.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.62))
                .lineLimit(5)
                .textSelection(.enabled)
            HStack {
                Spacer()
                detailsButton
            }
        }
    }

    private func ambientSheet(title: String, status: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow(title: title, status: status)
            Text(message)
                .font(DesignTokens.Typography.body(13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.56))
                .lineLimit(3)
            HStack {
                Spacer()
                detailsButton
            }
        }
    }

    private var followUpField: some View {
        HStack(spacing: 9) {
            Image(systemName: "arrow.turn.down.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.primaryLight)

            TextField("Ask follow-up...", text: $followUpDraft)
                .textFieldStyle(.plain)
                .font(DesignTokens.Typography.body(12.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.86))
                .tint(DesignTokens.Colors.primaryLight)
                .focused($isFollowUpFocused)
                .onSubmit(submitFollowUp)

            Button(action: submitFollowUp) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.black)
            .background(DesignTokens.Colors.primary, in: Circle())
            .disabled(followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
        }
        .padding(.leading, 12)
        .padding(.trailing, 7)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(isFollowUpFocused ? DesignTokens.Colors.primary.opacity(0.50) : Color.white.opacity(0.08), lineWidth: 0.6)
        )
    }

    private func headerRow(title: String, status: String) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 9) {
                compactStatusIcon
                    .font(.system(size: 13, weight: .bold))

                Text(title)
                    .font(DesignTokens.Typography.body(16, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear
                .frame(width: notchSafeGap)

            Text(status)
                .font(DesignTokens.Typography.mono(11))
                .foregroundStyle(Color.white.opacity(0.46))
                .monospacedDigit()
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var detailsButton: some View {
        Button {
            onOpenPanel()
        } label: {
            Label("Details", systemImage: "arrow.up.right.square")
                .font(DesignTokens.Typography.body(11, weight: .bold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.white.opacity(0.72))
        .background(Color.white.opacity(0.08), in: Capsule())
    }

    private func stepRow(index: Int, currentStage: Int, state: TaskStageState, events: [TaskEvent]) -> some View {
        let effectiveStatus = status(for: index, currentStage: currentStage, state: state)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 9) {
                stepMarker(status: effectiveStatus)
                Text(humanStageLabel(state.label))
                    .font(DesignTokens.Typography.body(12, weight: effectiveStatus == .running ? .bold : .medium))
                    .foregroundStyle(rowColor(status: effectiveStatus))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            if let event = latestEvent(for: state.label, events: events), !event.message.isEmpty {
                Text(label(for: event))
                    .font(DesignTokens.Typography.body(10.5))
                    .foregroundStyle(Color.white.opacity(0.38))
                    .lineLimit(2)
                    .padding(.leading, 21)
            }
        }
    }

    private func stepMarker(status: TaskStageStatus) -> some View {
        ZStack {
            Circle()
                .stroke(markerStrokeColor(for: status), lineWidth: 1)
                .frame(width: 12, height: 12)
            if status == .passed {
                Circle().fill(DesignTokens.Colors.success).frame(width: 12, height: 12)
                Image(systemName: "checkmark")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(Color.black)
            } else if status == .failed {
                Circle().fill(DesignTokens.Colors.warning).frame(width: 12, height: 12)
            } else if status == .running {
                Circle().fill(DesignTokens.Colors.primary).frame(width: 6, height: 6)
            }
        }
    }

    private var latestTaskTitle: String {
        switch bar.state {
        case .understanding(let prompt):
            return prompt
        case .running(_, _, _, let events):
            return events.first?.message ?? "Working"
        case .permissionRequired(let task, _):
            return task.prompt
        case .done(let summary):
            return summary.prompt
        case .refused(let prompt, _):
            return prompt
        case .minimised, .idle, .planned, .needsReview, .previewReady:
            return "Working"
        }
    }

    private var compactTint: Color {
        switch bar.state {
        case .running:
            return Color(hex: "#4F8BFF")
        case .minimised, .idle, .planned:
            return DesignTokens.Colors.primaryLight
        case .done, .previewReady:
            return DesignTokens.Colors.success
        case .permissionRequired, .refused:
            return DesignTokens.Colors.warning
        default:
            return DesignTokens.Colors.primaryLight
        }
    }

    private var isRunningLike: Bool {
        switch bar.state {
        case .understanding, .running:
            return true
        default:
            return false
        }
    }

    private var isAmbientLike: Bool {
        switch bar.state {
        case .minimised, .idle:
            return true
        default:
            return false
        }
    }

    private var compactProgress: CGFloat? {
        switch bar.state {
        case .running(let stage, let total, _, let events):
            return progress(stage: stage, total: total, events: events)
        case .permissionRequired:
            return 0.78
        case .done, .previewReady, .refused:
            return nil
        case .understanding, .minimised, .idle, .planned, .needsReview:
            return nil
        }
    }

    private var isIndeterminateProgress: Bool {
        switch bar.state {
        case .understanding:
            return true
        case .running(_, _, _, let events):
            return (events.last?.progress ?? 0) <= 0
        default:
            return false
        }
    }

    private var canCollapseOnHoverOut: Bool {
        !forcesExpansion && !keepsExpansionUntilDismissed && !isFollowUpFocused
    }

    private var canExpandFromPointer: Bool {
        switch bar.state {
        case .minimised, .idle:
            return false
        default:
            return true
        }
    }

    private var canCollapseOnEscape: Bool {
        !forcesExpansion
    }

    private var canCollapseFromOutsideClick: Bool {
        !forcesExpansion
    }

    private var keepsExpansionUntilDismissed: Bool {
        switch bar.state {
        case .previewReady, .refused:
            return true
        default:
            return false
        }
    }

    private func handleStateChange() {
        followUpDraft = ""
        startIndeterminateProgress()
        completedCollapseTask?.cancel()
        if forcesExpansion {
            isExpanded = true
        } else if case .done = bar.state {
            isExpanded = true
            focusFollowUpIfAvailable()
            scheduleCompletedCollapse()
        } else if case .previewReady = bar.state {
            isExpanded = true
        } else if case .refused = bar.state {
            isExpanded = true
        } else if isRunningLike {
            isExpanded = false
        } else {
            isExpanded = false
        }
    }

    private func scheduleCompletedCollapse() {
        completedCollapseTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled else { return }
            if case .done = bar.state, !isHovering, !isFollowUpFocused {
                bar.dismissCompletionToIdle()
                isExpanded = false
            }
        }
    }

    private func collapseFromOutsideClick() {
        guard effectiveExpanded, canCollapseFromOutsideClick else { return }
        isFollowUpFocused = false
        isExpanded = false
    }

    private func focusFollowUpIfAvailable() {
        guard canFocusFollowUp else { return }
        NotificationCenter.default.post(name: .focusAucNotchWindow, object: nil)
        DispatchQueue.main.async {
            isFollowUpFocused = true
        }
    }

    private var canFocusFollowUp: Bool {
        if case .done(let summary) = bar.state {
            return summary.succeeded && !bar.shouldAutoDismissCurrentDone
        }
        return false
    }

    private func startIndeterminateProgress() {
        indeterminatePhase = 0
        withAnimation(.linear(duration: 1.18).repeatForever(autoreverses: false)) {
            indeterminatePhase = 0.68
        }
    }

    private func submitFollowUp() {
        let draft = followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.isEmpty else { return }
        bar.askFollowUp(draft: draft)
        bar.submitFollowUp()
        followUpDraft = ""
        isFollowUpFocused = false
    }

    private func progress(stage: Int, total: Int, events: [TaskEvent]) -> CGFloat {
        if let eventProgress = events.last?.progress, eventProgress > 0 {
            return CGFloat(min(max(eventProgress, 0), 1))
        }
        guard total > 0 else { return 0.08 }
        return CGFloat(stage + 1) / CGFloat(total)
    }

    private func safeLabel(at index: Int, in labels: [String]) -> String? {
        guard !labels.isEmpty else { return nil }
        return labels[min(max(index, 0), labels.count - 1)]
    }

    private func stageStates(stage: Int, labels: [String], events: [TaskEvent]) -> [TaskStageState] {
        let effectiveLabels = labels.isEmpty ? ["Working", "Verify result"] : labels
        return TaskStageState.states(labels: effectiveLabels, events: events)
    }

    private func status(for index: Int, currentStage: Int, state: TaskStageState) -> TaskStageStatus {
        if state.status != .pending { return state.status }
        if index < currentStage { return .passed }
        if index == currentStage { return .running }
        return .pending
    }

    private func latestActionLabel(events: [TaskEvent]) -> String? {
        guard let event = events.reversed().first(where: { event in
            switch event.kind {
            case .stageChanged, .answer, .confirmationRequired, .verificationFailed, .verificationPassed, .cancelled, .contextUpdated:
                return true
            case .progress:
                return !event.message.localizedCaseInsensitiveContains("Tool completed with local validation")
            case .log, .started, .completed:
                return false
            }
        }) else {
            return nil
        }
        return label(for: event)
    }

    private func latestEvent(for label: String, events: [TaskEvent]) -> TaskEvent? {
        events.reversed().first { event in
            guard let stage = event.stage else { return false }
            return stage.caseInsensitiveCompare(label) == .orderedSame
                || normalizedStage(stage) == normalizedStage(label)
        }
    }

    private func label(for event: TaskEvent) -> String {
        let trimmed = event.message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return event.stage.map { "\(humanStageLabel($0))..." } ?? "Working..."
        }
        let firstLine = trimmed.components(separatedBy: .newlines).first ?? trimmed
        return humanProgressLabel(firstLine, stage: event.stage)
    }

    private func stageTitle(stage: Int, total: Int, labels: [String]) -> String {
        guard stage < labels.count else { return "Working" }
        return "\(humanStageLabel(labels[stage]))..."
    }

    private func resultTitle(_ summary: TaskRunSummary) -> String {
        switch summary.verificationStatus {
        case .passed:
            return summary.primaryArtifactPaths.isEmpty ? "Completed" : "Completed with file saved"
        case .cancelled:
            return "Cancelled"
        case .failed, .notRun:
            return "Needs attention"
        }
    }

    private func resultLine(_ summary: TaskRunSummary) -> String {
        if summary.verificationStatus == .passed, let result = summary.resultMessage {
            return humanReadable(result)
        }
        if let error = summary.errorMessage {
            return humanReadable(error)
        }
        return humanReadable(summary.verifierMessage)
    }

    private func humanProgressLabel(_ message: String, stage: String?) -> String {
        let cleaned = humanReadable(message)
            .replacingOccurrences(of: "Tool completed with local validation", with: "Checked result")
            .replacingOccurrences(of: "Starting LLM tool planner workflow", with: "Starting task")
            .replacingOccurrences(of: "Completed LLM tool planner workflow", with: "Completed task")

        if cleaned.localizedCaseInsensitiveContains("stageChanged"), let stage {
            return "\(humanStageLabel(stage))..."
        }
        return cleaned.replacingOccurrences(
            of: "\\b[a-zA-Z]+(?:_[a-zA-Z0-9]+){1,}\\b",
            with: "step",
            options: .regularExpression
        )
    }

    private func humanStageLabel(_ label: String) -> String {
        switch label {
        case "context.resolveReference", "context_resolveReference":
            return "Use current context"
        case "document.verifyPdf", "document_verifyPdf":
            return "Check PDF"
        case "document.extractText", "document.extractPdfText", "document_extractText", "file.readText", "file_readText":
            return "Read document"
        case "document.summarize", "document_summarize":
            return "Write answer"
        case "document.queryPdfText", "document.queryText", "document_queryText":
            return "Answer from evidence"
        case "answer.respond", "answer_respond":
            return "Show answer"
        case "file.findLatest", "file_findLatest":
            return "Find latest file"
        case "file.importLocal", "file_importLocal":
            return "Import file"
        case "file.open", "file_open":
            return "Open file"
        case "file.search", "file_search":
            return "Find matching file"
        case "file.count", "file_count":
            return "Count files"
        case "file.stat", "file_stat":
            return "Check file"
        case "folder.list", "folder_list":
            return "List folder"
        case "browser.search", "browser_search":
            return "Search web"
        case "browser.extractLinks", "browser_extractLinks":
            return "Find links"
        case "browser.open", "browser_open":
            return "Open webpage"
        case "browser.download", "browser_download", "web.download", "web_download":
            return "Download file"
        case "app.open", "app_open":
            return "Open app"
        case "artifact.writeCsv", "artifact_writeCsv":
            return "Save CSV"
        case "message.prepareSend", "message_prepareSend":
            return "Prepare message"
        case "mail.prepareSend", "mail_prepareSend":
            return "Prepare email"
        case "contact.search", "contact_search":
            return "Find contact"
        case "document.convert", "document_convert":
            return "Convert document"
        case "archive.zip", "archive_zip":
            return "Create zip"
        case "verify_count":
            return "Verify count"
        case "verify_open":
            return "Verify opened"
        case "verify_result", "agent_verify":
            return "Verify result"
        case "agent_plan":
            return "Plan route"
        case "agent_execute":
            return "Run action"
        case "confirm_send":
            return "Confirm send"
        case "file.verifyExists", "file.verifyNonEmpty", "file_verifyExists", "file_verifyNonEmpty":
            return "Check saved file"
        default:
            break
        }

        let spaced = label
            .replacingOccurrences(of: "Intent + Plan", with: "Preparing a plan")
            .replacingOccurrences(of: "PlanningClarification", with: "Choosing details")
            .replacingOccurrences(of: "DryRun", with: "Checking changes")
            .replacingOccurrences(of: "dry_run", with: "checking changes")
            .replacingOccurrences(of: "Tool", with: "Action")
            .replacingOccurrences(of: "tool", with: "action")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(
                of: "([a-z0-9])([A-Z])",
                with: "$1 $2",
                options: .regularExpression
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !spaced.isEmpty else { return "Working" }
        return spaced.prefix(1).uppercased() + String(spaced.dropFirst())
    }

    private func normalizedStage(_ label: String) -> String {
        humanStageLabel(label)
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }

    private func rowColor(status: TaskStageStatus) -> Color {
        switch status {
        case .passed:
            return Color.white.opacity(0.76)
        case .running:
            return Color.white.opacity(0.90)
        case .failed:
            return DesignTokens.Colors.warning
        case .pending:
            return Color.white.opacity(0.34)
        }
    }

    private func markerStrokeColor(for status: TaskStageStatus) -> Color {
        switch status {
        case .failed:
            return DesignTokens.Colors.warning
        case .pending:
            return Color.white.opacity(0.20)
        case .running:
            return DesignTokens.Colors.primary
        case .passed:
            return DesignTokens.Colors.success
        }
    }

    private func humanReadable(_ text: String) -> String {
        text
            .replacingOccurrences(of: "PlanningClarification", with: "Needs review")
            .replacingOccurrences(of: "Intent + Plan", with: "Resolve request")
            .replacingOccurrences(of: "YOLO", with: "fast run")
            .replacingOccurrences(of: "tool_id", with: "tool")
            .replacingOccurrences(of: "toolID", with: "tool")
            .replacingOccurrences(of: "_", with: " ")
    }
}

private struct AUCNotchVisibleSurfaceSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        guard next != .zero else { return }
        value = next
    }
}

private struct AUCStatusNotchShape: Shape {
    var bottomCornerRadius: CGFloat

    var animatableData: CGFloat {
        get { bottomCornerRadius }
        set { bottomCornerRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(bottomCornerRadius, rect.height / 2, rect.width / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - radius),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

private struct AUCNotchOutsideClickCatcher: NSViewRepresentable {
    let isEnabled: Bool
    let visibleSurfaceSize: CGSize
    let onOutsideClick: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = OutsideClickView()
        view.isEnabled = isEnabled
        view.visibleSurfaceSize = visibleSurfaceSize
        view.onOutsideClick = onOutsideClick
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? OutsideClickView else { return }
        view.isEnabled = isEnabled
        view.visibleSurfaceSize = visibleSurfaceSize
        view.onOutsideClick = onOutsideClick
    }

    private final class OutsideClickView: NSView {
        var isEnabled = false
        var visibleSurfaceSize: CGSize = .zero
        var onOutsideClick: () -> Void = {}

        override var isFlipped: Bool { false }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard isEnabled else { return nil }
            guard !visibleSurfaceSize.equalTo(.zero) else { return self }

            let hitSlop: CGFloat = 8
            let surfaceRect = CGRect(
                x: bounds.midX - (visibleSurfaceSize.width / 2),
                y: bounds.maxY - visibleSurfaceSize.height,
                width: visibleSurfaceSize.width,
                height: visibleSurfaceSize.height
            ).insetBy(dx: -hitSlop, dy: -hitSlop)

            return surfaceRect.contains(point) ? nil : self
        }

        override func mouseDown(with event: NSEvent) {
            onOutsideClick()
        }

        override func rightMouseDown(with event: NSEvent) {
            onOutsideClick()
        }

        override func otherMouseDown(with event: NSEvent) {
            onOutsideClick()
        }
    }
}

private struct AUCNotchProgressHaloShape: Shape {
    var start: CGFloat
    var end: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(start, end) }
        set {
            start = newValue.first
            end = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: 1.8, dy: 1.8)
        let radius = min(insetRect.height / 2, insetRect.width / 2)
        var path = Path()
        path.move(to: CGPoint(x: insetRect.midX, y: insetRect.minY))
        path.addLine(to: CGPoint(x: insetRect.maxX - radius, y: insetRect.minY))
        path.addQuadCurve(
            to: CGPoint(x: insetRect.maxX, y: insetRect.midY),
            control: CGPoint(x: insetRect.maxX, y: insetRect.minY)
        )
        path.addQuadCurve(
            to: CGPoint(x: insetRect.maxX - radius, y: insetRect.maxY),
            control: CGPoint(x: insetRect.maxX, y: insetRect.maxY)
        )
        path.addLine(to: CGPoint(x: insetRect.minX + radius, y: insetRect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: insetRect.minX, y: insetRect.midY),
            control: CGPoint(x: insetRect.minX, y: insetRect.maxY)
        )
        path.addQuadCurve(
            to: CGPoint(x: insetRect.minX + radius, y: insetRect.minY),
            control: CGPoint(x: insetRect.minX, y: insetRect.minY)
        )
        path.addLine(to: CGPoint(x: insetRect.midX, y: insetRect.minY))
        return path.trimmedPath(
            from: max(0, min(start, 1)),
            to: max(0, min(end, 1))
        )
    }
}

private struct AUCNotchEscapeMonitor: NSViewRepresentable {
    let isEnabled: Bool
    let onEscape: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = KeyCatcherView()
        view.onEscape = onEscape
        view.isEnabled = isEnabled
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? KeyCatcherView else { return }
        view.onEscape = onEscape
        view.isEnabled = isEnabled
    }

    private final class KeyCatcherView: NSView {
        var onEscape: () -> Void = {}
        var isEnabled = false

        override var acceptsFirstResponder: Bool { true }

        override func keyDown(with event: NSEvent) {
            if isEnabled, event.keyCode == 53 {
                onEscape()
            } else {
                super.keyDown(with: event)
            }
        }
    }
}
