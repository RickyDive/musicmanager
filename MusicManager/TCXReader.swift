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


//  Lettura di un file TCX (Garmin Training Center, XML) per la Run Map: è il formato che Garmin Connect esporta oltre al FIT e al GPX, e
//  l'unico che resta per le attività importate da altre app. Il risultato è un `FITActivity`, così il resto della Run Map non distingue
//  l'origine. Il TCX non ha dispositivi, sessioni né scarto dall'ora locale: restano vuoti. Tutto in memoria, nulla in log.
//

import Foundation

nonisolated enum TCXReader {
    /// nil se il file non è un TCX leggibile.
    static func parse(_ data: Data, name: String = "") -> FITActivity? {
        let parser = XMLParser(data: data)
        let handler = TCXHandler()
        parser.delegate = handler
        parser.shouldProcessNamespaces = false
        guard parser.parse() || !handler.act.records.isEmpty, handler.isTCX else { return nil }
        var act = handler.act
        act.name = name
        return act
    }
}

private nonisolated final class TCXHandler: NSObject, XMLParserDelegate {
    var act = FITActivity()
    var isTCX = false
    private var path: [String] = []
    private var text = ""
    private var inTrackpoint = false
    private var time: Date?, lat: Double?, lon: Double?, alt: Double?, dist: Double?, speed: Double?, hr: Int?, cad: Int?
    private var lapDistance = 0.0, lapTimer = 0.0
    private var haveLap = false

    private let plain: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()
    private let fractional: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()

    private func date(_ s: String) -> Date? { plain.date(from: s) ?? fractional.date(from: s) }
    /// Nome senza il prefisso dello spazio dei nomi («ns3:RunCadence» → «RunCadence»): il prefisso cambia da un'app all'altra.
    private func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName qName: String?, attributes attrs: [String: String] = [:]) {
        let n = local(name)
        text = ""
        path.append(n)
        switch n {
        case "TrainingCenterDatabase": isTCX = true
        case "Activity":
            if act.sport == nil, let s = attrs["Sport"] {
                switch s.lowercased() {
                case "running": act.sport = 1
                case "biking": act.sport = 2
                default: break   // «Other»: il TCX non distingue camminate, nuoto…
                }
            }
        case "Trackpoint":
            inTrackpoint = true
            time = nil; lat = nil; lon = nil; alt = nil; dist = nil; speed = nil; hr = nil; cad = nil
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        let n = local(name)
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = path.count >= 2 ? path[path.count - 2] : ""
        defer { if !path.isEmpty { path.removeLast() } }
        if inTrackpoint {
            switch n {
            case "Time": time = date(value)
            case "LatitudeDegrees": lat = Double(value)
            case "LongitudeDegrees": lon = Double(value)
            case "AltitudeMeters": alt = Double(value)
            case "DistanceMeters": dist = Double(value)
            case "Value" where parent == "HeartRateBpm": hr = Int(value)
            case "Cadence", "RunCadence": if let v = Double(value) { cad = Int(v.rounded()) }   // corsa: passi al minuto per piede; bici: giri al minuto
            case "Speed": speed = Double(value)
            case "Trackpoint":
                inTrackpoint = false
                if let time {
                    var lat = lat, lon = lon
                    if let a = lat, let o = lon, abs(a) > 90 || abs(o) > 180 || (a == 0 && o == 0) { lat = nil; lon = nil }
                    act.records.append(FITRecord(time: time, latitude: lat, longitude: lon, distance: dist, speed: speed, heartRate: hr, cadence: cad, altitude: alt))
                }
            default: break
            }
            return
        }
        switch n {
        case "Id" where parent == "Activity": if act.start == nil { act.start = date(value) }
        case "TotalTimeSeconds" where parent == "Lap": lapTimer += Double(value) ?? 0; haveLap = true
        case "DistanceMeters" where parent == "Lap": lapDistance += Double(value) ?? 0
        default: break
        }
    }

    func parserDidEndDocument(_ parser: XMLParser) {
        if haveLap { act.sessionDistance = lapDistance; act.sessionTimer = lapTimer }
        if act.start == nil { act.start = act.records.first?.time }
        act.messageCounts[18] = haveLap ? 1 : 0   // come la «sessione» del FIT: il TCX descrive un'attività se ha giri o registrazioni
    }
}
