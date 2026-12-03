import CoreLocation
import Foundation

/// A way out of a station, from OpenStreetMap: its sign ("A2") and name where mapped.
struct StationExit: Equatable {
    /// "A2, Otto-Suhr-Allee", the ref or the name alone, or empty when the entrance has neither.
    var label: String
    var latitude: Double
    var longitude: Double
    /// Mapped as a way into the station (`railway=subway_entrance`, `railway=train_station_entrance`,
    /// `public_transport=entrance`) rather than only as a door (`entrance=*`).
    var isStationEntrance: Bool

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// Which exit to take after getting off: the station's mapped entrances near the stop, and the one the walking path passes
/// through. Asked of OpenStreetMap's Overpass servers once per stop, with a short timeout; when nothing is found or the
/// servers are busy, no exit is shown.
enum StationExits {
    static let radius = 250
    /// A station entrance counts when the walking path passes this close to it.
    static let maxFromPath: CLLocationDistance = 40
    /// A plain door only when the path goes through it, so a shop door along the street is not taken for the exit.
    static let doorOnPath: CLLocationDistance = 5
    static let timeout: TimeInterval = 8

    /// Rides that stop in a station with exits, rather than at a stop on the street.
    static let stationModes: Set<String> = ["SUBWAY", "METRO", "RAIL", "SUBURBAN", "REGIONAL_RAIL", "REGIONAL_FAST_RAIL",
                                            "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "FUNICULAR"]

    /// Door kinds that are no way out for the public: a home's or a garage's, entry only, emergency only.
    private static let privateDoors: Set<String> = ["home", "garage", "service", "entrance", "emergency", "no"]

    /// Whether a leg is a walk that leaves a station after getting off: after a ride in a station, or from a stop point
    /// above or below the street, and not ending underground (a change inside the station).
    static func applies(_ trip: TransitItinerary, legIndex: Int) -> Bool {
        guard legIndex > 0, trip.legs.indices.contains(legIndex) else { return false }
        let walk = trip.legs[legIndex], before = trip.legs[legIndex - 1]
        guard walk.isWalk, before.isTransit else { return false }
        if let level = walk.to.level, level < 0 { return false }
        return stationModes.contains(before.mode) || (walk.from.level ?? 0) != 0
    }

    static func query(near c: CLLocationCoordinate2D) -> String {
        let around = "around:\(radius),\(String(format: "%.5f,%.5f", c.latitude, c.longitude))"
        return "[out:json][timeout:\(Int(timeout))];(node(\(around))[\"railway\"=\"subway_entrance\"];node(\(around))[\"entrance\"];"
            + "node(\(around))[\"public_transport\"=\"entrance\"];);out body 300;"
    }

    /// Answers kept for the app's run, by stop.
    @MainActor private static var known: [String: [StationExit]] = [:]

    /// The exit for a walk leaving a station, or nil when none is mapped near its path or the servers do not answer.
    @MainActor static func find(for walk: TransitLeg) async -> StationExit? {
        let stop = walk.from
        let key = stop.stopID.isEmpty ? String(format: "%.5f,%.5f", stop.latitude, stop.longitude) : stop.stopID
        if let exits = known[key] { return choose(exits, walk: walk) }
        let body = Data(("data=" + RouteStopSearch.percentEncoded(query(near: stop.coordinate))).utf8)
        for endpoint in SpeedCameras.endpoints.prefix(2) {
            if let data = try? await ProviderHTTP.data(endpoint, provider: "Overpass", timeout: timeout, body: body, contentType: "application/x-www-form-urlencoded"),
               let exits = try? parse(data) {
                known[key] = exits
                return choose(exits, walk: walk)
            }
        }
        return nil
    }

    static func parse(_ data: Data) throws -> [StationExit] {
        let root = try JSON.object(data, provider: "Overpass")
        let remark = root.string("remark").lowercased()
        if remark.contains("error") || remark.contains("timed out") || remark.contains("timeout") || remark.contains("out of memory") {
            throw ProviderError.badResponse(provider: "Overpass")
        }
        return root.array("elements").compactMap { e in
            guard let lat = e.double("lat"), let lon = e.double("lon") else { return nil }
            let tags = e.dict("tags") ?? [:]
            let access = tags.string("access")
            guard access != "private" && access != "no" else { return nil }
            let station = ["subway_entrance", "train_station_entrance"].contains(tags.string("railway")) || tags.string("public_transport") == "entrance"
            guard station || !privateDoors.contains(tags.string("entrance")) else { return nil }
            return StationExit(label: label(tags), latitude: lat, longitude: lon, isStationEntrance: station)
        }
    }

    /// The sign riders follow: the exit's ref with its name, or either alone.
    static func label(_ tags: [String: Any]) -> String {
        let ref = [tags.string("ref"), tags.string("railway:ref"), tags.string("local_ref")].first { !$0.isEmpty } ?? ""
        let name = tags.string("name")
        if !ref.isEmpty, !name.isEmpty, ref != name { return "\(ref), \(name)" }
        return ref.isEmpty ? name : ref
    }

    /// The entrance the walking path leaves through: the one closest to the path, station entrances before plain doors.
    /// Nil when none is close enough, or the closest has no ref or name to show.
    static func choose(_ exits: [StationExit], walk: TransitLeg) -> StationExit? {
        let coordinates = walk.coordinates.count >= 2 ? walk.coordinates : [walk.from.coordinate, walk.to.coordinate]
        let path = RouteOption(name: "", distance: 0, expectedTravelTime: 0, coordinates: coordinates, steps: [], advisories: [],
                               source: .online(TransitousClient.provider))
        let near = exits.compactMap { exit -> (exit: StationExit, distance: CLLocationDistance)? in
            guard let p = RouteGeometry.project(exit.coordinate, onto: path) else { return nil }
            return p.distance <= (exit.isStationEntrance ? maxFromPath : doorOnPath) ? (exit, p.distance) : nil
        }
        let closest = { (list: [(exit: StationExit, distance: CLLocationDistance)]) in list.min { $0.distance < $1.distance }?.exit }
        guard let best = closest(near.filter(\.exit.isStationEntrance)) ?? closest(near), !best.label.isEmpty else { return nil }
        return best
    }
}
