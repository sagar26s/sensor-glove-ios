import SwiftUI
import UIKit

enum RootTab: Hashable {
  case live, messages, settings
}

struct RootView: View {
  @EnvironmentObject var model: AppModel
  @State private var calibration: CalibrationMode?
  @State private var selection: RootTab

  /// `initialTab` lets the screenshot test open a specific tab.
  init(initialTab: RootTab = .live) {
    _selection = State(initialValue: initialTab)
  }

  var body: some View {
    ZStack {
      tabs
        .tint(Palette.brand)
        .sheet(item: $calibration) { mode in
          CalibrationView(mode: mode)
            .environmentObject(model)
        }
        .alert("Couldn't do that", isPresented: errorBinding, actions: {
          Button("OK", role: .cancel) {}
        }, message: {
          Text(model.lastError ?? "")
        })
        .onAppear {
          model.scenePhaseChanged(isActive: UIApplication.shared.applicationState == .active)
        }
        // Second source for "active": the first scene phase can report background.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
          model.scenePhaseChanged(isActive: true)
        }
        .accessibilityHidden(model.emergencyActive)
      if model.emergencyActive {
        EmergencyAlarmView()
          .environmentObject(model)
          .accessibilityAddTraits(.isModal)
          .transition(.opacity)
          .zIndex(1)
      }
    }
    .animation(.easeOut(duration: 0.2), value: model.emergencyActive)
    .onChange(of: model.emergencyActive) { active in
      if active { calibration = nil }
    }
  }

  private var tabs: some View {
    TabView(selection: $selection) {
      NavigationStack {
        DashboardView(calibration: $calibration)
      }
      .tabItem { Label("Live", systemImage: "waveform.path.ecg") }
      .tag(RootTab.live)

      NavigationStack {
        LogView(log: model.log)
      }
      .tabItem { Label("Messages", systemImage: "text.bubble") }
      .tag(RootTab.messages)

      NavigationStack {
        SettingsView(settings: model.settings, calibration: $calibration)
      }
      .tabItem { Label("Settings", systemImage: "gearshape") }
      .tag(RootTab.settings)
    }
  }

  private var errorBinding: Binding<Bool> {
    Binding(
      get: { model.lastError != nil && !model.emergencyActive },
      set: { if !$0 { model.clearError() } }
    )
  }
}
