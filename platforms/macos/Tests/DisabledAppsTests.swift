@testable import GoNhanh
import XCTest

// MARK: - Disabled Apps Tests

final class DisabledAppsTests: XCTestCase {
    // MARK: - Settings Keys

    func testSettingsKeysMatchExpectedStrings() {
        XCTAssertEqual(SettingsKey.disabledApps, "gonhanh.disabledApps")
        XCTAssertEqual(SettingsKey.disabledAppsMigrated, "gonhanh.disabledAppsMigrated")
    }

    // MARK: - Engine Gate (RustBridge.effectiveEnabled)

    func testEffectiveEnabledTruthTable() {
        XCTAssertTrue(RustBridge.effectiveEnabled(requested: true, appBlocked: false))
        XCTAssertFalse(RustBridge.effectiveEnabled(requested: true, appBlocked: true))
        XCTAssertFalse(RustBridge.effectiveEnabled(requested: false, appBlocked: false))
        XCTAssertFalse(RustBridge.effectiveEnabled(requested: false, appBlocked: true))
    }

    func testEffectiveEnabledRespectsInputSourceGate() {
        XCTAssertFalse(RustBridge.effectiveEnabled(requested: true, appBlocked: false, inputSourceAllowed: false))
        XCTAssertFalse(RustBridge.effectiveEnabled(requested: true, appBlocked: true, inputSourceAllowed: false))
        XCTAssertFalse(RustBridge.effectiveEnabled(requested: false, appBlocked: false, inputSourceAllowed: false))
        XCTAssertFalse(RustBridge.effectiveEnabled(requested: false, appBlocked: true, inputSourceAllowed: false))
    }

    // MARK: - Migration from Legacy Per-App Profiles

    func testMigrateDefaultDisabledProfileRemovesProfileAndAddsApp() {
        let profiles = [
            "com.apple.Terminal": PerAppConfig(enabledState: -1),
        ]

        let result = DisabledAppsMigration.migrate(
            profiles: profiles,
            disabledApps: [],
            ownBundleId: "org.gonhanh.GoNhanh"
        )

        XCTAssertEqual(result.migratedCount, 1)
        XCTAssertEqual(result.disabledApps, ["com.apple.Terminal"])
        XCTAssertNil(result.profiles["com.apple.Terminal"])
    }

    func testMigrateCustomDelayDisabledProfileKeepsProfileAsAutoAndAddsApp() {
        let customProfile = PerAppConfig(enabledState: -1, delayPreset: DelayPreset.medium.rawValue, injectionOverride: -1)
        let profiles = [
            "com.microsoft.VSCode": customProfile,
        ]

        let result = DisabledAppsMigration.migrate(
            profiles: profiles,
            disabledApps: [],
            ownBundleId: "org.gonhanh.GoNhanh"
        )

        XCTAssertEqual(result.migratedCount, 1)
        XCTAssertEqual(result.disabledApps, ["com.microsoft.VSCode"])
        XCTAssertEqual(
            result.profiles["com.microsoft.VSCode"],
            PerAppConfig(enabledState: 0, delayPreset: DelayPreset.medium.rawValue, injectionOverride: -1)
        )
    }

    func testMigrateCustomInjectionDisabledProfileKeepsProfileAsAutoAndAddsApp() {
        let customProfile = PerAppConfig(
            enabledState: -1,
            delayPreset: 0,
            injectionOverride: InjectionOverride.charByChar.rawValue
        )
        let profiles = [
            "com.apple.Safari": customProfile,
        ]

        let result = DisabledAppsMigration.migrate(
            profiles: profiles,
            disabledApps: [],
            ownBundleId: "org.gonhanh.GoNhanh"
        )

        XCTAssertEqual(result.migratedCount, 1)
        XCTAssertEqual(result.disabledApps, ["com.apple.Safari"])
        XCTAssertEqual(
            result.profiles["com.apple.Safari"],
            PerAppConfig(enabledState: 0, delayPreset: 0, injectionOverride: InjectionOverride.charByChar.rawValue)
        )
    }

    func testMigrateKeepsEnabledAndAutoProfilesUnchanged() {
        let profiles = [
            "com.apple.Notes": PerAppConfig(enabledState: 1, delayPreset: 1, injectionOverride: -1),
            "com.apple.TextEdit": PerAppConfig(enabledState: 0, delayPreset: 0, injectionOverride: -1),
        ]

        let result = DisabledAppsMigration.migrate(
            profiles: profiles,
            disabledApps: ["com.existing.App"],
            ownBundleId: "org.gonhanh.GoNhanh"
        )

        XCTAssertEqual(result.migratedCount, 0)
        XCTAssertEqual(result.disabledApps, ["com.existing.App"])
        XCTAssertEqual(result.profiles, profiles)
    }

    func testMigrateMixedProfilesAndPreservesExistingDisabledApps() {
        let profiles = [
            "com.apple.Terminal": PerAppConfig(enabledState: -1),
            "com.microsoft.VSCode": PerAppConfig(enabledState: -1, delayPreset: 3, injectionOverride: -1),
            "com.apple.Notes": PerAppConfig(enabledState: 1, delayPreset: 0, injectionOverride: -1),
            "com.apple.Safari": PerAppConfig(enabledState: 0, delayPreset: 2, injectionOverride: InjectionOverride.charByChar.rawValue),
        ]

        let result = DisabledAppsMigration.migrate(
            profiles: profiles,
            disabledApps: ["com.already.Disabled"],
            ownBundleId: "org.gonhanh.GoNhanh"
        )

        XCTAssertEqual(result.migratedCount, 2)
        XCTAssertEqual(
            result.disabledApps,
            ["com.already.Disabled", "com.apple.Terminal", "com.microsoft.VSCode"]
        )
        XCTAssertNil(result.profiles["com.apple.Terminal"])
        XCTAssertEqual(
            result.profiles["com.microsoft.VSCode"],
            PerAppConfig(enabledState: 0, delayPreset: 3, injectionOverride: -1)
        )
        XCTAssertEqual(
            result.profiles["com.apple.Notes"],
            PerAppConfig(enabledState: 1, delayPreset: 0, injectionOverride: -1)
        )
        XCTAssertEqual(
            result.profiles["com.apple.Safari"],
            PerAppConfig(enabledState: 0, delayPreset: 2, injectionOverride: InjectionOverride.charByChar.rawValue)
        )
    }

    func testMigrateNeverDisablesOwnApp() {
        let ownBundleId = "org.gonhanh.GoNhanh"
        let profiles = [
            ownBundleId: PerAppConfig(enabledState: -1),
        ]

        let result = DisabledAppsMigration.migrate(
            profiles: profiles,
            disabledApps: [],
            ownBundleId: ownBundleId
        )

        XCTAssertFalse(result.disabledApps.contains(ownBundleId))
        XCTAssertNil(result.profiles[ownBundleId])
    }

    // MARK: - Spotlight Check Policy

    func testShouldCheckSpotlightPolicy() {
        XCTAssertTrue(PerAppModeManager.shouldCheckSpotlight(
            perAppModeEnabled: true,
            hasDisabledApps: false,
            advancedMode: false,
            disablePanelDetection: false
        ))
        XCTAssertTrue(PerAppModeManager.shouldCheckSpotlight(
            perAppModeEnabled: false,
            hasDisabledApps: true,
            advancedMode: false,
            disablePanelDetection: false
        ))
        XCTAssertFalse(PerAppModeManager.shouldCheckSpotlight(
            perAppModeEnabled: false,
            hasDisabledApps: false,
            advancedMode: false,
            disablePanelDetection: false
        ))
        XCTAssertFalse(PerAppModeManager.shouldCheckSpotlight(
            perAppModeEnabled: true,
            hasDisabledApps: true,
            advancedMode: true,
            disablePanelDetection: true
        ))
        XCTAssertTrue(PerAppModeManager.shouldCheckSpotlight(
            perAppModeEnabled: false,
            hasDisabledApps: true,
            advancedMode: false,
            disablePanelDetection: true
        ))
    }

    // MARK: - Per-App Priority Policy (disabledApps > profile > remembered > global)

    func testPolicyDisabledAppsBeatsProfileAndRemembered() {
        let action = PerAppEnabledPolicy.resolve(
            isDisabledApp: true,
            advancedMode: true,
            profileEnabledState: 1,
            perAppModeEnabled: true,
            rememberedMode: true
        )
        XCTAssertEqual(action, .appDisabled)
    }

    func testPolicyProfileOnBeatsRememberedOff() {
        let action = PerAppEnabledPolicy.resolve(
            isDisabledApp: false,
            advancedMode: true,
            profileEnabledState: 1,
            perAppModeEnabled: true,
            rememberedMode: false
        )
        XCTAssertEqual(action, .profileOverride(true))
    }

    func testPolicyProfileOffBeatsRememberedOn() {
        let action = PerAppEnabledPolicy.resolve(
            isDisabledApp: false,
            advancedMode: true,
            profileEnabledState: -1,
            perAppModeEnabled: true,
            rememberedMode: true
        )
        XCTAssertEqual(action, .profileOverride(false))
    }

    func testPolicyAutoProfileDefersToRememberedMode() {
        let action = PerAppEnabledPolicy.resolve(
            isDisabledApp: false,
            advancedMode: true,
            profileEnabledState: 0,
            perAppModeEnabled: true,
            rememberedMode: false
        )
        XCTAssertEqual(action, .restoreRemembered(false))
    }

    func testPolicyProfileIgnoredWhenAdvancedModeOff() {
        let action = PerAppEnabledPolicy.resolve(
            isDisabledApp: false,
            advancedMode: false,
            profileEnabledState: 1,
            perAppModeEnabled: true,
            rememberedMode: false
        )
        XCTAssertEqual(action, .restoreRemembered(false))
    }

    func testPolicyNewAppSavesRememberedWhenPerAppModeOn() {
        let action = PerAppEnabledPolicy.resolve(
            isDisabledApp: false,
            advancedMode: false,
            profileEnabledState: nil,
            perAppModeEnabled: true,
            rememberedMode: nil
        )
        XCTAssertEqual(action, .saveCurrentAsRemembered)
    }

    func testPolicyUsesGlobalWhenPerAppModeOff() {
        let action = PerAppEnabledPolicy.resolve(
            isDisabledApp: false,
            advancedMode: false,
            profileEnabledState: nil,
            perAppModeEnabled: false,
            rememberedMode: false
        )
        XCTAssertEqual(action, .useGlobalState)
    }

    // MARK: - Active App Tracker

    func testActiveAppTrackerPreservesPanelAndClearsUnknownForeground() {
        var tracker = ActiveAppTracker()

        // Untracked falls back to frontmost application
        XCTAssertEqual(tracker.resolvedBundleId { "com.apple.Safari" }, "com.apple.Safari")

        // Active special panel app takes precedence over background frontmost fallback
        tracker.activate(bundleId: "com.apple.Spotlight")
        XCTAssertEqual(tracker.currentBundleId, "com.apple.Spotlight")
        XCTAssertEqual(tracker.resolvedBundleId { "com.apple.Safari" }, "com.apple.Spotlight")

        // Foreground process without bundle ID clears stale ID and does not fall back
        tracker.activate(bundleId: nil)
        XCTAssertEqual(tracker.state, .unknown)
        XCTAssertNil(tracker.currentBundleId)
        XCTAssertNil(tracker.resolvedBundleId { "com.apple.Spotlight" })

        // Empty bundle ID is treated as unknown foreground process
        tracker.activate(bundleId: "")
        XCTAssertEqual(tracker.state, .unknown)
        XCTAssertNil(tracker.currentBundleId)
    }

    // MARK: - Menubar Status Icon Priority

    func testStatusBarIconPriorityOrder() {
        // 1. Secure Input beats disabled app and non-Latin input source
        XCTAssertEqual(
            StatusBarIconPresentation.iconState(
                showSecureInputWarning: true,
                isCurrentAppDisabled: true,
                inputSourceAllowed: false,
                inputSourceDisplayChar: "あ",
                isEnabled: true
            ),
            .secureInput
        )

        // 2. Disabled app shows "E" even with Japanese/non-ABC input source
        XCTAssertEqual(
            StatusBarIconPresentation.iconState(
                showSecureInputWarning: false,
                isCurrentAppDisabled: true,
                inputSourceAllowed: false,
                inputSourceDisplayChar: "あ",
                isEnabled: true
            ),
            .text("E")
        )

        // 3. Non-disabled app with Japanese input source shows "あ"
        XCTAssertEqual(
            StatusBarIconPresentation.iconState(
                showSecureInputWarning: false,
                isCurrentAppDisabled: false,
                inputSourceAllowed: false,
                inputSourceDisplayChar: "あ",
                isEnabled: true
            ),
            .text("あ")
        )

        // 4. Non-disabled app with ABC input source shows "V" / "E" by isEnabled
        XCTAssertEqual(
            StatusBarIconPresentation.iconState(
                showSecureInputWarning: false,
                isCurrentAppDisabled: false,
                inputSourceAllowed: true,
                inputSourceDisplayChar: "V",
                isEnabled: true
            ),
            .text("V")
        )
        XCTAssertEqual(
            StatusBarIconPresentation.iconState(
                showSecureInputWarning: false,
                isCurrentAppDisabled: false,
                inputSourceAllowed: true,
                inputSourceDisplayChar: "V",
                isEnabled: false
            ),
            .text("E")
        )
    }

    // MARK: - Blocked App Early Passthrough & Modifier Reset (R2-4, R3-2)

    func testShouldPassthroughForAppBlockedRespectsShortcutRecording() {
        XCTAssertTrue(RustBridge.shouldPassthroughForAppBlocked(isAppBlocked: true, isRecordingShortcut: false))
        XCTAssertFalse(RustBridge.shouldPassthroughForAppBlocked(isAppBlocked: true, isRecordingShortcut: true))
        XCTAssertFalse(RustBridge.shouldPassthroughForAppBlocked(isAppBlocked: false, isRecordingShortcut: false))
        XCTAssertFalse(RustBridge.shouldPassthroughForAppBlocked(isAppBlocked: false, isRecordingShortcut: true))
    }

    func testModifierChordTrackerResetPreventsStalePeakAfterBlockedApp() {
        let ctrl = CGEventFlags.maskControl
        let shift = CGEventFlags.maskShift
        let ctrlShift = CGEventFlags([.maskControl, .maskShift])
        var tracker = ModifierChordTracker()

        // Start Ctrl+Shift in unblocked app A
        XCTAssertNil(tracker.modifiersChanged(to: ctrl))
        XCTAssertNil(tracker.modifiersChanged(to: ctrlShift))

        // Enter blocked app B while modifiers are held -> resets peak and invalidates
        tracker.reset(modifiersHeld: ctrlShift)

        // Modifiers are released inside blocked app B (skipped by passthrough), then return to A with none held
        tracker.reset(modifiersHeld: [])

        // Tapping Shift alone in A must report only Shift, not stale Ctrl+Shift peak
        XCTAssertNil(tracker.modifiersChanged(to: shift))
        XCTAssertEqual(tracker.modifiersChanged(to: []), shift)
    }

    func testModifierChordTrackerResetWithHeldModifiersInvalidatesCrossBoundaryChord() {
        let ctrl = CGEventFlags.maskControl
        let ctrlShift = CGEventFlags([.maskControl, .maskShift])
        let ctrlShiftCmd = CGEventFlags([.maskControl, .maskShift, .maskCommand])
        var tracker = ModifierChordTracker()

        // Cross blocked→unblocked boundary while modifiers are held
        tracker.reset(modifiersHeld: ctrlShiftCmd)
        XCTAssertNil(tracker.modifiersChanged(to: ctrlShift))
        XCTAssertNil(tracker.modifiersChanged(to: ctrl))
        XCTAssertNil(tracker.modifiersChanged(to: []))

        // Next clean Ctrl+Shift chord in unblocked app works normally
        XCTAssertNil(tracker.modifiersChanged(to: ctrl))
        XCTAssertNil(tracker.modifiersChanged(to: ctrlShift))
        XCTAssertEqual(tracker.modifiersChanged(to: []), ctrlShift)
    }
}
