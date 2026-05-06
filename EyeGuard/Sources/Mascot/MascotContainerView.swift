import SwiftUI

/// Container view combining the mascot character with a speech bubble.
///
/// Manages the `MascotViewModel` lifecycle, applies breathing scale,
/// and hosts the speech bubble above the mascot.
/// Wires break events from the scheduler to mascot state transitions.
///
/// State synchronization logic extracted to `MascotStateSync` in v2.1.
struct MascotContainerView: View {
    /// View model driving all rendered mascot state.
    ///
    /// Accepted from the outside so callers (notably `MascotWindowController`)
    /// can hold the same instance the view renders. Previously this was a
    /// `@State private var viewModel = MascotViewModel()`, which silently
    /// created a SECOND view model — `MascotWindowController.viewModel` and
    /// the rendered VM were different instances, so external `transition(to:)`
    /// calls (DebugTrigger, pre-alert observers) had no visible effect.
    /// Bug surfaced via test report I1 (iter1): all mascot states rendered
    /// identical pixels because the visible VM was being driven only by
    /// `MascotStateSync`, never by external commands.
    @State var viewModel: MascotViewModel

    /// External binding to the BreakScheduler for state synchronization.
    let scheduler: BreakScheduler

    /// Callback for tap on the mascot.
    var onTap: (@MainActor () -> Void)?

    /// Callback for hover state changes.
    var onHoverChanged: (@MainActor (Bool) -> Void)?

    /// Callback for "Take Break Now" from mascot menu.
    var onTakeBreak: (@MainActor () -> Void)?

    /// Callback for "Snooze 5 min" from mascot menu.
    var onSnooze: (@MainActor () -> Void)?

    /// Callback for "Generate Report" from mascot menu.
    var onGenerateReport: (@MainActor () -> Void)?

    /// Callback for "Start Eye Exercises" from mascot menu.
    var onStartExercises: (@MainActor () -> Void)?

    /// Callback for "Show Eye Tip" from mascot menu.
    var onShowTip: (@MainActor () -> Void)?

    /// Callback for "Dashboard" from mascot menu.
    var onDashboard: (@MainActor () -> Void)?

    var body: some View {
        VStack(spacing: 4) {
            if viewModel.showBubble {
                SpeechBubbleView(
                    text: viewModel.bubbleText,
                    isNightMode: NightModeManager.shared.isNightModeActive
                )
                    .transition(.scale.combined(with: .opacity))
                    .animation(
                        .easeInOut(duration: MascotAnimations.bubbleFadeDuration),
                        value: viewModel.showBubble
                    )
            }

            MascotView(
                state: viewModel.mascotState,
                restingMode: viewModel.restingMode,
                eyelidClosedness: viewModel.eyelidClosedness,
                pupilOffset: viewModel.pupilOffset,
                bounceOffset: viewModel.bounceOffset,
                eyeScale: viewModel.eyeScale,
                isHighScore: viewModel.isHighScore,
                alertGlowOpacity: viewModel.alertGlowOpacity,
                handGesture: viewModel.handGesture,
                gestureWiggle: viewModel.gestureWiggle
            )
            .scaleEffect(viewModel.breathScale * viewModel.celebrateScale)
            .rotationEffect(.degrees(viewModel.celebrateRotation))
            .offset(x: viewModel.swayOffset)
        }
        .frame(width: 120, height: 130)
        .contentShape(Rectangle())
        .onHover { isHovering in
            onHoverChanged?(isHovering)
        }
        .simultaneousGesture(
            TapGesture()
                .onEnded {
                    onTap?()
                }
        )
        .contextMenu {
            mascotContextMenu
        }
        .onAppear {
            viewModel.startIdleAnimations()
            MascotStateSync.start(viewModel: viewModel, scheduler: scheduler)
        }
    }

    // MARK: - Context Menu

    @ViewBuilder
    private var mascotContextMenu: some View {
        Button {
            onTakeBreak?()
        } label: {
            Label(L("mascot.context.take_break"), systemImage: "eye")
        }

        Button {
            onSnooze?()
        } label: {
            Label(L("mascot.context.snooze"), systemImage: "clock.badge.questionmark")
        }

        Button {
            onStartExercises?()
        } label: {
            Label(L("mascot.context.exercises"), systemImage: "figure.run")
        }

        Button {
            onShowTip?()
        } label: {
            Label(L("mascot.context.show_tip"), systemImage: "lightbulb")
        }

        Divider()

        Button {
            onDashboard?()
        } label: {
            Label(L("mascot.context.dashboard"), systemImage: "chart.bar")
        }

        Button {
            onGenerateReport?()
        } label: {
            Label(L("mascot.context.report"), systemImage: "doc.text")
        }

        Button {
            PreferencesWindowController.shared.showPreferences()
        } label: {
            Label(L("mascot.context.settings"), systemImage: "gear")
        }

        Divider()

        Button {
            NSApplication.shared.terminate(nil)
        } label: {
            Label(L("mascot.context.quit"), systemImage: "power")
        }
    }
}
