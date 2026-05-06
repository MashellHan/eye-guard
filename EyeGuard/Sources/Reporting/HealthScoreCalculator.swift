import Foundation
import os

/// Trend direction for the health score over recent recalculations.
enum ScoreTrend: String, Codable, Sendable {
    case improving
    case stable
    case declining

    /// Arrow symbol for display.
    var symbol: String {
        switch self {
        case .improving: return "↑"
        case .stable:    return "→"
        case .declining: return "↓"
        }
    }

    /// Display label.
    var displayName: String {
        switch self {
        case .improving: return L("trend.improving")
        case .stable:    return L("trend.stable")
        case .declining: return L("trend.declining")
        }
    }
}

/// Detailed breakdown of a single score component with explanation text.
struct ScoreComponent: Codable, Sendable {
    let name: String
    let score: Int
    let maxScore: Int
    let explanation: String
}

/// Extended health score with component breakdowns and explanation text.
struct HealthScoreBreakdown: Codable, Sendable {
    let score: HealthScore
    let components: [ScoreComponent]
    let trend: ScoreTrend
    let summaryText: String
}

/// Calculates a daily health score (0-100) based on user break behavior.
///
/// Score breakdown:
/// - Break compliance: 40 pts — percentage of scheduled breaks taken
/// - Continuous use discipline: 30 pts — how well user avoids long stretches
/// - Total screen time: 20 pts — total hours vs recommended max
/// - Break quality: 10 pts — actual break duration vs recommended
struct HealthScoreCalculator: Sendable {

    /// Calculates the health score from today's activity data.
    ///
    /// - Parameters:
    ///   - breakEvents: All break events recorded today.
    ///   - totalScreenTime: Total active screen time in seconds.
    ///   - longestContinuousSession: Longest unbroken usage stretch in seconds.
    /// - Returns: A `HealthScore` with component breakdown.
    func calculate(
        breakEvents: [BreakEvent],
        totalScreenTime: TimeInterval,
        longestContinuousSession: TimeInterval,
        exerciseSessionsToday: Int = 0
    ) -> HealthScore {
        let compliance = calculateBreakCompliance(breakEvents)
        let discipline = calculateContinuousUseDiscipline(longestContinuousSession, events: breakEvents)
        let screenTime = calculateScreenTimeScore(totalScreenTime)
        let quality = calculateBreakQuality(breakEvents, exerciseSessions: exerciseSessionsToday)

        return HealthScore(
            breakCompliance: compliance,
            continuousUseDiscipline: discipline,
            screenTimeScore: screenTime,
            breakQuality: quality
        )
    }

    /// Calculates a full breakdown with per-component explanations and trend.
    ///
    /// - Parameters:
    ///   - breakEvents: All break events recorded today.
    ///   - totalScreenTime: Total active screen time in seconds.
    ///   - longestContinuousSession: Longest unbroken usage stretch in seconds.
    ///   - previousScores: Recent score history for trend calculation.
    /// - Returns: A `HealthScoreBreakdown` with component details and trend.
    func calculateBreakdown(
        breakEvents: [BreakEvent],
        totalScreenTime: TimeInterval,
        longestContinuousSession: TimeInterval,
        previousScores: [Int],
        exerciseSessionsToday: Int = 0
    ) -> HealthScoreBreakdown {
        let score = calculate(
            breakEvents: breakEvents,
            totalScreenTime: totalScreenTime,
            longestContinuousSession: longestContinuousSession,
            exerciseSessionsToday: exerciseSessionsToday
        )

        let complianceExplanation = complianceExplanation(breakEvents)
        let disciplineExplanation = disciplineExplanation(longestContinuousSession, events: breakEvents)
        let screenTimeExplanation = screenTimeExplanation(totalScreenTime)
        let qualityExplanation = qualityExplanation(breakEvents, exerciseSessions: exerciseSessionsToday)

        let components = [
            ScoreComponent(
                name: "Breaks",
                score: score.breakCompliance,
                maxScore: EyeGuardConstants.breakComplianceMaxPoints,
                explanation: complianceExplanation
            ),
            ScoreComponent(
                name: "Discipline",
                score: score.continuousUseDiscipline,
                maxScore: EyeGuardConstants.continuousUseDisciplineMaxPoints,
                explanation: disciplineExplanation
            ),
            ScoreComponent(
                name: "Time",
                score: score.screenTimeScore,
                maxScore: EyeGuardConstants.screenTimeMaxPoints,
                explanation: screenTimeExplanation
            ),
            ScoreComponent(
                name: "Quality",
                score: score.breakQuality,
                maxScore: EyeGuardConstants.breakQualityMaxPoints,
                explanation: qualityExplanation
            ),
        ]

        let trend = calculateTrend(currentScore: score.totalScore, previousScores: previousScores)
        let summaryText = generateSummaryText(score: score.totalScore, trend: trend)

        return HealthScoreBreakdown(
            score: score,
            components: components,
            trend: trend,
            summaryText: summaryText
        )
    }

    // MARK: - Trend Calculation

    /// Determines trend direction from recent score history.
    /// Uses the last 5 scores (or fewer if not enough history).
    func calculateTrend(currentScore: Int, previousScores: [Int]) -> ScoreTrend {
        guard !previousScores.isEmpty else { return .stable }

        let recentScores = Array(previousScores.suffix(5))
        let averagePrevious = Double(recentScores.reduce(0, +)) / Double(recentScores.count)
        let difference = Double(currentScore) - averagePrevious

        if difference > 3.0 {
            return .improving
        } else if difference < -3.0 {
            return .declining
        } else {
            return .stable
        }
    }

    // MARK: - Component Calculations

    /// Break compliance: what percentage of scheduled breaks were taken?
    /// Uses recency weighting: last 10 breaks count 2x to make recent behavior
    /// more impactful on the score. This gives users faster feedback when they
    /// start taking breaks after skipping several.
    private func calculateBreakCompliance(_ events: [BreakEvent]) -> Int {
        guard !events.isEmpty else {
            return EyeGuardConstants.breakComplianceMaxPoints
        }

        // Recency-weighted: last 10 breaks count double
        let recentCount = min(events.count, 10)
        let recentEvents = events.suffix(recentCount)
        let olderEvents = events.dropLast(recentCount)

        let recentTaken = Double(recentEvents.filter(\.wasTaken).count)
        let recentTotal = Double(recentEvents.count)
        let olderTaken = Double(olderEvents.filter(\.wasTaken).count)
        let olderTotal = Double(olderEvents.count)

        // Recent breaks have 2x weight
        let weightedTaken = recentTaken * 2.0 + olderTaken
        let weightedTotal = recentTotal * 2.0 + olderTotal

        let ratio = weightedTotal > 0 ? weightedTaken / weightedTotal : 1.0

        return Int(ratio * Double(EyeGuardConstants.breakComplianceMaxPoints))
    }

    /// Continuous use discipline: penalizes long unbroken stretches.
    /// Full score = never exceeding the mandatory break interval.
    ///
    /// Recovery: every 3 consecutive successfully-taken breaks at the tail
    /// of the day's history awards +1 recovery point. Skipping a break
    /// resets the streak. Total is capped at the component's max.
    private func calculateContinuousUseDiscipline(_ longestSession: TimeInterval, events: [BreakEvent]) -> Int {
        let baseScore = baseDisciplineScore(longestSession)
        let recovery = disciplineRecoveryPoints(events: events)
        return min(EyeGuardConstants.continuousUseDisciplineMaxPoints, baseScore + recovery)
    }

    private func baseDisciplineScore(_ longestSession: TimeInterval) -> Int {
        let maxAllowed = EyeGuardConstants.mandatoryBreakInterval
        let maxPoints = Double(EyeGuardConstants.continuousUseDisciplineMaxPoints)

        if longestSession <= EyeGuardConstants.microBreakInterval {
            // Perfect: never exceeded 20 minutes
            return EyeGuardConstants.continuousUseDisciplineMaxPoints
        } else if longestSession <= maxAllowed {
            // Proportional deduction
            let ratio = 1.0 - (longestSession - EyeGuardConstants.microBreakInterval)
                / (maxAllowed - EyeGuardConstants.microBreakInterval)
            return Int(max(0, ratio) * maxPoints)
        } else {
            // Exceeded mandatory interval
            return 0
        }
    }

    /// Counts the trailing streak of consecutively-taken breaks and
    /// awards 1 recovery point per `disciplineRecoveryStreakThreshold`
    /// (= 3) in the streak. Returns 0 if no streak (most recent break
    /// was skipped/postponed).
    ///
    /// The streak threshold is a gamification heuristic, not a medical
    /// constant — see `EyeGuardConstants.disciplineRecoveryStreakThreshold`.
    private func disciplineRecoveryPoints(events: [BreakEvent]) -> Int {
        var streak = 0
        for event in events.reversed() {
            if event.wasTaken {
                streak += 1
            } else {
                break
            }
        }
        return streak / EyeGuardConstants.disciplineRecoveryStreakThreshold
    }

    /// Current trailing streak of consecutively-taken breaks (for UI display).
    private func currentTakenStreak(events: [BreakEvent]) -> Int {
        var streak = 0
        for event in events.reversed() {
            if event.wasTaken { streak += 1 } else { break }
        }
        return streak
    }

    /// Screen time score: penalizes exceeding recommended daily max (BUG-004 fix).
    /// Full score = under recommended max (8 hours).
    ///
    /// Fixed boundary arithmetic: at exactly the recommended max, score is correctly
    /// calculated without discontinuity.
    private func calculateScreenTimeScore(_ totalTime: TimeInterval) -> Int {
        let recommended = EyeGuardConstants.recommendedMaxScreenTime
        let maxPoints = Double(EyeGuardConstants.screenTimeMaxPoints)

        if totalTime <= 0 {
            return EyeGuardConstants.screenTimeMaxPoints
        } else if totalTime <= recommended * 0.5 {
            // Under half the recommended max — full score
            return EyeGuardConstants.screenTimeMaxPoints
        } else if totalTime < recommended {
            // Between 50% and 100%: linear interpolation from maxPoints down to maxPoints * 0.5
            let fraction = (totalTime - recommended * 0.5) / (recommended * 0.5)
            let score = maxPoints * (1.0 - fraction * 0.5)
            return Int(score)
        } else {
            // At or over recommended max — steep penalty, min 0
            // At exactly recommended: score = maxPoints * 0.5 = 10
            // At 2x recommended: score = 0
            let overFraction = min((totalTime - recommended) / recommended, 1.0)
            let score = maxPoints * 0.5 * (1.0 - overFraction)
            return Int(max(0, score))
        }
    }

    /// Average per-break quality fraction (0.0–1.0). Returns `nil` when no
    /// breaks have been taken — both `calculateBreakQuality` and
    /// `qualityExplanation` interpret `nil` as "default to base max".
    /// Single source of truth — see W4 in `docs/backlog.md`.
    private func averageBreakQuality(_ takenBreaks: [BreakEvent]) -> Double? {
        guard !takenBreaks.isEmpty else { return nil }
        var totalQuality = 0.0
        for event in takenBreaks {
            totalQuality += min(event.actualDuration / event.type.duration, 1.0)
        }
        return totalQuality / Double(takenBreaks.count)
    }

    /// Break quality: did the user actually take the full break duration?
    /// Base score caps at `breakQualityBaseMaxPoints` without exercises;
    /// exercises add up to `breakQualityExerciseBonusPoints` bonus.
    private func calculateBreakQuality(_ events: [BreakEvent], exerciseSessions: Int = 0) -> Int {
        let maxPoints = EyeGuardConstants.breakQualityMaxPoints
        let baseMax = EyeGuardConstants.breakQualityBaseMaxPoints
        let exerciseBonus = EyeGuardConstants.breakQualityExerciseBonusPoints

        let takenBreaks = events.filter(\.wasTaken)
        let baseScore: Int
        if let avg = averageBreakQuality(takenBreaks) {
            baseScore = Int(avg * Double(baseMax))
        } else {
            // No breaks yet — default to full base score
            baseScore = baseMax
        }
        let bonus = exerciseSessions > 0 ? exerciseBonus : 0
        return min(baseScore + bonus, maxPoints)
    }

    // MARK: - Explanation Text

    private func complianceExplanation(_ events: [BreakEvent]) -> String {
        guard !events.isEmpty else {
            return L("report.explanation.compliance.no_breaks")
        }
        let taken = events.filter(\.wasTaken).count
        let total = events.count
        let percent = Int(Double(taken) / Double(total) * 100)
        let missed = total - taken
        if missed == 0 {
            return L("report.explanation.compliance.perfect_format", taken, total)
        }
        return L("report.explanation.compliance.partial_format", taken, total, percent, missed)
    }

    private func disciplineExplanation(_ longestSession: TimeInterval, events: [BreakEvent]) -> String {
        let minutes = Int(longestSession / 60)
        let microMin = Int(EyeGuardConstants.microBreakInterval / 60)
        let mandatoryMin = Int(EyeGuardConstants.mandatoryBreakInterval / 60)
        let base = baseDisciplineScore(longestSession)
        let maxPts = EyeGuardConstants.continuousUseDisciplineMaxPoints
        let streak = currentTakenStreak(events: events)
        let threshold = EyeGuardConstants.disciplineRecoveryStreakThreshold
        let recovery = streak / threshold
        let untilNextRecovery = streak == 0 ? threshold : (threshold - streak % threshold)

        let header: String
        if longestSession <= EyeGuardConstants.microBreakInterval {
            header = L("report.explanation.discipline.header.under_micro_format", minutes, microMin, base, maxPts)
        } else if longestSession <= EyeGuardConstants.mandatoryBreakInterval {
            header = L("report.explanation.discipline.header.over_micro_format", minutes, microMin, base, maxPts)
        } else {
            header = L("report.explanation.discipline.header.over_mandatory_format", minutes, mandatoryMin)
        }

        let recoveryLine: String
        if base >= maxPts {
            recoveryLine = L("report.explanation.discipline.recovery.maxed")
        } else if streak == 0 {
            recoveryLine = L("report.explanation.discipline.recovery.zero")
        } else {
            recoveryLine = L("report.explanation.discipline.recovery.streak_format", streak, recovery, untilNextRecovery)
        }

        return header + "\n" + recoveryLine
    }

    private func screenTimeExplanation(_ totalTime: TimeInterval) -> String {
        let hours = Int(totalTime / 3600)
        let minutes = Int((totalTime.truncatingRemainder(dividingBy: 3600)) / 60)
        let recommended = Int(EyeGuardConstants.recommendedMaxScreenTime / 3600)
        if totalTime <= EyeGuardConstants.recommendedMaxScreenTime * 0.5 {
            return L("report.explanation.screentime.under_format", hours, minutes, recommended)
        } else if totalTime <= EyeGuardConstants.recommendedMaxScreenTime {
            return L("report.explanation.screentime.near_format", hours, minutes, recommended)
        } else {
            return L("report.explanation.screentime.over_format", hours, minutes, recommended)
        }
    }

    private func qualityExplanation(_ events: [BreakEvent], exerciseSessions: Int = 0) -> String {
        let baseMax = EyeGuardConstants.breakQualityBaseMaxPoints
        let exerciseBonus = EyeGuardConstants.breakQualityExerciseBonusPoints
        let takenBreaks = events.filter(\.wasTaken)
        let didExercise = exerciseSessions > 0

        // Base portion — uses the same averageBreakQuality helper as
        // `calculateBreakQuality` so the two never drift.
        let baseLine: String
        if let avg = averageBreakQuality(takenBreaks) {
            let baseScore = Int(avg * Double(baseMax))
            let avgPercent = Int(avg * 100)
            if baseScore >= baseMax {
                baseLine = L("report.explanation.quality.base.full_format", baseScore, baseMax, avgPercent)
            } else {
                baseLine = L("report.explanation.quality.base.partial_format", baseScore, baseMax, avgPercent)
            }
        } else {
            baseLine = L("report.explanation.quality.base.none_format", baseMax, baseMax)
        }

        // Bonus portion — recoverable today by completing an exercise session.
        let bonusLine: String
        if didExercise {
            bonusLine = L("report.explanation.quality.bonus.done_format", exerciseBonus, exerciseSessions)
        } else {
            bonusLine = L("report.explanation.quality.bonus.none_format", exerciseBonus)
        }

        let header = L("report.explanation.quality.header_format", baseMax, exerciseBonus)
        return header + "\n\n" + baseLine + "\n\n" + bonusLine
    }

    // MARK: - Summary Text

    private func generateSummaryText(score: Int, trend: ScoreTrend) -> String {
        let trendText: String
        switch trend {
        case .improving: trendText = "and improving"
        case .stable:    trendText = "and stable"
        case .declining: trendText = "but declining"
        }

        switch score {
        case 80...100:
            return "Your eye health is excellent \(trendText)!"
        case 50..<80:
            return "Your eye health is fair \(trendText). Take more breaks."
        case 30..<50:
            return "Your eye health needs attention \(trendText)."
        default:
            return "Your eye health is poor \(trendText). Please take a break!"
        }
    }
}
