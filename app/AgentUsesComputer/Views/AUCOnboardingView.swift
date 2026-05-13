import AVFoundation
import SwiftUI

struct AUCOnboardingView: View {
    @ObservedObject var model: AgentPanelModel
    var onFinish: () -> Void

    @State private var step: OnboardingStep = .welcome
    @State private var manualKey = ""
    @State private var audioPlayer: AVAudioPlayer?

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                progress
                    .padding(.horizontal, 28)
                    .padding(.top, 24)

                Group {
                    switch step {
                    case .welcome:
                        welcomeStep
                    case .openAI:
                        openAIStep
                    case .permissions:
                        permissionsStep
                    case .launcher:
                        launcherStep
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity.combined(with: .scale(scale: 0.985)))
            }
        }
        .frame(width: 660, height: 540)
        .foregroundStyle(DesignTokens.Colors.n900)
        .onAppear {
            playWelcomeSound()
            model.refreshOpenAISettingsStatus()
        }
    }

    private var background: some View {
        ZStack {
            DesignTokens.Colors.backgroundVoid
            LinearGradient(
                colors: [
                    DesignTokens.Colors.primary.opacity(0.18),
                    DesignTokens.Colors.backgroundElevated.opacity(0.76),
                    DesignTokens.Colors.backgroundVoid
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(DesignTokens.Colors.primary.opacity(0.22))
                .frame(width: 260, height: 260)
                .blur(radius: 80)
                .offset(x: 210, y: -180)
        }
    }

    private var progress: some View {
        HStack(spacing: 8) {
            ForEach(OnboardingStep.allCases, id: \.self) { item in
                Capsule()
                    .fill(item.rawValue <= step.rawValue ? DesignTokens.Colors.primary : DesignTokens.Colors.borderMedium)
                    .frame(width: item == step ? 34 : 9, height: 6)
                    .animation(.spring(response: 0.28, dampingFraction: 0.86), value: step)
            }
            Spacer()
            Text("auc setup")
                .font(DesignTokens.Typography.body(12, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.n500)
        }
    }

    private var welcomeStep: some View {
        VStack(spacing: 22) {
            Spacer()
            mark
            VStack(spacing: 8) {
                Text("AUC")
                    .font(DesignTokens.Typography.body(42, weight: .bold))
                Text("Run tasks from anywhere on your Mac.")
                    .font(DesignTokens.Typography.body(17, weight: .medium))
                    .foregroundStyle(DesignTokens.Colors.n600)
            }
            Button {
                advance(to: .openAI)
            } label: {
                Label("Get started", systemImage: "arrow.right")
            }
            .buttonStyle(OnboardingPrimaryButtonStyle())
            Spacer()
        }
        .padding(36)
    }

    private var openAIStep: some View {
        VStack(spacing: 22) {
            Spacer()
            OnboardingGlassCard(systemImage: "key.horizontal", title: "OpenAI ready") {
                VStack(spacing: 16) {
                    statusRow
                    if !model.hasOpenAIAPIKey {
                        SecureField("Paste OpenAI API key", text: $manualKey)
                            .textFieldStyle(.plain)
                            .font(DesignTokens.Typography.body(14, weight: .medium))
                            .foregroundStyle(DesignTokens.Colors.n900)
                            .tint(DesignTokens.Colors.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(DesignTokens.Colors.backgroundSurface.opacity(0.68), in: RoundedRectangle(cornerRadius: 12))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(DesignTokens.Colors.borderMedium, lineWidth: 0.5)
                            }
                    }
                }
            }
            HStack(spacing: 10) {
                if !model.hasOpenAIAPIKey && !model.isDemoKeyActive {
                    Button("Skip for now") {
                        advance(to: .launcher)
                    }
                    .buttonStyle(OnboardingSecondaryButtonStyle())
                }
                Button(model.hasOpenAIAPIKey ? "Continue" : "Save key") {
                    saveKeyOrContinue()
                }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .disabled(!model.hasOpenAIAPIKey && manualKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Spacer()
        }
        .padding(36)
    }

    private var statusRow: some View {
        HStack(spacing: 14) {
            Image(systemName: model.hasOpenAIAPIKey ? "checkmark.seal.fill" : "key.fill")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(model.hasOpenAIAPIKey ? DesignTokens.Colors.success : DesignTokens.Colors.warning)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.openAIOnboardingStatusTitle)
                    .font(DesignTokens.Typography.body(16, weight: .bold))
                Text(model.openAIOnboardingStatusDetail)
                    .font(DesignTokens.Typography.body(13, weight: .medium))
                    .foregroundStyle(DesignTokens.Colors.n600)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private var launcherStep: some View {
        VStack(spacing: 22) {
            Spacer()
            OnboardingGlassCard(systemImage: "command", title: "Start with the launcher") {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        Keycap("⌃")
                        Text("+")
                            .font(DesignTokens.Typography.body(18, weight: .semibold))
                            .foregroundStyle(DesignTokens.Colors.n500)
                        Keycap("Space")
                    }
                    Text("AUC lives in your notch. Move to the notch or press Ctrl-Space, type a task, then follow up in place.")
                        .font(DesignTokens.Typography.body(17, weight: .medium))
                        .foregroundStyle(DesignTokens.Colors.n700)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                model.completeOnboarding()
                onFinish()
            } label: {
                Label("Show notch", systemImage: "sparkle.magnifyingglass")
            }
            .buttonStyle(OnboardingPrimaryButtonStyle())
            Spacer()
        }
        .padding(36)
    }

    private var mark: some View {
        AUCChromeCubeMark(size: 122, spinDuration: 34, glowOpacity: 0.24)
    }

    private func saveKeyOrContinue() {
        if model.hasOpenAIAPIKey {
            advance(to: .launcher)
            return
        }
        model.saveOpenAIAPIKeyFromOnboarding(manualKey)
        if model.hasOpenAIAPIKey {
            manualKey = ""
            advance(to: .permissions)
        }
    }

    private var permissionsStep: some View {
        VStack(spacing: 18) {
            Spacer()
            OnboardingGlassCard(systemImage: "hand.raised.fill", title: "Allow Mac actions") {
                VStack(alignment: .leading, spacing: 14) {
                    Text("AUC can ask macOS for the access its tools need. Sends, writes, shell, AppleScript, and UI actions still require your confirmation before they run.")
                        .font(DesignTokens.Typography.body(14, weight: .medium))
                        .foregroundStyle(DesignTokens.Colors.n600)
                        .fixedSize(horizontal: false, vertical: true)

                    PermissionFlowListView(flows: model.orderedPermissionFlows)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                Button("App Control") { model.requestAutomationPermission() }
                    .buttonStyle(OnboardingSecondaryButtonStyle())
                Button("Contacts") { model.requestContactsPermission() }
                    .buttonStyle(OnboardingSecondaryButtonStyle())
                Button("Computer Use") { model.requestAccessibilityPermission() }
                    .buttonStyle(OnboardingSecondaryButtonStyle())
                Button("Screen Recording") { model.requestScreenRecordingPermission() }
                    .buttonStyle(OnboardingSecondaryButtonStyle())
            }

            HStack(spacing: 10) {
                Button("Skip for now") {
                    model.skipOptionalPermissions()
                    advance(to: .launcher)
                }
                .buttonStyle(OnboardingSecondaryButtonStyle())

                Button {
                    advance(to: .launcher)
                } label: {
                    Label("Continue", systemImage: "arrow.right")
                }
                .buttonStyle(OnboardingPrimaryButtonStyle())
            }
            Spacer()
        }
        .padding(34)
    }

    private func advance(to next: OnboardingStep) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            step = next
        }
    }

    private func playWelcomeSound() {
        guard let url = Bundle.main.url(forResource: "AUCWelcome", withExtension: "m4a") ??
            Bundle.main.url(forResource: "BoringNotch-boring", withExtension: "m4a") else {
            return
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.volume = 0.30
            player.prepareToPlay()
            player.play()
            audioPlayer = player
        } catch {
            audioPlayer = nil
        }
    }
}

private enum OnboardingStep: Int, CaseIterable {
    case welcome
    case openAI
    case permissions
    case launcher
}

private struct OnboardingGlassCard<Content: View>: View {
    let systemImage: String
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.primaryLight)
                    .frame(width: 40, height: 40)
                    .background(DesignTokens.Colors.primary.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
                Text(title)
                    .font(DesignTokens.Typography.body(24, weight: .bold))
                Spacer()
            }
            content
        }
        .padding(24)
        .frame(maxWidth: 470)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 24)
                    .fill(DesignTokens.Colors.backgroundElevated.opacity(0.56))
            }
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .stroke(DesignTokens.Colors.borderMedium, lineWidth: 0.6)
        }
        .shadow(color: .black.opacity(0.24), radius: 24, y: 18)
    }
}

private struct Keycap: View {
    let label: String

    init(_ label: String) {
        self.label = label
    }

    var body: some View {
        Text(label)
            .font(DesignTokens.Typography.mono(label == "Space" ? 16 : 19))
            .foregroundStyle(DesignTokens.Colors.n900)
            .padding(.horizontal, label == "Space" ? 18 : 12)
            .frame(height: 40)
            .background(DesignTokens.Colors.backgroundSurface.opacity(0.82), in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(DesignTokens.Colors.primary.opacity(0.32), lineWidth: 0.7)
            }
    }
}

private struct OnboardingPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DesignTokens.Typography.body(14, weight: .bold))
            .foregroundStyle(DesignTokens.Colors.n900)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(
                Capsule()
                    .fill(DesignTokens.Colors.primary.opacity(configuration.isPressed ? 0.78 : 1))
            )
            .shadow(color: DesignTokens.Colors.glowViolet, radius: configuration.isPressed ? 8 : 16)
    }
}

private struct OnboardingSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DesignTokens.Typography.body(14, weight: .semibold))
            .foregroundStyle(DesignTokens.Colors.n700)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(DesignTokens.Colors.backgroundSurface.opacity(configuration.isPressed ? 0.48 : 0.72), in: Capsule())
            .overlay {
                Capsule().stroke(DesignTokens.Colors.borderMedium, lineWidth: 0.6)
            }
    }
}
