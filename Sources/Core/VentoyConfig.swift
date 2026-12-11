import Foundation

// The model behind the ventoy.json editor: <first partition>/ventoy/ventoy.json, the file Ventoy reads at boot to
// set its menu, theme, names, automatic installs and persistence.
//
// Rules this file follows (from Ventoy's own documentation):
//  - the file is one JSON object, UTF-8, with no comments (Ventoy's parser is "very simple");
//  - "control" is an array of single-key objects whose values are all strings;
//  - every other section is an object or an array of objects, with the keys the docs list.
//
// Everything the editor does not know about is kept as it was, so editing one option never loses another.

// MARK: - JSON values

/// A JSON value that can be compared, so a config that holds unknown keys is still `Equatable`.
indirect enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    /// From what `JSONSerialization` returns.
    static func from(_ any: Any) -> JSONValue {
        switch any {
        case is NSNull:
            return .null
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            let whole = number.int64Value
            if NSNumber(value: whole) == number, let int = Int(exactly: whole) { return .int(int) }
            return .double(number.doubleValue)
        case let string as String:
            return .string(string)
        case let array as [Any]:
            return .array(array.map(JSONValue.from))
        case let object as [String: Any]:
            return .object(object.mapValues(JSONValue.from))
        default:
            return .null
        }
    }

    /// For `JSONSerialization`.
    var foundation: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .int(let i): return i
        case .double(let d): return d
        case .string(let s): return s
        case .array(let a): return a.map(\.foundation)
        case .object(let o): return o.mapValues(\.foundation)
        }
    }
}

// MARK: - Errors and issues

enum ConfigIssueSeverity: Equatable {
    case error
    case warning
}

/// A problem found in the values, before anything is written. Errors block saving; warnings do not.
enum ConfigIssue: Equatable {
    case pathNotAbsolute(field: String, value: String)
    case pathTrailingSlash(field: String, value: String)
    case notNegative(field: String, value: String)
    case notZeroOrOne(field: String, value: String)
    case controlValueNotAllowed(key: String, value: String)
    case displayModeUnknown(value: String)
    case aliasEmpty(field: String)
    case bothTargets(field: String)
    case templateMissing(field: String)
    case backendMissing(field: String)
    // warnings
    case defaultImageOutsideRoot(image: String, root: String)
    case secondaryTimeoutIgnored
    case autoselOutOfRange(field: String, value: Int, count: Int)
    case themeDefaultFileIgnored
    case resolutionFitIgnored
    case serialParamIgnored
    case duplicateTarget(field: String, value: String)

    var severity: ConfigIssueSeverity {
        switch self {
        case .defaultImageOutsideRoot, .secondaryTimeoutIgnored, .autoselOutOfRange, .themeDefaultFileIgnored,
            .resolutionFitIgnored, .serialParamIgnored, .duplicateTarget:
            return .warning
        default:
            return .error
        }
    }

    var message: String {
        switch self {
        case .pathNotAbsolute(let field, let value): return LC.issuePathNotAbsolute.format(field, value)
        case .pathTrailingSlash(let field, let value): return LC.issuePathTrailingSlash.format(field, value)
        case .notNegative(let field, let value): return LC.issueNotNegative.format(field, value)
        case .notZeroOrOne(let field, let value): return LC.issueNotZeroOrOne.format(field, value)
        case .controlValueNotAllowed(let key, let value): return LC.issueControlValue.format(key, value)
        case .displayModeUnknown(let value): return LC.issueDisplayMode.format(value)
        case .aliasEmpty(let field): return LC.issueAliasEmpty.format(field)
        case .bothTargets(let field): return LC.issueBothTargets.format(field)
        case .templateMissing(let field): return LC.issueTemplateMissing.format(field)
        case .backendMissing(let field): return LC.issueBackendMissing.format(field)
        case .defaultImageOutsideRoot(let image, let root): return LC.issueImageOutsideRoot.format(image, root)
        case .secondaryTimeoutIgnored: return LC.issueSecondaryTimeout.string
        case .autoselOutOfRange(let field, let value, let count):
            return LC.issueAutoselRange.format(field, String(value), String(count))
        case .themeDefaultFileIgnored: return LC.issueThemeDefaultFile.string
        case .resolutionFitIgnored: return LC.issueResolutionFit.string
        case .serialParamIgnored: return LC.issueSerialParam.string
        case .duplicateTarget(let field, let value): return LC.issueDuplicate.format(field, value)
        }
    }
}

enum ConfigError: LocalizedError, Equatable {
    case invalidJSON(String)
    case notAnObject
    case wrongType(field: String, expected: String)
    case trailingComma(line: Int)
    case invalid([ConfigIssue])
    case io(String)

    var errorDescription: String? {
        switch self {
        case .invalidJSON(let why): return LC.errorInvalidJSON.format(why)
        case .notAnObject: return LC.errorNotAnObject.string
        case .wrongType(let field, let expected): return LC.errorWrongType.format(field, expected)
        case .trailingComma(let line): return LC.errorTrailingComma.format(String(line))
        case .invalid(let issues): return issues.map(\.message).joined(separator: "\n")
        case .io(let why): return LC.errorIO.format(why)
        }
    }
}

// MARK: - The options of "control"

/// The options Ventoy documents for the "control" plugin.
enum ControlKey: String, CaseIterable {
    case menuLanguage = "VTOY_MENU_LANGUAGE"
    case defaultMenuMode = "VTOY_DEFAULT_MENU_MODE"
    case treeViewMenuStyle = "VTOY_TREE_VIEW_MENU_STYLE"
    case filtDotUnderscoreFile = "VTOY_FILT_DOT_UNDERSCORE_FILE"
    case sortCaseSensitive = "VTOY_SORT_CASE_SENSITIVE"
    case maxSearchLevel = "VTOY_MAX_SEARCH_LEVEL"
    case defaultSearchRoot = "VTOY_DEFAULT_SEARCH_ROOT"
    case menuTimeout = "VTOY_MENU_TIMEOUT"
    case defaultImage = "VTOY_DEFAULT_IMAGE"
    case vhdNoWarning = "VTOY_VHD_NO_WARNING"
    case defaultKbdLayout = "VTOY_DEFAULT_KBD_LAYOUT"
    case fileFilterISO = "VTOY_FILE_FLT_ISO"
    case fileFilterWIM = "VTOY_FILE_FLT_WIM"
    case fileFilterEFI = "VTOY_FILE_FLT_EFI"
    case fileFilterIMG = "VTOY_FILE_FLT_IMG"
    case fileFilterVHD = "VTOY_FILE_FLT_VHD"
    case fileFilterVTOY = "VTOY_FILE_FLT_VTOY"
    case win11BypassCheck = "VTOY_WIN11_BYPASS_CHECK"
    case win11BypassNRO = "VTOY_WIN11_BYPASS_NRO"
    case secondaryBootMenu = "VTOY_SECONDARY_BOOT_MENU"
    case secondaryTimeout = "VTOY_SECONDARY_TIMEOUT"
    case showPasswordAsterisk = "VTOY_SHOW_PASSWORD_ASTERISK"
    case winUEFIResLock = "VTOY_WIN_UEFI_RES_LOCK"
    case secureBootPolicy = "VTOY_SECURE_BOOT_POLICY"

    enum Kind: Equatable {
        case flag  // "0" or "1"
        case choice([String])
        case text  // free text, not empty
        case seconds  // a number of seconds, 0 or more
        case maxLevel  // "max" or a number of levels
        case path  // starts with "/"
        case image  // a path, "VTOY_EXIT" or "Fn>…" (a function-key action)
    }

    static let keyboardLayouts = [
        "QWERTY_USA", "AZERTY", "CZECH_QWERTY", "CZECH_QWERTZ", "DANISH", "DVORAK_USA", "FRENCH", "GERMAN",
        "ITALIANO", "JAPAN_106", "LATIN_USA", "PORTU_BRAZIL", "QWERTY_UK", "QWERTZ", "QWERTZ_HUN",
        "QWERTZ_SLOV_CROAT", "SPANISH", "SWEDISH", "TURKISH_Q", "VIETNAMESE",
    ]

    /// The language codes the documentation shows as examples; any other code is accepted as typed.
    static let exampleLanguages = ["en_US", "zh_CN", "de_DE"]

    var kind: Kind {
        switch self {
        case .menuLanguage: return .text
        case .defaultMenuMode, .treeViewMenuStyle, .filtDotUnderscoreFile, .sortCaseSensitive, .vhdNoWarning,
            .fileFilterISO, .fileFilterWIM, .fileFilterEFI, .fileFilterIMG, .fileFilterVHD, .fileFilterVTOY,
            .win11BypassCheck, .win11BypassNRO, .secondaryBootMenu, .showPasswordAsterisk, .secureBootPolicy:
            return .flag
        case .maxSearchLevel: return .maxLevel
        case .defaultSearchRoot: return .path
        case .menuTimeout, .secondaryTimeout: return .seconds
        case .defaultImage: return .image
        case .defaultKbdLayout: return .choice(Self.keyboardLayouts)
        case .winUEFIResLock: return .choice(["0", "1", "2", "3"])
        }
    }

    /// The default the documentation states, or nil when it states none.
    var documentedDefault: String? {
        switch self {
        case .menuLanguage: return "en_US"
        case .defaultMenuMode, .treeViewMenuStyle, .sortCaseSensitive, .vhdNoWarning, .secureBootPolicy,
            .fileFilterISO, .fileFilterWIM, .fileFilterEFI, .fileFilterIMG, .fileFilterVHD, .fileFilterVTOY:
            return "0"
        case .win11BypassCheck, .win11BypassNRO, .secondaryBootMenu, .showPasswordAsterisk: return "1"
        case .maxSearchLevel: return "max"
        case .defaultKbdLayout: return "QWERTY_USA"
        case .winUEFIResLock: return "3"
        case .filtDotUnderscoreFile, .defaultSearchRoot, .menuTimeout, .defaultImage, .secondaryTimeout: return nil
        }
    }

    func accepts(_ value: String) -> Bool {
        switch kind {
        case .flag: return value == "0" || value == "1"
        case .choice(let options): return options.contains(value)
        case .text: return !value.trimmingCharacters(in: .whitespaces).isEmpty
        case .seconds: return Self.isNonNegativeInteger(value)
        case .maxLevel: return value == "max" || Self.isNonNegativeInteger(value)
        case .path: return value.hasPrefix("/")
        case .image:
            return value.hasPrefix("/") || value == "VTOY_EXIT"
                || value.range(of: #"^F[0-9]+>.+"#, options: .regularExpression) != nil
        }
    }

    static func isNonNegativeInteger(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy(\.isASCII) && s.allSatisfy(\.isNumber)
    }
}

// MARK: - Sections

/// One element of the "control" array. Anything that is not a single key with a string value is kept as it is.
enum ControlItem: Equatable {
    case option(key: String, value: String)
    case opaque([String: JSONValue])
}

/// A path or a list of paths: Ventoy accepts either a string or an array wherever the docs say "string or array".
/// Remembers which one it was, so a file that used a string is written back with a string.
struct StringOrList: Equatable {
    var items: [String]
    var wasArray: Bool

    init(_ items: [String] = [], asArray: Bool = false) {
        self.items = items
        self.wasArray = asArray
    }

    var json: JSONValue {
        items.count == 1 && !wasArray ? .string(items[0]) : .array(items.map(JSONValue.string))
    }

    static func parse(_ value: JSONValue, field: String) throws -> StringOrList {
        switch value {
        case .string(let s):
            return StringOrList([s], asArray: false)
        case .array(let values):
            let strings: [String] = try values.map {
                guard case .string(let s) = $0 else { throw ConfigError.wrongType(field: field, expected: "string") }
                return s
            }
            return StringOrList(strings, asArray: true)
        default:
            throw ConfigError.wrongType(field: field, expected: "string or array of strings")
        }
    }
}

struct Theme: Equatable {
    var files = StringOrList()
    var defaultFile: Int?
    var resolutionFit: Int?
    var gfxmode: String?
    var displayMode: String?
    var serialParam: String?
    var left: String?
    var top: String?
    var color: String?
    var fonts: [String]?
    var extra: [String: JSONValue] = [:]

    static let displayModes = ["GUI", "CLI", "serial", "serial_console"]
}

struct MenuAlias: Equatable, Identifiable {
    enum Target: Equatable {
        case image(String)
        case directory(String)
    }

    var id = UUID()
    var target: Target = .image("")
    var alias = ""
    var extra: [String: JSONValue] = [:]

    static func == (l: MenuAlias, r: MenuAlias) -> Bool {
        l.target == r.target && l.alias == r.alias && l.extra == r.extra
    }
}

struct AutoInstallRule: Equatable, Identifiable {
    enum Target: Equatable {
        case image(String)
        case parent(String)
    }

    var id = UUID()
    var target: Target = .image("")
    var templates = StringOrList()
    var autosel: Int?
    var timeout: Int?
    var extra: [String: JSONValue] = [:]

    static func == (l: AutoInstallRule, r: AutoInstallRule) -> Bool {
        l.target == r.target && l.templates == r.templates && l.autosel == r.autosel && l.timeout == r.timeout
            && l.extra == r.extra
    }
}

struct PersistenceRule: Equatable, Identifiable {
    var id = UUID()
    var image = ""
    var backends = StringOrList()
    var autosel: Int?
    var timeout: Int?
    var extra: [String: JSONValue] = [:]

    static func == (l: PersistenceRule, r: PersistenceRule) -> Bool {
        l.image == r.image && l.backends == r.backends && l.autosel == r.autosel && l.timeout == r.timeout
            && l.extra == r.extra
    }
}

// MARK: - The config

struct VentoyConfig: Equatable {
    static let fileName = "ventoy.json"
    static let backupName = "ventoy.json.bootstick-backup"
    private static let temporaryName = ".ventoy.json.bootstick-tmp"

    var control: [ControlItem] = []
    var theme: Theme?
    var menuAliases: [MenuAlias] = []
    var autoInstall: [AutoInstallRule] = []
    var persistence: [PersistenceRule] = []
    /// Every other top-level key, exactly as it was in the file.
    var other: [String: JSONValue] = [:]

    static func fileURL(in volume: URL) -> URL {
        volume.appendingPathComponent("ventoy", isDirectory: true).appendingPathComponent(fileName)
    }

    // MARK: Control options

    func value(for key: ControlKey) -> String? { value(forRawKey: key.rawValue) }

    func value(forRawKey raw: String) -> String? {
        for case .option(let k, let v) in control where k == raw { return v }
        return nil
    }

    /// Sets an option (replacing the first one with that key and dropping repeats), or removes it when `value` is nil.
    mutating func set(_ key: ControlKey, to value: String?) { set(rawKey: key.rawValue, to: value) }

    mutating func set(rawKey raw: String, to value: String?) {
        var seen = false
        var result: [ControlItem] = []
        for item in control {
            if case .option(let k, _) = item, k == raw {
                if let value, !seen { result.append(.option(key: raw, value: value)) }
                seen = true
            } else {
                result.append(item)
            }
        }
        if let value, !seen { result.append(.option(key: raw, value: value)) }
        control = result
    }

    /// The value in effect: what the file says, else the documented default.
    func effectiveValue(for key: ControlKey) -> String? { value(for: key) ?? key.documentedDefault }

    func isOn(_ key: ControlKey) -> Bool { effectiveValue(for: key) == "1" }

    // MARK: Reading

    init() {}

    init(parsing data: Data) throws {
        var bytes = data
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        if String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }

        // Foundation accepts a trailing comma; Ventoy's parser may not, so it is an error here.
        if let line = Self.lineOfTrailingComma(in: bytes) { throw ConfigError.trailingComma(line: line) }

        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(with: bytes, options: [])
        } catch {
            let ns = error as NSError
            let detail = (ns.userInfo[NSDebugDescriptionErrorKey] as? String) ?? error.localizedDescription
            throw ConfigError.invalidJSON(detail)
        }
        guard case .object(var root) = JSONValue.from(parsed) else { throw ConfigError.notAnObject }

        if let value = root.removeValue(forKey: "control") { control = try Self.parseControl(value) }
        if let value = root.removeValue(forKey: "theme") { theme = try Self.parseTheme(value) }
        if let value = root.removeValue(forKey: "menu_alias") {
            menuAliases = try Self.objects(value, field: "menu_alias").enumerated().map {
                try Self.parseAlias($1, index: $0)
            }
        }
        if let value = root.removeValue(forKey: "auto_install") {
            autoInstall = try Self.objects(value, field: "auto_install").enumerated().map {
                try Self.parseAutoInstall($1, index: $0)
            }
        }
        if let value = root.removeValue(forKey: "persistence") {
            persistence = try Self.objects(value, field: "persistence").enumerated().map {
                try Self.parsePersistence($1, index: $0)
            }
        }
        other = root
    }

    /// Reads <volume>/ventoy/ventoy.json. A missing file is an empty config; an unreadable one is an error and is
    /// never overwritten by this call.
    static func load(volume: URL) throws -> VentoyConfig {
        let url = fileURL(in: volume)
        guard FileManager.default.fileExists(atPath: url.path) else { return VentoyConfig() }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw ConfigError.io(error.localizedDescription) }
        return try VentoyConfig(parsing: data)
    }

    /// The line of the first comma that is followed (ignoring spaces) by "}" or "]", outside any string; nil if none.
    static func lineOfTrailingComma(in bytes: Data) -> Int? {
        var line = 1
        var inString = false
        var escaped = false
        var pendingComma: Int?
        for byte in bytes {
            if byte == 0x0A { line += 1 }
            if inString {
                if escaped {
                    escaped = false
                } else if byte == 0x5C {
                    escaped = true
                } else if byte == 0x22 {
                    inString = false
                }
                continue
            }
            switch byte {
            case 0x22:
                inString = true
                pendingComma = nil
            case 0x2C:
                pendingComma = line
            case 0x20, 0x09, 0x0A, 0x0D:
                break
            case 0x7D, 0x5D:
                if let comma = pendingComma { return comma }
            default:
                pendingComma = nil
            }
        }
        return nil
    }

    // MARK: Validation

    /// Every problem in the values. Errors stop `save`; warnings are only shown.
    func validate() -> [ConfigIssue] {
        var issues: [ConfigIssue] = []

        func absolute(_ field: String, _ value: String) {
            if !value.hasPrefix("/") { issues.append(.pathNotAbsolute(field: field, value: value)) }
        }
        func noTrailingSlash(_ field: String, _ value: String) {
            if value.count > 1 && value.hasSuffix("/") { issues.append(.pathTrailingSlash(field: field, value: value)) }
        }
        func nonNegative(_ field: String, _ value: Int?) {
            if let value, value < 0 { issues.append(.notNegative(field: field, value: String(value))) }
        }

        for case .option(let key, let value) in control {
            if let known = ControlKey(rawValue: key), !known.accepts(value) {
                issues.append(.controlValueNotAllowed(key: key, value: value))
            }
        }
        if let image = value(for: .defaultImage), let root = value(for: .defaultSearchRoot), image.hasPrefix("/"),
            !(image == root || image.hasPrefix(root.hasSuffix("/") ? root : root + "/"))
        {
            issues.append(.defaultImageOutsideRoot(image: image, root: root))
        }
        if value(for: .secondaryTimeout) != nil, effectiveValue(for: .secondaryBootMenu) == "0" {
            issues.append(.secondaryTimeoutIgnored)
        }

        if let theme {
            for (i, file) in theme.files.items.enumerated() { absolute("theme.file[\(i)]", file) }
            for (i, font) in (theme.fonts ?? []).enumerated() { absolute("theme.fonts[\(i)]", font) }
            if let mode = theme.displayMode, !Theme.displayModes.contains(mode) {
                issues.append(.displayModeUnknown(value: mode))
            }
            nonNegative("theme.default_file", theme.defaultFile)
            if let fit = theme.resolutionFit, fit != 0 && fit != 1 {
                issues.append(.notZeroOrOne(field: "theme.resolution_fit", value: String(fit)))
            }
            if theme.defaultFile != nil && !theme.files.wasArray { issues.append(.themeDefaultFileIgnored) }
            if theme.resolutionFit != nil && (theme.files.items.count < 2 || (theme.defaultFile ?? 0) != 0) {
                issues.append(.resolutionFitIgnored)
            }
            if theme.serialParam != nil, let mode = theme.displayMode, mode != "serial" && mode != "serial_console" {
                issues.append(.serialParamIgnored)
            }
        }

        var seen = Set<String>()
        for (i, entry) in menuAliases.enumerated() {
            let field = "menu_alias[\(i)]"
            switch entry.target {
            case .image(let path):
                absolute("\(field).image", path)
                if seen.contains("image:" + path) { issues.append(.duplicateTarget(field: field, value: path)) }
                seen.insert("image:" + path)
            case .directory(let path):
                absolute("\(field).dir", path)
                noTrailingSlash("\(field).dir", path)
                if seen.contains("dir:" + path) { issues.append(.duplicateTarget(field: field, value: path)) }
                seen.insert("dir:" + path)
            }
            if entry.alias.trimmingCharacters(in: .whitespaces).isEmpty { issues.append(.aliasEmpty(field: field)) }
            if entry.extra["image"] != nil || entry.extra["dir"] != nil { issues.append(.bothTargets(field: field)) }
        }

        for (i, rule) in autoInstall.enumerated() {
            let field = "auto_install[\(i)]"
            switch rule.target {
            case .image(let path): absolute("\(field).image", path)
            case .parent(let path):
                absolute("\(field).parent", path)
                noTrailingSlash("\(field).parent", path)
            }
            if rule.extra["image"] != nil || rule.extra["parent"] != nil { issues.append(.bothTargets(field: field)) }
            if rule.templates.items.isEmpty { issues.append(.templateMissing(field: field)) }
            for (j, template) in rule.templates.items.enumerated() { absolute("\(field).template[\(j)]", template) }
            nonNegative("\(field).autosel", rule.autosel)
            nonNegative("\(field).timeout", rule.timeout)
            if let sel = rule.autosel, sel > rule.templates.items.count, !rule.templates.items.isEmpty {
                issues.append(.autoselOutOfRange(field: field, value: sel, count: rule.templates.items.count))
            }
        }

        for (i, rule) in persistence.enumerated() {
            let field = "persistence[\(i)]"
            absolute("\(field).image", rule.image)
            if rule.backends.items.isEmpty { issues.append(.backendMissing(field: field)) }
            for (j, backend) in rule.backends.items.enumerated() { absolute("\(field).backend[\(j)]", backend) }
            nonNegative("\(field).autosel", rule.autosel)
            nonNegative("\(field).timeout", rule.timeout)
            if let sel = rule.autosel, sel > rule.backends.items.count, !rule.backends.items.isEmpty {
                issues.append(.autoselOutOfRange(field: field, value: sel, count: rule.backends.items.count))
            }
        }
        return issues
    }

    // MARK: Writing

    /// The file's bytes: pretty-printed JSON, UTF-8, no byte-order mark, and no "\/" escapes (Ventoy's parser is simple).
    func serialized() throws -> Data {
        var root = other
        if !control.isEmpty {
            root["control"] = .array(
                control.map {
                    switch $0 {
                    case .option(let key, let value): return .object([key: .string(value)])
                    case .opaque(let object): return .object(object)
                    }
                })
        }
        if let theme { root["theme"] = Self.encode(theme) }
        if !menuAliases.isEmpty { root["menu_alias"] = .array(menuAliases.map(Self.encode)) }
        if !autoInstall.isEmpty { root["auto_install"] = .array(autoInstall.map(Self.encode)) }
        if !persistence.isEmpty { root["persistence"] = .array(persistence.map(Self.encode)) }
        do {
            var data = try JSONSerialization.data(
                withJSONObject: JSONValue.object(root).foundation,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            data.append(0x0A)
            return data
        } catch {
            throw ConfigError.io(error.localizedDescription)
        }
    }

    /// Validates, then writes <volume>/ventoy/ventoy.json: a temporary file next to it, the previous file kept as
    /// ventoy.json.bootstick-backup, then a rename over the original. Creates /ventoy when it is missing.
    func save(to volume: URL) throws {
        let errors = validate().filter { $0.severity == .error }
        if !errors.isEmpty { throw ConfigError.invalid(errors) }
        let data = try serialized()

        let fm = FileManager.default
        let dir = volume.appendingPathComponent("ventoy", isDirectory: true)
        let target = dir.appendingPathComponent(Self.fileName)
        let backup = dir.appendingPathComponent(Self.backupName)
        let temporary = dir.appendingPathComponent(Self.temporaryName)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? fm.removeItem(at: temporary)
            try data.write(to: temporary)
            if let handle = try? FileHandle(forWritingTo: temporary) {
                try? handle.synchronize()
                try? handle.close()
            }
            if fm.fileExists(atPath: target.path) {
                try? fm.removeItem(at: backup)
                try fm.copyItem(at: target, to: backup)
            }
            if rename(temporary.path, target.path) != 0 {
                // some file systems refuse to rename over an existing file
                try? fm.removeItem(at: target)
                try fm.moveItem(at: temporary, to: target)
            }
            // exFAT keeps macOS's extended attributes in hidden "._" files: leave none next to ventoy.json
            BootTheme.removeAppleDoubleFiles(under: dir)
        } catch {
            try? fm.removeItem(at: temporary)
            throw ConfigError.io(error.localizedDescription)
        }
    }

    // MARK: Discovery (for the pickers)

    private static let imageExtensions: Set<String> = ["iso", "wim", "img", "vhd", "vhdx", "efi", "vtoy"]
    private static let skippedNames: Set<String> = ["$RECYCLE.BIN", "System Volume Information"]

    /// Image files on the stick as paths from its root ("/ISO/debian.iso"), sorted. Skips names that start with a dot
    /// (macOS "._" files), symbolic links, and anything deeper than `maxDepth` folder levels.
    static func discoverImages(in volume: URL, maxDepth: Int = 6) -> [String] {
        walk(root: volume, prefix: "", maxDepth: maxDepth, files: true) {
            imageExtensions.contains($0.pathExtension.lowercased())
        }
    }

    /// Folders, as paths without a trailing slash ("/ISO/Linux"), sorted. Same limits as `discoverImages`.
    static func discoverDirectories(in volume: URL, maxDepth: Int = 6) -> [String] {
        walk(root: volume, prefix: "", maxDepth: maxDepth, files: false) { _ in true }
    }

    /// Everything in /ventoy/script, the usual home of automatic-install templates.
    static func discoverTemplates(in volume: URL) -> [String] {
        walk(
            root: volume.appendingPathComponent("ventoy/script", isDirectory: true), prefix: "/ventoy/script",
            maxDepth: 3, files: true
        ) { _ in true }
    }

    /// Persistence images (*.dat) anywhere on the stick.
    static func discoverPersistenceFiles(in volume: URL, maxDepth: Int = 6) -> [String] {
        walk(root: volume, prefix: "", maxDepth: maxDepth, files: true) { $0.pathExtension.lowercased() == "dat" }
    }

    private static func walk(
        root: URL, prefix: String, maxDepth: Int, files wantFiles: Bool, limit: Int = 5000,
        matches: (URL) -> Bool
    ) -> [String] {
        var found: [String] = []
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey]
        func visit(_ dir: URL, _ path: String, _ depth: Int) {
            guard found.count < limit,
                let children = try? FileManager.default.contentsOfDirectory(
                    at: dir, includingPropertiesForKeys: keys, options: [])
            else { return }
            for child in children where found.count < limit {
                let name = child.lastPathComponent
                if name.hasPrefix(".") || skippedNames.contains(name) { continue }
                guard let values = try? child.resourceValues(forKeys: Set(keys)), values.isSymbolicLink != true else {
                    continue
                }
                let childPath = path + "/" + name
                if values.isDirectory == true {
                    if !wantFiles { found.append(childPath) }
                    if depth < maxDepth { visit(child, childPath, depth + 1) }
                } else if wantFiles && matches(child) {
                    found.append(childPath)
                }
            }
        }
        visit(root, prefix, 0)
        return found.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

// MARK: - JSON <-> model

extension VentoyConfig {
    fileprivate static func objects(_ value: JSONValue, field: String) throws -> [[String: JSONValue]] {
        guard case .array(let values) = value else { throw ConfigError.wrongType(field: field, expected: "array") }
        return try values.enumerated().map { index, item in
            guard case .object(let object) = item else {
                throw ConfigError.wrongType(field: "\(field)[\(index)]", expected: "object")
            }
            return object
        }
    }

    fileprivate static func string(_ object: inout [String: JSONValue], _ key: String, field: String) throws -> String?
    {
        guard let value = object.removeValue(forKey: key) else { return nil }
        guard case .string(let s) = value else {
            throw ConfigError.wrongType(field: "\(field).\(key)", expected: "string")
        }
        return s
    }

    fileprivate static func integer(_ object: inout [String: JSONValue], _ key: String, field: String) throws -> Int? {
        guard let value = object.removeValue(forKey: key) else { return nil }
        guard case .int(let i) = value else {
            throw ConfigError.wrongType(field: "\(field).\(key)", expected: "integer")
        }
        return i
    }

    fileprivate static func list(
        _ object: inout [String: JSONValue], _ key: String, field: String
    ) throws
        -> StringOrList?
    {
        guard let value = object.removeValue(forKey: key) else { return nil }
        return try StringOrList.parse(value, field: "\(field).\(key)")
    }

    fileprivate static func parseControl(_ value: JSONValue) throws -> [ControlItem] {
        guard case .array(let items) = value else { throw ConfigError.wrongType(field: "control", expected: "array") }
        return try items.enumerated().map { index, item in
            guard case .object(let object) = item else {
                throw ConfigError.wrongType(field: "control[\(index)]", expected: "object")
            }
            if object.count == 1, let (key, inner) = object.first, case .string(let text) = inner {
                return .option(key: key, value: text)
            }
            return .opaque(object)  // several keys, or a value that is not a string: kept untouched
        }
    }

    fileprivate static func parseTheme(_ value: JSONValue) throws -> Theme {
        guard case .object(var object) = value else { throw ConfigError.wrongType(field: "theme", expected: "object") }
        var theme = Theme()
        theme.files = try list(&object, "file", field: "theme") ?? StringOrList()
        theme.defaultFile = try integer(&object, "default_file", field: "theme")
        theme.resolutionFit = try integer(&object, "resolution_fit", field: "theme")
        theme.gfxmode = try string(&object, "gfxmode", field: "theme")
        theme.displayMode = try string(&object, "display_mode", field: "theme")
        theme.serialParam = try string(&object, "serial_param", field: "theme")
        theme.left = try string(&object, "ventoy_left", field: "theme")
        theme.top = try string(&object, "ventoy_top", field: "theme")
        theme.color = try string(&object, "ventoy_color", field: "theme")
        if let fonts = try list(&object, "fonts", field: "theme") { theme.fonts = fonts.items }
        theme.extra = object
        return theme
    }

    fileprivate static func parseAlias(_ object: [String: JSONValue], index: Int) throws -> MenuAlias {
        var object = object
        let field = "menu_alias[\(index)]"
        var entry = MenuAlias()
        let image = try string(&object, "image", field: field)
        let dir = try string(&object, "dir", field: field)
        entry.alias = try string(&object, "alias", field: field) ?? ""
        switch (image, dir) {
        case (let image?, let dir?):
            entry.target = .image(image)
            object["dir"] = .string(dir)  // both: kept, and `validate` reports it
        case (let image?, nil): entry.target = .image(image)
        case (nil, let dir?): entry.target = .directory(dir)
        case (nil, nil): entry.target = .image("")
        }
        entry.extra = object
        return entry
    }

    fileprivate static func parseAutoInstall(_ object: [String: JSONValue], index: Int) throws -> AutoInstallRule {
        var object = object
        let field = "auto_install[\(index)]"
        var rule = AutoInstallRule()
        let image = try string(&object, "image", field: field)
        let parent = try string(&object, "parent", field: field)
        switch (image, parent) {
        case (let image?, let parent?):
            rule.target = .image(image)
            object["parent"] = .string(parent)
        case (let image?, nil): rule.target = .image(image)
        case (nil, let parent?): rule.target = .parent(parent)
        case (nil, nil): rule.target = .image("")
        }
        rule.templates = try list(&object, "template", field: field) ?? StringOrList()
        rule.autosel = try integer(&object, "autosel", field: field)
        rule.timeout = try integer(&object, "timeout", field: field)
        rule.extra = object
        return rule
    }

    fileprivate static func parsePersistence(_ object: [String: JSONValue], index: Int) throws -> PersistenceRule {
        var object = object
        let field = "persistence[\(index)]"
        var rule = PersistenceRule()
        rule.image = try string(&object, "image", field: field) ?? ""
        rule.backends = try list(&object, "backend", field: field) ?? StringOrList()
        rule.autosel = try integer(&object, "autosel", field: field)
        rule.timeout = try integer(&object, "timeout", field: field)
        rule.extra = object
        return rule
    }

    fileprivate static func encode(_ theme: Theme) -> JSONValue {
        var object = theme.extra
        if !theme.files.items.isEmpty || theme.files.wasArray { object["file"] = theme.files.json }
        if let v = theme.defaultFile { object["default_file"] = .int(v) }
        if let v = theme.resolutionFit { object["resolution_fit"] = .int(v) }
        if let v = theme.gfxmode { object["gfxmode"] = .string(v) }
        if let v = theme.displayMode { object["display_mode"] = .string(v) }
        if let v = theme.serialParam { object["serial_param"] = .string(v) }
        if let v = theme.left { object["ventoy_left"] = .string(v) }
        if let v = theme.top { object["ventoy_top"] = .string(v) }
        if let v = theme.color { object["ventoy_color"] = .string(v) }
        if let v = theme.fonts { object["fonts"] = .array(v.map(JSONValue.string)) }
        return .object(object)
    }

    fileprivate static func encode(_ alias: MenuAlias) -> JSONValue {
        var object = alias.extra
        switch alias.target {
        case .image(let path): object["image"] = .string(path)
        case .directory(let path): object["dir"] = .string(path)
        }
        object["alias"] = .string(alias.alias)
        return .object(object)
    }

    fileprivate static func encode(_ rule: AutoInstallRule) -> JSONValue {
        var object = rule.extra
        switch rule.target {
        case .image(let path): object["image"] = .string(path)
        case .parent(let path): object["parent"] = .string(path)
        }
        object["template"] = rule.templates.json
        if let v = rule.autosel { object["autosel"] = .int(v) }
        if let v = rule.timeout { object["timeout"] = .int(v) }
        return .object(object)
    }

    fileprivate static func encode(_ rule: PersistenceRule) -> JSONValue {
        var object = rule.extra
        object["image"] = .string(rule.image)
        object["backend"] = rule.backends.json
        if let v = rule.autosel { object["autosel"] = .int(v) }
        if let v = rule.timeout { object["timeout"] = .int(v) }
        return .object(object)
    }
}
