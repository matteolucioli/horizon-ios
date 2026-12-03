import ActivityKit
import Foundation
import os

/// What the Lock Screen shows for the trip being followed, from the same state the transit screen draws. Pure, so it is
/// tested.
enum TransitActivityContent {
    typealias State = TransitActivityAttributes.ContentState

    static func state(trip: TransitItinerary, legIndex: Int, ride: TransitRideProgress?, notice: String?, arrived: Bool, now: Date) -> State {
        let last = trip.legs.last
        let arrival = TransitFormat.time(trip.end, zone: last?.to.timeZone ?? "")
        let destination = last?.to.name ?? ""
        var state = State(mode: .walk, line: "", lineColor: "", lineTextColor: "", symbol: "figure.walk", towards: "", stop: destination,
                          stopsRemaining: nil, platform: "", time: trip.end, clock: arrival, delay: "", notice: notice ?? "", arrival: arrival)
        guard !arrived, trip.legs.indices.contains(legIndex) else {
            state.mode = .arrived
            state.symbol = "flag.checkered"
            state.notice = ""
            return state
        }
        let leg = trip.legs[legIndex]
        // The ride on now, or the next one walked to. None on the last walk: the destination and its arrival time.
        let next = leg.isTransit ? leg : trip.legs[legIndex...].first(where: \.isTransit)
        guard let next else { return state }
        state.line = next.line.isEmpty ? next.mode.capitalized : next.line
        state.lineColor = next.routeColor
        state.lineTextColor = next.routeTextColor
        state.symbol = next.symbolName
        state.towards = next.headsign
        if !leg.isTransit {
            state.stop = next.from.name
            state.platform = TransitFormat.platform(next.from) ?? ""
            state.time = next.start
            state.clock = TransitFormat.time(next.start, zone: next.from.timeZone)
            state.delay = TransitFormat.delay(next) ?? ""
        } else if ride?.departed == true || now >= leg.start {
            state.mode = .ride
            state.stop = leg.to.name
            state.stopsRemaining = ride?.stopsRemaining ?? leg.intermediateStops.count + 1
            state.platform = TransitFormat.platform(leg.to) ?? ""
            state.time = leg.to.arrival ?? leg.end
            state.clock = TransitFormat.time(state.time, zone: leg.to.timeZone)
        } else {
            state.mode = .wait
            state.stop = leg.to.name
            state.stopsRemaining = leg.intermediateStops.count + 1
            state.platform = TransitFormat.platform(leg.from) ?? ""
            state.time = leg.start
            state.clock = TransitFormat.time(leg.start, zone: leg.from.timeZone)
            state.delay = TransitFormat.delay(leg) ?? ""
        }
        return state
    }
}

/// The trip on the Lock Screen and in the Dynamic Island while it is followed. Started with the trip, updated when what it
/// shows changes, and ended with the trip. Nothing is shown when Live Activities are off for the app or in Settings.
@MainActor
final class TransitLiveActivity {
    private var activity: Activity<TransitActivityAttributes>?
    private var shown: TransitActivityAttributes.ContentState?
    /// The system refused to start one for this trip: not asked again until the next.
    private var refused = false
    private let log = Logger(subsystem: "com.horizonnav.ios", category: "transit")

    /// How long the arrival stays on the Lock Screen.
    static let arrivedFor: TimeInterval = 5 * 60

    var isEnabled: Bool { TransitSettings.liveActivity && ActivityAuthorizationInfo().areActivitiesEnabled }

    /// For a new trip: a refusal for the last one does not stop this one.
    func reset() { refused = false }

    func show(_ state: TransitActivityAttributes.ContentState, destination: String) {
        guard isEnabled else { end(); return }
        guard state != shown else { return }
        shown = state
        let content = ActivityContent(state: state, staleDate: nil)
        if let activity {
            Task { await activity.update(content) }
        } else if !refused {
            do {
                activity = try Activity.request(attributes: TransitActivityAttributes(destination: destination), content: content)
            } catch {
                refused = true
                shown = nil
                log.error("Live Activity not started: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Ends it at once, or with a last state (the arrival) left on the Lock Screen for a few minutes.
    func end(with state: TransitActivityAttributes.ContentState? = nil) {
        shown = nil
        guard let activity else { return }
        self.activity = nil
        let content = state.map { ActivityContent(state: $0, staleDate: nil) }
        let policy: ActivityUIDismissalPolicy = state == nil ? .immediate : .after(Date().addingTimeInterval(Self.arrivedFor))
        Task { await activity.end(content, dismissalPolicy: policy) }
    }

    /// One left from an earlier run (the app was closed during a trip) shows a trip no longer followed: ended at launch.
    static func endLeftovers() {
        let leftovers = Activity<TransitActivityAttributes>.activities
        guard !leftovers.isEmpty else { return }
        Task {
            for activity in leftovers { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
