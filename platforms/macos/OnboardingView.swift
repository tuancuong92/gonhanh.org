import SwiftUI

// MARK: - Accessibility Permission

/// Helpers around the macOS Accessibility (TCC) grant.
///
/// Ad-hoc signed builds are tied to one exact binary, so after a rebuild or in-place update
/// System Settings can still show the toggle ON while `AXIsProcessTrusted()` is false.
enum AccessibilityPermission {
    private static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Whether the permission was ever observed as granted (or onboarding was completed,
    /// which implies it), so a `false` from `isTrusted` means "lost" rather than "never given".
    static var wasGrantedBefore: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: SettingsKey.permissionGranted)
            || defaults.bool(forKey: SettingsKey.hasCompletedOnboarding)
    }

    static func markGranted() {
        guard !UserDefaults.standard.bool(forKey: SettingsKey.permissionGranted) else { return }
        UserDefaults.standard.set(true, forKey: SettingsKey.permissionGranted)
    }

    static func openSettings() {
        NSWorkspace.shared.open(settingsURL)
    }

    /// Ask macOS to register (and prompt for) an entry for the current binary.
    static func requestPrompt() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(opts)
    }

    /// Drop the stale TCC entry (`tccutil reset`, no sudo), then register the current binary
    /// and open the Accessibility pane. `completion(false)` means tccutil failed; the UI then
    /// falls back to the manual remove/re-add instructions.
    static func reset(completion: @escaping (Bool) -> Void) {
        guard let bundleId = Bundle.main.bundleIdentifier else {
            NSLog("[Permission] missing bundle identifier, cannot reset")
            finishReset(succeeded: false, completion: completion)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            task.arguments = ["reset", "Accessibility", bundleId]
            var succeeded = false
            do {
                try task.run()
                task.waitUntilExit()
                succeeded = task.terminationStatus == 0
                if !succeeded {
                    NSLog("[Permission] tccutil exited with status \(task.terminationStatus)")
                }
            } catch {
                NSLog("[Permission] tccutil failed to run: \(error)")
            }
            DispatchQueue.main.async { finishReset(succeeded: succeeded, completion: completion) }
        }
    }

    private static func finishReset(succeeded: Bool, completion: (Bool) -> Void) {
        requestPrompt()
        openSettings()
        completion(succeeded)
    }
}

extension Notification.Name {
    static let accessibilityPermissionLost = Notification.Name("accessibilityPermissionLost")
    static let accessibilityPermissionRestored = Notification.Name("accessibilityPermissionRestored")
}

// MARK: - Onboarding

enum OnboardingStep {
    case welcome
    case permission
    /// Permission was granted before but is no longer valid (update/rebuild/revoked).
    case permissionLost
    case setup
    /// Permission is granted but the event tap could not be created; a relaunch is needed.
    case restartNeeded
}

struct OnboardingView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var step: OnboardingStep
    @State private var selectedMode: InputMode = .telex
    @State private var isResetting = false
    @State private var resetFailed = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(initialStep: OnboardingStep = .welcome) {
        _step = State(initialValue: initialStep)
    }

    /// Progress dots only for the first-run flow.
    private var stepIndex: Int? {
        switch step {
        case .welcome: 0
        case .permission: 1
        case .setup: 2
        case .permissionLost, .restartNeeded: nil
        }
    }

    private let totalSteps = 3

    var body: some View {
        VStack(spacing: 0) {
            content.frame(height: 320)
            Divider()
            footer
        }
        .frame(width: 440)
        .onReceive(timer) { _ in
            switch step {
            case .permission where AccessibilityPermission.isTrusted:
                AccessibilityPermission.markGranted()
                step = .setup
            case .permissionLost where AccessibilityPermission.isTrusted:
                AccessibilityPermission.markGranted()
                // MenuBar restarts the engine and closes this window for returning users.
                NotificationCenter.default.post(name: .accessibilityPermissionRestored, object: nil)
                if !UserDefaults.standard.bool(forKey: SettingsKey.hasCompletedOnboarding) {
                    step = .setup
                }
            default:
                break
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome: WelcomeStep()
        case .permission: PermissionStep(resetFailed: resetFailed)
        case .permissionLost: PermissionLostStep(resetFailed: resetFailed)
        case .setup: SetupStep(selectedMode: $selectedMode)
        case .restartNeeded: RestartStep()
        }
    }

    private var footer: some View {
        HStack {
            HStack(spacing: 6) {
                if let stepIndex {
                    ForEach(0 ..< totalSteps, id: \.self) { i in
                        Circle()
                            .fill(i == stepIndex ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: 6, height: 6)
                    }
                }
            }
            Spacer()
            if step == .permission {
                Button("Quay lại") { step = .welcome }
            }
            if step == .permission || step == .permissionLost {
                Button("Đặt lại quyền") { resetPermission() }
                    .disabled(isResetting)
            }
            primaryButton
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch step {
        case .welcome: Button("Tiếp tục") { step = .permission }.buttonStyle(.borderedProminent)
        case .permission, .permissionLost: Button("Mở Cài đặt") { AccessibilityPermission.openSettings() }.buttonStyle(.borderedProminent)
        case .setup: Button("Hoàn tất") { finish() }.buttonStyle(.borderedProminent)
        case .restartNeeded: Button("Khởi động lại") { restart() }.buttonStyle(.borderedProminent)
        }
    }

    private func resetPermission() {
        isResetting = true
        AccessibilityPermission.reset { succeeded in
            resetFailed = !succeeded
            isResetting = false
        }
    }

    private func restart() {
        let task = Process()
        task.launchPath = "/bin/sh"
        task.arguments = ["-c", "sleep 0.5 && open \"\(Bundle.main.bundlePath)\""]
        try? task.run()
        NSApp.terminate(nil)
    }

    private func finish() {
        // Use AppState for method (syncs to UserDefaults + RustBridge automatically)
        AppState.shared.setMethod(selectedMode)
        UserDefaults.standard.set(true, forKey: SettingsKey.hasCompletedOnboarding)
        // Close first: starting the engine may reopen this window on the restart step.
        NSApp.keyWindow?.close()
        NotificationCenter.default.post(name: .onboardingCompleted, object: nil)
    }
}

// MARK: - Steps

private struct WelcomeStep: View {
    var body: some View {
        StepLayout {
            Image(nsImage: AppMetadata.logo)
                .resizable()
                .frame(width: 80, height: 80)

            Text("Chào mừng đến với \(AppMetadata.name)")
                .font(.title2.bold())

            Text(AppMetadata.tagline)
                .foregroundStyle(.secondary)
        }
    }
}

private struct PermissionStep: View {
    let resetFailed: Bool

    var body: some View {
        StepLayout {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 40))
                .foregroundStyle(.orange)

            Text("Cấp quyền Accessibility")
                .font(.title2.bold())

            Text("Bật \(AppMetadata.name) trong System Settings để gõ tiếng Việt.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(alignment: .leading, spacing: 8) {
                Label("Mở Privacy & Security → Accessibility", systemImage: "1.circle.fill")
                Label("Bật công tắc bên cạnh \(AppMetadata.name)", systemImage: "2.circle.fill")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.top, 4)

            ResetHint(resetFailed: resetFailed)
        }
    }
}

private struct PermissionLostStep: View {
    let resetFailed: Bool

    var body: some View {
        StepLayout {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 40))
                .foregroundStyle(.orange)

            Text("Quyền Accessibility không còn hiệu lực")
                .font(.title2.bold())
                .multilineTextAlignment(.center)

            Text("Sau khi cập nhật hoặc cài lại, macOS không còn nhận quyền đã cấp, dù trong Cài đặt \(AppMetadata.name) vẫn có thể đang bật. Nhấn \"Đặt lại quyền\" rồi bật lại \(AppMetadata.name).")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .font(.callout)

            ResetHint(resetFailed: resetFailed)
        }
    }
}

/// Manual fallback when "Đặt lại quyền" is not enough (or tccutil failed).
private struct ResetHint: View {
    let resetFailed: Bool

    var body: some View {
        VStack(spacing: 4) {
            if resetFailed {
                Text("Không thể đặt lại tự động.")
                    .foregroundStyle(.red)
            }
            Text("Nếu vẫn không được: trong Privacy & Security → Accessibility, chọn \(AppMetadata.name), nhấn \"−\" để xóa, rồi thêm lại bằng \"+\" hoặc bật lại công tắc.")
                .foregroundStyle(.secondary)
        }
        .font(.caption)
        .multilineTextAlignment(.center)
        .padding(.top, 4)
    }
}

private struct RestartStep: View {
    var body: some View {
        StepLayout {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 40))
                .foregroundStyle(.green)

            Text("Đã cấp quyền")
                .font(.title2.bold())

            Text("Cần khởi động lại \(AppMetadata.name) để áp dụng. Nhấn \"Khởi động lại\".")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}

private struct SetupStep: View {
    @Binding var selectedMode: InputMode

    var body: some View {
        StepLayout {
            Image(systemName: "keyboard")
                .font(.system(size: 40))
                .foregroundStyle(.blue)

            Text("Chọn kiểu gõ")
                .font(.title2.bold())

            Text("Có thể thay đổi sau trong menu.")
                .foregroundStyle(.secondary)

            VStack(spacing: 8) {
                ForEach(InputMode.allCases, id: \.rawValue) { mode in
                    ModeOption(mode: mode, isSelected: selectedMode == mode) {
                        selectedMode = mode
                    }
                }
            }
            .frame(maxWidth: 260)
            .padding(.top, 8)
        }
    }
}

private struct ModeOption: View {
    let mode: InputMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.name)
                        .font(.headline)
                    Text(mode.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.4))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.1) : Color.secondary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.accentColor.opacity(0.5) : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Components

private struct StepLayout<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            content
            Spacer()
        }
        .padding(.horizontal, 40)
    }
}

// MARK: - Notification

extension Notification.Name {
    static let onboardingCompleted = Notification.Name("onboardingCompleted")
}
