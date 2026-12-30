import FernsyCore
import FernsyPlayer
import SwiftUI

/// Settings (ios-app "Settings"): accounts, adding one, the IPTV films and series switches,
/// playback, hidden categories and channels, youth protection (tv-ios-hidden-and-youth-protection),
/// iCloud, the log and the version. No recording settings on iPhone and iPad.
struct SettingsView: View {
    @EnvironmentObject private var model: TVModel
    @AppStorage(SyncStore.enabledKey) private var syncChoices = true
    @AppStorage(TrackPreferences.audioKey) private var audioLanguage = ""
    @AppStorage(TrackPreferences.subtitlesKey) private var subtitles = "off"
    @State private var showsCloud = false

    var body: some View {
        Form {
            Section("Accounts") {
                if let credentials = model.credentials {
                    NavigationLink { AccountView() } label: {
                        row(Text(verbatim: URL(string: credentials.server)?.host() ?? credentials.server), Text("IPTV"), dot: Color(hex: 0x4CD07D))
                    }
                    .accessibilityIdentifier("settings.account")
                }
                if let session = model.jellyfin.session {
                    NavigationLink { JellyfinAccountView() } label: {
                        row(Text(verbatim: session.serverName), Text("Jellyfin"), dot: model.jellyfin.isOffline ? TVTheme.warning : Color(hex: 0x4CD07D))
                    }
                    .accessibilityIdentifier("settings.jellyfin")
                }
                if model.credentials == nil {
                    NavigationLink("Add IPTV Account") { IPTVSignInView() }.accessibilityIdentifier("add.iptv")
                }
                if model.jellyfin.session == nil {
                    NavigationLink("Add Jellyfin Server") { JellyfinSignInView() }.accessibilityIdentifier("add.jellyfin")
                }
            }
            Section("App") {
                NavigationLink { PlaybackSettingsView() } label: { row(Text("Playback"), Text(playbackSummary)) }
                    .accessibilityIdentifier("settings.playback")
                if CloudFeature.isEnabled {
                    NavigationLink { CloudSettingsView() } label: { row(Text(verbatim: "Fernsy Cloud"), Text(verbatim: cloudSummary)) }
                        .accessibilityIdentifier("settings.cloud")
                }
                if model.credentials != nil {
                    NavigationLink { HiddenItemsView() } label: {
                        row(Text("Hidden"), Text(verbatim: "\(model.hiddenCategories.count + model.hiddenChannels.count)"))
                    }
                    .accessibilityIdentifier("settings.hidden")
                }
                NavigationLink { YouthProtectionView() } label: {
                    row(Text("Youth Protection"), Text(model.showAdult ? "Adult Categories Shown" : "Adult Categories Hidden"))
                }
                .accessibilityIdentifier("settings.youth")
                NavigationLink { ICloudSettingsView() } label: {
                    row(Text("iCloud"), Text(model.iCloudAvailable ? (syncChoices ? "On" : "Off") : "Not Available"))
                }
                .accessibilityIdentifier("settings.icloud")
                NavigationLink("Log") { LogView() }.accessibilityIdentifier("settings.log")
            }
            Section {
                HStack(spacing: 12) {
                    Image("FernsyIcon").resizable().frame(width: 40, height: 40)
                    Text(verbatim: "Fernsy \(Self.version)").foregroundStyle(TVTheme.secondary)
                        .accessibilityIdentifier("settings.version")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(TVTheme.background.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationDestination(isPresented: $showsCloud) { CloudSettingsView() }
        #if DEBUG
        // IPTV_SETTINGS=cloud: opens Fernsy Cloud (screenshots without touch input).
        .onAppear { if ProcessInfo.processInfo.environment["IPTV_SETTINGS"] == "cloud", CloudFeature.isEnabled { showsCloud = true } }
        #endif
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private var playbackSummary: String {
        let audio = audioLanguage.isEmpty ? String(localized: "System language") : LanguageChoice.name(audioLanguage)
        let subs: String = switch subtitles {
        case "off": String(localized: "subtitles off")
        case "forced": String(localized: "forced subtitles")
        default: String(localized: "subtitles \(LanguageChoice.name(subtitles))")
        }
        return "\(audio) · \(subs)"
    }

    private var cloudSummary: String {
        if let account = model.cloud.account, model.cloud.hasAccount { return CloudModel.stateText(account) }
        return model.cloud.hasSubscription ? String(localized: "Active") : String(localized: "No subscription")
    }

    private func row(_ title: Text, _ value: Text, dot: Color? = nil) -> some View {
        HStack {
            if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
            title
            Spacer()
            value.foregroundStyle(TVTheme.tertiary).lineLimit(1)
        }
    }
}

/// The languages offered for audio and subtitles.
enum LanguageChoice {
    static let codes = ["de", "en", "fr", "es", "it", "tr", "pl", "nl"]

    static func name(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code)?.capitalized ?? code
    }
}

private struct AccountView: View {
    @EnvironmentObject private var model: TVModel
    @ObservedObject private var vpnGuard = VPNGuardState.shared
    @State private var confirm = false

    var body: some View {
        Form {
            if let credentials = model.credentials {
                Section {
                    LabeledContent("Server", value: credentials.server)
                    LabeledContent("Username", value: credentials.username)
                    LabeledContent("Streams at a time", value: "\(model.maxConnections)")
                }
                Section {
                    Toggle("Movies", isOn: $model.showsIPTVMovies).accessibilityIdentifier("settings.iptvMovies")
                    Toggle("Series", isOn: $model.showsIPTVSeries).accessibilityIdentifier("settings.iptvSeries")
                } footer: {
                    Text("Sections that are switched off are not loaded or searched. Favorites and resume positions are kept.")
                }
                // "IPTV only with VPN" (vpn-guard): per device, with what Fernsy sees of a VPN
                // right now, also while it is off.
                Section {
                    Toggle("IPTV only with VPN", isOn: Binding(get: { vpnGuard.isEnabled }, set: { vpnGuard.setEnabled($0) }))
                        .accessibilityIdentifier("settings.vpnGuard")
                    // A plain row: as the value of a LabeledContent, the Label made the row
                    // several lines tall on iOS 27.
                    HStack {
                        Text("VPN on this device")
                        Spacer()
                        HStack(spacing: 6) {
                            Image(systemName: vpnGuard.isVPNConnected ? "lock.shield.fill" : "lock.open")
                            Text(vpnGuard.isVPNConnected ? "Connected" : "Not connected")
                        }
                        .foregroundStyle(vpnGuard.isVPNConnected ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("settings.vpnStatus")
                    .accessibilityValue(vpnGuard.isVPNConnected ? "connected" : "not connected")
                } footer: {
                    Text("Fernsy contacts your IPTV provider only while this device's internet traffic runs through a VPN. Any VPN app that carries all traffic counts; a VPN on your router, or one set to leave Fernsy out, cannot be seen. Jellyfin and Fernsy Cloud are not affected.")
                }
                .onAppear { vpnGuard.watch(true) }
                .onDisappear { vpnGuard.watch(false) }
            }
            Section {
                Button("Sign Out", role: .destructive) { confirm = true }.accessibilityIdentifier("settings.signOut")
            }
        }
        .scrollContentBackground(.hidden)
        .background(TVTheme.background.ignoresSafeArea())
        .navigationTitle("IPTV Account")
        .confirmationDialog("Sign out of this account?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { model.signOut() }
        } message: {
            Text("Favorites and hidden channels stay on this device for when you sign in again.")
        }
    }
}

private struct JellyfinAccountView: View {
    @EnvironmentObject private var model: TVModel
    @State private var confirm = false
    @AppStorage(SegmentPreferences.autoplayKey) private var autoplayNext = true
    @AppStorage(SegmentPreferences.skippingKey) private var skipSegments = SegmentPreferences.Skipping.button.rawValue

    var body: some View {
        Form {
            if let session = model.jellyfin.session {
                Section {
                    LabeledContent("Server", value: "\(session.serverName) · \(session.version)")
                    LabeledContent("Address", value: session.server)
                    LabeledContent("User", value: session.userName)
                }
                Section {
                    Toggle("Play Next Episode Automatically", isOn: $autoplayNext)
                        .accessibilityIdentifier("settings.jellyfinAutoplay")
                    Picker("Skip Intros and Recaps", selection: $skipSegments) {
                        ForEach(SegmentPreferences.Skipping.allCases, id: \.self) { choice in
                            Text(choice.title).tag(choice.rawValue)
                        }
                    }
                    .accessibilityIdentifier("settings.jellyfinSkip")
                } footer: {
                    Text("Jellyfin knows where intros, recaps and credits are when a plugin such as Intro Skipper is installed on the server.")
                }
                JellyfinDownloadsSettings(store: model.jellyfin)
            }
            Section {
                Button("Sign Out", role: .destructive) { confirm = true }.accessibilityIdentifier("settings.jellyfinSignOut")
            }
        }
        .scrollContentBackground(.hidden)
        .background(TVTheme.background.ignoresSafeArea())
        .navigationTitle("Jellyfin Server")
        .confirmationDialog("Sign out of this Jellyfin server?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { model.jellyfin.signOut() }
        } message: {
            // jellyfin-offline-downloads: they belong to the account.
            if model.jellyfin.downloads?.downloads.isEmpty == false {
                Text("The account's downloads on this device are removed.")
            }
        }
    }
}

private struct PlaybackSettingsView: View {
    @AppStorage(TrackPreferences.audioKey) private var audioLanguage = ""
    @AppStorage(TrackPreferences.subtitlesKey) private var subtitles = "off"
    @AppStorage(StreamInfoSetting.key) private var showStreamInfo = false

    var body: some View {
        Form {
            Section {
                Picker("Audio Track", selection: $audioLanguage) {
                    Text("System Language").tag("")
                    ForEach(LanguageChoice.codes, id: \.self) { code in Text(verbatim: LanguageChoice.name(code)).tag(code) }
                }
                Picker("Subtitles", selection: $subtitles) {
                    Text("Off").tag("off")
                    Text("Forced Only").tag("forced")
                    ForEach(LanguageChoice.codes, id: \.self) { code in Text(verbatim: LanguageChoice.name(code)).tag(code) }
                }
            } footer: {
                Text("Applies when playback starts, if the channel has the track.")
            }
            Section {
                Toggle("Technical Info", isOn: $showStreamInfo).accessibilityIdentifier("settings.streamInfo")
            } footer: {
                Text("Shows codec, decoder, buffer, reconnects and a buffer chart in the player, to look into stutters.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(TVTheme.background.ignoresSafeArea())
        .navigationTitle("Playback")
    }
}

/// iCloud sync (icloud-sync): the two switches and whether iCloud is there.
private struct ICloudSettingsView: View {
    @EnvironmentObject private var model: TVModel
    @AppStorage(SyncStore.enabledKey) private var syncChoices = true
    @AppStorage(LoginSync.enabledKey) private var syncLogins = true

    var body: some View {
        Form {
            if !model.iCloudAvailable {
                Text("iCloud is not available. Sign in to iCloud in the device’s settings; until then Fernsy keeps this device’s settings.")
                    .foregroundStyle(TVTheme.warning)
            }
            Section {
                Toggle("Sync with iCloud", isOn: Binding(get: { syncChoices }, set: { model.sync.isEnabled = $0; syncChoices = $0 }))
                    .accessibilityIdentifier("settings.icloud.choices")
            } footer: {
                Text("Hidden categories and channels, favorites, recently watched channels, where you stopped movies and episodes, and audio and subtitle languages, on all your devices.")
            }
            Section {
                Toggle("Sync Logins", isOn: $syncLogins).accessibilityIdentifier("settings.icloud.logins")
            } footer: {
                Text("Your provider’s and your Jellyfin server’s address, user and password, end-to-end encrypted in your iCloud. Another device offers them when it has no account yet.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(TVTheme.background.ignoresSafeArea())
        .navigationTitle("iCloud")
        .task { await model.refreshSyncedLogins() }
    }
}

/// Settings › Ausgeblendet (tv-ios-hidden-and-youth-protection): the account's hidden categories
/// and channels; a tap shows one again, "Show All" all of them.
private struct HiddenItemsView: View {
    @EnvironmentObject private var model: TVModel

    var body: some View {
        let categories = model.hiddenCategories, channels = model.hiddenChannels
        Form {
            if categories.isEmpty && channels.isEmpty {
                Text("Nothing is hidden. Hide a channel or a category by touching and holding it in Live TV or All Categories.")
                    .foregroundStyle(TVTheme.secondary)
                    .accessibilityIdentifier("hidden.empty")
            } else {
                Section {
                    Button("Show All") { model.showAllHidden() }.accessibilityIdentifier("hidden.showAll")
                } footer: {
                    Text("Tap an entry to show it again.")
                }
                if !categories.isEmpty {
                    Section("Categories") {
                        ForEach(categories, id: \.id) { category in
                            Button { model.setHidden(category, false) } label: { hiddenRow(category.name) }
                                .accessibilityIdentifier("hidden.category.\(category.id)")
                        }
                    }
                }
                if !channels.isEmpty {
                    Section("Channels") {
                        ForEach(channels, id: \.id) { channel in
                            Button { model.setHidden(channel, false) } label: { hiddenRow(channel.name) }
                                .accessibilityIdentifier("hidden.channel.\(channel.id)")
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(TVTheme.background.ignoresSafeArea())
        .navigationTitle("Hidden")
    }

    private func hiddenRow(_ name: String) -> some View {
        HStack {
            Text(verbatim: name).foregroundStyle(TVTheme.text)
            Spacer()
            Label("Show Again", systemImage: "eye").labelStyle(.iconOnly).foregroundStyle(TVTheme.accentLight)
        }
    }
}

/// Settings › Jugendschutz (tv-ios-hidden-and-youth-protection): the Mac's two settings on this
/// device only, and the categories detected as adult content.
private struct YouthProtectionView: View {
    @EnvironmentObject private var model: TVModel

    var body: some View {
        let detected = model.detectedAdultCategories
        Form {
            Section {
                Toggle("Show adult categories", isOn: $model.showAdult).accessibilityIdentifier("youth.showAdult")
                Toggle("Show adult channels in Recently Watched", isOn: Binding(get: { model.showAdult && model.showAdultInRecent },
                                                                                 set: { model.showAdultInRecent = $0 }))
                    .disabled(!model.showAdult)
                    .accessibilityIdentifier("youth.showAdultInRecent")
            } footer: {
                Text("Fernsy detects adult categories by their name and hides them along with their content. This is not a parental lock. Adult channels appear in Recently Watched only when both are on. These settings apply to this device only.")
            }
            Section("Detected categories (\(detected.count))") {
                if detected.isEmpty {
                    Text("None detected").foregroundStyle(TVTheme.secondary)
                } else {
                    ForEach(detected.indices, id: \.self) { index in
                        LabeledContent {
                            Text(verbatim: detected[index].kind).foregroundStyle(TVTheme.secondary)
                        } label: {
                            Text(verbatim: detected[index].category.name).lineLimit(1).truncationMode(.middle)
                        }
                        .accessibilityIdentifier("youth.detected.\(detected[index].category.id)")
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(TVTheme.background.ignoresSafeArea())
        .navigationTitle("Youth Protection")
    }
}

/// The app log of this run, newest last.
private struct LogView: View {
    var body: some View {
        let entries = AppLog.shared.query(minimum: .info, query: "", limit: 400).entries
        List(entries, id: \.id) { entry in
            Text(verbatim: entry.line)
                .font(.caption.monospaced())
                .foregroundStyle(entry.level == .error ? TVTheme.live : entry.level == .warning ? TVTheme.warning : TVTheme.text.opacity(0.8))
                .textSelection(.enabled)
        }
        .listStyle(.plain)
        .navigationTitle("Log")
    }
}
