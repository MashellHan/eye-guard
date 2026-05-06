import Foundation
import Testing

@testable import EyeGuard

// MARK: - ColorAnalyzer Tests

@Suite("ColorAnalyzer")
struct ColorAnalyzerTests {

    @Test("All color families have display names")
    func colorFamiliesHaveDisplayNames() {
        for family in ColorAnalyzer.ColorFamily.allCases {
            #expect(!family.displayName.isEmpty)
        }
    }

    @Test("All color families have complementary colors")
    func colorFamiliesHaveComplementary() {
        for family in ColorAnalyzer.ColorFamily.allCases {
            let comp = family.complementary
            // Complementary should not be the same (except neutral which maps to green)
            if family != .neutral && family != .green {
                #expect(comp != family)
            }
        }
    }

    @Test("All color families have display colors with valid ranges")
    func colorFamiliesHaveValidDisplayColors() {
        for family in ColorAnalyzer.ColorFamily.allCases {
            let color = family.displayColor
            #expect(color.red >= 0 && color.red <= 1)
            #expect(color.green >= 0 && color.green <= 1)
            #expect(color.blue >= 0 && color.blue <= 1)
        }
    }

    @Test("Blue complementary is green")
    func blueComplementary() {
        #expect(ColorAnalyzer.ColorFamily.blue.complementary == .green)
    }

    @Test("Red complementary is green")
    func redComplementary() {
        #expect(ColorAnalyzer.ColorFamily.red.complementary == .green)
    }

    @Test("Green complementary is blue")
    func greenComplementary() {
        #expect(ColorAnalyzer.ColorFamily.green.complementary == .blue)
    }

    @Test("Yellow complementary is purple")
    func yellowComplementary() {
        #expect(ColorAnalyzer.ColorFamily.yellow.complementary == .purple)
    }

    @Test("Suggestion-count map has entries for all color families")
    func suggestionsHaveAllFamilies() {
        for family in ColorAnalyzer.ColorFamily.allCases {
            let count = ColorAnalyzer.suggestionCounts[family]
            #expect(count != nil, "Missing suggestion count for \(family.rawValue)")
            #expect((count ?? 0) >= 2, "Too few suggestions for \(family.rawValue)")
        }
    }

    @Test("All localized suggestion variants resolve to non-empty strings")
    func allSuggestionMessagesValid() {
        for (family, count) in ColorAnalyzer.suggestionCounts {
            for index in 0..<count {
                let line = L("color.suggestion.\(family.rawValue).\(index)")
                #expect(!line.isEmpty)
                // Resolved string should differ from the raw key (catalog hit).
                #expect(line != "color.suggestion.\(family.rawValue).\(index)")
            }
        }
    }

    @Test("Initial dominant color is neutral")
    @MainActor
    func initialDominantIsNeutral() {
        let analyzer = ColorAnalyzer.shared
        // On fresh start or after reset, should be neutral
        analyzer.resetDaily()
        #expect(analyzer.dominantColorFamily == .neutral)
    }

    @Test("Reset clears analysis count")
    @MainActor
    func resetClearsCount() {
        let analyzer = ColorAnalyzer.shared
        analyzer.resetDaily()
        #expect(analyzer.analysisCount == 0)
        #expect(analyzer.colorHistory.isEmpty)
    }

    @Test("Suggestion bubble text returns non-empty string")
    @MainActor
    func suggestionBubbleTextNotEmpty() {
        let analyzer = ColorAnalyzer.shared
        let text = analyzer.suggestionBubbleText()
        #expect(!text.isEmpty)
    }

    @Test("Current suggestion returns valid tuple")
    @MainActor
    func currentSuggestionValid() {
        let analyzer = ColorAnalyzer.shared
        let suggestion = analyzer.currentSuggestion()
        // Localized line carries the full "<emoji> <message>" — emoji
        // intentionally empty after i18n rework (lives inside the line).
        #expect(!suggestion.message.isEmpty)
    }

    @Test("Most frequent recent color returns neutral when history is empty")
    @MainActor
    func mostFrequentEmptyHistory() {
        let analyzer = ColorAnalyzer.shared
        analyzer.resetDaily()
        #expect(analyzer.mostFrequentRecentColor() == .neutral)
    }

    @Test("Color family raw values are all unique")
    func colorFamilyRawValuesUnique() {
        let rawValues = ColorAnalyzer.ColorFamily.allCases.map(\.rawValue)
        #expect(Set(rawValues).count == rawValues.count)
    }

    @Test("ColorFamily allCases has expected count")
    func colorFamilyCount() {
        #expect(ColorAnalyzer.ColorFamily.allCases.count == 7)
    }
}
