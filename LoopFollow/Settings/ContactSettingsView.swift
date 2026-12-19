// LoopFollow
// ContactSettingsView.swift

import Contacts
import SwiftUI

struct ContactSettingsView: View {
    @ObservedObject var viewModel: ContactSettingsViewModel
    @ObservedObject private var hubInfo = HubClient.shared.hubInfo
    @ObservedObject private var hubICloud = HubClient.shared.icloud
    @ObservedObject private var backgroundRefreshType = Storage.shared.backgroundRefreshType

    @State private var showAlert: Bool = false
    @State private var alertTitle: String = ""
    @State private var alertMessage: String = ""
    /// The hub's iCloud writing, read when the page opens while the hub offers it.
    @State private var icloudStatus: HubClient.ICloudStatus?
    @State private var contactsAccess = CNContactStore.authorizationStatus(for: .contacts)

    /// The hub can write the contact images to iCloud for this device.
    private var hubOffersContact: Bool {
        HubClient.shared.offers(HubClient.icloudContactFeature)
    }

    private var hubMode: Bool { HubClient.shared.isHubMode }

    var body: some View {
        Form {
            Section(header: Text("Contact Integration")) {
                Text(hubMode && hubOffersContact
                    ? "Add the contact named '\(viewModel.contactName)' to your watch face to show the current BG value. In LF Hub mode, LF Hub updates the contact's photo in your iCloud."
                    : "Add the contact named '\(viewModel.contactName)' to your watch face to show the current BG value in real time. Make sure to give the app full access to Contacts when prompted.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 4)

                if hubMode, !hubOffersContact {
                    Label(HubModeLimits.contactNote, systemImage: "xmark.circle")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                Toggle("Enable Contact BG Updates", isOn: $viewModel.contactEnabled)
                    .toggleStyle(SwitchToggleStyle())
                    .disabled(hubMode && !hubOffersContact)
                    .onChange(of: viewModel.contactEnabled) { isEnabled in
                        if isEnabled, !(hubMode && hubOffersContact) {
                            requestContactAccess()
                        }
                    }

                if viewModel.contactEnabled, !HubClient.shared.hubHandlesContact,
                   contactsAccess == .denied || contactsAccess == .restricted
                {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("The contact photo cannot be updated", systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.red)
                        Text("LoopFollow has no access to Contacts, so the photo on your watch face is not updated and can show an old value. Allow access to Contacts in Settings.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if hubOffersContact {
                hubSection
            }

            if viewModel.contactEnabled {
                Section(header: Text("Color Options")) {
                    Text("Select the colors for your BG values. Note: not all watch faces allow control over colors. Recommend options like Activity or Modular Duo if you want to customize colors.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .padding(.vertical, 4)

                    Picker("Background Color", selection: $viewModel.contactBackgroundColor) {
                        ForEach(ContactColorOption.allCases, id: \.rawValue) { option in
                            Text(option.rawValue.capitalized).tag(option.rawValue)
                        }
                    }

                    Picker("Color Mode", selection: $viewModel.contactColorMode) {
                        ForEach(ContactColorMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    if viewModel.contactColorMode == .staticColor {
                        Picker("Text Color", selection: $viewModel.contactTextColor) {
                            ForEach(ContactColorOption.allCases, id: \.rawValue) { option in
                                Text(option.rawValue.capitalized).tag(option.rawValue)
                            }
                        }
                    } else {
                        Text("Dynamic mode colors text based on BG range: Green (in range), Yellow (high), Red (low)")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                Section(header: Text("Additional Information")) {
                    Text("To see your trend, delta, or IOB, include them in another contact or create separate contacts. When using 'Include', select which contact to add the value to.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .padding(.vertical, 4)

                    Text("Trend")
                        .font(.subheadline)
                    Picker("Show Trend", selection: $viewModel.contactTrend) {
                        ForEach(ContactIncludeOption.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())

                    if viewModel.contactTrend == .include {
                        Picker("Include Trend in", selection: $viewModel.contactTrendTarget) {
                            ForEach(viewModel.availableTargets(for: .Trend), id: \.self) { target in
                                Text(target.rawValue).tag(target)
                            }
                        }
                    }

                    Text("Delta")
                        .font(.subheadline)
                    Picker("Show Delta", selection: $viewModel.contactDelta) {
                        ForEach(ContactIncludeOption.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())

                    if viewModel.contactDelta == .include {
                        Picker("Include Delta in", selection: $viewModel.contactDeltaTarget) {
                            ForEach(viewModel.availableTargets(for: .Delta), id: \.self) { target in
                                Text(target.rawValue).tag(target)
                            }
                        }
                    }

                    Text("IOB")
                        .font(.subheadline)
                    Picker("Show IOB", selection: $viewModel.contactIOB) {
                        ForEach(ContactIncludeOption.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())

                    if viewModel.contactIOB == .include {
                        Picker("Include IOB in", selection: $viewModel.contactIOBTarget) {
                            ForEach(viewModel.availableTargets(for: .IOB), id: \.self) { target in
                                Text(target.rawValue).tag(target)
                            }
                        }
                    }
                }
            }
        }
        .alert(isPresented: $showAlert) {
            Alert(title: Text(alertTitle), message: Text(alertMessage), dismissButton: .default(Text("OK")))
        }
        .task { await readHubStatus() }
        .preferredColorScheme(Storage.shared.appearanceMode.value.colorScheme)
        .navigationBarTitle("Contact", displayMode: .inline)
    }

    /// LF Hub's iCloud writing: its status, the way to set it up, and what the photo
    /// can and cannot be relied on for.
    private var hubSection: some View {
        Section(header: Text("LF Hub")) {
            NavigationLink(value: SettingsRoute.hubICloud) {
                HStack {
                    Text("iCloud for LF Hub")
                    Spacer()
                    Text(hubStatusTitle).foregroundColor(hubStatusNeedsUser ? .red : .secondary)
                }
            }
            if let icloudStatus {
                ForEach(HubICloud.problems(icloudStatus), id: \.self) { problem in
                    Text(problem).font(.footnote).foregroundColor(.red)
                }
            }
            if hubICloud.value?.configured != true {
                if hubMode, viewModel.contactEnabled {
                    Text("The contact photo is not updated until you set up iCloud for LF Hub. Until then, it shows no value.")
                        .font(.footnote)
                        .foregroundColor(.red)
                } else {
                    Text("Set up iCloud for LF Hub to keep the contact photo up to date while LoopFollow sleeps.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            if !hubMode {
                Text("LF Hub updates the photo only while Background Refresh uses LF Hub. Until then, LoopFollow updates it itself.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            Text(HubICloud.caveat)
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
        guard let icloudStatus else { return HubICloud.statusNeedsUser(hubICloud.value?.status) }
        return !HubICloud.problems(icloudStatus).isEmpty
    }

    /// Asks for Contacts access if the app writes the photo itself and never asked; then
    /// reads the hub's iCloud writing and tells once about contacts the hub removed copies of.
    private func readHubStatus() async {
        if !HubClient.shared.hubHandlesContact {
            await withCheckedContinuation { continuation in
                HubModeLimits.requestContactAccessIfNeeded { continuation.resume() }
            }
        }
        contactsAccess = CNContactStore.authorizationStatus(for: .contacts)
        guard hubOffersContact, hubICloud.value?.configured == true else { return }
        guard let status = try? await HubClient.shared.icloudStatus() else { return }
        icloudStatus = status
        let (types, seen) = HubICloud.newlyRemovedDuplicates(status.contact?.cards ?? [],
                                                             seen: HubICloud.removedDuplicatesSeen.value)
        HubICloud.removedDuplicatesSeen.value = seen
        if !types.isEmpty {
            showAlert(title: "Extra Contacts Removed", message: HubICloud.removedDuplicatesNotice(types))
        }
    }

    private func requestContactAccess() {
        let contactStore = CNContactStore()
        let status = CNContactStore.authorizationStatus(for: .contacts)

        if status == .authorized {
            // Already authorized, do nothing
        } else if status == .notDetermined {
            contactStore.requestAccess(for: .contacts) { granted, _ in
                DispatchQueue.main.async {
                    contactsAccess = CNContactStore.authorizationStatus(for: .contacts)
                    if !granted {
                        viewModel.contactEnabled = false
                        showAlert(title: "Access Denied", message: "Please allow access to Contacts in Settings to enable this feature.")
                    }
                }
            }
        } else if status == .denied {
            viewModel.contactEnabled = false
            showAlert(title: "Access Denied", message: "Access to Contacts is denied. Please go to Settings and enable Contacts access.")
        } else if status == .restricted {
            viewModel.contactEnabled = false
            showAlert(title: "Access Restricted", message: "Access to Contacts is restricted.")
        } else {
            viewModel.contactEnabled = false
            showAlert(title: "Error", message: "An unknown error occurred while checking Contacts access.")
        }
    }

    private func showAlert(title: String, message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}
