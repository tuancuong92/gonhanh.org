import SwiftUI

// MARK: - Per-App Profile Model

struct PerAppConfig: Codable, Equatable {
    var enabledState: Int = 0 // 0=auto, 1=on, -1=off
    var delayPreset: Int = 0
    var injectionOverride: Int = -1

    /// Create config pre-filled from system-detected defaults for this app
    static func fromDetected(bundleId: String) -> PerAppConfig {
        guard let info = getDetectedDefault(for: bundleId) else { return PerAppConfig() }
        return PerAppConfig(
            delayPreset: DelayPreset.closest(to: info.delays).rawValue,
            injectionOverride: InjectionOverride.from(detectedMethod: info.method).rawValue
        )
    }
}

// MARK: - Delay Preset

enum DelayPreset: Int, CaseIterable {
    case none = 0
    case low = 1
    case medium = 2
    case high = 3
    case veryHigh = 4

    var name: String {
        switch self {
        case .none: "Không"
        case .low: "Thấp"
        case .medium: "Vừa"
        case .high: "Cao"
        case .veryHigh: "Rất cao"
        }
    }

    /// Delay tuple: (backspace µs, wait µs, text µs) — matches detectMethod() values
    var delays: (UInt32, UInt32, UInt32) {
        switch self {
        case .none: (200, 800, 500) // fast default
        case .low: (1000, 3000, 1500)
        case .medium: (3000, 8000, 3000) // slow/Electron
        case .high: (8000, 25000, 8000)
        case .veryHigh: (12000, 25000, 12000)
        }
    }

    /// Find closest preset matching a delay tuple (by wait µs)
    static func closest(to delays: (UInt32, UInt32, UInt32)) -> DelayPreset {
        let wait = delays.1
        return allCases.min(by: {
            abs(Int($0.delays.1) - Int(wait)) < abs(Int($1.delays.1) - Int(wait))
        }) ?? .none
    }

    var color: Color {
        switch self {
        case .none: .blue
        case .low: .green
        case .medium: .orange
        case .high: Color(NSColor.systemRed)
        case .veryHigh: .purple
        }
    }
}

// MARK: - Injection Override (Kiểu inject)

/// User-facing injection method options (subset of internal InjectionMethod)
enum InjectionOverride: Int, CaseIterable {
    case auto = -1
    case fast = 0
    case slow = 1
    case charByChar = 2
    case selection = 3
    case emptyCharPrefix = 4

    var name: String {
        switch self {
        case .auto: "Tự động"
        case .fast: "Fast"
        case .slow: "Slow"
        case .charByChar: "Char-by-char"
        case .selection: "Selection"
        case .emptyCharPrefix: "Empty char"
        }
    }

    var subtitle: String {
        switch self {
        case .auto: "Để hệ thống chọn"
        case .fast: "Mặc định, backspace + text"
        case .slow: "Delay cao hơn cho Electron"
        case .charByChar: "Gõ từng ký tự, Safari/GDocs"
        case .selection: "Select + replace, combo box"
        case .emptyCharPrefix: "Phá autocomplete trình duyệt"
        }
    }

    /// Find override matching a detected method name string
    static func from(detectedMethod: String) -> InjectionOverride {
        allCases.first(where: { $0.internalMethodName == detectedMethod }) ?? .auto
    }

    /// Map to internal InjectionMethod string for RustBridge
    var internalMethodName: String {
        switch self {
        case .auto: "auto"
        case .fast: "fast"
        case .slow: "slow"
        case .charByChar: "charByChar"
        case .selection: "selection"
        case .emptyCharPrefix: "emptyCharPrefix"
        }
    }
}

// MARK: - Disabled Apps Migration

struct DisabledAppsMigrationResult: Equatable {
    let profiles: [String: PerAppConfig]
    let disabledApps: Set<String>
    let migratedCount: Int
}

enum DisabledAppsMigration {
    /// Migrate legacy per-app profiles with `enabledState == -1` into `disabledApps`.
    /// Profiles matching default `PerAppConfig()` delay/injection values are removed;
    /// profiles with custom delay/injection overrides are kept with `enabledState = 0`.
    /// Own app bundle ID is never added to `disabledApps`.
    static func migrate(
        profiles: [String: PerAppConfig],
        disabledApps: Set<String>,
        ownBundleId: String? = Bundle.main.bundleIdentifier
    ) -> DisabledAppsMigrationResult {
        let defaults = PerAppConfig()
        var newProfiles = profiles
        var newDisabledApps = disabledApps
        var migratedCount = 0

        for (bundleId, profile) in profiles where profile.enabledState == -1 {
            if bundleId != ownBundleId {
                newDisabledApps.insert(bundleId)
            }
            let hasCustomizations = profile.delayPreset != defaults.delayPreset
                || profile.injectionOverride != defaults.injectionOverride
            if hasCustomizations {
                var updated = profile
                updated.enabledState = 0
                newProfiles[bundleId] = updated
            } else {
                newProfiles.removeValue(forKey: bundleId)
            }
            migratedCount += 1
        }

        return DisabledAppsMigrationResult(
            profiles: newProfiles,
            disabledApps: newDisabledApps,
            migratedCount: migratedCount
        )
    }
}
