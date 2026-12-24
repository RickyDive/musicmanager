// Music Manager
// Copyright (C) 2026 Riccardo Colaiori
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.


import Foundation

// Lettura di un percorso GPX (2.6, Run Map): il file di gara che gli organizzatori mettono a disposizione. Si leggono solo le coordinate e la
// quota dei punti della traccia (`trkpt`, altrimenti `rtept`), il nome del percorso e i punti di interesse (`wpt`). Tempi, frequenza cardiaca e
// cadenza di un percorso di gara non servono: i tempi di una previsione vengono dal profilo PacePro. Se invece i punti hanno l'ora e la frequenza cardiaca o la cadenza (un GPX esportato da
// Garmin Connect o da un'altra app dopo un'attività) il file è un'attività vera e si legge come un FIT: tempi, frequenza cardiaca e cadenza
// (`GPXReader.activity`). Tutto in memoria, nulla in log.

/// Punto di interesse del file (rifornimento, cancello orario, vetta…).
nonisolated struct GPXWaypoint: Sendable {
    var name: String
    /// Tipo scritto nel file (per esempio «ENERGY GEL»): si mostra quando il punto non ha un nome.
    var type: String = ""
    var lat: Double
    var lon: Double
}

nonisolated struct GPXFile: Sendable {
    var name: String?
    var lats: [Double] = []
    var lons: [Double] = []
    /// Quota in metri per ogni punto (nil se manca nel file).
    var eles: [Double?] = []
    /// Ora, frequenza cardiaca e cadenza per ogni punto (nil se mancano): presenti solo in una traccia registrata, non in un percorso di gara.
    var times: [Date?] = []
    var heartRates: [Int?] = []
    var cadences: [Int?] = []
    /// Tipo di attività scritto nel file (per esempio «running», «cycling»); vuoto se manca.
    var activityType = ""
    var waypoints: [GPXWaypoint] = []
}

nonisolated enum GPXReader {
    /// nil se il file non è un XML leggibile; un GPX senza punti dà un `GPXFile` vuoto (lo scarta chi lo usa).
    static func parse(_ data: Data) -> GPXFile? {
        let handler = GPXHandler()
        let parser = XMLParser(data: data)
        parser.delegate = handler
        parser.shouldResolveExternalEntities = false
        let ok = parser.parse()
        guard ok || !handler.track.lats.isEmpty || !handler.route.lats.isEmpty else { return nil }
        var file = handler.track.lats.count >= 2 ? handler.track : handler.route
        file.name = handler.routeName
        file.activityType = handler.trackType
        file.waypoints = handler.waypoints
        return file
    }

    /// Se i punti della traccia hanno (quasi tutti) l'ora **e** la frequenza cardiaca o la cadenza, il GPX è un'attività registrata e si restituisce come
    /// un'attività FIT; altrimenti nil (è un percorso di gara, da usare per la previsione). L'ora da sola non basta: i pianificatori di percorso
    /// (Openrunner e simili) scrivono orari calcolati a passo teorico, con la partenza all'istante dell'esportazione; senza FC né cadenza non c'è modo di
    /// distinguerli da una registrazione e si ignorano gli orari (11/12/2026).
    static func activity(from file: GPXFile, name: String = "") -> FITActivity? {
        let n = file.lats.count
        guard n >= 2, file.times.count == n, file.times.compactMap({ $0 }).count * 10 >= n * 9 else { return nil }
        let withHR = file.heartRates.compactMap { $0 }.count, withCadence = file.cadences.compactMap { $0 }.count
        guard max(withHR, withCadence) * 10 >= n else { return nil }   // nessun dato fisiologico: percorso di gara con orari teorici, non un'attività
        var act = FITActivity()
        act.name = name
        var distance = 0.0
        var lastLat = 0.0, lastLon = 0.0, haveLast = false
        for i in 0..<n {
            guard let time = file.times[i] else { continue }
            if haveLast { distance += GPXRoute.haversine(lastLat, lastLon, file.lats[i], file.lons[i]) }
            lastLat = file.lats[i]; lastLon = file.lons[i]; haveLast = true
            act.records.append(FITRecord(time: time, latitude: file.lats[i], longitude: file.lons[i], distance: distance, speed: nil,
                                         heartRate: i < file.heartRates.count ? file.heartRates[i] : nil,
                                         cadence: i < file.cadences.count ? file.cadences[i] : nil, altitude: file.eles[i]))
        }
        guard let first = act.records.first, let last = act.records.last, last.time > first.time else { return nil }
        act.start = first.time
        act.sessionDistance = distance
        act.sessionTimer = last.time.timeIntervalSince(first.time)
        switch file.activityType.lowercased() {
        case "running", "run", "street_running", "track_running": act.sport = 1
        case "trail_running": act.sport = 1; act.subSport = 3
        case "cycling", "biking", "road_biking", "mountain_biking", "gravel_cycling", "virtual_ride": act.sport = 2
        case "walking": act.sport = 11
        case "hiking": act.sport = 17
        default: break
        }
        act.messageCounts[18] = 1
        return act
    }
}

private nonisolated final class GPXHandler: NSObject, XMLParserDelegate {
    var track = GPXFile()
    var route = GPXFile()
    var waypoints: [GPXWaypoint] = []
    var routeName: String?
    var trackType = ""

    private let plain: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()
    private let fractional: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    private var pointTime: Date?, pointHR: Int?, pointCad: Int?

    private var stack: [String] = []
    private var text = ""
    private var pointLat: Double?, pointLon: Double?, pointEle: Double?
    private var waypointName = ""
    private var waypointType = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName qName: String?, attributes attrs: [String: String] = [:]) {
        stack.append(name)
        text = ""
        switch name {
        case "trkpt", "rtept", "wpt":
            pointLat = Double(attrs["lat"] ?? "")
            pointLon = Double(attrs["lon"] ?? "")
            pointEle = nil
            pointTime = nil; pointHR = nil; pointCad = nil
            waypointName = ""
            waypointType = ""
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        let parent = stack.count >= 2 ? stack[stack.count - 2] : ""
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let inPoint = stack.contains("trkpt") || stack.contains("rtept")
        // L'estensione di Garmin ha un prefisso che cambia da un'app all'altra («gpxtpx:hr», «ns3:hr»).
        switch name.split(separator: ":").last.map(String.init) ?? name {
        case "time" where parent == "trkpt" || parent == "rtept": pointTime = plain.date(from: value) ?? fractional.date(from: value)
        case "hr" where inPoint: pointHR = Int(value)
        case "cad" where inPoint: if let v = Double(value) { pointCad = Int(v.rounded()) }
        case "type" where parent == "trk": if trackType.isEmpty { trackType = value }
        case "ele" where parent == "trkpt" || parent == "rtept" || parent == "wpt":
            pointEle = Double(value)
        case "name":
            if parent == "wpt" { waypointName = value }
            else if (parent == "trk" || parent == "rte") && routeName == nil && !value.isEmpty { routeName = value }
        case "type" where parent == "wpt":
            waypointType = value
        case "trkpt":
            if let la = pointLat, let lo = pointLon, abs(la) <= 90, abs(lo) <= 180 { track.lats.append(la); track.lons.append(lo); track.eles.append(pointEle); track.times.append(pointTime); track.heartRates.append(pointHR); track.cadences.append(pointCad) }
        case "rtept":
            if let la = pointLat, let lo = pointLon, abs(la) <= 90, abs(lo) <= 180 { route.lats.append(la); route.lons.append(lo); route.eles.append(pointEle); route.times.append(pointTime); route.heartRates.append(pointHR); route.cadences.append(pointCad) }
        case "wpt":
            if let la = pointLat, let lo = pointLon, abs(la) <= 90, abs(lo) <= 180 { waypoints.append(GPXWaypoint(name: waypointName, type: waypointType, lat: la, lon: lo)) }
        default: break
        }
        text = ""
        stack.removeLast()
    }
}

/// Il percorso con le distanze cumulate (formula dell'haversine: il GPX di gara non ha la distanza) e la quota levigata.
nonisolated struct GPXRoute: Sendable {
    let lats: [Double]
    let lons: [Double]
    /// Distanza dall'inizio in metri, un valore per punto.
    let cum: [Double]
    /// Quota media su alcuni punti vicini (il GPX di gara può avere quote «a gradini»); nil se il file non ha quote.
    let eles: [Double]?
    let ascent: Double?
    let descent: Double?

    var length: Double { cum.last ?? 0 }

    init(_ file: GPXFile) {
        lats = file.lats
        lons = file.lons
        var c = [0.0]
        c.reserveCapacity(file.lats.count)
        for i in 1..<max(file.lats.count, 1) {
            c.append(c[i - 1] + Self.haversine(file.lats[i - 1], file.lons[i - 1], file.lats[i], file.lons[i]))
        }
        cum = c
        // Quote mancanti: si riempiono con la più vicina disponibile.
        let known = file.eles.compactMap { $0 }
        if known.count >= 2 {
            var filled = file.eles
            var last: Double?
            for i in filled.indices { if let v = filled[i] { last = v } else if let l = last { filled[i] = l } }
            var next: Double?
            for i in filled.indices.reversed() { if let v = filled[i] { next = v } else if let n = next { filled[i] = n } }
            let raw = filled.map { $0 ?? 0 }
            var smooth = raw
            let h = 2
            for i in raw.indices {
                let lo = max(0, i - h), hi = min(raw.count - 1, i + h)
                smooth[i] = raw[lo...hi].reduce(0, +) / Double(hi - lo + 1)
            }
            eles = smooth
            var up = 0.0, down = 0.0
            for i in 1..<smooth.count {
                let d = smooth[i] - smooth[i - 1]
                if d > 0 { up += d } else { down -= d }
            }
            ascent = up
            descent = down
        } else {
            eles = nil
            ascent = nil
            descent = nil
        }
    }

    static func haversine(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6_371_000.0
        let p1 = lat1 * .pi / 180, p2 = lat2 * .pi / 180
        let dp = (lat2 - lat1) * .pi / 180, dl = (lon2 - lon1) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }

    /// Segmento che contiene la distanza `d` (metri dall'inizio) e frazione al suo interno.
    private func locate(_ d: Double) -> (i: Int, f: Double) {
        let n = cum.count
        guard n >= 2 else { return (0, 0) }
        let x = min(max(d, 0), cum[n - 1])
        var lo = 0, hi = n - 2
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if cum[mid] <= x { lo = mid } else { hi = mid - 1 }
        }
        let len = cum[lo + 1] - cum[lo]
        return (lo, len > 0 ? min(max((x - cum[lo]) / len, 0), 1) : 0)
    }

    func coordinate(at d: Double) -> (lat: Double, lon: Double) {
        let (i, f) = locate(d)
        guard i + 1 < lats.count else { return (lats.last ?? 0, lons.last ?? 0) }
        return (lats[i] + (lats[i + 1] - lats[i]) * f, lons[i] + (lons[i + 1] - lons[i]) * f)
    }

    /// Distanza in metri dall'inizio del punto della traccia più vicino a quello dato; nil se la traccia dista più di 300 m (punto lontano dal percorso).
    func distanceAlong(lat: Double, lon: Double) -> Double? {
        var best = Double.greatestFiniteMagnitude, at = 0
        for i in lats.indices {
            let d = Self.haversine(lat, lon, lats[i], lons[i])
            if d < best { best = d; at = i }
        }
        return best <= 300 ? cum[at] : nil
    }

    func elevation(at d: Double) -> Double? {
        guard let e = eles else { return nil }
        let (i, f) = locate(d)
        guard i + 1 < e.count else { return e.last }
        return e[i] + (e[i + 1] - e[i]) * f
    }

    /// Pendenza in % su una finestra di circa 80 m attorno alla distanza data (nil senza quota o ai margini troppo corti).
    func grade(at d: Double) -> Double? {
        guard eles != nil else { return nil }
        let lo = max(0, d - 40), hi = min(length, d + 40)
        guard hi - lo >= 20, let a = elevation(at: lo), let b = elevation(at: hi) else { return nil }
        return (b - a) / (hi - lo) * 100
    }
}
