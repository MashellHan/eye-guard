//
//  I18nTests.swift
//  EyeGuard — Tests
//
//  Verifies the i18n infrastructure delivered in I2:
//   - `L()` helper resolves keys from the Resources bundle
//   - `LanguageManager` persists preference + writes AppleLanguages
//   - `EyeHealthTip.localizedTitle` selects the right field based on locale
//   - `AppLanguage.appleLanguagesOverride` returns the expected arrays
//
//  We deliberately don't try to verify Chinese-vs-English at runtime —
//  bundle locale resolution depends on AppleLanguages being set BEFORE
//  the test process loads the bundle, and Swift Testing runs are launched
//  by `swift test` which doesn't honour mid-run AppleLanguages writes.
//  Instead we verify the catalog file exists and contains both locales,
//  and that the helper round-trips a known key.
//

import Foundation
import Testing
@testable import EyeGuard

@Suite("I18n — infrastructure")
struct I18nInfrastructureTests {

    @Test("L() returns the catalog template (not the key) for a known key")
    func lHelperResolvesKey() {
        let resolved = L("notch.health.title")
        // If the .lproj wasn't bundled, NSLocalizedString returns the key
        // verbatim. We ship both en and zh-Hans, so ANY non-key value means
        // the catalog wired up correctly.
        #expect(resolved != "notch.health.title")
    }

    @Test("L() with format args substitutes correctly")
    func lHelperFormatsArgs() {
        // notch.report_title: "EyeGuard Report — %@" / "EyeGuard 报告 — %@"
        let resolved = L("notch.report_title", "2026-05-06")
        #expect(resolved.contains("2026-05-06"))
    }

    @Test("AppLanguage.appleLanguagesOverride returns expected arrays")
    func appleLanguagesOverride() {
        #expect(AppLanguage.system.appleLanguagesOverride == nil)
        #expect(AppLanguage.chinese.appleLanguagesOverride == ["zh-Hans", "en"])
        #expect(AppLanguage.english.appleLanguagesOverride == ["en"])
    }
}

/// T3 (iter 4): per-locale lproj resolution tests.
///
/// The previous suite only checked "result != key", which silently passes even
/// when the resource bundle ships only English (the bug we hit in tester iter 1).
/// These tests open each lproj folder explicitly and assert known string values
/// in both languages — a regression in casing, missing folder, or missing
/// catalog file would now fail loudly at unit-test time.
@Suite("I18n — per-locale bundle resolution (T3 hardening)")
struct I18nBundleResolutionTests {

    /// Resolve a locale's `.lproj` bundle inside `Bundle.module`, tolerating
    /// SPM debug-config casing (it lower-cases `zh-Hans` → `zh-hans` in
    /// `swift build` debug; release preserves canonical casing, and the
    /// build-app.sh post-step renames defensively). Tests need to pass under
    /// debug, so we accept either casing here.
    private func lproj(_ locale: String) throws -> Bundle {
        let candidates = [locale, locale.lowercased()]
        for c in candidates {
            if let path = Bundle.module.path(forResource: c, ofType: "lproj"),
               let b = Bundle(path: path) {
                return b
            }
        }
        Issue.record("Resource bundle missing \(locale).lproj (tried casings: \(candidates))")
        throw CocoaError(.fileNoSuchFile)
    }

    @Test("zh-Hans.lproj resolves Chinese strings for representative keys")
    func zhHansBundleResolvesChinese() throws {
        let zh = try lproj("zh-Hans")
        // Header / section
        #expect(zh.localizedString(forKey: "menubar.section.health_score", value: nil, table: nil) == "护眼分数")
        // Notch label
        #expect(zh.localizedString(forKey: "notch.health.title", value: nil, table: nil) == "护眼分")
        // Prefs tab
        #expect(zh.localizedString(forKey: "prefs.section.general", value: nil, table: nil) == "通用")
        // Prefs language section (the very feature that motivated the fix)
        #expect(zh.localizedString(forKey: "prefs.section.language", value: nil, table: nil) == "语言")
        // Menu action
        #expect(zh.localizedString(forKey: "menubar.action.quit", value: nil, table: nil) == "退出")
    }

    @Test("en.lproj resolves English strings for representative keys")
    func enBundleResolvesEnglish() throws {
        let en = try lproj("en")
        #expect(en.localizedString(forKey: "menubar.section.health_score", value: nil, table: nil) == "Eye Health Score")
        #expect(en.localizedString(forKey: "notch.health.title", value: nil, table: nil) == "Health Score")
        #expect(en.localizedString(forKey: "prefs.section.general", value: nil, table: nil) == "General")
        #expect(en.localizedString(forKey: "prefs.section.language", value: nil, table: nil) == "Language")
        #expect(en.localizedString(forKey: "menubar.action.quit", value: nil, table: nil) == "Quit")
    }

    @Test("Resource bundle ships zh-Hans lproj (canonical or lowercased)")
    func resourceBundleZhHansCasing() throws {
        // BCP-47 region tag is case-sensitive for AppleLanguages matching at
        // runtime. SPM debug builds emit `zh-hans` (lowercased); release
        // builds emit canonical `zh-Hans`; build-app.sh post-step normalises
        // to canonical for the shipped .app. We accept either here so the
        // unit-test suite passes under `swift test` (debug) — the release
        // packaging is verified by the build script's smoke check.
        let canonical = Bundle.module.path(forResource: "zh-Hans", ofType: "lproj")
        let lower = Bundle.module.path(forResource: "zh-hans", ofType: "lproj")
        #expect(canonical != nil || lower != nil, "Neither zh-Hans.lproj nor zh-hans.lproj found.")
    }

    @Test("Bundle.module exposes both en and zh-Hans (case-insensitive) in localizations")
    func resourceBundleAdvertisesBothLocales() {
        // Lower-case for comparison so debug (zh-hans) and release (zh-Hans)
        // both pass.
        let locs = Set(Bundle.module.localizations.map { $0.lowercased() })
        #expect(locs.contains("en"), "Bundle.module.localizations missing 'en'.")
        #expect(locs.contains("zh-hans"), "Bundle.module.localizations missing 'zh-Hans' (case-insensitive).")
    }
}

@Suite("I18n — LanguageManager", .serialized)
@MainActor
struct LanguageManagerTests {

    /// Use an isolated UserDefaults suite so we never pollute the real one.
    /// `removePersistentDomain` between cases gives each test a clean slate.
    /// NOTE: `UserDefaults(suiteName:)` reads fall through to NSGlobalDomain,
    /// so we inspect the suite's persistent domain directly when we need to
    /// distinguish "not set in our suite" from "globally set elsewhere".
    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suite = "eyeguard.i18n.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    /// Reads ONLY the suite-scoped persistent domain (skips fall-through to
    /// the global AppleLanguages set by the host process).
    private func suiteValue(_ defaults: UserDefaults, _ suite: String, _ key: String) -> Any? {
        defaults.persistentDomain(forName: suite)?[key]
    }

    @Test("Default preference is .system when nothing persisted")
    func defaultPreferenceIsSystem() {
        let (defaults, _) = makeIsolatedDefaults()
        let manager = LanguageManager(defaults: defaults)
        #expect(manager.preference == .system)
    }

    @Test("setPreference persists and writes AppleLanguages")
    func setPreferencePersists() {
        let (defaults, suite) = makeIsolatedDefaults()
        let manager = LanguageManager(defaults: defaults)
        let changed = manager.setPreference(.chinese)
        #expect(changed)
        #expect(manager.preference == .chinese)
        #expect(suiteValue(defaults, suite, LanguageManager.preferenceKey) as? String == "chinese")
        let langs = suiteValue(defaults, suite, LanguageManager.appleLanguagesKey) as? [String]
        #expect(langs == ["zh-Hans", "en"])
    }

    @Test("setPreference returns false when value unchanged")
    func setPreferenceNoOpReturnsFalse() {
        let (defaults, _) = makeIsolatedDefaults()
        let manager = LanguageManager(defaults: defaults)
        _ = manager.setPreference(.english)
        let again = manager.setPreference(.english)
        #expect(!again)
    }

    @Test("Switching to .system removes AppleLanguages override")
    func systemPreferenceRemovesOverride() {
        let (defaults, suite) = makeIsolatedDefaults()
        let manager = LanguageManager(defaults: defaults)
        _ = manager.setPreference(.chinese)
        #expect(suiteValue(defaults, suite, LanguageManager.appleLanguagesKey) != nil)
        _ = manager.setPreference(.system)
        #expect(suiteValue(defaults, suite, LanguageManager.appleLanguagesKey) == nil)
    }

    @Test("injectDefaultLanguageIfNeeded writes zh-Hans on a clean install")
    func injectDefaultLanguageOnFreshInstall() {
        let (defaults, suite) = makeIsolatedDefaults()
        LanguageManager.injectDefaultLanguageIfNeeded(defaults: defaults, domainName: suite)
        let langs = suiteValue(defaults, suite, LanguageManager.appleLanguagesKey) as? [String]
        #expect(langs == ["zh-Hans", "en"])
    }

    @Test("injectDefaultLanguageIfNeeded skips when user already has a preference")
    func injectDefaultLanguageRespectsExistingPreference() {
        let (defaults, suite) = makeIsolatedDefaults()
        defaults.set("english", forKey: LanguageManager.preferenceKey)
        LanguageManager.injectDefaultLanguageIfNeeded(defaults: defaults, domainName: suite)
        // Should NOT have written AppleLanguages into the suite.
        #expect(suiteValue(defaults, suite, LanguageManager.appleLanguagesKey) == nil)
    }

    @Test("injectDefaultLanguageIfNeeded skips when AppleLanguages already set")
    func injectDefaultLanguageRespectsExistingAppleLanguages() {
        let (defaults, suite) = makeIsolatedDefaults()
        defaults.set(["fr"], forKey: LanguageManager.appleLanguagesKey)
        LanguageManager.injectDefaultLanguageIfNeeded(defaults: defaults, domainName: suite)
        let langs = suiteValue(defaults, suite, LanguageManager.appleLanguagesKey) as? [String]
        #expect(langs == ["fr"])
    }
}

@Suite("I18n — EyeHealthTip locale-aware accessors")
struct TipLocalizationTests {

    /// EyeHealthTip.localizedTitle reads `Locale.current` at call time, so
    /// we can't reliably force a Chinese return inside the test process.
    /// What we CAN verify: the value is one of the two known fields and
    /// matches the convention (zh→Chinese, otherwise→English).
    @Test("localizedTitle picks one of the two source fields")
    func localizedTitleReturnsKnownField() {
        let tip = EyeHealthTip(
            id: 999,
            title: "TEST_EN",
            titleChinese: "TEST_ZH",
            description: "desc en",
            descriptionChinese: "desc zh",
            source: "test",
            icon: "eye"
        )
        let title = tip.localizedTitle
        #expect(title == "TEST_EN" || title == "TEST_ZH")

        let desc = tip.localizedDescription
        #expect(desc == "desc en" || desc == "desc zh")
    }

    @Test("localizedTitle matches Locale.current language code policy")
    func localizedTitleMatchesCurrentLocale() {
        let tip = EyeHealthTip(
            id: 998,
            title: "EN",
            titleChinese: "ZH",
            description: "ed",
            descriptionChinese: "zd",
            source: "test",
            icon: "eye"
        )
        let isZh = Locale.current.language.languageCode?.identifier == "zh"
        #expect(tip.localizedTitle == (isZh ? "ZH" : "EN"))
    }
}
