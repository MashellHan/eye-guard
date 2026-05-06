import Foundation
import os

/// Generates daily Markdown reports summarizing eye health metrics.
///
/// Reports are saved to `~/EyeGuard/reports/YYYY-MM-DD.md`.
/// All file I/O is performed asynchronously.
///
/// Features (v0.7):
/// - Hourly activity breakdown table
/// - Break compliance statistics
/// - Longest continuous session tracking
/// - Personalized recommendations based on score components
/// - Detailed break event log
struct DailyReportGenerator: Sendable {

    private let calculator = HealthScoreCalculator()

    /// Generates and saves a daily report for the given data.
    ///
    /// File I/O is performed on a background thread via async (v0.2).
    /// Includes AI-powered insights section (v1.8).
    ///
    /// - Parameters:
    ///   - date: The date of the report.
    ///   - sessions: Usage sessions for the day.
    ///   - breakEvents: All break events for the day.
    ///   - totalScreenTime: Total active screen time in seconds.
    ///   - longestContinuousSession: Longest unbroken session in seconds.
    /// - Returns: The generated `DailyReport` struct.
    func generate(
        date: Date = .now,
        sessions: [UsageSession],
        breakEvents: [BreakEvent],
        totalScreenTime: TimeInterval,
        longestContinuousSession: TimeInterval
    ) async -> DailyReport {
        let healthScore = calculator.calculate(
            breakEvents: breakEvents,
            totalScreenTime: totalScreenTime,
            longestContinuousSession: longestContinuousSession
        )

        let takenCount = breakEvents.filter(\.wasTaken).count
        let report = DailyReport(
            date: date,
            sessions: sessions,
            healthScore: healthScore,
            totalScreenTime: totalScreenTime,
            totalBreaksTaken: takenCount,
            totalBreaksScheduled: breakEvents.count
        )

        // Generate AI insights for the report (v1.8)
        let insightGenerator = InsightGenerator()
        let aiInsights = await insightGenerator.generateReportInsights(report: report)

        await saveMarkdownReport(
            report,
            date: date,
            breakEvents: breakEvents,
            longestContinuousSession: longestContinuousSession,
            aiInsights: aiInsights
        )
        return report
    }

    /// Generates the Markdown content without saving (for preview / testing).
    func generateMarkdownContent(
        date: Date = .now,
        sessions: [UsageSession],
        breakEvents: [BreakEvent],
        totalScreenTime: TimeInterval,
        longestContinuousSession: TimeInterval
    ) -> String {
        let healthScore = calculator.calculate(
            breakEvents: breakEvents,
            totalScreenTime: totalScreenTime,
            longestContinuousSession: longestContinuousSession
        )

        let takenCount = breakEvents.filter(\.wasTaken).count
        let report = DailyReport(
            date: date,
            sessions: sessions,
            healthScore: healthScore,
            totalScreenTime: totalScreenTime,
            totalBreaksTaken: takenCount,
            totalBreaksScheduled: breakEvents.count
        )

        return renderMarkdown(
            report,
            date: date,
            breakEvents: breakEvents,
            longestContinuousSession: longestContinuousSession
        )
    }

    // MARK: - Markdown Generation

    /// Saves the report as a Markdown file on a background thread.
    private func saveMarkdownReport(
        _ report: DailyReport,
        date: Date,
        breakEvents: [BreakEvent],
        longestContinuousSession: TimeInterval,
        aiInsights: String = ""
    ) async {
        let markdown = renderMarkdown(
            report,
            date: date,
            breakEvents: breakEvents,
            longestContinuousSession: longestContinuousSession,
            aiInsights: aiInsights
        )
        let fileName = "\(report.dateString).md"
        let fileURL = EyeGuardConstants.reportsDirectory.appendingPathComponent(fileName)

        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            try markdown.write(to: fileURL, atomically: true, encoding: .utf8)
            Log.report.info("Report saved: \(fileURL.path)")
        } catch {
            Log.report.error("Failed to save report: \(error.localizedDescription)")
        }
    }

    /// Renders a `DailyReport` as a comprehensive Markdown string (v0.7, v1.8).
    private func renderMarkdown(
        _ report: DailyReport,
        date: Date,
        breakEvents: [BreakEvent],
        longestContinuousSession: TimeInterval,
        aiInsights: String = ""
    ) -> String {
        let dateFormatter = TimeFormatting.longDateFormatter

        let score = report.healthScore
        let screenTimeStr = TimeFormatting.formatDuration(report.totalScreenTime)

        var sections: [String] = []

        // Title
        sections.append("# \(healthEmoji(score.totalScore)) \(L("report.title_md"))")
        sections.append("")
        sections.append("> \(dateFormatter.string(from: date))")

        // --- Executive Summary (NEW) ---
        sections.append("")
        sections.append("## \(L("report.section.executive"))")
        sections.append("")
        sections.append(
            renderExecutiveSummary(
                report: report,
                breakEvents: breakEvents,
                longestContinuousSession: longestContinuousSession
            )
        )

        // --- Daily Summary ---
        sections.append("")
        sections.append("## \(L("report.section.summary"))")
        sections.append("")
        sections.append("| \(L("report.col.metric")) | \(L("report.col.value")) |")
        sections.append("|--------|-------|")
        sections.append("| **\(L("report.label.date"))** | \(dateFormatter.string(from: date)) |")
        sections.append("| **\(L("report.label.total_screen"))** | \(screenTimeStr) |")
        sections.append("| **\(L("report.label.health_score"))** | \(score.totalScore)/100 \(healthEmoji(score.totalScore)) |")
        sections.append("| **\(L("report.label.breaks_taken"))** | \(report.totalBreaksTaken) / \(report.totalBreaksScheduled) |")
        sections.append("| **\(L("report.label.sessions"))** | \(report.sessions.count) |")
        sections.append("| **\(L("report.label.longest_session"))** | \(TimeFormatting.formatDuration(longestContinuousSession)) |")
        sections.append("")
        sections.append("### \(L("report.section.score_breakdown_h"))")
        sections.append("")
        sections.append("| \(L("report.col.component")) | \(L("report.col.score")) | \(L("report.col.max")) | \(L("report.col.bar")) |")
        sections.append("|-----------|-------|-----|-----|")
        sections.append(
            "| \(L("report.label.break_compliance")) | \(score.breakCompliance) | 40 | \(renderBar(score.breakCompliance, max: 40)) |"
        )
        sections.append(
            "| \(L("report.label.continuous_discipline")) | \(score.continuousUseDiscipline) | 30 | \(renderBar(score.continuousUseDiscipline, max: 30)) |"
        )
        sections.append(
            "| \(L("report.label.screen_time")) | \(score.screenTimeScore) | 20 | \(renderBar(score.screenTimeScore, max: 20)) |"
        )
        sections.append(
            "| \(L("report.label.break_quality")) | \(score.breakQuality) | 10 | \(renderBar(score.breakQuality, max: 10)) |"
        )
        sections.append(
            "| **\(L("report.label.total"))** | **\(score.totalScore)** | **100** | \(renderBar(score.totalScore, max: 100)) |"
        )

        // --- Hourly Breakdown ---
        sections.append("")
        sections.append("## \(L("report.section.hourly"))")
        sections.append("")
        sections.append(renderHourlyBreakdown(breakEvents: breakEvents, sessions: report.sessions))

        // --- Break Compliance ---
        sections.append("")
        sections.append("## \(L("report.section.compliance"))")
        sections.append("")
        sections.append(renderBreakCompliance(breakEvents: breakEvents))

        // --- Longest Continuous Session ---
        sections.append("")
        sections.append("## \(L("report.section.longest_session"))")
        sections.append("")
        sections.append(
            renderLongestSession(longestContinuousSession: longestContinuousSession)
        )

        // --- Personalized Recommendations ---
        sections.append("")
        sections.append("## \(L("report.section.recommendations"))")
        sections.append("")
        sections.append(generateRecommendations(score))

        // --- Detailed Break Log ---
        sections.append("")
        sections.append("## \(L("report.section.break_log"))")
        sections.append("")
        sections.append(renderDetailedBreakLog(breakEvents: breakEvents))

        // --- Session Deep Dive (NEW) ---
        sections.append("")
        sections.append("## \(L("report.section.session_deep_dive"))")
        sections.append("")
        sections.append(renderSessionDeepDive(sessions: report.sessions))

        // --- Behavioral Insights (NEW) ---
        sections.append("")
        sections.append("## \(L("report.section.behavioral"))")
        sections.append("")
        sections.append(
            renderBehavioralInsights(
                breakEvents: breakEvents,
                sessions: report.sessions,
                totalScreenTime: report.totalScreenTime,
                longestContinuousSession: longestContinuousSession
            )
        )

        // --- Tomorrow's Action Plan (NEW) ---
        sections.append("")
        sections.append("## \(L("report.section.action_plan"))")
        sections.append("")
        sections.append(
            renderActionPlan(
                score: score,
                breakEvents: breakEvents,
                longestContinuousSession: longestContinuousSession
            )
        )

        // --- AI Insights (v1.8) ---
        if !aiInsights.isEmpty {
            sections.append("")
            sections.append("## \(L("report.section.ai"))")
            sections.append("")
            sections.append(aiInsights)
        }

        // --- Hourly Pattern Analysis (v1.8) ---
        let insightGen = InsightGenerator()
        let patterns = insightGen.analyzeHourlyPatterns(breakEvents: breakEvents)
        sections.append("")
        sections.append("## \(L("report.section.patterns"))")
        sections.append("")
        sections.append("| \(L("report.col.pattern")) | \(L("report.col.detail")) |")
        sections.append("|---------|--------|")
        sections.append("| **\(L("report.label.best_hour"))** | \(patterns.best) |")
        sections.append("| **\(L("report.label.worst_hour"))** | \(patterns.worst) |")

        // --- Tip of the Day (v1.3) ---
        sections.append("")
        sections.append("## \(L("report.section.tip_of_day"))")
        sections.append("")
        sections.append(renderTipOfTheDay(date: date))

        // Footer
        sections.append("")
        sections.append("---")
        sections.append("")
        sections.append(L("report.footer.generated_format", dateFormatter.string(from: .now)))

        return sections.joined(separator: "\n")
    }

    // MARK: - Section Renderers

    /// Renders a visual progress bar using block characters.
    private func renderBar(_ value: Int, max: Int) -> String {
        let total = 10
        let filled = max > 0 ? (value * total) / max : 0
        let empty = total - filled
        return String(repeating: "\u{2588}", count: filled)
            + String(repeating: "\u{2591}", count: empty)
    }

    /// Renders an hourly activity breakdown table.
    private func renderHourlyBreakdown(
        breakEvents: [BreakEvent],
        sessions: [UsageSession]
    ) -> String {
        var lines: [String] = []
        lines.append("| \(L("report.col.hour")) | \(L("report.col.breaks_taken")) | \(L("report.col.breaks_skipped")) | \(L("report.col.activity")) |")
        lines.append("|------|-------------|----------------|----------|")

        let calendar = Calendar.current

        for hour in 0..<24 {
            let hourBreaks = breakEvents.filter { event in
                calendar.component(.hour, from: event.timestamp) == hour
            }

            guard !hourBreaks.isEmpty else { continue }

            let taken = hourBreaks.filter(\.wasTaken).count
            let skipped = hourBreaks.filter { !$0.wasTaken }.count
            let bar = renderActivityBar(taken: taken, skipped: skipped)
            let hourLabel = String(format: "%02d:00", hour)

            lines.append("| \(hourLabel) | \(taken) | \(skipped) | \(bar) |")
        }

        if lines.count <= 2 {
            lines.append("| — | \(L("report.empty.no_activity")) | — | — |")
        }

        return lines.joined(separator: "\n")
    }

    /// Renders a small activity bar for the hourly table.
    private func renderActivityBar(taken: Int, skipped: Int) -> String {
        let takenSymbols = String(repeating: "\u{2705}", count: min(taken, 5))
        let skippedSymbols = String(repeating: "\u{274C}", count: min(skipped, 5))
        return takenSymbols + skippedSymbols
    }

    /// Renders break compliance statistics.
    private func renderBreakCompliance(breakEvents: [BreakEvent]) -> String {
        let taken = breakEvents.filter(\.wasTaken).count
        let total = breakEvents.count
        let compliancePercent = total > 0 ? Int(Double(taken) / Double(total) * 100) : 100

        var lines: [String] = []
        lines.append("| \(L("report.col.metric")) | \(L("report.col.value")) |")
        lines.append("|--------|-------|")
        lines.append("| \(L("report.label.suggested")) | \(total) |")
        lines.append("| \(L("report.label.breaks_taken")) | \(taken) |")
        lines.append("| \(L("report.label.breaks_skipped")) | \(total - taken) |")
        lines.append("| \(L("report.label.compliance_rate")) | \(compliancePercent)% |")

        // Per-type breakdown
        lines.append("")
        lines.append("### \(L("report.section.by_type_h"))")
        lines.append("")
        lines.append("| \(L("report.col.type")) | \(L("report.col.taken")) | \(L("report.col.skipped")) | \(L("report.col.rate")) |")
        lines.append("|------|-------|---------|------|")

        for breakType in BreakType.allCases {
            let typeEvents = breakEvents.filter { $0.type == breakType }
            guard !typeEvents.isEmpty else { continue }
            let typeTaken = typeEvents.filter(\.wasTaken).count
            let typeSkipped = typeEvents.count - typeTaken
            let typeRate = Int(Double(typeTaken) / Double(typeEvents.count) * 100)
            lines.append(
                "| \(breakType.displayName) | \(typeTaken) | \(typeSkipped) | \(typeRate)% |"
            )
        }

        return lines.joined(separator: "\n")
    }

    /// Renders the longest continuous session section.
    private func renderLongestSession(longestContinuousSession: TimeInterval) -> String {
        let duration = TimeFormatting.formatDuration(longestContinuousSession)
        let minutes = Int(longestContinuousSession / 60)
        let mandatoryMinutes = Int(EyeGuardConstants.mandatoryBreakInterval / 60)

        var lines: [String] = []
        lines.append("**\(L("report.longest.duration_label"))**: \(duration)")
        lines.append("")

        if longestContinuousSession <= EyeGuardConstants.microBreakInterval {
            lines.append(L("report.longest.excellent"))
        } else if longestContinuousSession <= EyeGuardConstants.macroBreakInterval {
            lines.append(L("report.longest.good_format", minutes))
        } else if longestContinuousSession <= EyeGuardConstants.mandatoryBreakInterval {
            lines.append(L("report.longest.warn_format", minutes))
        } else {
            lines.append(L("report.longest.critical_format", mandatoryMinutes, minutes))
        }

        return lines.joined(separator: "\n")
    }

    /// Renders the detailed break log table.
    private func renderDetailedBreakLog(breakEvents: [BreakEvent]) -> String {
        if breakEvents.isEmpty {
            return L("report.empty.no_breaks")
        }

        let timeFormatter = TimeFormatting.timeFormatter

        var lines: [String] = []
        lines.append("| \(L("report.col.index")) | \(L("report.col.time")) | \(L("report.col.type")) | \(L("report.col.status")) | \(L("report.col.duration")) |")
        lines.append("|---|------|------|--------|----------|")

        for (index, event) in breakEvents.enumerated() {
            let time = timeFormatter.string(from: event.timestamp)
            let status = event.wasTaken ? L("report.status.taken") : L("report.status.skipped")
            let duration =
                event.wasTaken
                ? TimeFormatting.formatDuration(event.actualDuration)
                : "\u{2014}"
            lines.append(
                "| \(index + 1) | \(time) | \(event.type.displayName) | \(status) | \(duration) |"
            )
        }

        return lines.joined(separator: "\n")
    }

    /// Generates personalized recommendations based on score components.
    private func generateRecommendations(_ score: HealthScore) -> String {
        var recommendations: [String] = []

        // Break compliance recommendations
        if score.breakCompliance < 10 {
            recommendations.append(L("report.recommendation.compliance.critical"))
        } else if score.breakCompliance < 20 {
            recommendations.append(L("report.recommendation.compliance.important"))
        } else if score.breakCompliance < 30 {
            recommendations.append(L("report.recommendation.compliance.suggestion"))
        }

        // Continuous use discipline recommendations
        if score.continuousUseDiscipline < 10 {
            recommendations.append(L("report.recommendation.discipline.critical"))
        } else if score.continuousUseDiscipline < 20 {
            recommendations.append(L("report.recommendation.discipline.important"))
        }

        // Screen time recommendations
        if score.screenTimeScore < 5 {
            recommendations.append(L("report.recommendation.screen.critical"))
        } else if score.screenTimeScore < 10 {
            recommendations.append(L("report.recommendation.screen.important"))
        } else if score.screenTimeScore < 15 {
            recommendations.append(L("report.recommendation.screen.suggestion"))
        }

        // Break quality recommendations (base max is 6/10 without exercises, 10/10 with)
        if score.breakQuality < 3 {
            recommendations.append(L("report.recommendation.quality.important"))
        } else if score.breakQuality < 5 {
            recommendations.append(L("report.recommendation.quality.suggestion"))
        }

        if recommendations.isEmpty {
            return L("report.recommendation.great")
        }

        return recommendations.joined(separator: "\n")
    }

    // MARK: - Helpers

    private func healthEmoji(_ score: Int) -> String {
        switch score {
        case 80...100: return "\u{1F7E2}"
        case 60..<80: return "\u{1F7E1}"
        case 40..<60: return "\u{1F7E0}"
        default: return "\u{1F534}"
        }
    }

    // MARK: - Rich Analysis Sections

    /// Renders an at-a-glance executive summary with grade, headline, and bullet highlights.
    private func renderExecutiveSummary(
        report: DailyReport,
        breakEvents: [BreakEvent],
        longestContinuousSession: TimeInterval
    ) -> String {
        let score = report.healthScore.totalScore
        let grade = letterGrade(score)
        let headline = headline(for: score)
        let taken = breakEvents.filter(\.wasTaken).count
        let total = breakEvents.count
        let compliancePct = total > 0 ? Int(Double(taken) / Double(total) * 100) : 100
        let screenHours = report.totalScreenTime / 3600
        let longestMin = Int(longestContinuousSession / 60)

        var lines: [String] = []
        lines.append("> **\(grade) — \(headline)**")
        lines.append("")
        lines.append("**\(L("report.exec.intro"))**")
        lines.append(
            "- " + L("report.exec.score_format", scoreEmoji(score), score, grade)
        )
        lines.append(
            "- " + L("report.exec.screen_format", String(format: "%.1f", screenHours), report.sessions.count)
        )
        lines.append(
            "- " + L("report.exec.compliance_format", compliancePct, taken, total)
        )
        lines.append(
            "- " + L("report.exec.longest_format", longestMin)
        )
        lines.append("")
        lines.append("**\(L("report.exec.bottom_line"))** \(bottomLine(score: score, compliance: compliancePct, longestMin: longestMin, screenHours: screenHours))")
        return lines.joined(separator: "\n")
    }

    private func letterGrade(_ score: Int) -> String {
        switch score {
        case 90...100: return "A"
        case 80..<90: return "B"
        case 70..<80: return "C"
        case 60..<70: return "D"
        default: return "F"
        }
    }

    private func headline(for score: Int) -> String {
        switch score {
        case 90...100: return L("report.headline.A")
        case 80..<90: return L("report.headline.B")
        case 70..<80: return L("report.headline.C")
        case 60..<70: return L("report.headline.D")
        case 40..<60: return L("report.headline.F1")
        default: return L("report.headline.F2")
        }
    }

    private func scoreEmoji(_ score: Int) -> String {
        score >= 80 ? "\u{1F4AA}" : (score >= 60 ? "\u{1F44C}" : "\u{1F6A8}")
    }

    private func bottomLine(score: Int, compliance: Int, longestMin: Int, screenHours: Double) -> String {
        var notes: [String] = []
        if compliance >= 80 { notes.append(L("report.exec.note.honored")) }
        else if compliance >= 50 { notes.append(L("report.exec.note.partial")) }
        else { notes.append(L("report.exec.note.skipped_most")) }

        if longestMin > 90 { notes.append(L("report.exec.note.long_stretch_90")) }
        else if longestMin > 45 { notes.append(L("report.exec.note.long_stretch_format", longestMin)) }

        if screenHours > 9 { notes.append(L("report.exec.note.heavy_screen")) }
        else if screenHours > 6 { notes.append(L("report.exec.note.moderate_screen")) }

        let trailing = score >= 80
            ? L("report.exec.trailing.high")
            : (score >= 60 ? L("report.exec.trailing.mid") : L("report.exec.trailing.low"))
        let combined = notes.joined(separator: ", ")
        let capitalized = combined.prefix(1).uppercased() + combined.dropFirst()
        return capitalized + "." + trailing
    }

    /// Per-session breakdown with start, end, duration, and breaks contained.
    private func renderSessionDeepDive(sessions: [UsageSession]) -> String {
        guard !sessions.isEmpty else {
            return L("report.empty.no_sessions")
        }
        let timeFmt = TimeFormatting.timeFormatter
        var lines: [String] = []
        lines.append("| \(L("report.col.index")) | \(L("report.col.start")) | \(L("report.col.end")) | \(L("report.col.duration")) | \(L("report.col.notes")) |")
        lines.append("|---|-------|-----|----------|-------|")
        for (idx, s) in sessions.enumerated() {
            let dur = sessionDuration(s)
            let start = timeFmt.string(from: s.startTime)
            let end = s.endTime.map(timeFmt.string(from:)) ?? L("report.status.ongoing")
            let durStr = TimeFormatting.formatDuration(dur)
            let note: String
            switch dur {
            case ..<(20 * 60): note = L("report.note.short")
            case (20 * 60)..<(60 * 60): note = L("report.note.healthy")
            case (60 * 60)..<(120 * 60): note = L("report.note.long")
            default: note = L("report.note.marathon")
            }
            lines.append("| \(idx + 1) | \(start) | \(end) | \(durStr) | \(note) |")
        }

        // Aggregate stats
        let durations = sessions.map { sessionDuration($0) }
        let avgDuration = durations.reduce(0, +) / Double(durations.count)
        let medianDuration = median(of: durations)
        lines.append("")
        lines.append("**\(L("report.label.avg_session"))**: \(TimeFormatting.formatDuration(avgDuration))  ")
        lines.append("**\(L("report.label.median_session"))**: \(TimeFormatting.formatDuration(medianDuration))  ")
        lines.append("**\(L("report.label.total_sessions"))**: \(sessions.count)")
        return lines.joined(separator: "\n")
    }

    private func median(of values: [TimeInterval]) -> TimeInterval {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[mid - 1] + sorted[mid]) / 2
        }
        return sorted[mid]
    }

    /// Behavioral analysis: streaks, drop-offs, peak fatigue periods.
    private func renderBehavioralInsights(
        breakEvents: [BreakEvent],
        sessions: [UsageSession],
        totalScreenTime: TimeInterval,
        longestContinuousSession: TimeInterval
    ) -> String {
        var lines: [String] = []

        // Skip streak: longest run of consecutive skipped breaks
        var currentStreak = 0
        var longestSkipStreak = 0
        var currentTakenStreak = 0
        var longestTakenStreak = 0
        for event in breakEvents.sorted(by: { $0.timestamp < $1.timestamp }) {
            if event.wasTaken {
                currentTakenStreak += 1
                longestTakenStreak = max(longestTakenStreak, currentTakenStreak)
                currentStreak = 0
            } else {
                currentStreak += 1
                longestSkipStreak = max(longestSkipStreak, currentStreak)
                currentTakenStreak = 0
            }
        }

        // Time-of-day pattern
        let calendar = Calendar.current
        var morningSkip = 0, morningTaken = 0
        var afternoonSkip = 0, afternoonTaken = 0
        var eveningSkip = 0, eveningTaken = 0
        for event in breakEvents {
            let hour = calendar.component(.hour, from: event.timestamp)
            switch hour {
            case 0..<12:
                event.wasTaken ? (morningTaken += 1) : (morningSkip += 1)
            case 12..<18:
                event.wasTaken ? (afternoonTaken += 1) : (afternoonSkip += 1)
            default:
                event.wasTaken ? (eveningTaken += 1) : (eveningSkip += 1)
            }
        }

        lines.append("### \(L("report.section.streaks_h"))")
        lines.append("")
        lines.append(L("report.streaks.taken_format", longestTakenStreak))
        lines.append(L("report.streaks.skipped_format", longestSkipStreak))
        lines.append("")
        lines.append("### \(L("report.section.time_pattern_h"))")
        lines.append("")
        lines.append("| \(L("report.col.period")) | \(L("report.col.taken")) | \(L("report.col.skipped")) | \(L("report.col.compliance")) |")
        lines.append("|--------|-------|---------|------------|")
        lines.append(periodRow(name: L("report.period.morning"), taken: morningTaken, skipped: morningSkip))
        lines.append(periodRow(name: L("report.period.afternoon"), taken: afternoonTaken, skipped: afternoonSkip))
        lines.append(periodRow(name: L("report.period.evening"), taken: eveningTaken, skipped: eveningSkip))

        lines.append("")
        lines.append("### \(L("report.section.observations_h"))")
        lines.append("")
        let beforeObservationsCount = lines.count
        if longestSkipStreak >= 3 {
            lines.append(L("report.observation.skip_streak_format", longestSkipStreak))
        }
        if longestTakenStreak >= 5 {
            lines.append(L("report.observation.taken_streak_format", longestTakenStreak))
        }
        let weakest = weakestPeriod(
            morning: (morningTaken, morningSkip),
            afternoon: (afternoonTaken, afternoonSkip),
            evening: (eveningTaken, eveningSkip)
        )
        if let w = weakest {
            lines.append(L("report.observation.weakest_format", w))
        }
        let avgSession = sessions.isEmpty ? 0 : totalScreenTime / Double(sessions.count)
        if avgSession > 60 * 60 {
            lines.append(L("report.observation.long_avg_format", Int(avgSession / 60)))
        }
        if longestContinuousSession > EyeGuardConstants.mandatoryBreakInterval {
            lines.append(L("report.observation.exceeded_mandatory"))
        }
        if lines.count == beforeObservationsCount {
            lines.append(L("report.observation.none"))
        }

        return lines.joined(separator: "\n")
    }

    private func periodRow(name: String, taken: Int, skipped: Int) -> String {
        let total = taken + skipped
        let pct = total > 0 ? Int(Double(taken) / Double(total) * 100) : 0
        let display = total > 0 ? "\(pct)%" : "—"
        return "| \(name) | \(taken) | \(skipped) | \(display) |"
    }

    private func weakestPeriod(
        morning: (Int, Int),
        afternoon: (Int, Int),
        evening: (Int, Int)
    ) -> String? {
        func rate(_ p: (Int, Int)) -> Double? {
            let total = p.0 + p.1
            guard total > 0 else { return nil }
            return Double(p.0) / Double(total)
        }
        let entries: [(String, Double)] = [
            (L("report.period.morning_short"), rate(morning) ?? 1.1),
            (L("report.period.afternoon_short"), rate(afternoon) ?? 1.1),
            (L("report.period.evening_short"), rate(evening) ?? 1.1)
        ].filter { $0.1 < 1.1 }
        return entries.min(by: { $0.1 < $1.1 })?.0
    }

    /// Concrete, prioritized actions for tomorrow.
    private func renderActionPlan(
        score: HealthScore,
        breakEvents: [BreakEvent],
        longestContinuousSession: TimeInterval
    ) -> String {
        var actions: [(priority: Int, text: String)] = []

        if score.breakCompliance < 30 {
            actions.append((1, L("report.action.priority.compliance")))
        }
        if longestContinuousSession > EyeGuardConstants.mandatoryBreakInterval {
            actions.append((1, L("report.action.priority.hardcap")))
        }
        if score.continuousUseDiscipline < 20 {
            actions.append((2, L("report.action.priority.discipline")))
        }
        if score.screenTimeScore < 10 {
            actions.append((2, L("report.action.priority.reduce")))
        }
        if score.breakQuality < 5 {
            actions.append((3, L("report.action.priority.quality")))
        }

        // Always-include positive habit
        actions.append((3, L("report.action.priority.hydration")))
        actions.append((3, L("report.action.priority.eod")))

        let sorted = actions.sorted { $0.priority < $1.priority }
        var lines: [String] = []
        lines.append("**\(L("report.action.intro"))**")
        lines.append("")
        for (i, action) in sorted.enumerated() {
            let icon = action.priority == 1 ? "\u{1F534}" : (action.priority == 2 ? "\u{1F7E0}" : "\u{1F7E2}")
            lines.append("\(i + 1). \(icon) \(action.text)")
        }
        return lines.joined(separator: "\n")
    }

    private func legacyHealthEmojiPlaceholder(_ score: Int) -> String { "" }

    /// Returns session duration: endTime - startTime, or 0 if still ongoing.
    private func sessionDuration(_ s: UsageSession) -> TimeInterval {
        guard let end = s.endTime else { return 0 }
        return end.timeIntervalSince(s.startTime)
    }

    /// Renders the Tip of the Day section using `TipDatabase` (v1.3).
    private func renderTipOfTheDay(date: Date) -> String {
        let tip = TipDatabase.tipOfTheDay(for: date)
        var lines: [String] = []
        lines.append("> **\(tip.localizedTitle)**")
        lines.append(">")
        lines.append("> \(tip.localizedDescription)")
        lines.append(">")
        lines.append("> *\(L("report.tip.source_prefix")) \(tip.source)*")
        return lines.joined(separator: "\n")
    }
}
