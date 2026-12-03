import ActivityKit
import SwiftUI
import WidgetKit

@main
struct HorizonTransitActivityBundle: WidgetBundle {
    var body: some Widget {
        TransitActivityWidget()
    }
}

/// The trip being followed on the Lock Screen and in the Dynamic Island: what to do now (walk, wait, ride), the line and
/// its direction, the stop, the platform and the time of the next thing to happen, counting down.
struct TransitActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TransitActivityAttributes.self) { context in
            TransitLockScreenView(state: context.state, destination: context.attributes.destination)
                .padding(14)
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    TransitActivityBadge(state: state).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TransitActivityCountdown(state: state, large: false).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(TransitActivityText.title(state)).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(TransitActivityText.subtitle(state, destination: context.attributes.destination))
                            .font(.subheadline).lineLimit(2)
                        if !state.notice.isEmpty {
                            Label(state.notice, systemImage: "bell.fill").font(.caption.weight(.semibold)).foregroundStyle(.orange).lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                HStack(spacing: 3) {
                    Image(systemName: state.symbol)
                    if !state.line.isEmpty, state.mode != .arrived { Text(state.line).font(.caption.weight(.bold)).lineLimit(1) }
                }
                .foregroundStyle(TransitActivityColor.tint(state))
            } compactTrailing: {
                TransitActivityCompact(state: state)
            } minimal: {
                if state.mode == .ride, let stops = state.stopsRemaining {
                    Text("\(stops)").font(.caption.weight(.bold)).monospacedDigit()
                } else {
                    Image(systemName: state.symbol).foregroundStyle(TransitActivityColor.tint(state))
                }
            }
            .keylineTint(TransitActivityColor.tint(state))
        }
    }
}

struct TransitLockScreenView: View {
    let state: TransitActivityAttributes.ContentState
    let destination: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                TransitActivityBadge(state: state)
                VStack(alignment: .leading, spacing: 2) {
                    Text(TransitActivityText.title(state)).font(.headline).lineLimit(2)
                    Text(TransitActivityText.subtitle(state, destination: destination)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                TransitActivityCountdown(state: state, large: true)
            }
            if !state.notice.isEmpty {
                Label(state.notice, systemImage: "bell.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.orange).lineLimit(2)
            } else if state.mode != .arrived, !state.arrival.isEmpty {
                Text("Arrive at \(destination) \(state.arrival)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// The line as the app shows it (its own colours), or the walking figure.
struct TransitActivityBadge: View {
    let state: TransitActivityAttributes.ContentState

    var body: some View {
        if state.mode == .arrived {
            Image(systemName: "flag.checkered").font(.title3.weight(.bold)).foregroundStyle(.green)
        } else if state.mode == .walk {
            Image(systemName: "figure.walk").font(.title3.weight(.bold)).foregroundStyle(TransitActivityColor.walk)
        } else {
            Label(state.line.isEmpty ? " " : state.line, systemImage: state.symbol)
                .font(.caption.weight(.bold))
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .foregroundStyle(TransitActivityColor.hex(state.lineTextColor) ?? .white)
                .background(TransitActivityColor.hex(state.lineColor) ?? .gray, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

/// The time of the next thing to happen, counting down, with the stops to go on board.
struct TransitActivityCountdown: View {
    let state: TransitActivityAttributes.ContentState
    let large: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            if state.mode == .ride, let stops = state.stopsRemaining {
                Text(stops == 1 ? "Next stop" : "\(stops) stops").font(large ? .title3.weight(.bold) : .headline).monospacedDigit()
            } else if state.mode != .arrived, state.time > Date() {
                Text(timerInterval: Date()...state.time, countsDown: true, showsHours: false)
                    .font(large ? .title3.weight(.bold) : .headline).monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: large ? 80 : 64, alignment: .trailing)
            }
            HStack(spacing: 3) {
                Text(state.clock).monospacedDigit()
                if !state.delay.isEmpty { Text(state.delay).foregroundStyle(.orange) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

struct TransitActivityCompact: View {
    let state: TransitActivityAttributes.ContentState

    var body: some View {
        if state.mode == .ride, let stops = state.stopsRemaining {
            Text(stops == 1 ? "Next" : "\(stops) stops").font(.caption.weight(.semibold)).monospacedDigit()
        } else if state.mode != .arrived, state.time > Date() {
            Text(timerInterval: Date()...state.time, countsDown: true, showsHours: false)
                .font(.caption.weight(.semibold)).monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 44)
        } else {
            Text(state.clock).font(.caption.weight(.semibold)).monospacedDigit()
        }
    }
}

enum TransitActivityText {
    static func title(_ state: TransitActivityAttributes.ContentState) -> String {
        switch state.mode {
        case .walk:
            return String(localized: "Walk to \(state.stop)")
        case .wait:
            return state.towards.isEmpty ? String(localized: "Take the \(state.line)") : String(localized: "\(state.line) towards \(state.towards)")
        case .ride:
            guard let stops = state.stopsRemaining else { return String(localized: "Get off at \(state.stop)") }
            return stops == 1 ? String(localized: "Next stop is yours") : String(localized: "\(stops) stops to go")
        case .arrived:
            return String(localized: "You have arrived")
        }
    }

    static func subtitle(_ state: TransitActivityAttributes.ContentState, destination: String) -> String {
        let platform = state.platform.isEmpty ? "" : " · \(state.platform)"
        switch state.mode {
        case .walk:
            guard !state.line.isEmpty else { return String(localized: "Arrive \(state.clock)") }
            let towards = state.towards.isEmpty ? "" : String(localized: " towards \(state.towards)")
            return String(localized: "Then \(state.line)\(towards) at \(state.clock)") + platform
        case .wait:
            return String(localized: "Leaves \(state.clock)") + platform + " · " + String(localized: "Get off at \(state.stop)")
        case .ride:
            return String(localized: "Get off at \(state.stop), \(state.clock)") + platform
        case .arrived:
            return destination
        }
    }
}

enum TransitActivityColor {
    static let walk = Color(red: 0.25, green: 0.6, blue: 1)

    static func tint(_ state: TransitActivityAttributes.ContentState) -> Color {
        switch state.mode {
        case .walk: return walk
        case .arrived: return .green
        case .wait, .ride: return hex(state.lineColor) ?? walk
        }
    }

    /// A colour from the service's "rrggbb" route colour. Nil when there is none.
    static func hex(_ text: String) -> Color? {
        let text = text.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        return Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
