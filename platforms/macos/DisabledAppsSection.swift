import AppKit
import SwiftUI

// MARK: - Disabled App Entry

struct DisabledAppEntry: Identifiable {
    let bundleId: String
    let displayName: String
    let icon: NSImage?
    let isInstalled: Bool

    var id: String { bundleId }

    /// Resolve display name and icon for a bundle ID, falling back to the bundle ID when uninstalled.
    static func resolve(bundleId: String) -> DisabledAppEntry {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            let rawName = FileManager.default.displayName(atPath: url.path)
            let name = rawName.hasSuffix(".app") ? String(rawName.dropLast(4)) : rawName
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            return DisabledAppEntry(bundleId: bundleId, displayName: name, icon: icon, isInstalled: true)
        }
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first {
            let name = running.localizedName ?? bundleId
            return DisabledAppEntry(bundleId: bundleId, displayName: name, icon: running.icon, isInstalled: true)
        }
        return DisabledAppEntry(bundleId: bundleId, displayName: bundleId, icon: nil, isInstalled: false)
    }
}

// MARK: - Disabled Apps Section

struct DisabledAppsSection: View {
    @ObservedObject var appState: AppState
    @State private var showAddApp = false

    private var sortedApps: [DisabledAppEntry] {
        appState.disabledApps
            .map { DisabledAppEntry.resolve(bundleId: $0) }
            .sorted { lhs, rhs in
                let cmp = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                return cmp == .orderedSame ? lhs.bundleId < rhs.bundleId : cmp == .orderedAscending
            }
    }

    private var excludedPickerBundleIds: Set<String> {
        var excluded = appState.disabledApps
        if let ownId = Bundle.main.bundleIdentifier {
            excluded.insert(ownId)
        }
        return excluded
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tắt Gõ Nhanh cho ứng dụng")
                        .font(.system(size: 13, weight: .medium))
                    Text("Luôn tắt khi dùng các ứng dụng này")
                        .font(.system(size: 11))
                        .foregroundColor(Color(NSColor.secondaryLabelColor))
                }
                Spacer()
                Button(action: { showAddApp = true }) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
                .help("Thêm ứng dụng")
            }

            if sortedApps.isEmpty {
                Divider().padding(.leading, 12)
                Text("Chưa có ứng dụng nào. Bấm ⊕ hoặc chọn \"Tắt Gõ Nhanh cho …\" trên menu thanh menubar")
                    .font(.system(size: 11))
                    .foregroundColor(Color(NSColor.secondaryLabelColor))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
            } else {
                ForEach(sortedApps) { entry in
                    Divider().padding(.leading, 12)
                    DisabledAppRow(entry: entry) {
                        appState.enableApp(entry.bundleId)
                    }
                }
            }
        }
        .cardBackground()
        .sheet(isPresented: $showAddApp) {
            AppPickerSheet(
                existingBundleIds: excludedPickerBundleIds,
                subtitle: "Chọn ứng dụng để tắt Gõ Nhanh"
            ) { bundleId in
                appState.disableApp(bundleId)
            }
        }
    }
}

// MARK: - Disabled App Row

struct DisabledAppRow: View {
    let entry: DisabledAppEntry
    let onRemove: () -> Void

    var body: some View {
        SettingsRow {
            HStack(spacing: 8) {
                Group {
                    if let icon = entry.icon {
                        Image(nsImage: icon).resizable()
                    } else {
                        Image(systemName: "app.dashed")
                            .font(.system(size: 14))
                            .foregroundColor(Color(NSColor.tertiaryLabelColor))
                    }
                }
                .frame(width: 20, height: 20)
                .cornerRadius(4)

                Text(entry.displayName)
                    .font(.system(size: 13))
                    .foregroundColor(entry.isInstalled ? Color(NSColor.labelColor) : Color(NSColor.secondaryLabelColor))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            DeleteButton(action: onRemove)
        }
    }
}
