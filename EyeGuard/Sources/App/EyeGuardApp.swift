import SwiftUI

/// Pre-`@main` bootstrap. Foundation reads `AppleLanguages` and caches the
/// preferred-locale list very early — by the time `AppDelegate.willFinishLaunching`
/// fires, `Bundle.module.preferredLocalizations` may already be frozen to `["en"]`.
///
/// We use a `static let` referenced from `EyeGuardApp.init()` so the side effect
/// runs the first time anything touches the App type. SwiftUI evaluates `@main`'s
/// `init()` before constructing any `Scene` / `View`, which in turn happens before
/// any string lookup. Verified empirically: this fires while bundle locale
/// resolution is still mutable.
///
/// AppDelegate keeps its own call as a defensive backup (no-op once we've already
/// written), but the load-bearing one is here.
private enum I18nBootstrap {
    static let didInject: Void = {
        LanguageManager.injectDefaultLanguageIfNeeded()
    }()
}

/// EyeGuard — a macOS menu bar app for eye health protection.
///
/// Uses `MenuBarExtra` to live exclusively in the menu bar (no dock icon).
/// Wires up the core services and provides the menu bar UI.
/// The menu bar title shows a countdown to the next 20-20-20 break.
///
/// Phase 3: presentation layer is chosen by ModeManager — either the
/// floating Apu mascot (default) or the Dynamic Notch overlay.
/// Holds the app-wide scheduler + mode coordinator. Created lazily on first
/// access (from `EyeGuardApp.init()`). AppDelegate posts
/// `.eyeGuardDidFinishLaunching` once `applicationDidFinishLaunching` runs;
/// this bootstrap registers an observer at App-init time so the coordinator
/// starts even when MenuBarExtra's SwiftUI lifecycle hooks (`.task` /
/// `.onAppear`) don't fire on a clean launch (which they often don't until
/// the user clicks the menubar icon).
@MainActor
final class AppBootstrap {
    static let shared = AppBootstrap()

    let scheduler = BreakScheduler()
    private(set) var coordinator: AppModeCoordinator?
    private var started = false
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(
            forName: .eyeGuardDidFinishLaunching,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.startIfNeeded() }
        }
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        ReportDataProvider.shared.register(scheduler: scheduler)
        let c = AppModeCoordinator(
            modeManager: ModeManager.shared,
            scheduler: scheduler
        )
        c.start()
        coordinator = c
        Log.app.info("AppModeCoordinator started (mode=\(ModeManager.shared.currentMode.rawValue)).")

        ExercisePresenter.shared.configure(scheduler: scheduler)
        ExercisePresenter.shared.observeStartFromBreak()

        if DebugTrigger.isRequested {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                DebugTrigger.activateIfRequested(scheduler: scheduler)
            }
        }
    }
}

@main
struct EyeGuardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Force the bootstrap side effect before SwiftUI resolves any
        // localized resources. Keep this as the very first line of init().
        _ = I18nBootstrap.didInject
        // Materialize AppBootstrap so its observer is registered before
        // AppDelegate posts `.eyeGuardDidFinishLaunching`.
        _ = MainActor.assumeIsolated { AppBootstrap.shared }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(scheduler: AppBootstrap.shared.scheduler)
                .onAppear {
                    AppBootstrap.shared.startIfNeeded()
                }
        } label: {
            MenuBarLabel(scheduler: AppBootstrap.shared.scheduler)
                .task {
                    AppBootstrap.shared.startIfNeeded()
                }
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - MenuBarLabel

/// Displays a countdown to the next break in the menu bar.
///
/// Format: 👁️ 18:32  (minutes:seconds until next break)
/// Shows ⏸ when paused.
/// Shows 🌙 prefix when night mode is active (v1.4).
private struct MenuBarLabel: View {
    let scheduler: BreakScheduler

    var body: some View {
        let countdown = formatCountdown(scheduler.timeUntilNextBreak)
        let nightIndicator = NightModeManager.shared.menuBarIndicator
        if scheduler.isPaused {
            Label("\(nightIndicator)⏸", systemImage: "eye.trianglebadge.exclamationmark")
        } else {
            Label(
                "\(nightIndicator)\(countdown)",
                systemImage: "eye.trianglebadge.exclamationmark"
            )
        }
    }

    /// Formats the remaining time as MM:SS for the menu bar title.
    private func formatCountdown(_ interval: TimeInterval) -> String {
        let totalSeconds = max(Int(interval), 0)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
