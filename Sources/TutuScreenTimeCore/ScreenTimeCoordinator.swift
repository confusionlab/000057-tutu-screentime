import AppKit
import Foundation

@MainActor
public final class ScreenTimeCoordinator {
    private let detector: GameDetector
    private let breakEnforcer: BreakEnforcer
    private let processController: ProcessController
    private let overlayController: OverlayController
    private let colorFilterController: ColorFilterControlling

    private var timer: Timer?
    private var wasGameRunning: Bool = false
    private var lastLoggedMinute: Int = -1

    public init() {
        self.detector = GameDetector()
        self.breakEnforcer = BreakEnforcer()
        self.processController = ProcessController()
        self.overlayController = OverlayController()
        self.colorFilterController = SystemColorFilterController()
    }

    init(
        detector: GameDetector = GameDetector(),
        breakEnforcer: BreakEnforcer = BreakEnforcer(),
        processController: ProcessController = ProcessController(),
        overlayController: OverlayController = OverlayController(),
        colorFilterController: ColorFilterControlling = SystemColorFilterController()
    ) {
        self.detector = detector
        self.breakEnforcer = breakEnforcer
        self.processController = processController
        self.overlayController = overlayController
        self.colorFilterController = colorFilterController
    }

    public func start() {
        Logger.log("service_started", fields: [
            "trigger_seconds": String(breakEnforcer.triggerSeconds),
            "break_seconds": String(breakEnforcer.breakDurationSeconds)
        ])

        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleTick()
            }
        }
        timer?.tolerance = 0.2
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        overlayController.hide()
        colorFilterController.restoreOriginalState()
        Logger.log("service_stopped")
    }

    private func handleTick() {
        let gameProcesses = detector.currentGameProcesses()
        let gamePIDs = Set(gameProcesses.map(\.pid))
        let gameExists = !gamePIDs.isEmpty

        if gameExists && !wasGameRunning {
            Logger.log("game_detected", fields: [
                "pids": pidList(gamePIDs)
            ])
        } else if !gameExists && wasGameRunning {
            Logger.log("game_lost")
        }
        wasGameRunning = gameExists

        let gameFrontmost = gameExists && detector.isGameFrontmost()
        let pausedAlive = processController.anyAlive(in: breakEnforcer.pausedPIDs)

        let decision = breakEnforcer.tick(
            gameExists: gameExists,
            gameFrontmost: gameFrontmost,
            pausedPIDsAlive: pausedAlive
        )

        logActivePlaytimeMilestoneIfNeeded()
        apply(decision: decision, currentGamePIDs: gamePIDs)
        updateColorFilter(gameExists: gameExists, gameFrontmost: gameFrontmost)
    }

    private func updateColorFilter(gameExists: Bool, gameFrontmost: Bool) {
        colorFilterController.setManagedGrayscaleActive(
            gameExists && gameFrontmost && !breakEnforcer.isBreakActive
        )
    }

    private func apply(decision: BreakDecision, currentGamePIDs: Set<pid_t>) {
        switch decision {
        case .none:
            return

        case .playtimeReset:
            lastLoggedMinute = -1
            Logger.log("playtime_reset", fields: ["reason": "game_not_running"])

        case .startBreak:
            let pausedPIDs = processController.stopProcesses(currentGamePIDs)
            breakEnforcer.beginBreak(pausedPIDs: pausedPIDs.isEmpty ? currentGamePIDs : pausedPIDs)

            var screens = detector.gameScreens(for: currentGamePIDs)
            if screens.isEmpty {
                screens = NSScreen.screens
                Logger.log("screen_target_fallback", fields: ["target": "all_displays"])
            }

            overlayController.show(on: screens, message: "look out the window")
            NSApp.activate(ignoringOtherApps: true)
            Logger.log("break_started", fields: [
                "paused_pids": pidList(breakEnforcer.pausedPIDs),
                "screen_count": String(screens.count)
            ])

        case .endBreak(let reason):
            overlayController.hide()

            let resumablePIDs = processController.alivePIDs(in: breakEnforcer.pausedPIDs)
            if !resumablePIDs.isEmpty {
                let resumed = processController.resumeProcesses(resumablePIDs)
                Logger.log("processes_resumed", fields: ["pids": pidList(resumed)])
            }

            breakEnforcer.completeBreak()
            lastLoggedMinute = -1
            Logger.log("break_ended", fields: ["reason": endReasonLabel(reason)])
        }
    }

    private func logActivePlaytimeMilestoneIfNeeded() {
        guard !breakEnforcer.isBreakActive else {
            return
        }
        let activeSeconds = breakEnforcer.activeSeconds
        guard activeSeconds > 0, activeSeconds % 60 == 0 else {
            return
        }
        let minute = activeSeconds / 60
        guard minute != lastLoggedMinute else {
            return
        }
        lastLoggedMinute = minute
        Logger.log("active_playtime", fields: ["seconds": String(activeSeconds)])
    }

    private func endReasonLabel(_ reason: BreakEndReason) -> String {
        switch reason {
        case .durationElapsed:
            return "duration_elapsed"
        case .gameExited:
            return "game_exited"
        }
    }

    private func pidList(_ pids: Set<pid_t>) -> String {
        pids
            .map(String.init)
            .sorted()
            .joined(separator: ",")
    }
}
