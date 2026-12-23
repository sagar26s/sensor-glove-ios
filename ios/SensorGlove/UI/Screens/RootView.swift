import SwiftUI
import UIKit

struct RootView: View {
  @EnvironmentObject var model: AppModel
  @State private var calibration: CalibrationMode?
  /// True while the calibration sheet is on screen. The alarm cover cannot be
  /// presented over it, so the sheet is closed first and the alarm follows.
  @State private var sheetVisible = false

  var body: some View {
    tabs
      .tint(Palette.brand)
      .sheet(item: $calibration, onDismiss: { sheetVisible = false }) { mode in
        CalibrationView(mode: mode)
          .environmentObject(model)
          .onAppear { sheetVisible = true }
      }
      .fullScreenCover(isPresented: alarmBinding) {
        EmergencyAlarmView()
          .environmentObject(model)
      }
      .alert("Couldn't do that", isPresented: errorBinding, actions: {
        Button("OK", role: .cancel) {}
      }, message: {
        Text(model.lastError ?? "")
      })
      .onChange(of: model.emergencyActive) { active in
        if active { calibration = nil }
      }
      .onAppear {
        model.scenePhaseChanged(isActive: UIApplication.shared.applicationState == .active)
      }
  }

  private var tabs: some View {
    TabView {
      NavigationStack {
        DashboardView(calibration: $calibration)
      }
      .tabItem { Label("Live", systemImage: "waveform.path.ecg") }

      NavigationStack {
        LogView(log: model.log)
      }
      .tabItem { Label("Messages", systemImage: "text.bubble") }

      NavigationStack {
        SettingsView(settings: model.settings, calibration: $calibration)
      }
      .tabItem { Label("Settings", systemImage: "gearshape") }
    }
  }

  private var alarmBinding: Binding<Bool> {
    Binding(get: { model.emergencyActive && !sheetVisible }, set: { _ in })
  }

  private var errorBinding: Binding<Bool> {
    Binding(
      get: { model.lastError != nil && !model.emergencyActive },
      set: { if !$0 { model.clearError() } }
    )
  }
}
