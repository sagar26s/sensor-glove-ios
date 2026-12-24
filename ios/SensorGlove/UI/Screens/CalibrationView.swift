import SwiftUI

enum CalibrationMode: Identifiable {
  case full, reZero
  var id: Self { self }
}

/// Mirrors the glove's calibration phases. The glove owns all timing.
struct CalibrationView: View {
  let mode: CalibrationMode
  @EnvironmentObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var sawActive = false
  /// Set if a finger had no signal while the glove was collecting samples.
  @State private var thumbDropped = false
  @State private var indexDropped = false

  init(mode: CalibrationMode) {
    self.mode = mode
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: Space.xl) {
          progressRing
          instructions
          steps
          warnings
          buttons
        }
        .padding(Space.l)
      }
      .background(Palette.background.ignoresSafeArea())
      .navigationTitle(mode == .full ? "Calibrate" : "Re-zero")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
    }
    .tint(Palette.brand)
    .onAppear {
      if phase != .idle { sawActive = true }
    }
    .onChange(of: model.glove?.calState) { newValue in
      if let state = newValue, state != .idle { sawActive = true }
    }
    .onChange(of: model.glove) { newValue in
      noteDroppedSignal(newValue)
    }
  }

  // MARK: State

  private var phase: CalState {
    model.glove?.calState ?? .idle
  }

  private var isReady: Bool {
    model.linkState == .ready
  }

  private var isRunning: Bool {
    isReady && phase != .idle
  }

  private var isDone: Bool {
    guard isReady, sawActive, let state = model.glove, state.calState == .idle else { return false }
    return mode == .reZero || state.isCalibrated
  }

  private func noteDroppedSignal(_ state: GloveState?) {
    guard let state = state, state.calState == .open || state.calState == .fist else { return }
    if state.thumbOhms == nil { thumbDropped = true }
    if state.indexOhms == nil { indexDropped = true }
  }

  /// One line per finger that has no signal now, or lost it during this run.
  private var signalProblems: [String] {
    guard isDone, let state = model.glove else { return [] }
    var problems: [String] = []
    if let text = signalProblem("Thumb", missing: state.thumbOhms == nil, dropped: thumbDropped) {
      problems.append(text)
    }
    if let text = signalProblem("Index finger", missing: state.indexOhms == nil, dropped: indexDropped) {
      problems.append(text)
    }
    return problems
  }

  private func signalProblem(_ finger: String, missing: Bool, dropped: Bool) -> String? {
    if missing { return "\(finger) has no signal. Check its wire and try again." }
    if dropped { return "\(finger) lost its signal during this run. Check its wire and try again." }
    return nil
  }

  private var hasSignalProblem: Bool {
    !signalProblems.isEmpty
  }

  // MARK: Views

  private var progressRing: some View {
    HoldRing(progress: ringProgress, tint: ringTint)
      .overlay(ringCenter)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Calibration step progress")
      .accessibilityValue(ringValue)
  }

  private var ringTint: Color {
    if hasSignalProblem { return Palette.warning }
    return isDone ? Palette.success : Palette.brand
  }

  private var ringValue: String {
    if hasSignalProblem { return "Finished with a signal problem" }
    return isDone ? "Complete" : "\(Int((ringProgress * 100).rounded())) percent"
  }

  private var ringProgress: Double {
    if isDone { return 1 }
    return isRunning ? (model.glove?.calFraction ?? 0) : 0
  }

  @ViewBuilder private var ringCenter: some View {
    if hasSignalProblem {
      Image(systemName: "exclamationmark.triangle.fill")
        .font(.system(size: 44, weight: .bold))
        .foregroundColor(Palette.warning)
    } else if isDone {
      Image(systemName: "checkmark")
        .font(.system(size: 44, weight: .bold))
        .foregroundColor(Palette.success)
    } else if isRunning && (phase == .gap || phase == .fist) {
      Text("\(Int((ringProgress * 100).rounded()))%")
        .font(Typo.title.monospacedDigit())
        .foregroundColor(Palette.brand)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: 90)
    } else {
      Image(systemName: "hand.raised.fill")
        .font(.system(size: 40))
        .foregroundColor(isRunning ? Palette.brand : Color.secondary)
    }
  }

  private var instructions: some View {
    VStack(spacing: Space.s) {
      Text(headline)
        .font(Typo.display)
      Text(detail)
        .font(Typo.body)
        .foregroundColor(.secondary)
    }
    .multilineTextAlignment(.center)
  }

  private var headline: String {
    if !isReady { return "Glove not connected" }
    if hasSignalProblem { return "Check the wire" }
    if isDone { return "Calibrated" }
    switch phase {
    case .idle: return "Ready"
    case .open: return "Open your hand"
    case .gap: return "Make a fist"
    case .fist: return "Hold the fist"
    }
  }

  private var detail: String {
    if !isReady { return "Wait for the glove to reconnect, then try again." }
    if isDone { return doneDetail }
    switch phase {
    case .idle: return "Ask the wearer to open their hand, then press Start."
    case .open: return "Keep the fingers straight and still."
    case .gap: return "Get ready — close the hand now."
    case .fist: return "Keep the fingers bent and still."
    }
  }

  /// After a full calibration the fist is still closed, which the glove would
  /// read as a gesture, so say to open the hand first.
  private var doneDetail: String {
    if mode == .full {
      return hasSignalProblem ? "Open the hand now." : "Open the hand now. You can close this screen."
    }
    return hasSignalProblem ? "The re-zero needs another try." : "You can close this screen."
  }

  private var steps: some View {
    Card {
      VStack(alignment: .leading, spacing: Space.l) {
        stepRow(number: 1, title: "Open hand", state: .open)
        if mode == .full {
          stepRow(number: 2, title: "Get ready — make a fist", state: .gap)
          stepRow(number: 3, title: "Hold the fist", state: .fist)
        }
      }
    }
  }

  private func stepRow(number: Int, title: String, state: CalState) -> some View {
    let current = isRunning && phase == state
    let finished = isDone || (isRunning && phase.rawValue > state.rawValue)
    return HStack(spacing: Space.m) {
      Image(systemName: finished ? "checkmark.circle.fill" : "\(number).circle.fill")
        .font(.title2)
        .foregroundColor(finished ? Palette.success : (current ? Palette.brand : Color.secondary))
        .accessibilityHidden(true)
      Text(title)
        .font(current ? Typo.headline : Typo.body)
        .foregroundColor(current || finished ? Color.primary : Color.secondary)
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Step \(number), \(title)")
    .accessibilityValue(finished ? "done" : (current ? "in progress" : "waiting"))
  }

  @ViewBuilder private var warnings: some View {
    if isDone, let state = model.glove {
      ForEach(signalProblems, id: \.self) { problem in
        warningRow(problem)
      }
      // A missing signal also reads as weak; show only the wire warning then.
      if state.thumbWeak && state.thumbOhms != nil && !thumbDropped {
        warningRow("Thumb signal is weak. Check the sensor and calibrate again.")
      }
      if state.indexWeak && state.indexOhms != nil && !indexDropped {
        warningRow("Index finger signal is weak. Check the sensor and calibrate again.")
      }
    }
  }

  private func warningRow(_ text: String) -> some View {
    Label {
      Text(text)
    } icon: {
      Image(systemName: "exclamationmark.triangle.fill")
        .foregroundColor(Palette.warning)
    }
    .font(Font.subheadline.weight(.medium))
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private var buttons: some View {
    if isDone {
      VStack(spacing: Space.m) {
        Button("Done") { dismiss() }
          .buttonStyle(PrimaryButtonStyle())
        Button("Start again", action: start)
          .buttonStyle(SecondaryButtonStyle())
      }
    } else {
      Button("Start", action: start)
        .buttonStyle(PrimaryButtonStyle())
        .disabled(!isReady || isRunning)
    }
  }

  private func start() {
    sawActive = false
    thumbDropped = false
    indexDropped = false
    if mode == .full {
      model.calibrateFull()
    } else {
      model.reZero()
    }
  }
}
