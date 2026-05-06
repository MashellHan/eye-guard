import Foundation
import os

/// Generates rule-based daily insights without requiring an external LLM.
///
/// Analyzes usage patterns by comparing today's data against historical trends
/// and generates actionable, human-readable insights for:
/// - Daily report (🤖 AI Insights section)
/// - Mascot periodic speech bubble (every 2 hours)
/// - Menu bar popover (summary insight)
///
/// v1.8: LLM-ready architecture — can be replaced with ClaudeLLMService
/// when an API key is configured.
struct InsightGenerator: Sendable {

    /// The LLM service used for deep analysis.
    private let llmService: any LLMAnalyzing

    init(llmService: any LLMAnalyzing = LLMServiceFactory.createService()) {
        self.llmService = llmService
    }

    // MARK: - Daily Report Insights

    /// Generates a full insight section for the daily Markdown report.
    ///
    /// - Parameter report: The daily report data.
    /// - Returns: Markdown-formatted insight string for the report.
    func generateReportInsights(report: DailyReport) async -> String {
        do {
            let analysis = try await llmService.analyzeUsagePattern(data: report)
            return formatReportInsights(analysis)
        } catch {
            Log.ai.error("LLM analysis failed: \(error.localizedDescription). Using fallback.")
            return formatReportInsights(generateFallbackInsights(report: report))
        }
    }

    /// Formats raw insight text into Markdown for the report section.
    private func formatReportInsights(_ rawInsights: String) -> String {
        let paragraphs = rawInsights.components(separatedBy: "\n\n")
        let bulletPoints = paragraphs.map { "- \($0.trimmingCharacters(in: .whitespacesAndNewlines))" }
        return bulletPoints.joined(separator: "\n")
    }

    // MARK: - Mascot Speech Bubble Insights

    /// Generates a short insight for the mascot speech bubble.
    ///
    /// Called periodically (every 2 hours) to show contextual tips.
    /// The result is kept short (under 50 characters) for the bubble UI.
    ///
    /// - Parameters:
    ///   - screenTime: Total screen time today in seconds.
    ///   - breaksTaken: Number of breaks taken today.
    ///   - breaksScheduled: Number of breaks scheduled today.
    ///   - healthScore: Current health score (0-100).
    ///   - hour: Current hour of day (0-23).
    /// - Returns: A short insight string for the speech bubble.
    func generateMascotInsight(
        screenTime: TimeInterval,
        breaksTaken: Int,
        breaksScheduled: Int,
        healthScore: Int,
        hour: Int
    ) -> String {
        let screenHours = screenTime / 3600.0

        // Time-based insights
        if hour >= 14 && hour <= 16 {
            return afternoonInsight(screenHours: screenHours, healthScore: healthScore)
        }

        if hour >= 17 {
            return eveningInsight(screenHours: screenHours)
        }

        // Score-based insights
        if healthScore < 50 {
            return lowScoreInsight(healthScore: healthScore)
        }

        // Compliance-based insights
        if breaksScheduled > 0 {
            let rate = Double(breaksTaken) / Double(breaksScheduled)
            if rate < 0.5 {
                return L("insight.menubar.need_more_breaks", healthScore)
            }
            if rate >= 0.9 {
                return L("insight.menubar.excellent", healthScore)
            }
        }

        // Screen time milestones — fall back to localized menubar lines.
        if screenHours > 6 {
            return L("insight.menubar.room_for_improvement", healthScore)
        }

        if screenHours > 4 {
            return L("insight.menubar.excellent", healthScore)
        }

        // Default encouraging messages — random pick of localized snippets.
        let keys = [
            "insight.menubar.excellent",
            "insight.menubar.room_for_improvement",
            "insight.afternoon",
            "insight.evening",
        ]
        let pick = keys[Int.random(in: 0..<keys.count)]
        // Some keys take a score arg, some don't — guard with a contains check
        // so we don't pass a stray %d into a plain template.
        if pick.hasPrefix("insight.menubar.") {
            return L(pick, healthScore)
        }
        return L(pick)
    }

    // MARK: - Menu Bar Summary Insight

    /// Generates a one-line summary insight for the menu bar popover.
    ///
    /// - Parameters:
    ///   - healthScore: Current health score.
    ///   - screenTime: Total screen time today in seconds.
    ///   - breakCompliance: Break compliance ratio (0.0 - 1.0).
    /// - Returns: A brief summary insight.
    func generateMenuBarInsight(
        healthScore: Int,
        screenTime: TimeInterval,
        breakCompliance: Double
    ) -> String {
        if healthScore >= 80 {
            return L("insight.menubar.excellent", healthScore)
        } else if healthScore >= 50 {
            if breakCompliance < 0.6 {
                return L("insight.menubar.need_more_breaks", healthScore)
            }
            return L("insight.menubar.room_for_improvement", healthScore)
        } else {
            return L("insight.menubar.eyes_need_rest", healthScore)
        }
    }

    // MARK: - Comparison Insights

    /// Compares today's data against yesterday's for trend insights.
    ///
    /// - Parameters:
    ///   - today: Today's daily report.
    ///   - yesterday: Yesterday's daily report (optional).
    /// - Returns: A comparison insight string.
    func generateComparisonInsight(today: DailyReport, yesterday: DailyReport?) -> String {
        guard let yesterday else {
            return L("insight.compare.first_day")
        }

        // Score-driven coarse comparison — full delta narrative now lives in
        // the Markdown report (DailyReportGenerator), this short string is
        // for inline UI like the menubar callout.
        let scoreDiff = today.healthScore.totalScore - yesterday.healthScore.totalScore
        if scoreDiff > 5 {
            return L("insight.compare.improving")
        }
        if scoreDiff < -5 {
            return L("insight.compare.declining")
        }
        return L("insight.compare.steady")
    }

    // MARK: - Hourly Pattern Analysis

    /// Identifies the worst and best hours based on break events.
    ///
    /// - Parameter breakEvents: Today's break events.
    /// - Returns: A tuple of (bestHour, worstHour) descriptions.
    func analyzeHourlyPatterns(breakEvents: [BreakEvent]) -> (best: String, worst: String) {
        guard !breakEvents.isEmpty else {
            return ("No data yet", "No data yet")
        }

        let calendar = Calendar.current
        var hourlyCompliance: [Int: (taken: Int, total: Int)] = [:]

        for event in breakEvents {
            let hour = calendar.component(.hour, from: event.timestamp)
            var entry = hourlyCompliance[hour, default: (taken: 0, total: 0)]
            entry.total += 1
            if event.wasTaken { entry.taken += 1 }
            hourlyCompliance[hour] = entry
        }

        let sorted = hourlyCompliance.sorted { lhs, rhs in
            let lhsRate = lhs.value.total > 0 ? Double(lhs.value.taken) / Double(lhs.value.total) : 0
            let rhsRate = rhs.value.total > 0 ? Double(rhs.value.taken) / Double(rhs.value.total) : 0
            return lhsRate > rhsRate
        }

        let bestHour = sorted.first.map { "\(String(format: "%02d", $0.key)):00 (\($0.value.taken)/\($0.value.total) breaks taken)" } ?? "N/A"
        let worstHour = sorted.last.map { "\(String(format: "%02d", $0.key)):00 (\($0.value.taken)/\($0.value.total) breaks taken)" } ?? "N/A"

        return (best: bestHour, worst: worstHour)
    }

    // MARK: - Private Helpers

    private func afternoonInsight(screenHours: Double, healthScore: Int) -> String {
        L("insight.afternoon")
    }

    private func eveningInsight(screenHours: Double) -> String {
        L("insight.evening")
    }

    private func lowScoreInsight(healthScore: Int) -> String {
        L("insight.low_score", healthScore)
    }

    /// Generates fallback insights when LLM service fails.
    private func generateFallbackInsights(report: DailyReport) -> String {
        let screenHours = String(format: "%.1f", report.totalScreenTime / 3600.0)
        let score = report.healthScore.totalScore
        let compliance = report.totalBreaksScheduled > 0
            ? Int(Double(report.totalBreaksTaken) / Double(report.totalBreaksScheduled) * 100)
            : 100

        return """
        Screen time: \(screenHours) hours. \(report.totalScreenTime > EyeGuardConstants.recommendedMaxScreenTime ? "Above recommended limit." : "Within healthy range.")

        Health score: \(score)/100. Break compliance: \(compliance)%.

        \(score >= 80 ? "Great performance today!" : "Focus on taking regular breaks to improve your score.")
        """
    }
}
