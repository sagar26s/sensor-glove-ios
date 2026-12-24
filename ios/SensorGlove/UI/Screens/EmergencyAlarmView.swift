import SwiftUI
import UIKit

/// Full-screen alarm. It closes only when the emergency is cleared.
struct EmergencyAlarmView: View {
  @EnvironmentObject var model: AppModel
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var pulse: CGFloat = 1.0

  var body: some View {
    ZStack {
      Palette.emergency.ignoresSafeArea()
      VStack(spacing: Space.l) {
        ScrollView {
          message
            .frame(maxWidth: .infinity)
            .padding(.top, Space.xxl * 2)
        }
        acknowledgeArea
      }
      .padding(Space.xl)
    }
    .foregroundColor(.white)
    .onAppear {
      // Auto-lock would stop the looping alarm sound.
      UIApplication.shared.isIdleTimerDisabled = true
      startPulse()
    }
    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
  }

  private var message: some View {
    VStack(spacing: Space.l) {
      Image(systemName: "exclamationmark.triangle.fill")
        .font(.system(size: 112))
        .scaleEffect(pulse)
        .padding(.bottom, Space.l)
        .accessibilityHidden(true)
      Text("EMERGENCY")
        .font(.system(size: 44, weight: .heavy, design: .rounded))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityAddTraits(.isHeader)
      Text("The wearer needs help now")
        .font(Typo.title)
      elapsed
    }
    .multilineTextAlignment(.center)
  }

  @ViewBuilder private var elapsed: some View {
    if let start = model.emergencyEntry?.date {
      TimelineView(.periodic(from: .now, by: 1)) { context in
        Text(elapsedText(from: start, to: context.date))
          .font(Font.system(.title3, design: .rounded).monospacedDigit())
      }
    }
  }

  private func elapsedText(from start: Date, to now: Date) -> String {
    let total = max(0, Int(now.timeIntervalSince(start)))
    return String(format: "%d:%02d ago", total / 60, total % 60)
  }

  private var acknowledgeArea: some View {
    VStack(spacing: Space.m) {
      Button {
        model.acknowledgeEmergency()
      } label: {
        Text("Acknowledge")
          .font(Typo.title.weight(.bold))
          .foregroundColor(Palette.emergency)
          .padding(Space.l)
          .frame(maxWidth: .infinity, minHeight: 72)
          .background(RoundedRectangle(cornerRadius: Space.cardRadius, style: .continuous).fill(Color.white))
      }
      .buttonStyle(.plain)
      Text("Acknowledging also clears the alarm on the glove.")
        .font(.footnote)
        .multilineTextAlignment(.center)
    }
  }

  private func startPulse() {
    guard !reduceMotion else { return }
    withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
      pulse = 1.15
    }
  }
}
