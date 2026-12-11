import AppKit
import Combine
import SwiftUI

/// No @main: the entry point is main.swift, which calls BootStickApp.main() when there is no CLI verb.
struct BootStickApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup(L.appName.string) {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 540, idealWidth: 580, minHeight: 640)
                .task {
                    model.refreshDisks()
                    model.prepareVentoy()
                }
        }
        .defaultSize(width: 620, height: 800)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(L.aboutMenuItem.string) { AboutPanel.show() }
            }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            MainColumn().padding(24)
        }
        .onReceive(timer) { _ in model.refreshDisks() }
        .alert(confirmTitle, isPresented: $model.showConfirm) {
            Button(L.buttonCancel.string, role: .cancel) {}
            Button(
                model.mode == .install ? L.buttonEraseAndInstall.string : L.buttonUpdate.string,
                role: model.mode == .install ? .destructive : nil
            ) { model.start() }
        } message: {
            Text(confirmMessage)
        }
        .sheet(isPresented: $model.showConfig) { ConfigSheet() }
    }

    private var confirmTitle: String {
        guard let d = model.selectedDisk else { return L.confirmGeneric.string }
        return model.mode == .install ? L.confirmEraseTitle.format(d.title) : L.confirmUpdateTitle.format(d.title)
    }

    private var confirmMessage: String {
        guard let d = model.selectedDisk else { return "" }
        if model.mode == .update {
            return model.forceUpdate
                ? "\(L.confirmUpdateMessage.string)\n\(L.confirmUpdateForce.string)" : L.confirmUpdateMessage.string
        }
        let vols = d.volumes.filter { !$0.name.isEmpty }.map(\.name)
        let lost = vols.isEmpty ? "" : L.confirmLostVolumes.format(vols.joined(separator: ", "))
        return L.confirmEraseMessage.format(d.id, d.sizeText, d.bus, lost)
    }
}

/// The ventoy.json editor in its own sheet, with a way out.
struct ConfigSheet: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if let volume = model.dataVolume {
                ConfigEditorView(volume: volume)
            } else {
                Label(L.copyNoVolume.string, systemImage: "externaldrive.badge.xmark")
                    .padding(40)
            }
            Divider()
            HStack {
                Spacer()
                Button(L.buttonClose.string) { model.showConfig = false }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(minWidth: 620, minHeight: 700)
    }
}

/// The window content without the ScrollView (so it can be rendered to PNG in snapshots).
struct MainColumn: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            switch model.run {
            case .idle:
                DiskSection()
                ActionSection()
                if model.mode == .install || model.mode == .update { VentoySection() }
                StartButton()
            case .running(let fraction, let message):
                RunningView(fraction: fraction, message: message)
            case .done(let summary):
                DoneView(summary: summary)
            case .failed(let message):
                FailedView(message: message)
            }
            Credit()
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "externaldrive.badge.plus")
                .font(.system(size: 34))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(L.appName.string).font(.title.weight(.semibold))
                Text(L.appTagline.string)
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

/// "Based on Ventoy", at the foot of the window.
struct Credit: View {
    var body: some View {
        HStack(spacing: 4) {
            Spacer()
            Text(L.basedOnVentoy.string)
            Link("ventoy.net", destination: URL(string: "https://www.ventoy.net")!)
            Spacer()
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.top, 4)
    }
}

enum AboutPanel {
    /// The standard About window, with the credit to Ventoy in it.
    static func show() {
        let text = NSMutableAttributedString(
            string: "\(L.appTagline.string)\n\n\(L.basedOnVentoyDetail.string)\n\n\(L.aboutFonts.string)",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        let range = (text.string as NSString).range(of: "www.ventoy.net")
        if range.location != NSNotFound { text.addAttribute(.link, value: "https://www.ventoy.net", range: range) }
        NSApp.orderFrontStandardAboutPanel(options: [.credits: text])
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Sections

struct Card<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
    }
}

struct DiskSection: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Card(title: L.sectionDrive.string) {
            if let err = model.diskListError {
                Label(err, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.callout)
            }
            if model.disks.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "powerplug").foregroundStyle(.secondary)
                    Text(L.drivePlugIn.string).foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            } else {
                ForEach(model.disks) { disk in DiskRow(disk: disk) }
            }
        }
    }
}

struct DiskRow: View {
    @EnvironmentObject var model: AppModel
    let disk: DiskInfo
    private var selected: Bool { model.selectedID == disk.id }

    var body: some View {
        Button {
            model.selectedID = disk.id
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(disk.title).fontWeight(.medium)
                        Text("\(disk.id) · \(disk.sizeText) · \(disk.bus)").foregroundStyle(.secondary)
                    }
                    Text(contents).font(.caption).foregroundStyle(.secondary)
                    if disk.sizeBytes > 256_000_000_000 {
                        Label(L.driveLarge.string, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if disk.blockSize != 512 {
                        Label(L.driveBlockUnsupported.format(String(disk.blockSize)), systemImage: "xmark.octagon.fill")
                            .font(.caption).foregroundStyle(.red)
                    }
                }
                Spacer()
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.12) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disk.blockSize != 512)
    }

    private var contents: String {
        let names = disk.volumes.filter { !$0.name.isEmpty }.map(\.name)
        if names.isEmpty { return disk.hasData ? L.driveContainsUnnamed.string : L.driveEmpty.string }
        return L.driveContains.format(names.joined(separator: ", "))
    }
}

struct ActionSection: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Card(title: L.sectionAction.string) {
            Picker("", selection: $model.mode) {
                ForEach(AppModel.Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch model.mode {
            case .install: InstallOptionsView()
            case .update: UpdateOptionsView()
            case .copy: CopyOptionsView()
            case .settings: SettingsHint()
            }
        }
    }
}

struct InstallOptionsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Label(L.actionInstallHint.string, systemImage: "trash")
            .font(.callout).foregroundStyle(.secondary)
        HStack {
            Text(L.volumeName.string)
            TextField(L.defaultLabel.string, text: $model.label)
                .textFieldStyle(.roundedBorder).frame(width: 160)
            if !model.labelIsValid {
                Text(L.labelRules.string).font(.caption).foregroundStyle(.red)
            }
        }
        HStack {
            Text(L.optionPartitionTable.string)
            Picker("", selection: $model.style) {
                Text(L.optionStyleMBR.string).tag(PartitionStyle.mbr)
                Text(L.optionStyleGPT.string).tag(PartitionStyle.gpt)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 140)
        }
        Text(L.optionStyleHint.string).font(.caption).foregroundStyle(.secondary)
        Toggle(L.optionSecureBoot.string, isOn: $model.secureBoot)
        Text(L.optionSecureBootHint.string).font(.caption).foregroundStyle(.secondary)
        Stepper(value: $model.reserveGB, in: 0...512) {
            Text(L.reserveStepper.format(String(model.reserveGB)))
        }
        Text(L.reserveHint.string)
            .font(.caption).foregroundStyle(.secondary)
    }
}

struct UpdateOptionsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Label(L.actionUpdateHint.string, systemImage: "arrow.triangle.2.circlepath")
            .font(.callout).foregroundStyle(.secondary)
        HStack {
            Text(L.optionSecureBoot.string)
            Picker("", selection: $model.updateSecureBoot) {
                ForEach(AppModel.SecureBootChoice.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 260)
        }
        Toggle(L.optionForceUpdate.string, isOn: $model.forceUpdate)
        StickStatus()
    }
}

/// What a check of the stick found, and what that means for an update.
struct StickStatus: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        switch model.stick {
        case .unknown:
            Button(L.stickCheck.string) { model.checkStick() }
                .disabled(model.selectedDisk == nil)
        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(L.stickChecking.string)
            }
        case .failed(let why):
            VStack(alignment: .leading, spacing: 6) {
                Label(why, systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.callout)
                Button(L.buttonRetry.string) { model.checkStick() }
            }
        case .known(let info):
            VStack(alignment: .leading, spacing: 4) {
                Label(
                    L.stickSummary.format(
                        info.version ?? L.cliUnknownVersion.string, info.style.rawValue.uppercased(),
                        info.secureBoot ? L.wordOn.string : L.wordOff.string),
                    systemImage: "info.circle")
                if let advice = model.updateAdvice {
                    Text(advice).font(.callout).foregroundStyle(.secondary)
                }
                if !info.hasDiskUUID {
                    Label(L.stickNoIdentity.string, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange)
                }
            }
        }
    }
}

struct CopyOptionsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Text(L.copyHint.string).font(.callout).foregroundStyle(.secondary)
        if model.dataVolume == nil {
            Label(L.copyNoVolume.string, systemImage: "externaldrive.badge.xmark")
                .font(.callout).foregroundStyle(.orange)
        } else if let volume = model.dataVolume {
            Text(L.copyFree.format(ByteFormat.string(ISOCopier.freeSpace(at: volume))))
                .font(.caption).foregroundStyle(.secondary)
        }
        HStack {
            Button(L.copyChoose.string) { model.chooseISOs() }
            if !model.isoFiles.isEmpty {
                Text(L.copyFilesTotal.format(String(model.isoFiles.count), ByteFormat.string(model.isoTotalBytes)))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        if model.isoFiles.isEmpty {
            Text(L.copyNoFiles.string).font(.callout).foregroundStyle(.secondary)
        } else {
            ForEach(model.isoFiles, id: \.self) { url in
                HStack {
                    Image(systemName: ISOCopier.isImage(url) ? "opticaldisc" : "exclamationmark.triangle.fill")
                        .foregroundStyle(ISOCopier.isImage(url) ? Color.secondary : Color.orange)
                        .help(ISOCopier.isImage(url) ? "" : L.copyNotImage.string)
                    Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(L.copyRemove.string) { model.removeISO(url) }.buttonStyle(.link)
                }
            }
        }
        Toggle(L.copyOptionOverwrite.string, isOn: $model.copyOverwrite)
        Toggle(L.copyOptionVerify.string, isOn: $model.copyVerify)
        HStack {
            Text(L.copyFolder.string)
            TextField(L.copyFolderPlaceholder.string, text: $model.copySubfolder)
                .textFieldStyle(.roundedBorder).frame(width: 180)
        }
        Text(L.copyFolderHint.string).font(.caption).foregroundStyle(.secondary)
        if !model.copyFolderIsValid {
            Text(L.copyFolderInvalid.string).font(.caption).foregroundStyle(.red)
        }
    }
}

struct SettingsHint: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Label(L.settingsHint.string, systemImage: "slider.horizontal.3")
            .font(.callout).foregroundStyle(.secondary)
        if model.dataVolume == nil {
            Label(L.copyNoVolume.string, systemImage: "externaldrive.badge.xmark")
                .font(.callout).foregroundStyle(.orange)
        } else {
            HStack {
                Button(L.settingsApplyLook.string) { model.applyLook() }
                Button(L.settingsRefreshInfo.string) { model.refreshImageInfo() }
            }
            Text(L.settingsLookHint.string).font(.caption).foregroundStyle(.secondary)
            if let message = model.lookMessage { Text(message).font(.callout).foregroundStyle(.secondary) }
        }
    }
}

struct VentoySection: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Card(title: L.sectionVentoy.string) {
            switch model.ventoy {
            case .checking:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L.ventoyChecking.string)
                }
            case .ready(let assets, let offline):
                Label(
                    offline ? L.ventoyReadyOffline.format(assets.version) : L.ventoyReady.format(assets.version),
                    systemImage: "checkmark.seal.fill"
                )
                .foregroundStyle(.green)
            case .failed(let why):
                VStack(alignment: .leading, spacing: 6) {
                    Label(why, systemImage: "wifi.exclamationmark").foregroundStyle(.red)
                    Button(L.buttonRetry.string) { model.prepareVentoy() }
                }
            }
        }
    }
}

struct StartButton: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack {
            Spacer()
            Button {
                switch model.mode {
                case .install, .update: model.showConfirm = true
                case .copy: model.startCopy()
                case .settings: model.showConfig = true
                }
            } label: {
                Text(title).frame(minWidth: 180)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!model.canStart)
        }
    }

    private var title: String {
        switch model.mode {
        case .install: return L.buttonInstallOnDrive.string
        case .update: return L.buttonUpdateDrive.string
        case .copy: return L.copyButton.format(String(model.isoFiles.count))
        case .settings: return L.buttonOpenSettings.string
        }
    }
}

// MARK: - States

struct RunningView: View {
    @EnvironmentObject var model: AppModel
    let fraction: Double
    let message: String

    var body: some View {
        Card(title: L.runWorking.string) {
            ProgressView(value: fraction).progressViewStyle(.linear)
            Text(message).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
            Label(L.runDoNotRemove.string, systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.orange)
            if model.isCopying {
                Button(L.buttonCancelCopy.string) { model.cancelCopy() }
            }
        }
    }
}

struct DoneView: View {
    @EnvironmentObject var model: AppModel
    let summary: AppModel.Summary

    var body: some View {
        Card(title: title) {
            switch summary.mode {
            case .copy: copyBody
            case .update: updateBody
            default: installBody
            }
            HStack {
                if let mp = summary.mountPoint {
                    Button(summary.mode == .copy ? L.copyShowInFinder.string : L.buttonOpenVolume.string) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: mp))
                    }
                }
                Button(L.buttonEject.string) {
                    model.eject(summary.diskID)
                    model.reset()
                }
                Button(L.buttonBack.string) { model.reset() }
            }
        }
    }

    private var title: String {
        switch summary.mode {
        case .copy: return L.copyDoneTitle.string
        case .update: return summary.wrote ? L.doneUpdated.string : L.stickUpToDate.string
        default: return L.doneInstalled.string
        }
    }

    @ViewBuilder private var installBody: some View {
        Label(L.doneSummary.format(summary.version, summary.diskID), systemImage: "checkmark.circle.fill")
            .foregroundStyle(.green)
        if let note = summary.themeNote {
            Label(L.cliThemeNote.format(note), systemImage: "exclamationmark.triangle").font(.callout)
                .foregroundStyle(.orange)
        }
        Text(L.doneCopyISOs.string).foregroundStyle(.secondary)
        #if arch(arm64)
        Text(L.doneAppleSilicon.string).font(.caption).foregroundStyle(.secondary)
        #endif
    }

    @ViewBuilder private var updateBody: some View {
        if summary.wrote {
            Label(
                L.doneUpdatedFromTo.format(
                    summary.fromVersion ?? L.cliUnknownVersion.string, summary.version, summary.diskID),
                systemImage: "checkmark.circle.fill"
            ).foregroundStyle(.green)
        } else {
            Label(L.doneUpToDate.format(summary.fromVersion ?? summary.version), systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        }
    }

    @ViewBuilder private var copyBody: some View {
        let copied = summary.copied.filter { if case .copied = $0.outcome { true } else { false } }
        let skipped = summary.copied.count - copied.count
        Label(
            L.copyDoneSummary.format(String(copied.count), String(skipped)), systemImage: "checkmark.circle.fill"
        ).foregroundStyle(.green)
        ForEach(copied, id: \.name) { item in
            if case .copied(let sha) = item.outcome {
                Text(L.copyResultLine.format(item.name, String(sha.prefix(16)) + "…"))
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    .help(sha)
            }
        }
        if let note = summary.themeNote {
            Label(note, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
        }
    }
}

struct FailedView: View {
    @EnvironmentObject var model: AppModel
    let message: String

    var body: some View {
        Card(title: L.failedTitle.string) {
            Label(message, systemImage: "xmark.octagon.fill").foregroundStyle(.red).textSelection(.enabled)
            Text(L.failedNote.string)
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                if message.contains(L.privacyPaneName.string) {
                    Button(L.buttonOpenPrivacy.string) {
                        if let url = URL(
                            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
                        {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Button(L.buttonBack.string) { model.reset() }
            }
        }
    }
}
