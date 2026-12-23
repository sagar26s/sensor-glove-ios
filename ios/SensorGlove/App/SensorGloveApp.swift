import SwiftUI

@main struct SensorGloveApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
  @StateObject private var model = AppModel.shared
  @Environment(\.scenePhase) private var scenePhase
  var body: some Scene { WindowGroup { RootView().environmentObject(model) }
    .onChange(of: scenePhase) { phase in model.scenePhaseChanged(isActive: phase == .active) } }
}
