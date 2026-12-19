// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Observation

/// Immutable snapshot shared by the UI, background work and the tunnel bridge.
/// The extension reads the same signed resources from the containing app.
struct Catalog {
    let tag: String
    let choice: String
    let systemTag: String
    let words: [String:String]
    var locale: Locale { Locale(identifier: tag) }
    var rtl: Bool { ["ar", "he", "fa", "ur"].contains(tag) }

    private static func read(_ name: String) -> [String:String] {
        var root = Bundle.main.bundleURL
        if root.pathExtension == "appex" {
            root.deleteLastPathComponent()
            root.deleteLastPathComponent()
        }
        let file = root.appendingPathComponent("strings", isDirectory:true).appendingPathComponent(name + ".json")
        guard let data = try? Data(contentsOf: file, options: [.mappedIfSafe]),
              let table = try? JSONDecoder().decode([String:String].self, from: data) else { return [:] }
        return table
    }
    static let names = read("languages")
    private static let aliases = read("display")
    private static let han = try! NSRegularExpression(pattern: #"[\u3400-\u9fff]+"#)
    private static let ordinal = try! NSRegularExpression(pattern: #"\u2068?([0-9]{1,10})\u2069?$"#)

    // Labels are for presentation and search only. Keep original selector
    // identifiers and profile data for the core and the editor.
    func policyLabel(_ raw: String) -> String {
        guard !raw.isEmpty else { return raw }
        if let key = Self.aliases["group/" + raw] { return text(key) }
        guard tag != "zh-Hans", raw.unicodeScalars.contains(where: { (0x3400...0x9fff).contains($0.value) }) else { return raw }
        // Keep a Latin ID and its numeric suffix in order around an RTL name.
        let mixed = rtl && raw.unicodeScalars.contains { (65...90).contains($0.value) || (97...122).contains($0.value) }
        let string = NSMutableString(string:raw)
        for match in Self.han.matches(in:raw,range:NSRange(location:0,length:string.length)).reversed() {
            let term = string.substring(with:match.range)
            let translated: String
            if let key = Self.aliases["term/" + term] {
                translated = text(key)
            } else if let region = Self.aliases["region/" + term] {
                translated = locale.localizedString(forRegionCode:region) ?? region
            } else { continue }
            guard translated != term else { continue }
            string.replaceCharacters(in:match.range,with:mixed ? "\u{2068}\(translated)\u{2069}" : translated)
        }
        let localized = string as String
        return mixed && localized != raw ? "\u{2066}\(localized)\u{2069}" : localized
    }
    func localProfileLabel(_ raw: String, demo: Bool) -> String {
        if let key = Self.aliases["profile/" + raw], key == "local" || (demo && key == "direct_only") { return text(key) }
        let source = raw as NSString
        guard let match = Self.ordinal.firstMatch(in:raw,range:NSRange(location:0,length:source.length)),
              Self.aliases["profile/" + source.substring(to:match.range.location) + "{0}"] == "local_name" else { return raw }
        return text("local_name",[source.substring(with:match.range(at:1))])
    }
    func chainLabel(_ raw: String) -> String {
        raw.components(separatedBy:" ‹ ").map(policyLabel).joined(separator:" ‹ ")
    }
    func ruleLabel(_ raw: String) -> String {
        let suffix = ",no-resolve"
        let end = raw.suffix(suffix.count).lowercased() == suffix ? raw.index(raw.endIndex,offsetBy:-suffix.count) : raw.endIndex
        guard let comma = raw[..<end].lastIndex(of:",") else { return raw }
        let start = raw.index(after:comma)
        let target = raw[start..<end].trimmingCharacters(in:.whitespaces)
        let label = policyLabel(target)
        return target == label ? raw : String(raw[..<start]) + label + String(raw[end...])
    }
    static let english = read("en")
    static let errors = read("errors")
    static func match(_ identifier: String) -> String? {
        let parts = identifier.replacingOccurrences(of: "_", with: "-").lowercased().split(separator: "-")
        guard let lang = parts.first else { return nil }
        let result: String
        switch lang {
        case "zh":
            if parts.contains("hans") { result = "zh-Hans" }
            else if parts.contains(where: { ["hant","tw","hk","mo"].contains(String($0)) }) { result = "zh-Hant" }
            else { result = "zh-Hans" }
        case "iw": result = "he"
        case "in": result = "id"
        case "no": result = "nb"
        case "tl": result = "fil"
        default: result = String(lang)
        }
        return names[result] == nil ? nil : result
    }
    init(choice: String, preferred: [String] = Locale.preferredLanguages) {
        let selected = Self.match(choice)
        self.choice = selected ?? ""
        systemTag = preferred.lazy.compactMap(Self.match).first ?? "en"
        tag = selected ?? systemTag
        words = tag == "en" ? Self.english : Self.read(tag)
    }

    private static let slot = try! NSRegularExpression(pattern: #"\{([0-9])\}"#)
    func text(_ key: String, _ args: [Any] = []) -> String {
        let format = words[key] ?? Self.english[key] ?? key
        guard !args.isEmpty else { return format }
        // Search the template once. Values can contain braces and percent signs.
        let string = NSMutableString(string: format)
        for match in Self.slot.matches(in: format, range: NSRange(location: 0, length: string.length)).reversed() {
            guard let n = Int((format as NSString).substring(with: match.range(at: 1))), n < args.count else { continue }
            let value = String(describing: args[n])
            string.replaceCharacters(in: match.range, with: rtl ? "\u{2068}" + value + "\u{2069}" : value)
        }
        return string as String
    }
}

// Every SwiftUI view that reads a translated label observes this snapshot.
// Keep the lock for background readers, and notify observers outside the lock.
@Observable private final class LiveCatalog {
    private let lock = NSLock()
    @ObservationIgnored private var stored: Catalog

    init(_ catalog: Catalog) { stored = catalog }

    var value: Catalog {
        get {
            access(keyPath: \.value)
            return lock.withLock { stored }
        }
        set {
            withMutation(keyPath: \.value) {
                lock.withLock { stored = newValue }
            }
        }
    }
}

enum Translations {
    static let key = "interface.language"
    static let defaults: UserDefaults = {
        #if targetEnvironment(simulator)
        return .standard
        #else
        return UserDefaults(suiteName: Disk.group) ?? .standard
        #endif
    }()
    private static let active = LiveCatalog(Catalog(choice: defaults.string(forKey:key) ?? ""))
    static var current: Catalog { active.value }
    static func select(_ tag: String) {
        guard tag.isEmpty || Catalog.names[tag] != nil else { return }
        defaults.set(tag, forKey:key)
        refresh()
    }
    static func refresh() {
        let choice = defaults.string(forKey:key) ?? ""
        let next = Catalog(choice: choice)
        let previous = current
        if previous.choice != next.choice || previous.systemTag != next.systemTag || previous.tag != next.tag {
            active.value = next
        }
    }
}
func tr(_ key: String, _ args: Any...) -> String {
    Translations.current.text(key, args)
}

// Keep number-unit pairs, counters and transfer rates in reading order.
func metric(_ value: String) -> String {
    Translations.current.rtl ? "\u{2066}" + value + "\u{2069}" : value
}

extension String {
    // Direction isolates only affect rendering, not search.
    private var withoutIsolates: String {
        String(unicodeScalars.filter { !(0x2066...0x2069).contains($0.value) })
    }
    func matchesLabel(_ query: String) -> Bool {
        withoutIsolates.localizedCaseInsensitiveContains(query.withoutIsolates)
    }
}
