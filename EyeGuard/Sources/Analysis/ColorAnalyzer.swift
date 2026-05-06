import AppKit
import Foundation
import Observation
import os

/// Analyzes dominant screen colors by periodically capturing a small screenshot
/// and sampling pixel colors to determine the dominant color family.
///
/// Suggests complementary colors to reduce eye strain from prolonged
/// exposure to a single color family.
///
/// Capture method: `CGWindowListCreateImage` (lightweight, no ML required).
/// Sampling frequency: Every 5 minutes.
@Observable
@MainActor
final class ColorAnalyzer: ColorAnalyzing {

    /// Shared singleton instance.
    static let shared = ColorAnalyzer()

    // MARK: - Published State

    /// The currently detected dominant color family.
    private(set) var dominantColorFamily: ColorFamily = .neutral

    /// The suggested complementary color family.
    private(set) var suggestedColorFamily: ColorFamily = .neutral

    /// Number of analyses performed today.
    private(set) var analysisCount: Int = 0

    /// History of detected color families (last 12 = 1 hour at 5-min intervals).
    private(set) var colorHistory: [ColorFamily] = []

    /// Whether the analyzer is currently running.
    private(set) var isRunning: Bool = false

    // MARK: - Color Families

    /// Broad color families detected from screen content.
    enum ColorFamily: String, Sendable, CaseIterable {
        case blue
        case red
        case green
        case yellow
        case purple
        case orange
        case neutral  // Gray, black, white — no strong color

        /// Localized display name (en + zh-Hans via catalog).
        var displayName: String {
            switch self {
            case .blue: return L("color.family.blue")
            case .red: return L("color.family.red")
            case .green: return L("color.family.green")
            case .yellow: return L("color.family.yellow")
            case .purple: return L("color.family.purple")
            case .orange: return L("color.family.orange")
            case .neutral: return L("color.family.neutral")
            }
        }

        /// The complementary color family for balance.
        var complementary: ColorFamily {
            switch self {
            case .blue: return .green
            case .red: return .green
            case .green: return .blue
            case .yellow: return .purple
            case .purple: return .yellow
            case .orange: return .blue
            case .neutral: return .green  // Default suggestion
            }
        }

        /// SwiftUI-compatible color for display.
        var displayColor: (red: Double, green: Double, blue: Double) {
            switch self {
            case .blue: return (0.2, 0.5, 0.9)
            case .red: return (0.9, 0.3, 0.3)
            case .green: return (0.3, 0.8, 0.4)
            case .yellow: return (0.9, 0.8, 0.2)
            case .purple: return (0.6, 0.3, 0.8)
            case .orange: return (0.9, 0.6, 0.2)
            case .neutral: return (0.6, 0.6, 0.6)
            }
        }
    }

    // MARK: - Suggestion Messages

    /// Number of localized suggestion variants per color family. Keys live in
    /// `Localizable.strings` as `color.suggestion.<family>.<index>` for
    /// `index in 0..<count` — keep this map in sync with the catalog.
    nonisolated static let suggestionCounts: [ColorFamily: Int] = [
        .blue: 3, .red: 3, .green: 3, .yellow: 3,
        .purple: 3, .orange: 3, .neutral: 3,
    ]

    // MARK: - Initialization

    private init() {}

    // MARK: - Analysis Task

    private var analysisTask: Task<Void, Never>?

    /// Starts periodic color analysis (every 5 minutes).
    func startAnalysis() {
        guard !isRunning else { return }
        isRunning = true

        analysisTask = Task {
            while !Task.isCancelled {
                await performAnalysis()
                try? await Task.sleep(for: .seconds(300)) // 5 minutes
            }
        }
        Log.colorAnalysis.info("Color analyzer started.")
    }

    /// Stops periodic color analysis.
    func stopAnalysis() {
        analysisTask?.cancel()
        analysisTask = nil
        isRunning = false
        Log.colorAnalysis.info("Color analyzer stopped.")
    }

    /// Performs a single color analysis of the current screen.
    func performAnalysis() async {
        guard let image = captureScreenSample() else {
            Log.colorAnalysis.warning("Failed to capture screen sample.")
            return
        }

        let family = analyzeImage(image)
        dominantColorFamily = family
        suggestedColorFamily = family.complementary
        analysisCount += 1

        // Maintain history (last 12 entries = 1 hour)
        colorHistory = Array((colorHistory + [family]).suffix(12))

        Log.colorAnalysis.info(
            "Analysis #\(self.analysisCount): dominant=\(family.rawValue), suggested=\(family.complementary.rawValue)"
        )
    }

    /// Returns a color suggestion message based on the dominant color.
    ///
    /// The catalog stores a fully-formatted "<emoji> <message>" line per
    /// variant; we no longer split emoji from message at this layer. The
    /// returned tuple keeps the protocol shape: `emoji` is empty and
    /// `message` carries the full localized line. Callers that just need
    /// the bubble text should use `suggestionBubbleText()`.
    func currentSuggestion() -> (message: String, emoji: String) {
        let family = dominantColorFamily
        let count = Self.suggestionCounts[family] ?? Self.suggestionCounts[.neutral] ?? 1
        let index = Int.random(in: 0..<max(count, 1))
        let line = L("color.suggestion.\(family.rawValue).\(index)")
        return (message: line, emoji: "")
    }

    /// Returns the full suggestion text for the mascot speech bubble.
    func suggestionBubbleText() -> String {
        return currentSuggestion().message
    }

    /// Resets daily statistics.
    func resetDaily() {
        analysisCount = 0
        colorHistory = []
        dominantColorFamily = .neutral
        suggestedColorFamily = .neutral
    }

    /// Returns the most frequently detected color family from recent history.
    func mostFrequentRecentColor() -> ColorFamily {
        guard !colorHistory.isEmpty else { return .neutral }

        var counts: [ColorFamily: Int] = [:]
        for family in colorHistory {
            counts[family, default: 0] += 1
        }

        return counts.max(by: { $0.value < $1.value })?.key ?? .neutral
    }

    // MARK: - Screen Capture

    /// Captures a small screenshot of the main display using CGWindowListCreateImage.
    /// Returns nil if capture fails or permissions are not granted.
    private func captureScreenSample() -> CGImage? {
        // Capture the entire main display at reduced quality
        let displayID = CGMainDisplayID()
        let displayBounds = CGDisplayBounds(displayID)

        // We only need a small sample — scale down for performance
        guard let image = CGWindowListCreateImage(
            displayBounds,
            .optionOnScreenOnly,
            kCGNullWindowID,
            [.bestResolution]
        ) else {
            return nil
        }

        return image
    }

    // MARK: - Color Analysis

    /// Analyzes a CGImage by sampling pixels to determine the dominant color family.
    /// Uses grid-based sampling (every 50th pixel) for efficiency.
    private func analyzeImage(_ image: CGImage) -> ColorFamily {
        let width = image.width
        let height = image.height

        guard width > 0, height > 0 else { return .neutral }

        // Create bitmap context to read pixel data
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        let bitsPerComponent = 8

        var pixelData = [UInt8](repeating: 0, count: width * height * bytesPerPixel)

        guard let context = CGContext(
            data: &pixelData,
            width: width,
            height: height,
            bitsPerComponent: bitsPerComponent,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .neutral
        }

        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Sample every 50th pixel in a grid pattern
        let step = 50
        var colorCounts: [ColorFamily: Int] = [:]

        var y = 0
        while y < height {
            var x = 0
            while x < width {
                let offset = (y * width + x) * bytesPerPixel
                let r = Double(pixelData[offset]) / 255.0
                let g = Double(pixelData[offset + 1]) / 255.0
                let b = Double(pixelData[offset + 2]) / 255.0

                let family = classifyColor(r: r, g: g, b: b)
                colorCounts[family, default: 0] += 1

                x += step
            }
            y += step
        }

        // Return the most frequent non-neutral family, or neutral if dominant
        let sorted = colorCounts.sorted { $0.value > $1.value }

        // If neutral is dominant but there's a strong secondary, prefer the secondary
        if let first = sorted.first, first.key == .neutral, sorted.count > 1 {
            let total = sorted.reduce(0) { $0 + $1.value }
            let neutralRatio = Double(first.value) / Double(max(total, 1))

            // If neutral is less than 70%, use the top non-neutral color
            if neutralRatio < 0.7, let second = sorted.dropFirst().first {
                return second.key
            }
        }

        return sorted.first?.key ?? .neutral
    }

    /// Classifies an RGB color into a broad color family.
    private func classifyColor(r: Double, g: Double, b: Double) -> ColorFamily {
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let saturation = maxC > 0 ? (maxC - minC) / maxC : 0

        // Low saturation = neutral (gray/black/white)
        guard saturation > 0.15 else { return .neutral }

        // Calculate hue (0-360)
        let hue: Double
        if maxC == minC {
            return .neutral
        } else if maxC == r {
            hue = 60.0 * ((g - b) / (maxC - minC)).truncatingRemainder(dividingBy: 6)
        } else if maxC == g {
            hue = 60.0 * ((b - r) / (maxC - minC) + 2)
        } else {
            hue = 60.0 * ((r - g) / (maxC - minC) + 4)
        }

        let normalizedHue = hue < 0 ? hue + 360 : hue

        // Classify by hue ranges
        switch normalizedHue {
        case 0..<15: return .red
        case 15..<45: return .orange
        case 45..<75: return .yellow
        case 75..<165: return .green
        case 165..<260: return .blue
        case 260..<330: return .purple
        case 330..<360: return .red
        default: return .neutral
        }
    }
}
