import SwiftUI

struct LogView: View {
  @ObservedObject var log: MessageLogStore

  private struct DayGroup: Identifiable {
    let id: Date
    var entries: [LogEntry]
  }

  private static let timeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "HH:mm:ss"
    return formatter
  }()

  private static let dayFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .none
    return formatter
  }()

  var body: some View {
    content
      .navigationTitle("Messages")
  }

  @ViewBuilder private var content: some View {
    if log.entries.isEmpty {
      emptyState
    } else {
      list
    }
  }

  private var emptyState: some View {
    VStack(spacing: Space.m) {
      Image(systemName: "text.bubble")
        .font(.system(size: 48))
        .foregroundColor(Palette.brand)
        .accessibilityHidden(true)
      Text("No messages yet")
        .font(Typo.title)
      Text("Messages from the glove are saved here.")
        .font(Typo.body)
        .foregroundColor(.secondary)
    }
    .multilineTextAlignment(.center)
    .padding(Space.xxl)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.background.ignoresSafeArea())
  }

  private var list: some View {
    List {
      ForEach(dayGroups) { group in
        Section(header: Text(dayTitle(group.id))) {
          ForEach(group.entries) { entry in
            row(entry)
          }
        }
      }
    }
    .listStyle(.insetGrouped)
  }

  /// `entries` is already sorted newest first, so one pass keeps the order.
  private var dayGroups: [DayGroup] {
    var groups: [DayGroup] = []
    for entry in log.entries {
      let day = Calendar.current.startOfDay(for: entry.date)
      if let last = groups.indices.last, groups[last].id == day {
        groups[last].entries.append(entry)
      } else {
        groups.append(DayGroup(id: day, entries: [entry]))
      }
    }
    return groups
  }

  private func dayTitle(_ day: Date) -> String {
    if Calendar.current.isDateInToday(day) { return "Today" }
    if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
    return Self.dayFormatter.string(from: day)
  }

  private func row(_ entry: LogEntry) -> some View {
    let isEmergency = entry.kind == .emergency
    return HStack(alignment: .top, spacing: Space.m) {
      Image(systemName: eventSymbol(for: entry))
        .font(.system(size: 16, weight: .semibold))
        .foregroundColor(eventTint(for: entry))
        .frame(width: 36, height: 36)
        .background(Circle().fill(eventTint(for: entry).opacity(0.15)))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Space.xs) {
        Text(entry.text)
          .font(isEmergency ? Typo.body.weight(.bold) : Typo.body)
          .foregroundColor(isEmergency ? Palette.danger : Color.primary)
        rowDetail(entry)
      }
    }
    .padding(.vertical, Space.xs)
    .accessibilityElement(children: .combine)
  }

  private func rowDetail(_ entry: LogEntry) -> some View {
    HStack(spacing: Space.s) {
      Text(Self.timeFormatter.string(from: entry.date))
        .font(Typo.caption.monospacedDigit())
      if entry.receivedLate {
        Text("received late")
          .font(Typo.caption)
      }
    }
    .foregroundColor(.secondary)
  }
}
