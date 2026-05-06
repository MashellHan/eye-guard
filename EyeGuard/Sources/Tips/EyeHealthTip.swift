import Foundation

/// A single eye health tip sourced from ophthalmological guidelines.
///
/// Each tip is bilingual (English/Chinese) and cites its medical source
/// (e.g., AAO, WHO, OSHA). Used in the mascot speech bubble rotation,
/// daily reports, and on-demand tip display.
struct EyeHealthTip: Identifiable, Sendable {
    let id: Int
    let title: String
    let titleChinese: String
    let description: String
    let descriptionChinese: String
    let source: String
    let icon: String

    /// Returns the full bilingual display text for the speech bubble.
    var bubbleText: String {
        "\(title)\n\(titleChinese)"
    }

    /// Returns a compact single-line display for the speech bubble.
    var shortBubbleText: String {
        "💡 \(titleChinese)"
    }

    /// Locale-aware title — Chinese when the resolved language is `zh`,
    /// English otherwise. Tips are baked-in bilingual content (see
    /// `TipDatabase`), so this stays out of the catalog and just selects
    /// the correct field at read time.
    var localizedTitle: String {
        Self.preferChinese ? titleChinese : title
    }

    /// Locale-aware description — same field-pick policy as `localizedTitle`.
    var localizedDescription: String {
        Self.preferChinese ? descriptionChinese : description
    }

    /// True when the user's resolved UI language is some flavour of Chinese.
    /// `Locale.current` reflects the active `AppleLanguages` write performed
    /// by `LanguageManager`, so this stays in sync with the picker.
    private static var preferChinese: Bool {
        Locale.current.language.languageCode?.identifier == "zh"
    }
}
