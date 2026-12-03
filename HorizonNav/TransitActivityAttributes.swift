import ActivityKit
import Foundation

/// The public transport trip being followed, as the Lock Screen and the Dynamic Island show it. Compiled into the app,
/// which starts and updates the Live Activity, and into the Live Activity extension, which draws it. Texts arrive already
/// formatted (times in the stop's time zone, platforms in the app's words), so the extension only lays them out.
struct TransitActivityAttributes: ActivityAttributes {
    /// Where the trip ends, fixed for the trip.
    var destination: String

    struct ContentState: Codable, Hashable {
        enum Mode: String, Codable, Hashable {
            /// Walking to a stop, or to the destination on the last walk.
            case walk
            /// At the stop, the ride not yet left.
            case wait
            /// On board.
            case ride
            case arrived
        }

        var mode: Mode
        /// The ride walked to, waited for or on: its name, colours ("rrggbb") and direction. Empty on the last walk.
        var line: String
        var lineColor: String
        var lineTextColor: String
        /// SF Symbol for the ride, or the walking figure.
        var symbol: String
        var towards: String
        /// The stop to get off at while waiting or riding; the stop to walk to (or the destination) while walking.
        var stop: String
        /// Stops still to go on board, counting the one to get off at.
        var stopsRemaining: Int?
        /// "Platform 2", where the timetable gives it: to board from while walking or waiting, to arrive at on board.
        var platform: String
        /// The next thing to happen: the ride leaving while walking or waiting, the arrival at the stop on board, the
        /// arrival at the destination on the last walk. `clock` is that time as the timetable shows it.
        var time: Date
        var clock: String
        /// "+3 min" when realtime data says the ride leaves late.
        var delay: String
        /// A stop alert or a problem with the trip, while the app shows it.
        var notice: String
        /// The trip's arrival time at the destination.
        var arrival: String
    }
}
