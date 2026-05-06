//
//  LanguageManager.swift
//  EyeGuard — App
//
//  Manages user-selected UI language. Three options:
//    - .system: follow macOS preferred language
//    - .chinese: force zh-Hans
//    - .english: force en
//
//  macOS resolves localized resources via `AppleLanguages` in the app's
//  UserDefaults. Switching language at runtime requires a restart because
//  SwiftUI / NSLocalizedString cache bundle lookups; we surface a "restart
//  required" alert from the Preferences picker rather than attempt
//  hot-reload (see plan §D6 / R4).
//
//  Default-language injection (writing `["zh-Hans", "en"]` when no
//  AppleLanguages array exists yet) lives in AppDelegate.willFinishLaunching
//  — that runs before the first SwiftUI body, which is the only safe spot.
//

import Foundation
import Observation

/// User-facing language preference.
public enum AppLanguage: String, CaseIterable, Sendable {
    case system
    case chinese
    case english

    /// The `AppleLanguages` array we should write for this preference, or
    /// `nil` to indicate "remove the override and follow the system".
    var appleLanguagesOverride: [String]? {
        switch self {
        case .system:  return nil
        case .chinese: return ["zh-Hans", "en"]
        case .english: return ["en"]
        }
    }
}

@MainActor
@Observable
public final class LanguageManager {
    public static let shared = LanguageManager()

    /// UserDefaults key storing the *user choice* (system / chinese / english).
    /// The actual `AppleLanguages` array is derived from this.
    public nonisolated static let preferenceKey = "eyeguard.language.preference"

    /// macOS-standard key for resolving localized bundles. NEVER rename.
    public nonisolated static let appleLanguagesKey = "AppleLanguages"

    /// Currently selected preference. Mutating writes both this key and
    /// `AppleLanguages` so the next launch picks up the new locale.
    public private(set) var preference: AppLanguage

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: Self.preferenceKey),
           let parsed = AppLanguage(rawValue: raw) {
            self.preference = parsed
        } else {
            self.preference = .system
        }
    }

    /// Apply a new language preference. Persists to UserDefaults and updates
    /// `AppleLanguages` for the next app launch. Returns `true` when the
    /// caller should prompt the user to restart (i.e. the preference
    /// actually changed).
    @discardableResult
    public func setPreference(_ new: AppLanguage) -> Bool {
        guard new != preference else { return false }
        preference = new
        defaults.set(new.rawValue, forKey: Self.preferenceKey)
        if let override = new.appleLanguagesOverride {
            defaults.set(override, forKey: Self.appleLanguagesKey)
        } else {
            defaults.removeObject(forKey: Self.appleLanguagesKey)
        }
        return true
    }

    /// Inject the *default* AppleLanguages on first run. Only writes when
    /// neither a user preference nor an AppleLanguages override already
    /// exists *in the inspected domain* — i.e. brand-new install — so we
    /// never override a user choice.
    ///
    /// We deliberately inspect a scoped persistent domain (rather than
    /// `array(forKey:)`, which falls through to NSGlobalDomain) so the
    /// very first launch on a system where the user has *never set*
    /// `AppleLanguages` for our app still gets the Chinese-first default
    /// per plan §D5.
    ///
    /// - Parameters:
    ///   - defaults: Target UserDefaults (typically `.standard`).
    ///   - domainName: Persistent domain to inspect. Defaults to the main
    ///     bundle identifier in production; tests pass an isolated suite.
    public nonisolated static func injectDefaultLanguageIfNeeded(
        defaults: UserDefaults = .standard,
        domainName: String? = nil
    ) {
        let name = domainName ?? Bundle.main.bundleIdentifier ?? ""
        let domain = defaults.persistentDomain(forName: name) ?? [:]
        if domain[preferenceKey] != nil { return }
        if domain[appleLanguagesKey] != nil { return }
        defaults.set(["zh-Hans", "en"], forKey: appleLanguagesKey)
    }
}
