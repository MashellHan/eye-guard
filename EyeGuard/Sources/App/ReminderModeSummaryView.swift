import SwiftUI

/// Read-only table showing behavior per break type for the selected mode.
/// Displayed in PreferencesView when mode != Custom.
struct ReminderModeSummaryView: View {

    let mode: ReminderMode

    private var profile: ReminderModeProfile {
        mode.profile()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Mode description
            HStack(spacing: 8) {
                Image(systemName: mode.iconName)
                    .foregroundStyle(modeColor)
                    .font(.title3)
                Text(mode.description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            // Behavior table
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                // Header row
                GridRow {
                    Text(L("reminder.column.break_type"))
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                    Text(L("reminder.column.notification"))
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                    Text(L("reminder.column.dismiss"))
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                }

                Divider()

                behaviorRow(L("reminder.row.micro"), behavior: profile.microBreak)
                behaviorRow(L("reminder.row.macro"), behavior: profile.macroBreak)
                behaviorRow(L("reminder.row.mandatory"), behavior: profile.mandatoryBreak)
            }

            // Escalation strategy
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(L("reminder.escalation_format", escalationLabel))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.3))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Helpers

    private func behaviorRow(_ label: String, behavior: BreakBehavior) -> some View {
        GridRow {
            Text(label)
                .font(.caption)

            HStack(spacing: 4) {
                Image(systemName: tierIcon(behavior.entryTier))
                    .font(.caption2)
                    .foregroundStyle(tierColor(behavior.entryTier))
                Text(behavior.entryTier.displayName)
                    .font(.caption)
            }

            Text(behavior.dismissPolicy.displayName)
                .font(.caption)
                .foregroundStyle(dismissColor(behavior.dismissPolicy))
        }
    }

    private var escalationLabel: String {
        switch profile.escalationStrategy {
        case .direct:
            return L("reminder.escalation.direct")
        case .tiered(let t1, let t2):
            return L("reminder.escalation.tiered_format", Int(t1 / 60), Int(t2 / 60))
        }
    }

    private var modeColor: Color {
        switch mode {
        case .gentle:     return .green
        case .aggressive: return .orange
        case .strict:     return .red
        case .custom:     return .blue
        }
    }

    private func tierIcon(_ tier: NotificationTier) -> String {
        switch tier {
        case .system:     return "bell"
        case .floating:   return "macwindow"
        case .fullScreen: return "rectangle.fill"
        }
    }

    private func tierColor(_ tier: NotificationTier) -> Color {
        switch tier {
        case .system:     return .green
        case .floating:   return .orange
        case .fullScreen: return .red
        }
    }

    private func dismissColor(_ policy: DismissPolicy) -> Color {
        switch policy {
        case .skippable:    return .green
        case .postponeOnly: return .orange
        case .mandatory:    return .red
        }
    }
}
