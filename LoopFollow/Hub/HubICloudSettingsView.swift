// LoopFollow
// HubICloudSettingsView.swift

import SwiftUI
import TipKit

/// Lets LF Hub write the contact images and the calendar event to this device's iCloud:
/// the Apple ID and an app-specific password go to the hub, which checks them with Apple.
/// Neither is kept on the phone: the fields are cleared once the hub has them.
struct HubICloudSettingsView: View {
    @ObservedObject private var hubURL = Storage.shared.hubURL
    @ObservedObject private var deviceKey = HubClient.shared.deviceKey
    @ObservedObject private var hubInfo = HubClient.shared.hubInfo
    @ObservedObject private var contactEnabled = Storage.shared.contactEnabled
    @ObservedObject private var writeCalendarEvent = Storage.shared.writeCalendarEvent
    @ObservedObject private var backgroundRefreshType = Storage.shared.backgroundRefreshType

    @State private var status: HubClient.ICloudStatus?
    @State private var loadError: String?
    @State private var appleId = ""
    @State private var appPassword = ""
    @State private var busy = false
    @State private var failure: Failure?
    @State private var confirmingRemove = false
    @State private var removed = false
    @State private var showingGuide = false
    @State private var editing = false
    /// The calendar picked in LoopFollow, read when the page loads.
    @State private var calendar: CalendarChoice?

    private let tip = AppPasswordTip()

    private struct Failure {
        let title: String
        let message: String
    }

    /// How often the page reads the hub's status again while it is shown.
    private static let reloadInterval: UInt64 = 30

    private var connected: Bool {
        !hubURL.value.isEmpty && !deviceKey.value.isEmpty
    }

    private func offers(_ feature: String) -> Bool {
        connected && hubInfo.value?.features.contains(feature) == true
    }

    private var offersContact: Bool { offers(HubClient.icloudContactFeature) }
    private var offersCalendar: Bool { offers(HubClient.icloudCalendarFeature) }
    private var offered: Bool { offersContact || offersCalendar }

    private var parts: HubICloud.Parts {
        .offered(contact: offersContact, calendar: offersCalendar)
    }

    /// The parts the hub is set to write; the offered parts when none is on.
    private var activeParts: HubICloud.Parts {
        let contact = offersContact && contactEnabled.value
        let calendar = offersCalendar && writeCalendarEvent.value
        return contact || calendar ? HubICloud.Parts(contact: contact, calendar: calendar) : parts
    }

    private var configured: Bool { status?.configured == true }

    /// The hub holds credentials that still work, so the page shows them as saved
    /// and offers the fields only on request.
    private var showsSaved: Bool {
        configured && !editing && !["unauthorized", "needsPassword"].contains(status?.status ?? "")
    }

    private var trimmedAppleId: String {
        appleId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedPassword: String {
        appPassword.filter { !$0.isWhitespace }
    }

    private var canSave: Bool {
        HubClient.isAppleID(trimmedAppleId) && HubClient.isAppPassword(trimmedPassword)
    }

    var body: some View {
        Form {
            if !connected {
                Section { Text("Connect to LF Hub first, under Settings → LF Hub.").foregroundColor(.secondary) }
            } else if !offered {
                Section {
                    Text("This LF Hub cannot update your watch face yet. Ask the person who runs it to update LF Hub.")
                        .foregroundColor(.secondary)
                }
            } else {
                statusSection
                explanationSection
                if showsSaved {
                    savedSection
                } else {
                    credentialsSection
                    if configured { removeSection }
                }
            }
        }
        .disabled(busy)
        .task {
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.reloadInterval * 1_000_000_000)
                if Task.isCancelled { break }
                if !busy { await load() }
            }
        }
        .refreshable { await load() }
        .navigationDestination(isPresented: $showingGuide) { AppPasswordGuideView() }
        .alert(failure?.title ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure?.message ?? "")
        }
        .confirmationDialog("Remove your Apple ID from LF Hub?", isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { Task { await remove() } }
        } message: {
            Text((offersCalendar
                    ? "LF Hub marks the contact photo as out of date and removes the calendar event, then deletes your Apple ID and app-specific password. "
                    : "LF Hub marks the contact photo as out of date, then deletes your Apple ID and app-specific password. ")
                + HubICloud.revokeReminder)
        }
        .preferredColorScheme(Storage.shared.appearanceMode.value.colorScheme)
        .navigationTitle("iCloud for LF Hub")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var statusSection: some View {
        Section(header: Text("Status")) {
            if let status {
                let problem = HubICloud.statusIsProblem(status.status, failingSince: status.failingSince, now: Date())
                let inactive = status.configured
                    ? HubICloud.inactiveNote(hubMode: HubClient.shared.isHubMode, contactEnabled: contactEnabled.value)
                    : nil
                if offersContact {
                    HStack {
                        Text("Contact photo")
                        Spacer()
                        Text(inactive != nil && !problem ? "Not updating"
                            : HubICloud.statusTitle(configured: status.configured, status: status.status))
                            .foregroundColor(problem ? .red : inactive != nil ? .orange : status.status == "ok" ? .green : .secondary)
                    }
                    if let inactive {
                        Text(inactive).font(.footnote).foregroundColor(.orange)
                    }
                }
                if offersCalendar, status.configured, writeCalendarEvent.value {
                    calendarRows(status, problem: problem)
                }
                if status.configured, problem, let detail = HubICloud.problemDetail(status.status, parts: activeParts) {
                    Text(detail).font(.footnote).foregroundColor(.red)
                } else if status.configured, inactive == nil || status.status != "pending",
                          let detail = HubICloud.statusDetail(status.status, parts: activeParts)
                {
                    Text(detail).font(.footnote).foregroundColor(.secondary)
                }
                if status.configured, let at = status.lastWriteOkAt {
                    HStack {
                        Text("Last update")
                        Spacer()
                        Text(HubSettingsView.relative(at, now: Date())).foregroundColor(.secondary)
                    }
                }
                if status.configured {
                    ForEach(status.contact?.cards ?? [], id: \.type) { card in
                        if let detail = HubICloud.cardDetail(card) {
                            Label {
                                Text(detail).font(.footnote)
                            } icon: {
                                Image(systemName: HubICloud.cardNeedsUser(card) ? "exclamationmark.circle.fill" : "info.circle")
                                    .foregroundColor(HubICloud.cardNeedsUser(card) ? .orange : .secondary)
                            }
                        }
                    }
                }
            } else if let loadError {
                Text(loadError).font(.footnote).foregroundColor(.secondary)
            } else {
                ProgressView()
            }
            if removed {
                Text("Removed. " + HubICloud.revokeReminder).font(.footnote)
                Link("Open account.apple.com", destination: HubICloud.accountURL)
            }
        }
    }

    /// The calendar event: whether the hub writes it, and why not.
    @ViewBuilder
    private func calendarRows(_ status: HubClient.ICloudStatus, problem: Bool) -> some View {
        let inactive = HubICloud.calendarInactiveNote(hubMode: HubClient.shared.isHubMode,
                                                      writeCalendarEvent: writeCalendarEvent.value, selected: calendar)
        let calendarProblem = HubCalendar.problem(writing: true, hubMode: HubClient.shared.isHubMode, selected: calendar,
                                                  state: status.calendar?.state)
        let state = calendar?.isICloud == false ? "notICloud" : status.calendar?.state
        HStack {
            Text("Calendar event")
            Spacer()
            if problem {
                Text(HubICloud.statusTitle(configured: true, status: status.status)).foregroundColor(.red)
            } else if calendarProblem != nil {
                Text(HubCalendar.stateTitle(state)).foregroundColor(.red)
            } else if inactive != nil {
                Text("Not updating").foregroundColor(.orange)
            } else {
                Text(HubCalendar.stateTitle(state)).foregroundColor(state == "ok" ? .green : .secondary)
            }
        }
        if let calendarProblem {
            Text(calendarProblem).font(.footnote).foregroundColor(.red)
        } else if let inactive {
            Text(inactive).font(.footnote).foregroundColor(.orange)
        } else if let detail = HubCalendar.stateDetail(status.calendar?.state, title: calendar?.title) {
            Text(detail).font(.footnote).foregroundColor(.secondary)
        }
    }

    private var explanationSection: some View {
        Section(header: Text("Let LF Hub update your watch face")) {
            Text(HubICloud.explanation(parts))
            Text(HubICloud.passwordExplanation).font(.footnote)
            VStack(alignment: .leading, spacing: 8) {
                Text("What you are giving access to:").font(.footnote.weight(.semibold))
                ForEach(HubICloud.access(parts), id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•")
                        Text(line)
                    }
                    .font(.footnote)
                }
            }
            .padding(.vertical, 4)
            Text(HubICloud.caveat(for: parts))
                .font(.footnote)
                .foregroundColor(.secondary)
                .padding(.vertical, 4)
        }
    }

    private var savedSection: some View {
        Section(
            header: Text("Apple ID and App-Specific Password"),
            footer: Text("LF Hub keeps them encrypted and never shows them. LoopFollow does not keep them on this phone.")
        ) {
            HStack {
                Text("Apple ID and password")
                Spacer()
                Text("Saved on LF Hub").foregroundColor(.secondary)
            }
            Button("Change Apple ID or Password") { editing = true }
            Button("Remove Apple ID from LF Hub", role: .destructive) { confirmingRemove = true }
        }
    }

    private var credentialsSection: some View {
        Section(
            header: Text(configured ? "Change Apple ID or Password" : "Apple ID and App-Specific Password"),
            footer: Text("LoopFollow sends these to LF Hub and does not keep them on this phone.")
        ) {
            TextField("Apple ID (email address)", text: $appleId)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TipView(tip) { action in
                if action.id == AppPasswordTip.guideAction { showingGuide = true }
            }
            // Not a password content type, so iOS neither suggests a strong password nor
            // offers to save this one in Passwords.
            SecureField("App-specific password", text: $appPassword)
                .textContentType(.oneTimeCode)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !trimmedPassword.isEmpty, !HubClient.isAppPassword(trimmedPassword) {
                Text("An app-specific password has 16 letters, like abcd-efgh-ijkl-mnop.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Button("How to Create an App-Specific Password") { showingGuide = true }
            Button(configured ? "Save New Apple ID and Password" : "Save") { Task { await save() } }
                .disabled(!canSave)
            if configured, editing {
                Button("Cancel") {
                    appleId = ""
                    appPassword = ""
                    editing = false
                }
            }
            if busy { ProgressView() }
        }
    }

    private var removeSection: some View {
        Section(footer: Text("LF Hub stops updating the \(parts.noun) on this phone's watch.")) {
            Button("Remove Apple ID from LF Hub", role: .destructive) { confirmingRemove = true }
        }
    }

    private func load() async {
        guard offered else { return }
        calendar = HubCalendar.selected()
        do {
            let status = try await HubClient.shared.icloudStatus()
            self.status = status
            loadError = nil
            if status.configured { tip.invalidate(reason: .actionPerformed) }
        } catch {
            if HubClient.isCancellation(error) { return }
            LogManager.shared.log(category: .hub, message: "Hub iCloud status failed: \(error.localizedDescription)")
            loadError = HubClient.userMessage(for: error)
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        do {
            status = try await HubClient.shared.setICloud(appleId: trimmedAppleId, appPassword: trimmedPassword)
            appleId = ""
            appPassword = ""
            editing = false
            removed = false
            tip.invalidate(reason: .actionPerformed)
        } catch {
            if case HubClient.HubError.http(422, _) = error { appPassword = "" }
            LogManager.shared.log(category: .hub, message: "Hub iCloud setup failed: \(error.localizedDescription)")
            failure = Failure(title: "Could Not Save", message: HubClient.icloudMessage(for: error))
        }
    }

    private func remove() async {
        busy = true
        defer { busy = false }
        do {
            try await HubClient.shared.removeICloud()
            removed = true
            editing = false
            await load()
        } catch {
            LogManager.shared.log(category: .hub, message: "Hub iCloud removal failed: \(error.localizedDescription)")
            failure = Failure(title: "Could Not Remove", message: HubClient.userMessage(for: error))
        }
    }
}
