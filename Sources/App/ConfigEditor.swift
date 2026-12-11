import SwiftUI

// The ventoy.json editor: opens <volume>/ventoy/ventoy.json, edits it section by section and saves it back.
// Present it with `ConfigEditorView(volume: URL)` (a sheet or a window), `volume` being the mount point of the stick's
// data partition. All the rules live in `VentoyConfig` (Core); this file is only the form.

// MARK: - Model

@MainActor
final class ConfigEditorModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case ready
        case invalid(String)  // the file exists but cannot be read: shown read-only
    }

    private struct Snapshot {
        var config: Result<VentoyConfig, Error>
        var existed: Bool
        var images: [String]
        var folders: [String]
        var templates: [String]
        var persistenceFiles: [String]
    }

    let volume: URL
    @Published var phase: Phase = .loading
    @Published var config = VentoyConfig()
    @Published private(set) var saved = VentoyConfig()
    @Published private(set) var fileExisted = false
    @Published var notice: String?
    @Published var failure: String?
    @Published private(set) var images: [String] = []
    @Published private(set) var folders: [String] = []
    @Published private(set) var templates: [String] = []
    @Published private(set) var persistenceFiles: [String] = []

    init(volume: URL) { self.volume = volume }

    var path: String { VentoyConfig.fileURL(in: volume).path }
    var isDirty: Bool { config != saved }
    var errors: [ConfigIssue] { config.validate().filter { $0.severity == .error } }
    var warnings: [ConfigIssue] { config.validate().filter { $0.severity == .warning } }
    var canSave: Bool { phase == .ready && isDirty && errors.isEmpty }

    func load() {
        phase = .loading
        notice = nil
        failure = nil
        let volume = self.volume
        Task {
            let snapshot = await Task.detached { () -> Snapshot in
                Snapshot(
                    config: Result { try VentoyConfig.load(volume: volume) },
                    existed: FileManager.default.fileExists(atPath: VentoyConfig.fileURL(in: volume).path),
                    images: VentoyConfig.discoverImages(in: volume),
                    folders: VentoyConfig.discoverDirectories(in: volume),
                    templates: VentoyConfig.discoverTemplates(in: volume),
                    persistenceFiles: VentoyConfig.discoverPersistenceFiles(in: volume))
            }.value
            images = snapshot.images
            folders = snapshot.folders
            templates = snapshot.templates
            persistenceFiles = snapshot.persistenceFiles
            fileExisted = snapshot.existed
            switch snapshot.config {
            case .success(let loaded):
                config = loaded
                saved = loaded
                phase = .ready
            case .failure(let error):
                config = VentoyConfig()
                saved = VentoyConfig()
                phase = .invalid(error.localizedDescription)
            }
        }
    }

    func save() {
        notice = nil
        failure = nil
        do {
            let hadFile = FileManager.default.fileExists(atPath: path)
            try config.save(to: volume)
            saved = config
            fileExisted = true
            notice = hadFile ? LC.configSaved.format(VentoyConfig.backupName) : LC.configSavedFirst.string
        } catch {
            failure = error.localizedDescription
        }
    }

    func revert() {
        config = saved
        notice = nil
        failure = nil
    }

    // MARK: Bindings for the "control" options

    func flag(_ key: ControlKey) -> Binding<Bool> {
        Binding(
            get: { self.config.isOn(key) },
            set: { self.config.set(key, to: $0 ? "1" : "0") })
    }

    func text(_ key: ControlKey) -> Binding<String> {
        Binding(
            get: { self.config.value(for: key) ?? "" },
            set: { self.config.set(key, to: $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0) })
    }

    func choice(_ key: ControlKey, options: [String]) -> Binding<String> {
        Binding(
            get: { self.config.value(for: key) ?? key.documentedDefault ?? options.first ?? "" },
            set: { self.config.set(key, to: $0) })
    }

    func seconds(_ key: ControlKey) -> Binding<Int?> {
        Binding(
            get: { self.config.value(for: key).flatMap { Int($0) } },
            set: { self.config.set(key, to: $0.map(String.init)) })
    }

    var theme: Binding<Theme> {
        Binding(get: { self.config.theme ?? Theme() }, set: { self.config.theme = $0 })
    }
}

// MARK: - Editor

struct ConfigEditorView: View {
    @StateObject private var model: ConfigEditorModel

    init(volume: URL) { _model = StateObject(wrappedValue: ConfigEditorModel(volume: volume)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                switch model.phase {
                case .loading:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(LC.configLoading.string)
                    }
                case .invalid(let reason):
                    InvalidFileCard(model: model, reason: reason)
                case .ready:
                    if !model.fileExisted {
                        Label(LC.configNoFile.string, systemImage: "doc.badge.plus").foregroundStyle(.secondary)
                    }
                    ControlCard(model: model, title: LC.sectionMenu.string, keys: ConfigEditorLayout.menu)
                    ControlCard(model: model, title: LC.sectionFiles.string, keys: ConfigEditorLayout.files)
                    ControlCard(model: model, title: LC.sectionWindows.string, keys: ConfigEditorLayout.windows)
                    ThemeCard(model: model)
                    AliasCard(model: model)
                    AutoInstallCard(model: model)
                    PersistenceCard(model: model)
                    ProblemsCard(model: model)
                    FooterBar(model: model)
                }
            }
            .padding(24)
        }
        .frame(minWidth: 580, minHeight: 640)
        .task { model.load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LC.configTitle.string).font(.title2.weight(.semibold))
            Text(LC.configSubtitle.string).font(.callout).foregroundStyle(.secondary).wrapped()
            Text(LC.configFile.format(model.path)).font(.caption).foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}

/// Which "control" options go in which card (every documented option appears in exactly one).
enum ConfigEditorLayout {
    static let menu: [ControlKey] = [
        .menuLanguage, .defaultMenuMode, .treeViewMenuStyle, .sortCaseSensitive, .menuTimeout, .secondaryBootMenu,
        .secondaryTimeout, .defaultSearchRoot, .maxSearchLevel, .defaultImage,
    ]
    static let files: [ControlKey] = [
        .filtDotUnderscoreFile, .fileFilterISO, .fileFilterWIM, .fileFilterEFI, .fileFilterIMG, .fileFilterVHD,
        .fileFilterVTOY,
    ]
    static let windows: [ControlKey] = [
        .win11BypassCheck, .win11BypassNRO, .winUEFIResLock, .vhdNoWarning, .secureBootPolicy, .showPasswordAsterisk,
        .defaultKbdLayout,
    ]
}

// MARK: - Cards

struct InvalidFileCard: View {
    @ObservedObject var model: ConfigEditorModel
    let reason: String

    var body: some View {
        Card(title: LC.configInvalidTitle.string) {
            Label(reason, systemImage: "xmark.octagon.fill").foregroundStyle(.red).textSelection(.enabled)
            Text(LC.configInvalidNote.string).font(.callout).foregroundStyle(.secondary).wrapped()
            Button(LC.configReload.string) { model.load() }
        }
    }
}

struct ControlCard: View {
    @ObservedObject var model: ConfigEditorModel
    let title: String
    let keys: [ControlKey]

    var body: some View {
        Card(title: title) {
            ForEach(keys, id: \.self) { key in
                ControlRow(model: model, key: key)
                if key != keys.last { Divider() }
            }
        }
    }
}

struct ControlRow: View {
    @ObservedObject var model: ConfigEditorModel
    let key: ControlKey

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                control
                Spacer(minLength: 8)
                if model.config.value(for: key) != nil {
                    Button(LC.buttonUseDefault.string) { model.config.set(key, to: nil) }
                        .buttonStyle(.link).font(.caption)
                }
            }
            if key == .filtDotUnderscoreFile {
                Label(LC.dotUnderscoreWarning.string, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
            }
            if let hint = LC.hint(for: key) {
                Text(hint).font(.caption).foregroundStyle(.secondary).wrapped()
            }
            Text(defaultCaption).font(.caption2).foregroundStyle(.tertiary)
        }
    }

    private var defaultCaption: String {
        guard let value = key.documentedDefault else { return LC.controlNoDefault.string }
        return LC.controlDefault.format(label(for: value))
    }

    private func label(for value: String) -> String {
        switch key {
        case .winUEFIResLock: return LC.resolutionLockLabel(value)
        case .maxSearchLevel where value == "max": return LC.controlMaxLevelMax.string
        case .defaultMenuMode, .treeViewMenuStyle, .filtDotUnderscoreFile, .sortCaseSensitive, .vhdNoWarning,
            .fileFilterISO, .fileFilterWIM, .fileFilterEFI, .fileFilterIMG, .fileFilterVHD, .fileFilterVTOY,
            .win11BypassCheck, .win11BypassNRO, .secondaryBootMenu, .showPasswordAsterisk, .secureBootPolicy:
            return value == "1" ? "✓" : "✗"
        default: return value
        }
    }

    @ViewBuilder private var control: some View {
        switch key.kind {
        case .flag:
            Toggle(LC.title(for: key), isOn: model.flag(key))
        case .choice(let options):
            LabeledContent(LC.title(for: key)) {
                Picker(selection: model.choice(key, options: options), label: Text(LC.title(for: key))) {
                    ForEach(options, id: \.self) { Text(label(for: $0)).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
        case .text:
            LabeledContent(LC.title(for: key)) {
                HStack {
                    TextField(key.documentedDefault ?? String(), text: model.text(key))
                        .textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                    Menu {
                        ForEach(ControlKey.exampleLanguages, id: \.self) { code in
                            Button(code) { model.config.set(key, to: code) }
                        }
                    } label: {
                        Image(systemName: "chevron.down.circle")
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                }
            }
        case .seconds:
            LabeledContent(LC.title(for: key)) {
                OptionalIntField(value: model.seconds(key), initial: 10, range: 0...86_400)
            }
        case .maxLevel:
            LabeledContent(LC.title(for: key)) {
                Picker(selection: model.choice(key, options: maxLevelOptions), label: Text(LC.title(for: key))) {
                    ForEach(maxLevelOptions, id: \.self) { Text(label(for: $0)).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
        case .path:
            VStack(alignment: .leading, spacing: 4) {
                Text(LC.title(for: key))
                PathField(text: model.text(key), options: model.folders)
            }
        case .image:
            VStack(alignment: .leading, spacing: 4) {
                Text(LC.title(for: key))
                PathField(text: model.text(key), options: model.images)
            }
        }
    }

    private var maxLevelOptions: [String] {
        var options = ["max", "0", "1", "2", "3", "4", "5", "6"]
        if let current = model.config.value(for: key), !options.contains(current) { options.append(current) }
        return options
    }
}

struct ThemeCard: View {
    @ObservedObject var model: ConfigEditorModel

    var body: some View {
        Card(title: LC.sectionTheme.string) {
            Toggle(
                LC.themeUse.string,
                isOn: Binding(
                    get: { model.config.theme != nil },
                    set: { model.config.theme = $0 ? Theme() : nil }))
            if model.config.theme != nil {
                ThemeFields(theme: model.theme)
            }
        }
    }
}

struct ThemeFields: View {
    @Binding var theme: Theme

    private var serialMode: Bool { theme.displayMode == "serial" || theme.displayMode == "serial_console" }
    private var several: Bool { theme.files.items.count > 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            StringListEditor(
                title: LC.themeFiles.string,
                items: Binding(
                    get: { theme.files.items },
                    set: {
                        theme.files.items = $0
                        if $0.count > 1 { theme.files.wasArray = true }
                    }),
                options: [])
            LabeledContent(LC.themeDisplayMode.string) {
                Picker(
                    selection: Binding(get: { theme.displayMode ?? "GUI" }, set: { theme.displayMode = $0 }),
                    label: Text(LC.themeDisplayMode.string)
                ) {
                    ForEach(Theme.displayModes, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            optionalText(LC.themeGfxmode.string, $theme.gfxmode)
            optionalText(LC.themeLeft.string, $theme.left)
            optionalText(LC.themeTop.string, $theme.top)
            optionalText(LC.themeColor.string, $theme.color)
            if serialMode { optionalText(LC.themeSerial.string, $theme.serialParam) }
            if several {
                LabeledContent(LC.themeDefaultFile.string) {
                    OptionalIntField(value: $theme.defaultFile, initial: 0, range: 0...99)
                }
                Toggle(
                    LC.themeResolutionFit.string,
                    isOn: Binding(
                        get: { (theme.resolutionFit ?? 0) == 1 },
                        set: { theme.resolutionFit = $0 ? 1 : 0 }))
            }
            StringListEditor(
                title: LC.themeFonts.string,
                items: Binding(
                    get: { theme.fonts ?? [] },
                    set: { theme.fonts = $0.isEmpty ? nil : $0 }),
                options: [])
            Text(LC.themeNotesFonts.string).font(.caption).foregroundStyle(.secondary).wrapped()
        }
    }

    private func optionalText(_ title: String, _ value: Binding<String?>) -> some View {
        LabeledContent(title) {
            TextField(
                String(),
                text: Binding(
                    get: { value.wrappedValue ?? "" },
                    set: { value.wrappedValue = $0.isEmpty ? nil : $0 })
            )
            .textFieldStyle(.roundedBorder).frame(maxWidth: 220)
        }
    }
}

struct AliasCard: View {
    @ObservedObject var model: ConfigEditorModel

    var body: some View {
        Card(title: LC.sectionAliases.string) {
            if model.config.menuAliases.isEmpty {
                Text(LC.aliasEmpty.string).font(.callout).foregroundStyle(.secondary).wrapped()
            }
            ForEach($model.config.menuAliases) { $alias in
                AliasRow(alias: $alias, images: model.images, folders: model.folders) {
                    model.config.menuAliases.removeAll { $0.id == alias.id }
                }
            }
            AddButton { model.config.menuAliases.append(MenuAlias()) }
        }
    }
}

struct AliasRow: View {
    @Binding var alias: MenuAlias
    let images: [String]
    let folders: [String]
    let onRemove: () -> Void

    private enum Kind: Hashable {
        case file
        case folder
    }

    private var kind: Binding<Kind> {
        Binding(
            get: {
                if case .directory = alias.target { return .folder }
                return .file
            },
            set: { newKind in
                let current = path.wrappedValue
                alias.target = newKind == .file ? .image(current) : .directory(current)
            })
    }

    private var path: Binding<String> {
        Binding(
            get: {
                switch alias.target {
                case .image(let p), .directory(let p): return p
                }
            },
            set: {
                switch alias.target {
                case .image: alias.target = .image($0)
                case .directory: alias.target = .directory($0)
                }
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker(selection: kind, label: Text(LC.fieldPath.string)) {
                    Text(LC.kindFile.string).tag(Kind.file)
                    Text(LC.kindFolder.string).tag(Kind.folder)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                PathField(text: path, options: kind.wrappedValue == .file ? images : folders)
                RemoveButton(action: onRemove)
            }
            TextField(LC.fieldAlias.string, text: $alias.alias).textFieldStyle(.roundedBorder)
        }
        .rowBackground()
    }
}

struct AutoInstallCard: View {
    @ObservedObject var model: ConfigEditorModel

    var body: some View {
        Card(title: LC.sectionAutoInstall.string) {
            if model.config.autoInstall.isEmpty {
                Text(LC.autoInstallEmpty.string).font(.callout).foregroundStyle(.secondary).wrapped()
            }
            ForEach($model.config.autoInstall) { $rule in
                AutoInstallRow(rule: $rule, images: model.images, folders: model.folders, templates: model.templates) {
                    model.config.autoInstall.removeAll { $0.id == rule.id }
                }
            }
            AddButton { model.config.autoInstall.append(AutoInstallRule()) }
        }
    }
}

struct AutoInstallRow: View {
    @Binding var rule: AutoInstallRule
    let images: [String]
    let folders: [String]
    let templates: [String]
    let onRemove: () -> Void

    private enum Kind: Hashable {
        case image
        case parent
    }

    private var kind: Binding<Kind> {
        Binding(
            get: {
                if case .parent = rule.target { return .parent }
                return .image
            },
            set: { newKind in
                let current = path.wrappedValue
                rule.target = newKind == .image ? .image(current) : .parent(current)
            })
    }

    private var path: Binding<String> {
        Binding(
            get: {
                switch rule.target {
                case .image(let p), .parent(let p): return p
                }
            },
            set: {
                switch rule.target {
                case .image: rule.target = .image($0)
                case .parent: rule.target = .parent($0)
                }
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker(selection: kind, label: Text(LC.fieldPath.string)) {
                    Text(LC.kindFile.string).tag(Kind.image)
                    Text(LC.kindParentFolder.string).tag(Kind.parent)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                PathField(text: path, options: kind.wrappedValue == .image ? images : folders)
                RemoveButton(action: onRemove)
            }
            StringListEditor(
                title: LC.fieldTemplates.string,
                items: Binding(
                    get: { rule.templates.items },
                    set: {
                        rule.templates.items = $0
                        if $0.count > 1 { rule.templates.wasArray = true }
                    }),
                options: templates)
            LabeledContent(LC.fieldAutosel.string) {
                OptionalIntField(value: $rule.autosel, initial: 1, range: 0...99)
            }
            LabeledContent(LC.fieldTimeout.string) {
                OptionalIntField(value: $rule.timeout, initial: 10, range: 0...3600)
            }
        }
        .rowBackground()
    }
}

struct PersistenceCard: View {
    @ObservedObject var model: ConfigEditorModel

    var body: some View {
        Card(title: LC.sectionPersistence.string) {
            if model.config.persistence.isEmpty {
                Text(LC.persistenceEmpty.string).font(.callout).foregroundStyle(.secondary).wrapped()
            }
            ForEach($model.config.persistence) { $rule in
                PersistenceRow(rule: $rule, images: model.images, backends: model.persistenceFiles) {
                    model.config.persistence.removeAll { $0.id == rule.id }
                }
            }
            AddButton { model.config.persistence.append(PersistenceRule()) }
            Text(LC.persistenceNote.string).font(.caption).foregroundStyle(.secondary).wrapped()
        }
    }
}

struct PersistenceRow: View {
    @Binding var rule: PersistenceRule
    let images: [String]
    let backends: [String]
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(LC.fieldImage.string)
                PathField(text: $rule.image, options: images)
                RemoveButton(action: onRemove)
            }
            StringListEditor(
                title: LC.fieldBackends.string,
                items: Binding(
                    get: { rule.backends.items },
                    set: {
                        rule.backends.items = $0
                        if $0.count > 1 { rule.backends.wasArray = true }
                    }),
                options: backends)
            LabeledContent(LC.fieldAutosel.string) {
                OptionalIntField(value: $rule.autosel, initial: 1, range: 0...99)
            }
            LabeledContent(LC.fieldTimeout.string) {
                OptionalIntField(value: $rule.timeout, initial: 10, range: 0...3600)
            }
        }
        .rowBackground()
    }
}

struct ProblemsCard: View {
    @ObservedObject var model: ConfigEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !model.errors.isEmpty {
                Card(title: LC.configProblems.string) {
                    ForEach(Array(model.errors.enumerated()), id: \.offset) { _, issue in
                        Label(issue.message, systemImage: "xmark.octagon.fill").font(.callout).foregroundStyle(.red)
                    }
                }
            }
            if !model.warnings.isEmpty {
                Card(title: LC.configWarnings.string) {
                    ForEach(Array(model.warnings.enumerated()), id: \.offset) { _, issue in
                        Label(issue.message, systemImage: "exclamationmark.triangle.fill").font(.callout)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
    }
}

struct FooterBar: View {
    @ObservedObject var model: ConfigEditorModel

    var body: some View {
        HStack {
            if let failure = model.failure {
                Label(failure, systemImage: "xmark.octagon.fill").font(.callout).foregroundStyle(.red)
            } else if let notice = model.notice, !model.isDirty {
                Label(notice, systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(.green)
            } else if model.isDirty {
                Text(LC.configUnsaved.string).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button(LC.configRevert.string) { model.revert() }.disabled(!model.isDirty)
            Button(LC.configSave.string) { model.save() }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!model.canSave)
        }
    }
}

// MARK: - Small pieces

/// A path field with a menu that fills it from what is on the stick.
struct PathField: View {
    @Binding var text: String
    let options: [String]

    var body: some View {
        HStack(spacing: 6) {
            TextField(LC.fieldPath.string, text: $text).textFieldStyle(.roundedBorder)
            PickMenu(options: options) { text = $0 }
        }
    }
}

struct PickMenu: View {
    let options: [String]
    let onPick: (String) -> Void

    var body: some View {
        Menu {
            if options.isEmpty {
                Text(LC.pickNothing.string)
            } else {
                ForEach(options.prefix(300), id: \.self) { option in
                    Button(option) { onPick(option) }
                }
            }
        } label: {
            Image(systemName: "folder")
        }
        .menuStyle(.borderlessButton).fixedSize().help(LC.buttonPick.string)
    }
}

struct StringListEditor: View {
    let title: String
    @Binding var items: [String]
    let options: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline)
            ForEach(Array(items.enumerated()), id: \.offset) { index, _ in
                HStack(spacing: 6) {
                    TextField(LC.fieldPath.string, text: item(index)).textFieldStyle(.roundedBorder)
                    PickMenu(options: options) { picked in
                        if index < items.count { items[index] = picked }
                    }
                    RemoveButton {
                        if index < items.count { items.remove(at: index) }
                    }
                }
            }
            Button {
                items.append(String())
            } label: {
                Label(LC.addPath.string, systemImage: "plus.circle")
            }
            .buttonStyle(.borderless)
        }
    }

    /// A binding that tolerates the row disappearing while SwiftUI still holds it.
    private func item(_ index: Int) -> Binding<String> {
        Binding(
            get: { index < items.count ? items[index] : String() },
            set: { if index < items.count { items[index] = $0 } })
    }
}

/// An optional whole number: a switch to set it, and a stepper once it is set.
struct OptionalIntField: View {
    @Binding var value: Int?
    let initial: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack {
            Toggle(LC.fieldSet.string, isOn: Binding(get: { value != nil }, set: { value = $0 ? initial : nil }))
            if let current = value {
                Stepper(value: Binding(get: { current }, set: { value = $0 }), in: range) {
                    Text(String(current)).monospacedDigit()
                }
            }
        }
    }
}

struct AddButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(LC.buttonAdd.string, systemImage: "plus")
        }
    }
}

struct RemoveButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle")
        }
        .buttonStyle(.borderless).help(LC.buttonRemove.string)
    }
}

extension View {
    /// Lets a long explanation use as many lines as it needs instead of ending in "…".
    fileprivate func wrapped() -> some View {
        fixedSize(horizontal: false, vertical: true)
    }

    fileprivate func rowBackground() -> some View {
        padding(8).background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
    }
}
