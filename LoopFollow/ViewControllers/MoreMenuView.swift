// LoopFollow
// MoreMenuView.swift

import SwiftUI
import UIKit

struct MoreMenuView: View {
    @State private var pendingRoute: MenuRoute?
    @State private var latestVersion: String?
    @State private var versionTint: Color = .secondary
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false
    @State private var currentVersion: String = AppVersionManager().version()
    @State private var searchText = ""
    @ObservedObject private var nightscoutURL = Storage.shared.url
    @ObservedObject private var alarms = Storage.shared.alarms
    @ObservedObject private var remoteType = Storage.shared.remoteType
    @ObservedObject private var device = Storage.shared.device
    @ObservedObject private var remoteCommands = Storage.shared.remoteCommands
    @ObservedObject private var loopRemoteCommands = Storage.shared.loopRemoteCommands

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        List {
            if isSearching {
                searchResultsSection
            } else {
                menuContent
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Menu")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $searchText, prompt: "Search")
        .overlay {
            if isSearching, filteredSearchItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("No Results")
                        .font(.headline)
                    Text("No matches for “\(searchText)”.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal)
            }
        }
        .task {
            await fetchVersionInfo()
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
        .navigationDestination(for: SettingsRoute.self) { $0.destination }
        .navigationDestination(
            isPresented: Binding(
                get: { pendingRoute != nil },
                set: { if !$0 { pendingRoute = nil } }
            )
        ) {
            if let route = pendingRoute {
                route.destination
            }
        }
    }

    // MARK: - Menu content

    @ViewBuilder
    private var menuContent: some View {
        // Settings
        Section {
            NavigationLink(value: SettingsRoute.settings) {
                Label("Settings", systemImage: "gearshape")
            }
        }

        // Features
        Section("Features") {
            ForEach(TabItem.featureOrder) { item in
                FullRowButton(showsChevron: true) {
                    selectFeature(item)
                } label: {
                    Label(item.displayName, systemImage: item.icon)
                }
            }
        }

        // Logging
        Section("Logging") {
            FullRowButton(showsChevron: true) { pendingRoute = .log } label: {
                Label("View Log", systemImage: "doc.text.magnifyingglass")
            }

            FullRowButton { shareLogs() } label: {
                Label("Share Logs", systemImage: "square.and.arrow.up")
            }
        }

        // Support & Community
        Section("Support & Community") {
            ForEach(MenuSearchIndex.supportLinks, id: \.url) { link in
                Link(destination: link.url) {
                    HStack {
                        Label(link.title, systemImage: link.icon)
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }

        // Build Information
        Section("Build Information") {
            buildInfoRow(title: "Version", value: currentVersion, color: versionTint)
            buildInfoRow(title: "Latest version", value: latestVersion ?? "Fetching…", color: .secondary)

            let build = BuildDetails.default
            if !(build.isMacApp() || build.isSimulatorBuild()) {
                buildInfoRow(
                    title: build.expirationHeaderString,
                    value: dateTimeUtils.formattedDate(from: build.calculateExpirationDate()),
                    color: .secondary
                )
            }

            buildInfoRow(title: "Built", value: dateTimeUtils.formattedDate(from: build.buildDate()), color: .secondary)
            buildInfoRow(title: "Branch", value: build.branchAndSha, color: .secondary)
        }
    }

    private func selectFeature(_ item: TabItem) {
        let tabs = Storage.shared.orderedTabBarItems()
        if let tabIndex = tabs.firstIndex(of: item) {
            Observable.shared.selectedTabIndex.value = tabIndex
        } else {
            pendingRoute = MenuRoute(item)
        }
    }

    // MARK: - Search

    private var filteredSearchItems: [MenuSearchItem] {
        MenuSearchIndex.filter(
            MenuSearchIndex.items(
                nightscoutConfigured: !nightscoutURL.value.isEmpty,
                remote: .current,
                alarms: alarms.value
            ),
            query: searchText
        )
    }

    @ViewBuilder
    private var searchResultsSection: some View {
        Section {
            ForEach(filteredSearchItems) { item in
                searchRow(for: item)
            }
        }
    }

    @ViewBuilder
    private func searchRow(for item: MenuSearchItem) -> some View {
        switch item.kind {
        case let .settings(route):
            NavigationRow(title: item.title, subtitle: item.subtitle, icon: item.icon, value: route)
        case let .feature(feature):
            FullRowButton(showsChevron: true) { selectFeature(feature) } label: {
                Label(item.title, systemImage: item.icon)
            }
        case let .remote(entry):
            FullRowButton(showsChevron: true) { openRemoteCommand(entry) } label: {
                searchRowLabel(item)
            }
        case let .alarm(target):
            FullRowButton(showsChevron: true) { pendingRoute = .alarm(target) } label: {
                searchRowLabel(item)
            }
        case .viewLog:
            FullRowButton(showsChevron: true) { pendingRoute = .log } label: {
                Label(item.title, systemImage: item.icon)
            }
        case .shareLogs:
            FullRowButton { shareLogs() } label: {
                Label(item.title, systemImage: item.icon)
            }
        case let .link(url):
            Link(destination: url) {
                HStack {
                    Label(item.title, systemImage: item.icon)
                    Spacer()
                    Image(systemName: "arrow.up.right.square")
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    /// Opens a command screen only while the Remote tab still offers it; remote settings can change while results show.
    private func openRemoteCommand(_ entry: RemoteCommandScreen.Entry) {
        guard RemoteCommandScreen.entries(for: .current).contains(where: { $0 == entry && $0.isAvailable }) else { return }
        pendingRoute = .remoteCommand(entry)
    }

    private func searchRowLabel(_ item: MenuSearchItem) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: item.icon)
        }
    }

    // MARK: - Helpers

    private func buildInfoRow(title: String, value: String, color: Color) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(color)
        }
    }

    private func shareLogs() {
        let files = LogManager.shared.logFilesForTodayAndYesterday()
        guard !files.isEmpty else {
            alertTitle = "No Logs Available"
            alertMessage = "There are no logs to share."
            showAlert = true
            return
        }

        let noticeView = ShareLogNoticeView(
            onCancel: {
                UIApplication.shared.topMost?.dismiss(animated: true)
            },
            onShare: { noticeText in
                let presenter = UIApplication.shared.topMost
                presenter?.dismiss(animated: true) {
                    Task { @MainActor in
                        let hubFiles = await HubClient.shared.diagnosticLogFiles()
                        presentLogShareSheet(noticeText: noticeText, logFiles: files + hubFiles)
                    }
                }
            }
        )
        let host = UIHostingController(rootView: noticeView)
        host.overrideUserInterfaceStyle = Storage.shared.appearanceMode.value.userInterfaceStyle
        host.modalPresentationStyle = .formSheet
        UIApplication.shared.topMost?.present(host, animated: true)
    }

    private func presentLogShareSheet(noticeText: String, logFiles: [URL]) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmm"
        let timestamp = formatter.string(from: Date())

        var files = logFiles
        if let noticeURL = writeShareNoticeFile(text: noticeText, timestamp: timestamp) {
            files.insert(noticeURL, at: 0)
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let items: [Any]
            do {
                items = try [LogArchiver.zip(files: files, archiveName: "LoopFollow Logs \(timestamp)")]
            } catch {
                LogManager.shared.log(category: .general, message: "Failed to zip log files, sharing them uncompressed: \(error)")
                items = files
            }
            DispatchQueue.main.async {
                let avc = UIActivityViewController(activityItems: items, applicationActivities: nil)
                UIApplication.shared.topMost?.present(avc, animated: true)
            }
        }
    }

    private func writeShareNoticeFile(text: String, timestamp: String) -> URL? {
        let version = AppVersionManager().version()
        let branchAndSha = BuildDetails.default.branchAndSha

        let body = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "(no description provided)"
            : text

        let contents = """
        LoopFollow Log Share Notice
        Date: \(ISO8601DateFormatter().string(from: Date()))
        App version: \(version) (\(branchAndSha))

        User description:
        \(body)
        """

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShareNotice_\(timestamp).txt")
        do {
            try contents.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            LogManager.shared.log(category: .general, message: "Failed to write share notice file: \(error)")
            return nil
        }
    }

    private func fetchVersionInfo() async {
        let mgr = AppVersionManager()
        let (latest, newer, blacklisted) = await mgr.checkForNewVersionAsync()
        latestVersion = latest ?? "Unknown"

        versionTint = blacklisted ? .red
            : newer ? .orange
            : latest == currentVersion ? .green
            : .secondary
    }
}

// MARK: – Full-row tappable button

private struct FullRowButton<Label: View>: View {
    var showsChevron: Bool = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            HStack {
                label()
                Spacer(minLength: 0)
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: – Menu routing

enum MenuRoute: Hashable {
    case home
    case alarms
    case remote
    case nightscout
    case snoozer
    case treatments
    case stats
    case log
    case remoteCommand(RemoteCommandScreen.Entry)
    case alarm(AlarmsContainerView.MenuSearchTarget)

    init(_ item: TabItem) {
        switch item {
        case .home: self = .home
        case .alarms: self = .alarms
        case .remote: self = .remote
        case .nightscout: self = .nightscout
        case .snoozer: self = .snoozer
        case .treatments: self = .treatments
        case .stats: self = .stats
        }
    }

    @ViewBuilder
    var destination: some View {
        switch self {
        case .home: HomeContentView(isModal: true)
        case .alarms: AlarmsContainerView(embedsInNavigationStack: false)
        case .remote: RemoteContentView(embedsInNavigationStack: false)
        case .nightscout: NightscoutContentView()
        case .snoozer: SnoozerView()
        case .treatments: TreatmentsView()
        case .stats: AggregatedStatsContentView(mainViewController: MainViewController.shared)
        case .log: LogView()
        case let .remoteCommand(entry): entry.destination
        case let .alarm(target): AlarmsContainerView(embedsInNavigationStack: false, menuSearchTarget: target)
        }
    }
}
