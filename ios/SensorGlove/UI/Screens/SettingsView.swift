import SwiftUI

struct SettingsView: View {
  @EnvironmentObject var model: AppModel
  @ObservedObject var settings: SettingsStore
  @Binding var calibration: CalibrationMode?
  @State private var confirmClear = false

  init(settings: SettingsStore, calibration: Binding<CalibrationMode?>) {
    self.settings = settings
    self._calibration = calibration
  }

  private static let limitations: [String] = [
    "Notification sounds follow the silent switch. Focus or Do Not Disturb can also hide alerts. The alarm sound inside the app plays only while the app is open on screen.",
    "With a free Apple ID the app stops opening after 7 days. Sideload it again with Sideloadly.",
    "Do not swipe the app away in the app switcher. A force-quit app cannot receive messages.",
    "iOS may reopen the app for glove messages if the system closed it, but not after you force-quit it or switch Bluetooth off and on. After restarting the phone, unlock it and open the app.",
    "Only one phone can be connected to the glove at a time.",
    "The Bluetooth link has no pairing or encryption. Anyone nearby could connect to the glove.",
    "Automated tests do not use a real glove or phone over Bluetooth. Check alerts yourself before relying on them."
  ]

  var body: some View {
    Form {
      notificationSection
      repeatSection
      testSection
      gloveSection
      dataSection
      aboutSection
    }
    .navigationTitle("Settings")
    .onChange(of: model.emergencyActive) { active in
      if active { confirmClear = false }
    }
  }

  private var notificationSection: some View {
    Section(header: Text("Notifications")) {
      Toggle("Message alerts", isOn: $settings.messageAlerts)
      Toggle("Disconnect alert", isOn: $settings.disconnectAlert)
    }
  }

  private var repeatSection: some View {
    Section(header: Text("Emergency repeat"),
            footer: Text("Alerts repeat until you acknowledge. After about 19 minutes they come every 60 s.")) {
      Picker("Emergency repeat", selection: $settings.emergencyRepeatSeconds) {
        Text("Every 30 s").tag(30)
        Text("Every 60 s").tag(60)
      }
      .pickerStyle(.segmented)
      .labelsHidden()
    }
  }

  private var testSection: some View {
    Section(header: Text("Test"),
            footer: Text("The alert arrives after 3 seconds. Lock the phone within 3 s to check what you will see and hear.")) {
      Button {
        NotificationManager.shared.postTest(emergency: false)
      } label: {
        Label("Test message notification", systemImage: "bell.fill")
      }
      Button {
        NotificationManager.shared.postTest(emergency: true)
      } label: {
        Label("Test emergency alert", systemImage: "exclamationmark.triangle.fill")
          .foregroundColor(Palette.danger)
      }
    }
  }

  private var gloveSection: some View {
    Section(header: Text("Glove")) {
      infoRow(title: "Status", value: model.linkState.label)
      infoRow(title: "Firmware", value: model.firmwareInfo ?? "Not read yet")
      Button("Calibrate") { calibration = .full }
        .disabled(model.linkState != .ready)
      Button("Re-zero") { calibration = .reZero }
        .disabled(model.linkState != .ready)
      Button("Forget glove", role: .destructive) { model.forgetGlove() }
    }
  }

  private var dataSection: some View {
    Section(header: Text("Data")) {
      Button("Clear message log", role: .destructive) { confirmClear = true }
        .confirmationDialog("Clear all messages?", isPresented: $confirmClear, titleVisibility: .visible) {
          Button("Clear message log", role: .destructive) { model.log.clear() }
          Button("Cancel", role: .cancel) {}
        } message: {
          Text("This cannot be undone.")
        }
    }
  }

  private var aboutSection: some View {
    Section(header: Text("About")) {
      infoRow(title: "Version", value: appVersion)
      DisclosureGroup("Limitations") {
        ForEach(Self.limitations, id: \.self) { item in
          Label {
            Text(item)
              .font(.footnote)
          } icon: {
            Image(systemName: "info.circle")
              .foregroundColor(.secondary)
          }
        }
      }
    }
  }

  private func infoRow(title: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: Space.xs) {
      Text(title)
      Text(value)
        .font(Typo.metric)
        .foregroundColor(.secondary)
    }
    .accessibilityElement(children: .combine)
  }

  private var appVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
  }
}
