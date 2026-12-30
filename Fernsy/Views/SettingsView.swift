import FernsyCore
import FernsyPlayer
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case accounts, playback, recordings, icloud, youthProtection, assistants
    var id: String { rawValue }
}

struct SettingsView: View {
    @State private var tab: SettingsTab = Self.initialTab

    var body: some View {
        TabView(selection: $tab) {
            AccountsSettings()
                .tabItem { Label("Accounts", systemImage: "person.crop.circle") }
                .tag(SettingsTab.accounts)
            PlaybackSettings()
                .tabItem { Label("Playback", systemImage: "play.rectangle") }
                .tag(SettingsTab.playback)
            RecordingSettings()
                .tabItem { Label("Recordings", systemImage: "record.circle") }
                .tag(SettingsTab.recordings)
            ICloudSettings()
                .tabItem { Label("iCloud", systemImage: "icloud") }
                .tag(SettingsTab.icloud)
            YouthProtectionSettings()
                .tabItem { Label("Youth Protection", systemImage: "hand.raised") }
                .tag(SettingsTab.youthProtection)
            AssistantSettings()
                .tabItem { Label("Assistants", systemImage: "bubble.left.and.text.bubble.right") }
                .tag(SettingsTab.assistants)
        }
        .frame(width: 560)
    }

    /// IPTV_TESTSETTINGS=<tab> (DEBUG) opens Settings on that tab.
    private static var initialTab: SettingsTab {
        #if DEBUG
        if let tab = ProcessInfo.processInfo.environment["IPTV_TESTSETTINGS"].flatMap(SettingsTab.init) { return tab }
        #endif
        return .accounts
    }
}

private struct AccountsSettings: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var jellyfin: JellyfinStore
    @AppStorage(SegmentPreferences.autoplayKey) private var autoplayNext = true
    @AppStorage(SegmentPreferences.skippingKey) private var skipSegments = SegmentPreferences.Skipping.button.rawValue
    @ObservedObject private var vpnGuard = VPNGuardState.shared
    @State private var addingAccount: AccountKind?
    @State private var confirmJellyfinSignOut = false
    @State private var confirmRemoveDownloads = false

    var body: some View {
        Form {
            Section {
                if let creds = app.credentials {
                    LabeledContent("Server", value: creds.server)
                    LabeledContent("User", value: creds.username)
                    if let expires = app.account?.expiresAt {
                        LabeledContent("Valid until", value: expires.formatted(date: .long, time: .omitted))
                    }
                    if let max = app.account?.maxConnections {
                        LabeledContent("Max. connections", value: String(max))
                    }
                    if let updated = app.lastUpdated {
                        LabeledContent("Catalog updated", value: updated.formatted(date: .abbreviated, time: .shortened))
                    }
                    Toggle("Movies", isOn: $app.showsIPTVMovies)
                    Toggle("Series", isOn: $app.showsIPTVSeries)
                    HStack {
                        Button("Refresh Catalog") { Task { await app.loadCatalog(forceRefresh: true) } }
                            .disabled(app.isLoading)
                        Spacer()
                        Button("Sign Out", role: .destructive) { app.logout() }
                    }
                } else {
                    Button("Add IPTV Account …") { addingAccount = .iptv }
                }
            } header: {
                Text("IPTV")
            } footer: {
                if app.credentials != nil {
                    Text("Sections that are switched off are not loaded or searched. Favorites and resume positions are kept.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            // "IPTV only with VPN" (vpn-guard): per Mac, and the line below says what Fernsy sees
            // also while it is off, so the detection can be checked first.
            Section {
                Toggle("IPTV only with VPN", isOn: Binding(get: { vpnGuard.isEnabled }, set: { vpnGuard.setEnabled($0) }))
                LabeledContent("VPN on this Mac") {
                    Label(vpnGuard.isVPNConnected ? "Connected" : "Not connected",
                          systemImage: vpnGuard.isVPNConnected ? "lock.shield.fill" : "lock.open")
                        .foregroundStyle(vpnGuard.isVPNConnected ? AnyShapeStyle(.green) : AnyShapeStyle(vpnGuard.isEnabled ? Theme.warning : Color.secondary))
                }
            } footer: {
                Text("Fernsy contacts your IPTV provider only while this Mac's internet traffic runs through a VPN. Any VPN that carries all traffic counts; a VPN on your router, or one set to leave Fernsy out, cannot be seen. Jellyfin and Fernsy Cloud are not affected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .onAppear { vpnGuard.watch(true) }
            .onDisappear { vpnGuard.watch(false) }
            Section("Jellyfin") {
                if let session = jellyfin.session {
                    LabeledContent("Server", value: "\(session.serverName) (Jellyfin \(session.version))")
                    LabeledContent("Address", value: session.server)
                    LabeledContent("User", value: session.userName)
                    if jellyfin.isExpired {
                        Text("The session has expired.").foregroundStyle(.orange)
                    }
                    Toggle("Play Next Episode Automatically", isOn: $autoplayNext)
                    Picker("Skip Intros and Recaps", selection: $skipSegments) {
                        Text("Show Button").tag(SegmentPreferences.Skipping.button.rawValue)
                        Text("Automatically").tag(SegmentPreferences.Skipping.auto.rawValue)
                        Text("Never").tag(SegmentPreferences.Skipping.never.rawValue)
                    }
                    if let downloads = jellyfin.downloads, !downloads.downloads.isEmpty {
                        // jellyfin-offline-downloads: the storage downloads take on this Mac.
                        LabeledContent("Downloads") {
                            HStack {
                                Text(ByteCountFormatter.string(fromByteCount: downloads.usedBytes, countStyle: .file))
                                    .foregroundStyle(.secondary)
                                Button("Remove All Downloads …", role: .destructive) { confirmRemoveDownloads = true }
                                    .accessibilityIdentifier("settings.removeDownloads")
                            }
                        }
                    }
                    HStack {
                        Button("Refresh Library") { Task { await jellyfin.loadLibrary(forceRefresh: true) } }
                            .disabled(jellyfin.isLoading)
                        if jellyfin.isExpired {
                            Button("Sign In Again …") { addingAccount = .jellyfin }
                        }
                        Spacer()
                        Button("Sign Out", role: .destructive) { confirmJellyfinSignOut = true }
                            .accessibilityIdentifier("settings.jellyfinSignOut")
                    }
                    .confirmationDialog("Sign out of this Jellyfin server?", isPresented: $confirmJellyfinSignOut, titleVisibility: .visible) {
                        Button("Sign Out", role: .destructive) { jellyfin.signOut() }
                    } message: {
                        if jellyfin.downloads?.downloads.isEmpty == false {
                            Text("The account's downloads on this Mac are removed.")
                        }
                    }
                    .confirmationDialog("Remove all downloads?", isPresented: $confirmRemoveDownloads, titleVisibility: .visible) {
                        Button("Remove All Downloads", role: .destructive) { jellyfin.downloads?.removeAll() }
                    } message: {
                        Text("The movies and episodes downloaded from Jellyfin are removed from this Mac. They stay on the server.")
                    }
                } else {
                    Button("Add Jellyfin Server …") { addingAccount = .jellyfin }
                }
            }
            #if DIRECT_DISTRIBUTION
            UpdateSettingsSection(updater: app.updater)
            #endif
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(item: $addingAccount) { kind in
            VStack {
                switch kind {
                case .iptv: IPTVSignInForm { addingAccount = nil }
                case .jellyfin:
                    JellyfinSignInForm(prefillServer: jellyfin.session?.server, prefillUser: jellyfin.session?.userName) { addingAccount = nil }
                }
                Button("Cancel") { addingAccount = nil }.keyboardShortcut(.cancelAction)
            }
            .padding(28)
        }
    }
}

private struct PlaybackSettings: View {
    @EnvironmentObject private var app: AppModel
    @AppStorage(AppModel.timeshiftMinutesKey) private var timeshiftMinutes = 60
    @AppStorage(TrackPreferences.audioKey) private var audioLanguage = ""
    @AppStorage(TrackPreferences.subtitlesKey) private var subtitleMode = "off"

    var body: some View {
        Form {
            Section {
                Picker("Audio Track", selection: $audioLanguage) {
                    Text("System Language (\(SettingsView.languageName(SettingsView.systemLanguage)))").tag("")
                    Divider()
                    ForEach(SettingsView.languages, id: \.self) { code in Text(SettingsView.languageName(code)).tag(code) }
                }
                Picker("Subtitles", selection: $subtitleMode) {
                    Text("Off").tag("off")
                    Text("Forced Only").tag("forced")
                    Divider()
                    ForEach(SettingsView.languages, id: \.self) { code in Text(SettingsView.languageName(code)).tag(code) }
                }
            } header: {
                Text("Language & Subtitles")
            } footer: {
                Text("Applies when playback starts, if the track exists. “Forced only” shows subtitles only for foreign-language passages. If you pick other tracks in the player during a series episode, Fernsy keeps them for the following episodes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Rewind up to", selection: $timeshiftMinutes) {
                    Text("2 minutes").tag(2)
                    Text("15 minutes").tag(15)
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                    Text("2 hours").tag(120)
                }
            } header: {
                Text("Time Shift")
            } footer: {
                Text("The rewind buffer takes about 2–4 GB per hour for HD channels.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: timeshiftMinutes) { _, _ in app.applyTimeshiftSetting() }
    }
}

private struct RecordingSettings: View {
    @AppStorage(Recorder.padBeforeKey) private var padBefore = 10
    @AppStorage(Recorder.padAfterKey) private var padAfter = 10
    @AppStorage(MenuBarSupport.enabledKey) private var showsMenuBarItem = true
    @AppStorage(Recorder.keepAwakeHoursKey) private var keepAwakeHours = 6
    @StateObject private var loginItem = LoginItem()

    var body: some View {
        Form {
            Section {
                MinutesField("Record before", value: $padBefore)
                MinutesField("Record after", value: $padAfter)
                LabeledContent("Location") {
                    HStack {
                        Text("Movies › Fernsy").foregroundStyle(.secondary)
                        Button("Show in Finder") {
                            try? FileManager.default.createDirectory(at: Recorder.folder, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(Recorder.folder)
                        }
                    }
                }
            } header: {
                Text("Recordings")
            } footer: {
                Text("Recordings only run while Fernsy is open.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Keep Mac awake", selection: $keepAwakeHours) {
                    ForEach(Recorder.keepAwakeChoices, id: \.self) { hours in
                        Text(Self.keepAwakeLabel(hours)).tag(hours)
                    }
                }
            } footer: {
                Text(keepAwakeHours < 0
                     ? "Fernsy does not keep the Mac awake. If it goes to sleep, a running recording stops."
                     : "The Mac does not go to sleep on its own during recordings and before scheduled ones. This does not prevent closing the lid on battery or choosing Sleep in the Apple menu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if CloudFeature.isEnabled {
                CloudSettingsSection()
                ServerSettingsSection()
            }
            Section {
                Toggle("Show in menu bar", isOn: $showsMenuBarItem)
                Toggle("Open at Login", isOn: Binding(
                    get: { loginItem.status != .off },
                    set: { loginItem.setEnabled($0) }))
                if loginItem.status == .requiresApproval {
                    LabeledContent {
                        Button("Open Login Items …") { loginItem.openSystemSettings() }
                    } label: {
                        Text("macOS still has to allow opening at login.")
                            .foregroundStyle(.orange)
                    }
                }
            } footer: {
                Text("With the menu bar icon, Fernsy keeps running there after you close all windows. Opened at login, Fernsy starts without a window so that scheduled recordings happen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in loginItem.refresh() }
    }
}

extension RecordingSettings {
    static func keepAwakeLabel(_ hours: Int) -> LocalizedStringKey {
        switch hours {
        case ..<0: "Off"
        case 0: "Always while a recording is scheduled"
        case 1: "1 hour before a recording"
        default: "\(hours) hours before a recording"
        }
    }
}

/// iCloud sync (icloud-sync): the two switches and whether iCloud is there.
private struct ICloudSettings: View {
    @EnvironmentObject private var app: AppModel
    @AppStorage(SyncStore.enabledKey) private var syncChoices = true
    @AppStorage(LoginSync.enabledKey) private var syncLogins = true

    var body: some View {
        Form {
            Section {
                Toggle("Sync with iCloud", isOn: Binding(get: { syncChoices }, set: { app.sync.isEnabled = $0; syncChoices = $0 }))
                Text("Hidden categories and channels, favorites, recently watched channels, where you stopped movies and episodes, audio and subtitle languages and recording padding, on your Macs and Apple TVs.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Sync Logins", isOn: $syncLogins)
                Text("Your provider’s and your Jellyfin server’s address, user and password, end-to-end encrypted in your iCloud. Another Mac or Apple TV offers them when it has no account yet; each signs in to Jellyfin as its own device.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !app.iCloudAvailable {
                Section {
                    Label("iCloud is not available. Sign in to iCloud in System Settings; until then Fernsy keeps this Mac’s settings.", systemImage: "icloud.slash")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .task { await app.refreshSyncedLogins() }
    }
}

private struct YouthProtectionSettings: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        let detected: [(section: LocalizedStringKey, category: XCategory)] =
            app.liveCategories.filter(app.isAdultCategory).map { ("Live TV", $0) }
            + app.movieCategories.filter(app.isAdultCategory).map { ("Movies", $0) }
            + app.seriesCategories.filter(app.isAdultCategory).map { ("Series", $0) }
        Form {
            Section {
                Toggle("Show adult categories", isOn: $app.showAdult)
                Toggle("Show adult channels in Recently Watched", isOn: $app.showAdultInRecent)
                    .disabled(!app.showAdult)
            } footer: {
                Text("Fernsy detects adult categories by their name and hides them along with their content. This is not a parental lock. Adult channels appear in Recently Watched only when both are on.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                if detected.isEmpty {
                    Text("None detected").foregroundStyle(.secondary)
                } else {
                    ForEach(detected.indices, id: \.self) { i in
                        LabeledContent {
                            Text(verbatim: detected[i].category.name)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } label: {
                            Text(detected[i].section)
                        }
                    }
                }
            } header: {
                Text("Detected categories (\(detected.count))")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(detected.count < 8)
        .frame(height: detected.count < 8 ? nil : 460)
        .fixedSize(horizontal: false, vertical: detected.count < 8)
    }
}

extension SettingsView {
    /// Languages offered for audio and subtitles, sorted by their name in the UI language.
    static let languages: [String] = ["ar", "cs", "da", "de", "el", "en", "es", "fi", "fr", "he", "hu", "it", "ja",
                                      "ko", "nb", "nl", "pl", "pt", "ro", "ru", "sv", "tr", "uk", "zh"]
        .sorted { languageName($0).localizedCompare(languageName($1)) == .orderedAscending }

    static var systemLanguage: String {
        Locale.preferredLanguages.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier(.alpha2) } ?? "de"
    }

    static func languageName(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code)?.localizedCapitalized ?? code
    }
}

/// Whole minutes 0…60 as a number field with a stepper; values outside are clamped.
private struct MinutesField: View {
    let label: LocalizedStringKey
    @Binding var value: Int

    init(_ label: LocalizedStringKey, value: Binding<Int>) {
        self.label = label
        _value = value
    }

    static func clamp(_ minutes: Int) -> Int { min(60, max(0, minutes)) }

    var body: some View {
        let clamped = Binding(get: { value }, set: { value = Self.clamp($0) })
        LabeledContent(label) {
            HStack(spacing: 6) {
                TextField("", value: clamped, format: .number)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 48)
                Text("min").foregroundStyle(.secondary)
                Stepper("", value: clamped, in: 0...60).labelsHidden()
            }
        }
    }
}

/// Settings › Assistenten: the local MCP server for Claude and other assistants.
private struct AssistantSettings: View {
    @EnvironmentObject private var app: AppModel

    var body: some View { MCPSettingsForm(mcp: app.mcp) }
}

private struct MCPSettingsForm: View {
    @ObservedObject var mcp: MCPServer

    private var claudeCode: String {
        "claude mcp add --transport http fernsy \(MCPServer.endpoint) --header \"Authorization: Bearer \(mcp.token)\""
    }

    private var claudeDesktop: String {
        """
        "fernsy": {
          "command": "npx",
          "args": ["-y", "mcp-remote", "\(MCPServer.endpoint)", "--header", "Authorization: Bearer \(mcp.token)", "--transport", "http-only"]
        }
        """
    }

    var body: some View {
        Form {
            Section {
                Toggle("MCP Server", isOn: $mcp.isEnabled)
                LabeledContent("Status") { statusText }
                LabeledContent("Address") { Text(verbatim: MCPServer.endpoint).textSelection(.enabled) }
                LabeledContent("Access Token") {
                    HStack {
                        Button("Copy") { copy(mcp.token) }
                        Button("Regenerate") { mcp.regenerateToken() }
                    }
                }
            } footer: {
                Text("Claude and other assistants can read the guide, your history and Fernsy's log (without credentials), schedule recordings and play shows. Only programs on this Mac with the access token can connect, and only while Fernsy is open.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent {
                    Button("Copy Command") { copy(claudeCode) }
                } label: {
                    Text("Run in Terminal")
                }
            } header: {
                Text(verbatim: "Claude Code")
            }
            Section {
                LabeledContent {
                    Button("Add to Claude Desktop …") { MCPDesktopExtension.addToClaude(token: mcp.token) }
                } label: {
                    Text("Install as an extension")
                }
                LabeledContent {
                    Button("Copy Entry") { copy(claudeDesktop) }
                } label: {
                    Text("Set up manually")
                }
            } header: {
                Text(verbatim: "Claude Desktop")
            } footer: {
                Text("Claude Desktop shows an install dialog; after that, Claude can use Fernsy. After \"Regenerate\", add Fernsy again. Manually: paste the entry under \"mcpServers\" in claude_desktop_config.json (needs Node.js).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var statusText: some View {
        switch mcp.status {
        case .off: Text("Off").foregroundStyle(.secondary)
        case .starting: Text("Starting …").foregroundStyle(.secondary)
        case .running: Text("Ready").foregroundStyle(.green)
        case .failed(let message): Text("Error: \(message)").foregroundStyle(.red)
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
