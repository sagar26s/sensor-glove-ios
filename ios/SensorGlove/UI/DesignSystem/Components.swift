import SwiftUI

// MARK: - Containers

/// Padded rounded card with a soft shadow in light mode.
struct Card<Content: View>: View {
  @Environment(\.colorScheme) private var colorScheme
  private let content: Content

  init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  var body: some View {
    content
      .padding(Space.l)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: Space.cardRadius, style: .continuous)
          .fill(Palette.card)
          .shadow(color: shadowColor, radius: 8, x: 0, y: 2)
      )
  }

  private var shadowColor: Color {
    colorScheme == .light ? Color.black.opacity(0.06) : Color.clear
  }
}

struct SectionHeader: View {
  let title: String

  var body: some View {
    Text(title)
      .font(Typo.headline)
      .foregroundColor(.secondary)
      .accessibilityAddTraits(.isHeader)
  }
}

// MARK: - Status

struct StatusPill: View {
  let text: String
  let color: Color
  let systemImage: String

  var body: some View {
    HStack(spacing: Space.xs) {
      Image(systemName: systemImage)
        .foregroundColor(color)
        .accessibilityHidden(true)
      Text(text)
        .foregroundColor(.primary)
    }
    .font(Font.subheadline.weight(.semibold))
    .padding(.horizontal, Space.m)
    .padding(.vertical, Space.s)
    .background(Capsule().fill(color.opacity(0.15)))
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Sensors

/// One finger: name, state badge, resistance and a bend-score bar.
struct FingerBar: View {
  let name: String
  let score: Double
  let bent: Bool
  let weak: Bool
  let noSignal: Bool
  let ohms: Int?

  var body: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      header
      bar
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(name)
    .accessibilityValue(spokenValue)
  }

  private var header: some View {
    HStack(spacing: Space.s) {
      Text(name)
        .font(Typo.headline)
      badge
      Spacer(minLength: Space.s)
      Text(resistanceText)
        .font(Typo.metric)
        .foregroundColor(.secondary)
    }
  }

  @ViewBuilder private var badge: some View {
    if noSignal {
      FingerBadge(text: "No signal", color: Palette.danger, systemImage: "bolt.slash.fill")
    } else if weak {
      FingerBadge(text: "Weak", color: Palette.warning, systemImage: "exclamationmark.triangle.fill")
    }
  }

  private var bar: some View {
    GeometryReader { proxy in
      ZStack(alignment: .leading) {
        Capsule().fill(Palette.track)
        Capsule()
          .fill(bent ? Palette.success : Palette.brand)
          .frame(width: proxy.size.width * CGFloat(fraction))
      }
    }
    .frame(height: 14)
    .animation(.linear(duration: 0.1), value: fraction)
  }

  private var fraction: Double {
    noSignal ? 0 : min(max(score, 0), 1)
  }

  private var resistanceText: String {
    guard !noSignal, let value = ohms else { return "— kΩ" }
    return String(format: "%.2f kΩ", Double(value) / 1000.0)
  }

  private var spokenValue: String {
    if noSignal { return "no signal" }
    let percent = Int((fraction * 100).rounded())
    var parts = ["\(percent) percent", bent ? "bent" : "straight"]
    if weak { parts.append("weak sensor") }
    return parts.joined(separator: ", ")
  }
}

private struct FingerBadge: View {
  let text: String
  let color: Color
  let systemImage: String

  var body: some View {
    HStack(spacing: Space.xs) {
      Image(systemName: systemImage)
        .foregroundColor(color)
      Text(text)
        .foregroundColor(.primary)
    }
      .font(Typo.caption.weight(.semibold))
      .padding(.horizontal, Space.s)
      .padding(.vertical, Space.xs)
      .background(Capsule().fill(color.opacity(0.15)))
  }
}

/// Circular progress with an optional tick at `marker` (0...1).
struct HoldRing: View {
  let progress: Double
  let tint: Color
  var marker: Double? = nil
  var size: CGFloat = 120
  var lineWidth: CGFloat = 12
  var trackColor: Color = Palette.track
  var tickColor: Color = .primary

  var body: some View {
    ZStack {
      Circle().stroke(trackColor, lineWidth: lineWidth)
      Circle()
        .trim(from: 0, to: CGFloat(clamped))
        .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        .rotationEffect(.degrees(-90))
        .animation(.linear(duration: 0.1), value: clamped)
      tick
    }
    .frame(width: size, height: size)
    .padding(Space.s)
  }

  @ViewBuilder private var tick: some View {
    if let position = marker {
      Capsule()
        .fill(tickColor)
        .frame(width: 4, height: lineWidth + 10)
        .offset(y: -size / 2)
        .rotationEffect(.degrees(position * 360.0))
    }
  }

  private var clamped: Double {
    min(max(progress, 0), 1)
  }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    FilledButtonBody(configuration: configuration, fill: Palette.brandFill, foreground: .white)
  }
}

struct SecondaryButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    FilledButtonBody(configuration: configuration, fill: Palette.brand.opacity(0.12), foreground: Palette.brand)
  }
}

private struct FilledButtonBody: View {
  @Environment(\.isEnabled) private var isEnabled
  let configuration: ButtonStyleConfiguration
  let fill: Color
  let foreground: Color

  var body: some View {
    configuration.label
      .font(Typo.headline)
      .foregroundColor(foreground)
      .padding(.horizontal, Space.l)
      .frame(maxWidth: .infinity, minHeight: 52)
      .background(RoundedRectangle(cornerRadius: Space.buttonRadius, style: .continuous).fill(fill))
      .opacity(opacity)
  }

  private var opacity: Double {
    if !isEnabled { return 0.4 }
    return configuration.isPressed ? 0.75 : 1.0
  }
}

// MARK: - Icons and names

func eventSymbol(for entry: LogEntry) -> String {
  if entry.kind == .emergency || entry.code == 4 { return "exclamationmark.triangle.fill" }
  if entry.kind == .acknowledged { return "checkmark.seal.fill" }
  if entry.kind == .system { return "info.circle.fill" }
  switch entry.code {
  case 1: return "drop.fill"
  case 2: return "toilet.fill"
  case 3: return "bandage.fill"
  default: return "questionmark.circle.fill"
  }
}

func eventTint(for entry: LogEntry) -> Color {
  switch entry.kind {
  case .emergency: return Palette.danger
  case .acknowledged: return Palette.success
  case .system: return Color.secondary
  case .message: return Palette.brand
  }
}

func gestureName(_ gesture: GestureCandidate) -> String {
  switch gesture {
  case GestureCandidate.none: return "No gesture"
  case .water: return "Water"
  case .washroom: return "Washroom"
  case .both: return "Both fingers"
  case .pain: return "Pain"
  case .emergency: return "Emergency"
  }
}

func gestureSymbol(_ gesture: GestureCandidate) -> String {
  switch gesture {
  case GestureCandidate.none: return "hand.raised.fill"
  case .water: return "drop.fill"
  case .washroom: return "toilet.fill"
  case .both: return "exclamationmark.circle.fill"
  case .pain: return "bandage.fill"
  case .emergency: return "exclamationmark.triangle.fill"
  }
}
