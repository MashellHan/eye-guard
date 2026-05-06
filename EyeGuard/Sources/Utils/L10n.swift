//
//  L10n.swift
//  EyeGuard — Utils
//
//  Tiny wrapper around NSLocalizedString that:
//   1. Pins the lookup to the SwiftPM-generated `Bundle.module` so the
//      `.lproj/Localizable.strings` files inside `Resources/` resolve
//      correctly regardless of caller location.
//   2. Provides a single-call `String(format:locale:arguments:)` shortcut
//      so view code can write `L("key", value)` instead of stitching
//      template + format together at every call site.
//
//  Why a free function rather than a String extension?
//  - Shorter at the call site (`L("…")` vs `String.localized("…")`).
//  - Doesn't pollute String's namespace.
//  - Allows `@inlinable` so the compiler can fold the bundle lookup.
//

import Foundation

/// Look up a localized string by key from the EyeGuard bundle.
///
/// - Parameters:
///   - key: Catalog key, format `<scope>.<context>.<name>` (lowercase + dot).
///   - args: Optional `CVarArg` substitutions for `%@`, `%d`, `%lld`, etc.
/// - Returns: The localized template, or — when `args` is non-empty — the
///   template formatted with `Locale.current`.
func L(_ key: String, _ args: CVarArg...) -> String {
    let template = NSLocalizedString(key, bundle: .module, comment: "")
    if args.isEmpty {
        return template
    }
    return String(format: template, locale: Locale.current, arguments: args)
}
