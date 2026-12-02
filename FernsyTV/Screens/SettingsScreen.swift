import FernsyCore
import FernsyPlayer
import SwiftUI

/// Settings (design screen `einstellungen`): accounts, adding one, playback languages, the
/// recordings' padding, hidden categories and channels, youth protection, iCloud, the log and the
/// version (youth protection since tv-ios-hidden-and-youth-protection; the user reversed the
/// decision of 2026-10-26 on 2026-12-02).
struct SettingsScreen: View {
    @EnvironmentObject private var model: TVModel
    @AppStorage(SyncStore.enabledKey) private var syncChoices = true
    @AppStorage(Recorder.padBeforeKey) private var padBefore = 10
    @AppStorage(Recorder.padAfterKey) private var padAfter = 10
    @AppStorage(TrackPreferences.audioKey) private var audioLanguage = ""
    @AppStorage(TrackPreferences.subtitlesKey) private var subtitles = "off"

    var body: some View {
        NavigationStack {
            HStack(alignment: .top, spacing: 90) {
                VStack(spacing: 24) {
                    Image("FernsyIcon").resizable().frame(width: 300, height: 300)
                    Text(verbatim: "Fernsy \(Self.version) · Apple TV")
                        .font(.system(size: 22)).foregroundStyle(TVTheme.text.opacity(0.55))
                        .accessibilityIdentifier("settings.version")
                }
                .frame(width: 620)
                .frame(maxHeight: .infinity)

                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        header("ACCOUNTS")
                        if let credentials = model.credentials {
                            NavigationLink { AccountScreen() } label: {
                                SettingsRow(title: Text(verbatim: URL(string: credentials.server)?.host() ?? credentials.server),
                                            value: Text("IPTV"), dot: Color(hex: 0x4CD07D))
                            }
                            .accessibilityIdentifier("settings.account")
                        }
                        if let session = model.jellyfin.session {
                            NavigationLink { JellyfinAccountScreen() } label: {
                                SettingsRow(title: Text(verbatim: session.serverName), value: Text("Jellyfin"),
                                            dot: model.jellyfin.isOffline ? TVTheme.warning : Color(hex: 0x4CD07D))
                            }
                            .accessibilityIdentifier("settings.jellyfin")
                        }
                        NavigationLink { AddAccountScreen() } label: { SettingsRow(title: Text("Add Account")) }
                            .accessibilityIdentifier("settings.addAccount")
                        header("APP")
                        NavigationLink { PlaybackSettingsScreen() } label: {
                            SettingsRow(title: Text("Playback"), value: Text(playbackSummary))
                        }
                        .accessibilityIdentifier("settings.playback")
                        NavigationLink { RecordingSettingsScreen() } label: {
                            SettingsRow(title: Text("Recordings"), value: Text("Before \(padBefore) · After \(padAfter) min"))
                        }
                        .accessibilityIdentifier("settings.recordings")
                        if CloudFeature.isEnabled {
                            NavigationLink { CloudSettingsScreen() } label: {
                                SettingsRow(title: Text(verbatim: "Fernsy Cloud"), value: Text(verbatim: cloudSummary))
                            }
                            .accessibilityIdentifier("settings.cloud")
                        }
                        if model.credentials != nil {
                            NavigationLink { HiddenItemsScreen() } label: {
                                SettingsRow(title: Text("Hidden"), value: Text("\(model.hiddenCategories.count + model.hiddenChannels.count)"))
                            }
                            .accessibilityIdentifier("settings.hidden")
                        }
                        NavigationLink { YouthProtectionScreen() } label: {
                            SettingsRow(title: Text("Youth Protection"), value: Text(model.showAdult ? "Adult Categories Shown" : "Adult Categories Hidden"))
                        }
                        .accessibilityIdentifier("settings.youth")
                        NavigationLink { ICloudSettingsScreen() } label: {
                            SettingsRow(title: Text("iCloud"), value: Text(model.iCloudAvailable ? (syncChoices ? "On" : "Off") : "Not Available"))
                        }
                        .accessibilityIdentifier("settings.icloud")
                        NavigationLink { LogScreen() } label: { SettingsRow(title: Text("Log")) }
                            .accessibilityIdentifier("settings.log")
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 20)
                }
                .buttonStyle(TVTileStyle(rest: .clear, radius: 16, scale: 1.03))
            }
            .padding(.leading, 90).padding(.trailing, 70)
            .padding(.top, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(TVTheme.background)
            .foregroundStyle(TVTheme.text)
        }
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

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 20, weight: .bold)).tracking(1.4)
            .foregroundStyle(TVTheme.text.opacity(0.5))
            .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 4)
    }
}

/// A settings row of the design: title, value and a chevron, light while focused.
struct SettingsRow: View {
    let title: Text
    var value: Text?
    var dot: Color?

    var body: some View {
        HStack(spacing: 16) {
            if let dot { Circle().fill(dot).frame(width: 12, height: 12) }
            title.fontWeight(.medium)
            Spacer()
            value?.opacity(0.6)
            Image(systemName: "chevron.right").opacity(0.4)
        }
        .font(.system(size: 26))
        .padding(.horizontal, 28)
        .frame(height: 76)
    }
}

/// A page under Settings: title and its content.
struct SettingsPage<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text(title).font(.system(size: 52, weight: .bold))
            ScrollView {
                VStack(alignment: .leading, spacing: 10) { content }
                    .padding(.vertical, 10).padding(.horizontal, 20)
            }
            .buttonStyle(TVTileStyle(rest: .white.opacity(0.06), radius: 16, scale: 1.03))
        }
        .padding(.horizontal, 300)
        .padding(.top, 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(TVTheme.background.ignoresSafeArea())
        .foregroundStyle(TVTheme.text)
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct ChoiceRow: View {
    let title: Text
    let chosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                title
                Spacer()
                if chosen { Image(systemName: "checkmark") }
            }
            .font(.system(size: 26, weight: .medium))
            .padding(.horizontal, 28)
            .frame(height: 76)
        }
    }
}

/// "IPTV only with VPN" (vpn-guard): per device, with what Fernsy sees of a VPN right now, also
/// while it is off, so the detection can be checked first.
private struct VPNGuardRows: View {
    @ObservedObject private var vpnGuard = VPNGuardState.shared

    var body: some View {
        ChoiceRow(title: Text("IPTV only with VPN"), chosen: vpnGuard.isEnabled) { vpnGuard.setEnabled(!vpnGuard.isEnabled) }
            .accessibilityIdentifier("settings.vpnGuard")
            .accessibilityValue(vpnGuard.isEnabled ? "on" : "off")
            .padding(.top, 24)
        // Not a `SettingsRow`: nothing opens from it, so no chevron.
        HStack(spacing: 16) {
            Circle().fill(vpnGuard.isVPNConnected ? TVTheme.accent : vpnGuard.isEnabled ? TVTheme.warning : TVTheme.secondary)
                .frame(width: 12, height: 12)
            Text("VPN on this Apple TV").fontWeight(.medium)
            Spacer()
            (vpnGuard.isVPNConnected ? Text("Connected") : Text("Not connected")).opacity(0.6)
        }
        .font(.system(size: 26))
        .padding(.horizontal, 28)
        .frame(height: 76)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.vpnStatus")
        .accessibilityValue(vpnGuard.isVPNConnected ? "connected" : "not connected")
        Text("Fernsy contacts your IPTV provider only while this Apple TV's internet traffic runs through a VPN. Any VPN app that carries all traffic counts; a VPN on your router, or one set to leave Fernsy out, cannot be seen. Jellyfin and Fernsy Cloud are not affected.")
            .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28).padding(.top, 20)
            .onAppear { vpnGuard.watch(true) }
            .onDisappear { vpnGuard.watch(false) }
    }
}

private struct AccountScreen: View {
    @EnvironmentObject private var model: TVModel
    @State private var confirm = false
    @AppStorage(DisplayModeController.iptvKey) private var matchDisplayMode = false

    var body: some View {
        SettingsPage(title: "IPTV Account") {
            if let credentials = model.credentials {
                SettingsRow(title: Text("Server"), value: Text(verbatim: credentials.server)).padding(.trailing, -40)
                SettingsRow(title: Text("Username"), value: Text(verbatim: credentials.username)).padding(.trailing, -40)
                SettingsRow(title: Text("Streams at a time"), value: Text(verbatim: "\(model.maxConnections)")).padding(.trailing, -40)
                ChoiceRow(title: Text("Movies"), chosen: model.showsIPTVMovies) { model.showsIPTVMovies.toggle() }
                    .accessibilityIdentifier("settings.iptvMovies")
                    .accessibilityValue(model.showsIPTVMovies ? "on" : "off")
                    .padding(.top, 24)
                ChoiceRow(title: Text("Series"), chosen: model.showsIPTVSeries) { model.showsIPTVSeries.toggle() }
                    .accessibilityIdentifier("settings.iptvSeries")
                    .accessibilityValue(model.showsIPTVSeries ? "on" : "off")
                Text("Sections that are switched off are not loaded or searched. Favorites and resume positions are kept.")
                    .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28).padding(.top, 20)
                MatchDisplayModeRow(id: "settings.iptvMatchDisplayMode", on: $matchDisplayMode,
                                    note: Text("For live TV, catch-up, movies, series and recordings. Switching the TV takes a few seconds of black picture, also when you change channels. The TV only switches when “Match Content” is on in the Apple TV’s Settings › Video and Audio."))
                VPNGuardRows()
            }
            Button { confirm = true } label: {
                Text("Sign Out").font(.system(size: 26, weight: .semibold)).foregroundStyle(TVTheme.live)
                    .padding(.horizontal, 28).frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            }
            .padding(.top, 30)
            .accessibilityIdentifier("settings.signOut")
        }
        .confirmationDialog("Sign out of this account?", isPresented: $confirm) {
            Button("Sign Out", role: .destructive) { model.signOut() }
        } message: {
            Text("Favorites, hidden channels and recordings stay on this Apple TV for when you sign in again.")
        }
    }
}

/// "Match Frame Rate and Dynamic Range" of an account (tvos-match-content).
private struct MatchDisplayModeRow: View {
    let id: String
    @Binding var on: Bool
    let note: Text

    var body: some View {
        ChoiceRow(title: Text("Match Frame Rate and Dynamic Range"), chosen: on) { on.toggle() }
            .accessibilityIdentifier(id)
            .accessibilityValue(on ? "on" : "off")
            .padding(.top, 24)
        note.font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28).padding(.top, 20)
    }
}

/// Offers the kind of account not yet signed in.
private struct AddAccountScreen: View {
    @EnvironmentObject private var model: TVModel

    var body: some View {
        SettingsPage(title: "Add Account") {
            if model.credentials == nil {
                NavigationLink { IPTVSignInScreen() } label: { SettingsRow(title: Text("IPTV Account")) }
                    .accessibilityIdentifier("add.iptv")
            } else {
                SettingsRow(title: Text("IPTV Account"), value: Text("Signed in")).opacity(0.5).padding(.trailing, -40)
            }
            if model.jellyfin.session == nil {
                NavigationLink { JellyfinSignInScreen() } label: { SettingsRow(title: Text("Jellyfin Server")) }
                    .accessibilityIdentifier("add.jellyfin")
            } else {
                SettingsRow(title: Text("Jellyfin Server"), value: Text("Signed in")).opacity(0.5).padding(.trailing, -40)
            }
            Text("Fernsy uses one IPTV account and one Jellyfin server at a time; sign out to use another one.")
                .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28).padding(.top, 20)
        }
    }
}

private struct JellyfinAccountScreen: View {
    @EnvironmentObject private var model: TVModel
    @State private var confirm = false
    @AppStorage(DisplayModeController.jellyfinKey) private var matchDisplayMode = true
    @AppStorage(SegmentPreferences.autoplayKey) private var autoplayNext = true
    @AppStorage(SegmentPreferences.skippingKey) private var skipSegments = SegmentPreferences.Skipping.button.rawValue

    var body: some View {
        SettingsPage(title: "Jellyfin Server") {
            if let session = model.jellyfin.session {
                SettingsRow(title: Text("Server"), value: Text(verbatim: "\(session.serverName) · \(session.version)")).padding(.trailing, -40)
                SettingsRow(title: Text("Address"), value: Text(verbatim: session.server)).padding(.trailing, -40)
                SettingsRow(title: Text("User"), value: Text(verbatim: session.userName)).padding(.trailing, -40)
                MatchDisplayModeRow(id: "settings.jellyfinMatchDisplayMode", on: $matchDisplayMode,
                                    note: Text("Switches the TV to the frame rate and HDR mode of what plays from this server. The TV only switches when “Match Content” is on in the Apple TV’s Settings › Video and Audio."))
                ChoiceRow(title: Text("Play Next Episode Automatically"), chosen: autoplayNext) { autoplayNext.toggle() }
                    .accessibilityIdentifier("settings.jellyfinAutoplay")
                    .accessibilityValue(autoplayNext ? "on" : "off")
                    .padding(.top, 24)
                Text("SKIP INTROS AND RECAPS").font(.system(size: 20, weight: .bold)).tracking(1.4).opacity(0.5)
                    .padding(.horizontal, 28).padding(.top, 24)
                ForEach(SegmentPreferences.Skipping.allCases, id: \.self) { choice in
                    ChoiceRow(title: Text(choice.title), chosen: skipSegments == choice.rawValue) { skipSegments = choice.rawValue }
                        .accessibilityIdentifier("settings.jellyfinSkip.\(choice.rawValue)")
                }
                Text("Jellyfin knows where intros, recaps and credits are when a plugin such as Intro Skipper is installed on the server.")
                    .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28).padding(.top, 20)
            }
            Button { confirm = true } label: {
                Text("Sign Out").font(.system(size: 26, weight: .semibold)).foregroundStyle(TVTheme.live)
                    .padding(.horizontal, 28).frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            }
            .padding(.top, 30)
            .accessibilityIdentifier("settings.jellyfinSignOut")
        }
        .confirmationDialog("Sign out of this Jellyfin server?", isPresented: $confirm) {
            Button("Sign Out", role: .destructive) { model.jellyfin.signOut() }
        }
    }
}

private struct PlaybackSettingsScreen: View {
    @AppStorage(TrackPreferences.audioKey) private var audioLanguage = ""
    @AppStorage(TrackPreferences.subtitlesKey) private var subtitles = "off"
    @AppStorage(StreamInfoSetting.key) private var showStreamInfo = false

    var body: some View {
        SettingsPage(title: "Playback") {
            Text("AUDIO TRACK").font(.system(size: 20, weight: .bold)).tracking(1.4).opacity(0.5).padding(.horizontal, 28)
            ChoiceRow(title: Text("System Language"), chosen: audioLanguage.isEmpty) { audioLanguage = "" }
            ForEach(LanguageChoice.codes, id: \.self) { code in
                ChoiceRow(title: Text(verbatim: LanguageChoice.name(code)), chosen: audioLanguage == code) { audioLanguage = code }
            }
            Text("SUBTITLES").font(.system(size: 20, weight: .bold)).tracking(1.4).opacity(0.5).padding(.horizontal, 28).padding(.top, 24)
            ChoiceRow(title: Text("Off"), chosen: subtitles == "off") { subtitles = "off" }
            ChoiceRow(title: Text("Forced Only"), chosen: subtitles == "forced") { subtitles = "forced" }
            ForEach(LanguageChoice.codes, id: \.self) { code in
                ChoiceRow(title: Text(verbatim: LanguageChoice.name(code)), chosen: subtitles == code) { subtitles = code }
            }
            Text("Applies when playback starts, if the channel has the track.")
                .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28).padding(.top, 20)
            Text("PLAYER").font(.system(size: 20, weight: .bold)).tracking(1.4).opacity(0.5).padding(.horizontal, 28).padding(.top, 24)
            ChoiceRow(title: Text("Technical Info"), chosen: showStreamInfo) { showStreamInfo.toggle() }
                .accessibilityIdentifier("settings.streamInfo")
                .accessibilityValue(showStreamInfo ? "on" : "off")
            Text("Shows codec, decoder, buffer, reconnects and a buffer chart in the player, to look into stutters.")
                .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28).padding(.top, 20)
        }
    }
}

/// iCloud sync (icloud-sync): the two switches and whether iCloud is there.
private struct ICloudSettingsScreen: View {
    @EnvironmentObject private var model: TVModel
    @AppStorage(SyncStore.enabledKey) private var syncChoices = true
    @AppStorage(LoginSync.enabledKey) private var syncLogins = true

    var body: some View {
        SettingsPage(title: "iCloud") {
            if !model.iCloudAvailable {
                Text("iCloud is not available. Sign in to iCloud in the Apple TV’s settings; until then Fernsy keeps this Apple TV’s settings.")
                    .font(.system(size: 24)).foregroundStyle(TVTheme.warning).padding(.horizontal, 28).padding(.bottom, 20)
            }
            ChoiceRow(title: Text("Sync with iCloud"), chosen: syncChoices) { model.sync.isEnabled = !syncChoices; syncChoices.toggle() }
                .accessibilityIdentifier("settings.icloud.choices")
            Text("Hidden categories and channels, favorites, recently watched channels, where you stopped movies and episodes, audio and subtitle languages and recording padding, on your Macs and Apple TVs.")
                .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28).padding(.bottom, 20)
            ChoiceRow(title: Text("Sync Logins"), chosen: syncLogins) { syncLogins.toggle() }
                .accessibilityIdentifier("settings.icloud.logins")
            Text("Your provider’s and your Jellyfin server’s address, user and password, end-to-end encrypted in your iCloud. Another Mac or Apple TV offers them when it has no account yet; each signs in to Jellyfin as its own device.")
                .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28)
        }
        .task { await model.refreshSyncedLogins() }
    }
}

private struct RecordingSettingsScreen: View {
    @AppStorage(Recorder.padBeforeKey) private var padBefore = 10
    @AppStorage(Recorder.padAfterKey) private var padAfter = 10
    static let choices = [0, 2, 5, 10, 15, 30]

    var body: some View {
        SettingsPage(title: "Recordings") {
            Text("START EARLIER").font(.system(size: 20, weight: .bold)).tracking(1.4).opacity(0.5).padding(.horizontal, 28)
            HStack(spacing: 16) {
                ForEach(Self.choices, id: \.self) { minutes in
                    ChoiceRow(title: Text("\(minutes) min"), chosen: padBefore == minutes) { padBefore = minutes }
                        .accessibilityIdentifier("padBefore.\(minutes)")
                }
            }
            Text("END LATER").font(.system(size: 20, weight: .bold)).tracking(1.4).opacity(0.5).padding(.horizontal, 28).padding(.top, 24)
            HStack(spacing: 16) {
                ForEach(Self.choices, id: \.self) { minutes in
                    ChoiceRow(title: Text("\(minutes) min"), chosen: padAfter == minutes) { padAfter = minutes }
                        .accessibilityIdentifier("padAfter.\(minutes)")
                }
            }
            Text("Scheduled recordings follow the new times. Fernsy records only while it is open on this Apple TV.")
                .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28).padding(.top, 20)
        }
    }
}

/// Settings › Ausgeblendet (tv-ios-hidden-and-youth-protection): the account's hidden categories
/// and channels; a click shows one again, "Show All" all of them.
private struct HiddenItemsScreen: View {
    @EnvironmentObject private var model: TVModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let categories = model.hiddenCategories, channels = model.hiddenChannels
        SettingsPage(title: "Hidden") {
            if categories.isEmpty && channels.isEmpty {
                // A focusable row: a page with nothing to focus does not get Back from the remote
                // (after "Show All" the focus had nowhere to go and the page could not be left).
                Button { dismiss() } label: { SettingsRow(title: Text("Nothing is hidden")) }
                    .accessibilityIdentifier("hidden.empty")
                Text("Hide a channel or a category with a long press in Live TV or All Categories.")
                    .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28)
            } else {
                Button { model.showAllHidden() } label: { SettingsRow(title: Text("Show All")) }
                    .accessibilityIdentifier("hidden.showAll")
                Text("Click an entry to show it again.")
                    .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28).padding(.bottom, 10)
                if !categories.isEmpty {
                    Text("CATEGORIES").font(.system(size: 20, weight: .bold)).tracking(1.4).opacity(0.5).padding(.horizontal, 28)
                    ForEach(categories, id: \.id) { category in
                        Button { model.setHidden(category, false) } label: {
                            SettingsRow(title: Text(verbatim: category.name), value: Text("Show Again"))
                        }
                        .accessibilityIdentifier("hidden.category.\(category.id)")
                    }
                }
                if !channels.isEmpty {
                    Text("CHANNELS").font(.system(size: 20, weight: .bold)).tracking(1.4).opacity(0.5).padding(.horizontal, 28).padding(.top, 14)
                    ForEach(channels, id: \.id) { channel in
                        Button { model.setHidden(channel, false) } label: {
                            SettingsRow(title: Text(verbatim: channel.name), value: Text("Show Again"))
                        }
                        .accessibilityIdentifier("hidden.channel.\(channel.id)")
                    }
                }
            }
        }
    }
}

/// Settings › Jugendschutz (tv-ios-hidden-and-youth-protection): the Mac's two settings on this
/// Apple TV only, and the categories detected as adult content.
private struct YouthProtectionScreen: View {
    @EnvironmentObject private var model: TVModel

    var body: some View {
        let detected = model.detectedAdultCategories
        SettingsPage(title: "Youth Protection") {
            ChoiceRow(title: Text("Show adult categories"), chosen: model.showAdult) { model.showAdult.toggle() }
                .accessibilityIdentifier("youth.showAdult")
            ChoiceRow(title: Text("Show adult channels in Recently Watched"), chosen: model.showAdult && model.showAdultInRecent) {
                model.showAdultInRecent.toggle()
            }
            .disabled(!model.showAdult)
            .opacity(model.showAdult ? 1 : 0.45)
            .accessibilityIdentifier("youth.showAdultInRecent")
            Text("Fernsy detects adult categories by their name and hides them along with their content. This is not a parental lock. Adult channels appear in Recently Watched only when both are on. These settings apply to this Apple TV only.")
                .font(.system(size: 22)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28).padding(.bottom, 20)
            Text("DETECTED CATEGORIES (\(detected.count))").font(.system(size: 20, weight: .bold)).tracking(1.4).opacity(0.5).padding(.horizontal, 28)
            if detected.isEmpty {
                Text("None detected").font(.system(size: 24)).foregroundStyle(TVTheme.secondary).padding(.horizontal, 28)
            } else {
                // Focusable rows without an action: the Siri Remote scrolls a long list only by focus.
                ForEach(detected.indices, id: \.self) { index in
                    Button {} label: {
                        SettingsRow(title: Text(verbatim: detected[index].category.name), value: Text(verbatim: detected[index].kind))
                    }
                    .accessibilityIdentifier("youth.detected.\(detected[index].category.id)")
                }
            }
        }
    }
}

/// The app log of this run, newest last.
private struct LogScreen: View {
    var body: some View {
        SettingsPage(title: "Log") {
            let entries = AppLog.shared.query(minimum: .info, query: "", limit: 400).entries
            ForEach(entries, id: \.id) { entry in
                Text(verbatim: entry.line)
                    .font(.system(size: 18).monospaced())
                    .foregroundStyle(entry.level == .error ? TVTheme.live : entry.level == .warning ? TVTheme.warning : TVTheme.text.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusable()
            }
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

/// Settings › Fernsy Cloud (add-recording-cloud, cloud-account-from-icloud-key, cloud-assistant):
/// the offer naming the assistant and the recordings; with a subscription the account, the
/// assistant's requests this month, moving and deleting; the assistant's consent. No sign-in.
/// Under every subscription offer (subscription-terms-links): the renewal and the addresses of
/// the Terms of Use and the privacy policy, as text, since tvOS opens no web pages.
struct CloudTermsText: View {
    let terms: CloudTerms

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: terms.renewal)
            Text(verbatim: "\(terms.termsTitle): \(terms.termsURL.absoluteString)").accessibilityIdentifier("cloud.terms")
            Text(verbatim: "\(terms.privacyTitle): \(terms.privacyURL.absoluteString)").accessibilityIdentifier("cloud.privacy")
        }
        .font(.system(size: 20))
        .foregroundStyle(TVTheme.secondary)
        .padding(.top, 8)
    }
}

/// This device only plays recordings; uploads come from the Mac.
private struct CloudSettingsScreen: View {
    @EnvironmentObject private var model: TVModel
    @State private var confirmDeleteAll = false

    var body: some View {
        let cloud = model.cloud
        SettingsPage(title: "Fernsy Cloud") {
            Text("Your Mac’s recordings in your own private storage, played here – end-to-end encrypted, so nobody else can see them, not even mobilistics.")
                .font(.system(size: 24)).foregroundStyle(TVTheme.secondary).padding(.bottom, 10)
            // Without an active subscription, also in the grace period after it ended
            // (subscription-offer-after-end): the account rows follow below.
            if cloud.offersSubscription {
                ForEach(CloudModel.offerParts, id: \.self) { part in
                    Label { Text(verbatim: part) } icon: { Image(systemName: "checkmark") }
                        .font(.system(size: 22)).foregroundStyle(TVTheme.secondary)
                }
                .accessibilityIdentifier("cloud.offerParts")
                Text(verbatim: cloud.terms.offerLine(cloud.offer)).font(.system(size: 26, weight: .semibold))
                Button { Task { await cloud.purchase() } } label: { SettingsRow(title: Text("Subscribe")) }
                    .accessibilityIdentifier("cloud.subscribe")
                Button { Task { await cloud.restore() } } label: { SettingsRow(title: Text("Restore Purchases")) }
                CloudTermsText(terms: cloud.terms)
            }
            if cloud.canUseCloud {
                if let account = cloud.account, cloud.hasAccount {
                    SettingsRow(title: Text("Subscription"), value: Text(verbatim: CloudModel.stateText(account)))
                    SettingsRow(title: Text("Storage"), value: Text(verbatim: CloudModel.storageText(account)))
                    if let usage = model.assistant.usageText {
                        SettingsRow(title: Text("Assistant Requests"), value: Text(verbatim: usage))
                            .accessibilityIdentifier("assistant.usage")
                    }
                    if let note = cloud.deletionNote {
                        Text(verbatim: note).font(.system(size: 22)).foregroundStyle(TVTheme.warning)
                    }
                }
                NavigationLink { ServerSettingsScreen() } label: {
                    SettingsRow(title: Text(verbatim: "Fernsy Server"),
                                value: Text(cloud.server.isPaired ? "Paired" : "Not Set Up"))
                }
                .accessibilityIdentifier("cloud.server")
                if cloud.canMoveSubscription {
                    Text("Your subscription is linked to another Fernsy Cloud key, for example from before your iCloud data was reset. Move it here to use Fernsy Cloud with this key. Recordings under the old key cannot be read anymore and are deleted after 30 days.")
                        .font(.system(size: 22)).foregroundStyle(TVTheme.warning)
                    Button { Task { await cloud.moveSubscription() } } label: { SettingsRow(title: Text("Move Subscription Here")) }
                        .accessibilityIdentifier("cloud.move")
                }
                if cloud.hasAccount {
                    Button(role: .destructive) { confirmDeleteAll = true } label: { SettingsRow(title: Text("Delete Fernsy Cloud Data")) }
                        .accessibilityIdentifier("cloud.deleteAll")
                }
                // tvOS has no subscription sheet: name the place instead. A subscription bought outside
                // the App Store is managed there, without a link (App Store guideline 3.1.3(b)).
                if cloud.account?.isWebPurchase == true {
                    Text("This subscription is managed where you bought it.")
                        .font(.system(size: 20)).foregroundStyle(TVTheme.secondary)
                } else {
                    Text("To cancel the subscription, open Settings › Users and Accounts › your account › Subscriptions on this Apple TV.")
                        .font(.system(size: 20)).foregroundStyle(TVTheme.secondary)
                }
            }
            if model.assistant.hasConsent {
                Button { model.assistant.withdrawConsent() } label: { SettingsRow(title: Text("Withdraw Consent for the Assistant")) }
                    .accessibilityIdentifier("assistant.consent.withdraw")
            }
            if case .failed(let message) = cloud.phase {
                Text(verbatim: message).font(.system(size: 22)).foregroundStyle(TVTheme.warning)
            }
        }
        .confirmationDialog("Delete all Fernsy Cloud data?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("Delete All", role: .destructive) { Task { try? await cloud.deleteCloudData() } }
        } message: {
            Text("All cloud recordings are removed on all devices. Recordings on your Mac stay. Your subscription continues until you cancel it.")
        }
        .task {
            await cloud.refreshSubscription()
            await cloud.refresh()
        }
    }
}
