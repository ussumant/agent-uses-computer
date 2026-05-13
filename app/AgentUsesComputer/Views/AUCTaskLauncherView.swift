import SwiftUI

struct AUCTaskLauncherView: View {
    enum Presentation {
        case palette
        case embedded
    }

    @Binding var searchText: String
    let records: [TaskRecord]
    let isBusy: Bool
    let submitTask: (String) -> Void
    let selectTask: (TaskRecord) -> Void
    let openSettings: () -> Void
    let close: () -> Void
    var presentation: Presentation = .palette
    @FocusState private var isSearchFocused: Bool

    private var topLevelRecords: [TaskRecord] {
        var groups: [String: [TaskRecord]] = [:]
        for record in records {
            let key = record.taskThreadID?.uuidString ?? record.id.uuidString
            groups[key, default: []].append(record)
        }

        return groups.values.compactMap { group in
            group.first { $0.isFollowUp != true } ?? group.first
        }
        .sorted { lhs, rhs in
            displayDate(for: lhs) > displayDate(for: rhs)
        }
    }

    private var visibleRecords: [TaskRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cutoff = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        let candidates = topLevelRecords.filter { record in
            guard displayDate(for: record) >= cutoff else { return false }
            guard !query.isEmpty else { return true }
            return record.prompt.localizedCaseInsensitiveContains(query)
                || record.displayTitle.localizedCaseInsensitiveContains(query)
                || record.displayThreadTitle.localizedCaseInsensitiveContains(query)
        }
        return Array(candidates.prefix(8))
    }

    private var newTaskPrompt: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func displayDate(for record: TaskRecord) -> Date {
        record.completedAt ?? record.startedAt ?? record.createdAt
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar

            if presentation == .palette {
                Divider()
                    .overlay(Color.white.opacity(0.08))
                    .padding(.top, 14)
            }

            Button {
                submitTask(newTaskPrompt)
            } label: {
                HStack(spacing: presentation == .embedded ? 10 : 14) {
                    Image(systemName: "plus")
                        .font(DesignTokens.Typography.body(presentation == .embedded ? 15 : 20, weight: .regular))
                        .frame(width: presentation == .embedded ? 18 : 24)
                    Text("New task")
                        .font(DesignTokens.Typography.body(presentation == .embedded ? 14.5 : 19, weight: .medium))
                    Spacer()
                    if isBusy {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .foregroundStyle(DesignTokens.Colors.n900)
                .frame(height: presentation == .embedded ? 40 : 56)
                .padding(.horizontal, presentation == .embedded ? 12 : 22)
                .background(DesignTokens.Colors.primaryDark, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
            }
            .buttonStyle(.plain)
            .disabled(newTaskPrompt.isEmpty || isBusy)
            .padding(.horizontal, presentation == .embedded ? 0 : 22)
            .padding(.top, presentation == .embedded ? 14 : 26)

            VStack(alignment: .leading, spacing: 0) {
                Text("Last 7 days")
                    .font(DesignTokens.Typography.body(13.5, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.n500)
                    .padding(.horizontal, presentation == .embedded ? 0 : 24)
                    .padding(.top, 16)
                    .padding(.bottom, 8)

                if visibleRecords.isEmpty {
                    Text(searchText.isEmpty ? "No tasks yet" : "No matching tasks")
                        .font(DesignTokens.Typography.body(13.5, weight: .medium))
                        .foregroundStyle(DesignTokens.Colors.n500)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, presentation == .embedded ? 0 : 24)
                        .padding(.vertical, 16)
                } else {
                    ForEach(visibleRecords) { record in
                        Button {
                            selectTask(record)
                        } label: {
                            TaskLauncherRow(record: record)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer(minLength: 16)

            if presentation == .palette {
                Divider()
                    .overlay(Color.white.opacity(0.08))

                HStack(spacing: 18) {
                    KeyHint(keys: "↑↓", label: "Navigate")
                    KeyHint(keys: "↵", label: "Select")
                    KeyHint(keys: "Esc", label: "Close")
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(DesignTokens.Colors.backgroundVoid.opacity(0.88))
            }
        }
        .frame(minHeight: 470)
        .background(containerBackground, in: RoundedRectangle(cornerRadius: containerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: containerRadius)
                .stroke(Color.white.opacity(presentation == .embedded ? 0 : 0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(presentation == .embedded ? 0 : 0.5), radius: presentation == .embedded ? 0 : 28, y: presentation == .embedded ? 0 : 18)
        .onAppear {
            isSearchFocused = true
        }
        .onExitCommand(perform: close)
    }

    private var containerRadius: CGFloat {
        presentation == .embedded ? 22 : 28
    }

    private var containerBackground: AnyShapeStyle {
        if presentation == .embedded {
            return AnyShapeStyle(Color.clear)
        }
        return AnyShapeStyle(DesignTokens.Colors.backgroundVoid.opacity(0.96))
    }

    private var searchBar: some View {
        HStack(spacing: presentation == .embedded ? 12 : 16) {
            Image(systemName: "magnifyingglass")
                .font(DesignTokens.Typography.body(presentation == .embedded ? 17 : 22, weight: .regular))
                .foregroundStyle(DesignTokens.Colors.n500)

            TextField("Search tasks...", text: $searchText)
                .textFieldStyle(.plain)
                .font(DesignTokens.Typography.body(presentation == .embedded ? 15.5 : 21, weight: .regular))
                .foregroundStyle(DesignTokens.Colors.n900)
                .tint(DesignTokens.Colors.primaryLight)
                .focused($isSearchFocused)
                .onSubmit {
                    submitTask(newTaskPrompt)
                }

            Button {
                submitTask(newTaskPrompt)
            } label: {
                Image(systemName: "plus")
                    .font(DesignTokens.Typography.body(presentation == .embedded ? 19 : 27, weight: .regular))
                    .frame(width: presentation == .embedded ? 34 : 56, height: presentation == .embedded ? 34 : 56)
                    .foregroundStyle(DesignTokens.Colors.n900)
                    .background(DesignTokens.Colors.primaryDark, in: Circle())
                    .shadow(color: DesignTokens.Colors.glowViolet, radius: presentation == .embedded ? 10 : 18)
            }
            .buttonStyle(.plain)
            .disabled(newTaskPrompt.isEmpty || isBusy)
            .help("Start new task")

            if presentation == .palette {
                Button(action: openSettings) {
                    Image(systemName: "chevron.down")
                        .font(DesignTokens.Typography.body(18, weight: .medium))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(DesignTokens.Colors.n500)
                .help("Settings")

                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(DesignTokens.Typography.body(18, weight: .regular))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(DesignTokens.Colors.n500)
                .help("Close")
            }
        }
        .padding(presentation == .embedded ? 10 : 18)
        .background(DesignTokens.Colors.n100.opacity(presentation == .embedded ? 0.66 : 0.72), in: RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
        .overlay {
            RoundedRectangle(cornerRadius: DesignTokens.Radius.sm)
                .stroke(isSearchFocused ? DesignTokens.Colors.primary.opacity(0.18) : Color.white.opacity(0.045), lineWidth: 0.6)
        }
        .padding(.horizontal, presentation == .embedded ? 0 : 22)
        .padding(.top, presentation == .embedded ? 0 : 20)
    }
}

private struct TaskLauncherRow: View {
    let record: TaskRecord

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 3) {
                Text(record.displayTitle)
                    .font(DesignTokens.Typography.body(14.5, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.n800)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let summary = record.summary, summary != record.displayTitle {
                    Text(summary)
                        .font(DesignTokens.Typography.body(11.5, weight: .medium))
                        .foregroundStyle(DesignTokens.Colors.n500)
                        .lineLimit(1)
                }
            }

            Text(record.status.rawValue)
                .font(DesignTokens.Typography.body(10.5, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.n500)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(DesignTokens.Colors.n100.opacity(0.001))
        )
    }

    private var statusColor: Color {
        switch record.status {
        case .completed:
            return DesignTokens.Colors.success
        case .running, .queued, .waitingPermission:
            return DesignTokens.Colors.warning
        case .failed, .cancelled:
            return DesignTokens.Colors.error
        }
    }
}

private struct KeyHint: View {
    let keys: String
    let label: String

    var body: some View {
        HStack(spacing: 7) {
            Text(keys)
                .font(DesignTokens.Typography.body(12, weight: .bold))
                .foregroundStyle(DesignTokens.Colors.n800)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(DesignTokens.Colors.n100, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
            Text(label)
                .font(DesignTokens.Typography.body(13, weight: .medium))
                .foregroundStyle(DesignTokens.Colors.n500)
        }
    }
}
