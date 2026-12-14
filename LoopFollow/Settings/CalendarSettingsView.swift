// LoopFollow
// CalendarSettingsView.swift

import EventKit
import SwiftUI

struct CalendarSettingsView: View {
    // MARK: Storage bindings

    @ObservedObject private var writeCalendarEvent = Storage.shared.writeCalendarEvent
    @ObservedObject private var calendarIdentifier = Storage.shared.calendarIdentifier
    @ObservedObject private var watchLine1 = Storage.shared.watchLine1
    @ObservedObject private var watchLine2 = Storage.shared.watchLine2
    @ObservedObject private var hubInfo = HubClient.shared.hubInfo
    @ObservedObject private var hubICloud = HubClient.shared.icloud
    @ObservedObject private var backgroundRefreshType = Storage.shared.backgroundRefreshType

    // MARK: Local state

    @State private var calendars: [CalendarChoice] = []
    @State private var accessDenied = false
    /// The hub's iCloud writing, read when the page opens while the hub offers the calendar.
    @State private var icloudStatus: HubClient.ICloudStatus?

    /// How often the page reads the hub's state while it is shown.
    private static let hubStatusInterval: UInt64 = 30

    /// The hub can write the calendar event to iCloud for this device.
    private var hubOffersCalendar: Bool {
        HubClient.shared.offers(HubClient.icloudCalendarFeature)
    }

    private var hubMode: Bool { HubClient.shared.isHubMode }

    private var selected: CalendarChoice? {
        calendars.first { $0.id == calendarIdentifier.value }
    }

    // MARK: Body

    var body: some View {
        Form {
            // ------------- Calendar write -------------
            if hubMode, !hubOffersCalendar {
                Section {
                    Label(HubModeLimits.calendarNote, systemImage: "xmark.circle")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }

            Section {
                Toggle("Save BG to Calendar",
                       isOn: $writeCalendarEvent.value)
                    .disabled(accessDenied || (hubMode && !hubOffersCalendar)) // prevent use when no access
            } footer: {
                Text("""
                Add the Apple-Calendar complication to your watch or CarPlay \
                to see BG readings. Create a separate calendar (e.g. “Follow”) \
                — this view will **delete** events on the same calendar each time \
                it writes new readings.
                """)
            }

            // ------------- Access / calendar picker -------------
            if accessDenied {
                Text("Calendar access denied")
                    .foregroundColor(.red)
            } else {
                let choices = HubCalendar.pickerChoices(calendars, selected: calendarIdentifier.value)
                if !choices.isEmpty {
                    Picker("Calendar",
                           selection: $calendarIdentifier.value)
                    {
                        ForEach(choices, id: \.id) { choice in
                            calendarRow(choice).tag(choice.id)
                        }
                    }
                    .pickerStyle(.navigationLink)
                }
            }

            if hubOffersCalendar {
                hubSection
            }

            // ------------- Template lines -------------
            Section("Calendar Text") {
                TextField("Line 1", text: $watchLine1.value)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)

                TextField("Line 2", text: $watchLine2.value)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
            }

            // ------------- Variable cheat-sheet -------------
            Section {
                ForEach(variableDescriptions, id: \.token) { variable in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(variable.token) : \(variable.description)")
                        if hubOffersCalendar, HubCalendar.emptyInHubMode.contains(variable.token) {
                            Text("Not available in LF Hub mode").font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            } header: {
                Text("Available Variables")
            } footer: {
                if hubOffersCalendar {
                    Text("In LF Hub mode, LF Hub writes the event once for each reading, and the variables marked above stay empty.")
                }
            }
        }
        .task { // runs once on appear
            await requestCalendarAccessAndLoad()
            while !Task.isCancelled {
                await readHubStatus()
                try? await Task.sleep(nanoseconds: Self.hubStatusInterval * 1_000_000_000)
            }
        }
        // The hub's state was for the calendar picked before; it is read again with the next status.
        .onChange(of: calendarIdentifier.value) { _ in icloudStatus = nil }
        .onChange(of: writeCalendarEvent.value) { _ in icloudStatus = nil }
        .preferredColorScheme(Storage.shared.appearanceMode.value.colorScheme)
        .navigationBarTitle("Calendar", displayMode: .inline)
    }

    /// A calendar with its account, and what keeps LoopFollow or LF Hub from writing to it.
    private func calendarRow(_ choice: CalendarChoice) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(choice.title)
                Spacer()
                Text(choice.sourceTitle).foregroundColor(.secondary)
            }
            if let note = HubCalendar.pickerNote(choice) {
                Text(note).font(.caption).foregroundColor(.secondary)
            }
        }
    }

    /// LF Hub's iCloud writing: its status, the way to set it up, why it does not write
    /// this calendar, and what the event can and cannot be relied on for.
    private var hubSection: some View {
        Section(header: Text("LF Hub")) {
            NavigationLink(value: SettingsRoute.hubICloud) {
                HStack {
                    Text("iCloud for LF Hub")
                    Spacer()
                    Text(hubStatusTitle).foregroundColor(hubStatusNeedsUser ? .red : .secondary)
                }
            }
            if let problem = HubCalendar.problem(writing: writeCalendarEvent.value, hubMode: hubMode, selected: selected,
                                                 state: icloudStatus?.calendar?.state)
            {
                Text(problem).font(.footnote).foregroundColor(hubMode ? .red : .secondary)
            } else if writeCalendarEvent.value, icloudStatus?.calendar?.state == "error",
                      let detail = HubCalendar.stateDetail("error", title: selected?.title)
            {
                Text(detail).font(.footnote).foregroundColor(.secondary)
            }
            if hubICloud.value?.configured != true {
                if hubMode, writeCalendarEvent.value {
                    Text("The calendar event is not written until you set up iCloud for LF Hub.")
                        .font(.footnote)
                        .foregroundColor(.red)
                } else {
                    Text("Set up iCloud for LF Hub to keep the calendar event up to date while LoopFollow sleeps.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            if !hubMode {
                Text("LF Hub updates the calendar event only while Background Refresh uses LF Hub. Until then, LoopFollow updates it itself.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            Text(HubICloud.calendarCaveat)
                .font(.footnote)
                .foregroundColor(.secondary)
                .padding(.vertical, 4)
        }
    }

    private var hubStatusTitle: String {
        let summary = icloudStatus?.summary ?? hubICloud.value
        return HubICloud.statusTitle(configured: summary?.configured == true, status: summary?.status)
    }

    private var hubStatusNeedsUser: Bool {
        HubICloud.statusNeedsUser(icloudStatus?.status ?? hubICloud.value?.status)
    }

    // MARK: - Helpers

    /// The variables the calendar text can use, with what each one is.
    private var variableDescriptions: [(token: String, description: String)] {
        [
            ("%BG%", "Blood-glucose reading"),
            ("%DIRECTION%", "Dexcom trend arrow"),
            ("%DELTA%", "Difference from last reading"),
            ("%IOB%", "Insulin-on-Board"),
            ("%COB%", "Carbs-on-Board"),
            ("%BASAL%", "Current basal U/h"),
            ("%LOOP%", "Loop status symbol"),
            ("%OVERRIDE%", "Active override %"),
            ("%MINAGO%", "Minutes since last reading"),
        ]
    }

    /// Ask for calendar permission, then pull the user’s calendars.
    private func requestCalendarAccessAndLoad() async {
        let store = EKEventStore()
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        accessDenied = !granted
        guard granted else { return }
        calendars = store.calendars(for: .event).map(CalendarChoice.init)

        // If the previously-saved calendar no longer exists, blank it out
        if !calendarIdentifier.value.isEmpty,
           !calendars.contains(where: { $0.id == calendarIdentifier.value })
        {
            calendarIdentifier.value = ""
        }
    }

    /// Reads the hub's iCloud writing, for the calendar's state there.
    private func readHubStatus() async {
        guard hubOffersCalendar, hubICloud.value?.configured == true else { return }
        icloudStatus = try? await HubClient.shared.icloudStatus()
    }
}
