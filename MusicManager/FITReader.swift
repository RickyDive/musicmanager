import Foundation

// Custom Wizard, passo 7 (2.6): lettura dei file FIT del dispositivo per ricavare la cadenza reale di corsa a ogni passo.
// Si leggono solo sessioni e giri (nessun GPS): bastano i file di `GARMIN/SUMMARY`. Nessuna credenziale Garmin, nessuna rete.

/// Un giro (lap) di un'attività, con i soli campi che servono.
struct FITLap: Sendable {
    var distance: Double        // metri
    var timer: Double           // secondi in movimento
    var cadence: Int?           // passi al minuto PER PIEDE come scritto nel file (nil se assente)
}

/// Un punto di registrazione (messaggio «record», circa uno al secondo): servono solo per la Run Map e si leggono solo su richiesta
/// (`parse(_:name:withRecords:)`). Le coordinate non vanno mai nei log né in file: restano in memoria.
struct FITRecord: Sendable {
    var time: Date
    var latitude: Double?       // gradi
    var longitude: Double?      // gradi
    var distance: Double?       // metri dall'inizio
    var speed: Double?          // m/s
    var heartRate: Int?
    var cadence: Int?           // passi al minuto PER PIEDE come scritto nel file
    var altitude: Double?       // metri (quota; nil se assente)
}

/// Un dispositivo del file («file_id» e «device_info»): l'orologio che ha registrato l'attività e i sensori collegati.
/// Il file ha solo codici numerici (costruttore, prodotto, tipo): nessun nome di prodotto in chiaro, salvo rari casi.
struct FITDevice: Sendable {
    var index: Int?             // 0 = il dispositivo che ha creato il file
    var type: Int?              // tipo di dispositivo (per i sensori ANT+/Bluetooth: 120 fascia cardio, 124 footpod, 11 potenza…)
    var source: Int?            // 0 ANT, 1 ANT+, 2 Bluetooth, 3 Bluetooth LE, 4 Wi-Fi, 5 interno al dispositivo
    var manufacturer: Int?      // 1 = Garmin
    var product: Int?
    var serial: UInt64?
    var software: Double?       // versione software (centesimi nel file)
    var hardware: Int?
    var battery: Int?           // 1 nuova, 2 buona, 3 ok, 4 scarica, 5 critica, 6 in carica
    var name = ""               // nome del prodotto o descrizione, se il file li contiene

    /// Sensore esterno: collegato con ANT, ANT+, Bluetooth o Bluetooth LE.
    var isAccessory: Bool { (index ?? 0) != 0 && [0, 1, 2, 3].contains(source ?? 5) }
}

/// Un file FIT letto: sport, giri e un riepilogo dei tipi di messaggio trovati (per la diagnosi).
struct FITActivity: Sendable {
    var name = ""
    var start: Date?
    var sport: Int?
    /// Nome dell'attività scritto dall'orologio nel messaggio «sport» (12), nella sua lingua: «Track Me», «Corsa»…
    var sportName: String?
    var subSport: Int?
    var sessionDistance: Double?
    var sessionTimer: Double?
    var sessionCadence: Int?
    var laps: [FITLap] = []
    var records: [FITRecord] = []
    var messageCounts: [Int: Int] = [:]
    /// Dispositivo che ha creato il file («file_id») e dispositivi del messaggio «device_info» (uno per indice, valori più recenti).
    var fileId: FITDevice?
    var devices: [FITDevice] = []
    /// Scarto dell'ora locale dell'attività dall'UTC in secondi (messaggio «activity»: local_timestamp − timestamp); nil se manca.
    var utcOffset: Int?

    /// Corsa (sport 1, compreso il trail e il tapis roulant). Camminata (11), bici (2) e generiche (0) restano fuori.
    var isRun: Bool { sport == 1 }
}

enum FITReader {
    /// Secondi tra il 1970 e l'origine dei tempi FIT (31/12/1989 00:00 UTC).
    private static let fitEpochOffset: TimeInterval = 631_065_600

    private struct FieldDef { let number: Int; let size: Int }
    private struct Definition {
        let bigEndian: Bool
        let global: Int
        let fields: [FieldDef]
        let developerSize: Int
    }

    /// Legge un file FIT. Nil se non è un FIT valido. Tollera file troncati: si ferma dove finiscono i dati.
    static func parse(_ data: Data, name: String = "", withRecords: Bool = false) -> FITActivity? {
        let b = [UInt8](data)
        guard b.count >= 14, Int(b[0]) >= 12, b[8] == 0x2E, b[9] == 0x46, b[10] == 0x49, b[11] == 0x54 else { return nil }   // ".FIT"
        let headerSize = Int(b[0])
        let dataSize = Int(b[4]) | Int(b[5]) << 8 | Int(b[6]) << 16 | Int(b[7]) << 24
        let end = min(b.count, headerSize + dataSize)
        var pos = headerSize
        var defs = [Definition?](repeating: nil, count: 16)
        var act = FITActivity()
        act.name = name

        func uint(_ at: Int, _ size: Int, _ big: Bool) -> UInt64? {
            guard size >= 1, size <= 4, at + size <= b.count else { return nil }
            var v: UInt64 = 0
            if big { for i in 0..<size { v = v << 8 | UInt64(b[at + i]) } }
            else { for i in (0..<size).reversed() { v = v << 8 | UInt64(b[at + i]) } }
            let invalid: UInt64 = size == 1 ? 0xFF : size == 2 ? 0xFFFF : size == 3 ? 0xFFFFFF : 0xFFFF_FFFF
            return v == invalid ? nil : v        // valore «non valido» del formato FIT
        }

        /// Gradi da semicerchi (nil se «non valido», 0x7FFFFFFF).
        func degrees(_ raw: UInt64?) -> Double? {
            guard let raw else { return nil }
            let v = Int32(bitPattern: UInt32(truncatingIfNeeded: raw))
            return v == Int32.max ? nil : Double(v) * (180.0 / 2_147_483_648.0)
        }

        /// Interpreta un messaggio dati (sessione 18, giro 19 e, su richiesta, registrazione 20).
        func handle(_ d: Definition, at start: Int) {
            act.messageCounts[d.global, default: 0] += 1
            // Dispositivi: file_id (0: 1 costruttore, 2 prodotto, 3 seriale, 8 nome) e device_info (23: 0 indice, 1 tipo, 2 costruttore, 3 seriale, 4 prodotto,
            // 5 versione software ×100, 6 versione hardware, 11 batteria, 19 descrizione, 25 origine, 27 nome del prodotto).
            if d.global == 0 || d.global == 23 {
                var dev = FITDevice()
                var p = start
                for f in d.fields {
                    func text() -> String {
                        guard p + f.size <= b.count else { return "" }
                        return String(decoding: b[p..<(p + f.size)].prefix { $0 != 0 }, as: UTF8.self)
                    }
                    let v = uint(p, f.size, d.bigEndian)
                    if d.global == 0 {
                        switch f.number {
                        case 1: dev.manufacturer = v.map { Int($0) }
                        case 2: dev.product = v.map { Int($0) }
                        case 3: dev.serial = v.flatMap { $0 == 0 ? nil : $0 }
                        case 8: dev.name = text()
                        default: break
                        }
                    } else {
                        switch f.number {
                        case 0: dev.index = v.map { Int($0) }
                        case 1: dev.type = v.map { Int($0) }
                        case 2: dev.manufacturer = v.map { Int($0) }
                        case 3: dev.serial = v.flatMap { $0 == 0 ? nil : $0 }
                        case 4: dev.product = v.map { Int($0) }
                        case 5: dev.software = v.map { Double($0) / 100 }
                        case 6: dev.hardware = v.map { Int($0) }
                        case 11: dev.battery = v.map { Int($0) }
                        case 19, 27: let s = text(); if !s.isEmpty { dev.name = s }
                        case 25: dev.source = v.map { Int($0) }
                        default: break
                        }
                    }
                    p += f.size
                }
                if d.global == 0 {
                    act.fileId = dev
                } else if let i = act.devices.firstIndex(where: { $0.index == dev.index }) {
                    // Stesso dispositivo più volte (inizio e fine attività): si tengono i valori più recenti, completando i mancanti.
                    var old = act.devices[i]
                    old.type = dev.type ?? old.type; old.source = dev.source ?? old.source; old.manufacturer = dev.manufacturer ?? old.manufacturer
                    old.product = dev.product ?? old.product; old.serial = dev.serial ?? old.serial; old.software = dev.software ?? old.software
                    old.hardware = dev.hardware ?? old.hardware; old.battery = dev.battery ?? old.battery; if !dev.name.isEmpty { old.name = dev.name }
                    act.devices[i] = old
                } else {
                    act.devices.append(dev)
                }
                return
            }
            if d.global == 12 {
                // Sport: 3 nome (testo), 0 sport, 1 sotto-sport.
                var p = start
                for f in d.fields {
                    if f.number == 3, p + f.size <= b.count {
                        let s = String(decoding: b[p..<(p + f.size)].prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
                        if !s.isEmpty { act.sportName = s }
                    }
                    p += f.size
                }
                return
            }
            if d.global == 34 {
                // Attività: 253 orario (UTC), 5 orario locale. La differenza è il fuso dove si è svolta l'attività.
                var p = start, utc: UInt64?, local: UInt64?
                for f in d.fields {
                    if f.number == 253 { utc = uint(p, f.size, d.bigEndian) } else if f.number == 5 { local = uint(p, f.size, d.bigEndian) }
                    p += f.size
                }
                if let utc, let local { act.utcOffset = Int(local) - Int(utc) }
                return
            }
            guard d.global == 18 || d.global == 19 || (withRecords && d.global == 20) else { return }
            var values: [Int: UInt64] = [:]
            var p = start
            for f in d.fields {
                if let v = uint(p, f.size, d.bigEndian) { values[f.number] = v }
                p += f.size
            }
            if d.global == 18 {
                // Sessione: 2 inizio, 5 sport, 6 sotto-sport, 8 tempo in movimento (ms), 9 distanza (cm), 18 cadenza.
                if let s = values[2] { act.start = Date(timeIntervalSince1970: Double(s) + fitEpochOffset) }
                if let v = values[5] { act.sport = Int(v) }
                if let v = values[6] { act.subSport = Int(v) }
                if let v = values[8] { act.sessionTimer = Double(v) / 1000 }
                if let v = values[9] { act.sessionDistance = Double(v) / 100 }
                if let v = values[18] { act.sessionCadence = Int(v) }
            } else if d.global == 20 {
                // Registrazione: 253 orario, 0 latitudine e 1 longitudine (semicerchi), 3 FC, 4 cadenza, 5 distanza (cm),
                // 6 velocità (mm/s), 73 velocità «enhanced» (mm/s, preferita), 2 e 78 quota (vedi sotto).
                guard let t = values[253] else { return }
                let speed = (values[73] ?? values[6]).map { Double($0) / 1000 }
                // Quota: 78 «enhanced» (preferita) o 2, entrambe con scala 5 e offset 500 → metri = grezzo / 5 − 500.
                let altitude = (values[78] ?? values[2]).map { Double($0) / 5 - 500 }
                act.records.append(FITRecord(time: Date(timeIntervalSince1970: Double(t) + fitEpochOffset),
                                             latitude: degrees(values[0]), longitude: degrees(values[1]),
                                             distance: values[5].map { Double($0) / 100 }, speed: speed,
                                             heartRate: values[3].map { Int($0) }, cadence: values[4].map { Int($0) }, altitude: altitude))
            } else {
                // Giro: 8 tempo in movimento (ms), 9 distanza (cm), 17 cadenza media.
                guard let timer = values[8], let dist = values[9] else { return }
                act.laps.append(FITLap(distance: Double(dist) / 100, timer: Double(timer) / 1000, cadence: values[17].map { Int($0) }))
            }
        }

        while pos < end {
            let header = b[pos]; pos += 1
            if header & 0x80 != 0 {
                // Intestazione con tempo compresso: messaggio dati, tipo locale nei bit 5-6.
                guard let d = defs[Int((header >> 5) & 0x03)] else { break }
                handle(d, at: pos)
                pos += d.fields.reduce(0) { $0 + $1.size } + d.developerSize
                continue
            }
            let local = Int(header & 0x0F)
            if header & 0x40 != 0 {
                // Definizione di messaggio.
                guard pos + 5 <= end else { break }
                let big = b[pos + 1] == 1
                let global = big ? Int(b[pos + 2]) << 8 | Int(b[pos + 3]) : Int(b[pos + 3]) << 8 | Int(b[pos + 2])
                let n = Int(b[pos + 4]); pos += 5
                guard pos + n * 3 <= end else { break }
                var fields: [FieldDef] = []
                for i in 0..<n { fields.append(FieldDef(number: Int(b[pos + i * 3]), size: Int(b[pos + i * 3 + 1]))) }
                pos += n * 3
                var devSize = 0
                if header & 0x20 != 0 {
                    guard pos < end else { break }
                    let dn = Int(b[pos]); pos += 1
                    guard pos + dn * 3 <= end else { break }
                    for i in 0..<dn { devSize += Int(b[pos + i * 3 + 1]) }
                    pos += dn * 3
                }
                defs[local] = Definition(bigEndian: big, global: global, fields: fields, developerSize: devSize)
            } else {
                guard let d = defs[local] else { break }
                let length = d.fields.reduce(0) { $0 + $1.size } + d.developerSize
                guard pos + length <= end else { break }
                handle(d, at: pos)
                pos += length
            }
        }

        return act
    }
}

/// Un giro valido (già filtrato) tenuto nell'archivio: passo al km, cadenza in passi/min (due piedi) e durata.
struct FITCachedLap: Codable, Sendable {
    var pace: Double
    var cadence: Int
    var seconds: Double
}

/// Una corsa nell'archivio: solo i giri validi.
struct FITCachedRun: Codable, Sendable {
    var name: String
    var start: Date?
    var laps: [FITCachedLap]

    /// nil se l'attività non è una corsa o non ha nessun giro valido.
    init?(activity a: FITActivity) {
        let laps = FITCadenceAnalysis.validLaps(a)
        guard a.isRun, !laps.isEmpty else { return nil }
        name = a.name
        start = a.start
        self.laps = laps
    }
}

/// Un punto della tabella passo → cadenza (fascia di 15 s/km).
struct FITPaceBin: Sendable {
    let paceLow: Int            // secondi/km, estremo basso della fascia
    let laps: Int
    let activities: Int
    let cadence: Double         // passi/min (due piedi), MEDIANA dei giri della fascia
    let minCadence: Int
    let maxCadence: Int
}

/// Cadenza suggerita per un passo.
struct FITSuggestion: Sendable {
    let cadence: Int
    let laps: Int
    let activities: Int
}

enum FITCadenceAnalysis {
    static let binSeconds = 15
    /// Filtri anti-anomalie su ogni giro.
    static let minLapDistance = 400.0, minLapSeconds = 60.0
    static let cadenceRange = 120...215
    static let paceRange = 180.0...600.0
    /// Un'attività con meno giri validi di così è un riscaldamento: non conta.
    static let minLapsPerActivity = 2
    /// Una fascia è utilizzabile con almeno questi giri, da almeno queste attività diverse.
    static let minLapsPerBin = 3, minActivitiesPerBin = 2
    /// Si tengono le ultime N corse (per data di inizio).
    static let maxRuns = 30
    /// Oltre questo passo (8:30/km) non si suggerisce niente.
    static let maxSuggestPace = 510.0

    struct Result: Sendable {
        var runsFound = 0           // corse con almeno un giro valido
        var runsUsed = 0            // dopo il filtro dei riscaldamenti e il limite alle ultime N
        var lapsUsed = 0
        var bins: [FITPaceBin] = []
    }

    /// Giri validi (già filtrati) di un'attività di corsa.
    static func validLaps(_ a: FITActivity) -> [FITCachedLap] {
        guard a.isRun else { return [] }
        return a.laps.compactMap { lap in
            guard lap.distance >= minLapDistance, lap.timer >= minLapSeconds, let c = lap.cadence else { return nil }
            let cadence = c * 2
            let pace = lap.timer / (lap.distance / 1000)
            guard cadenceRange.contains(cadence), paceRange.contains(pace) else { return nil }
            return FITCachedLap(pace: pace, cadence: cadence, seconds: lap.timer)
        }
    }

    static func isUsable(_ bin: FITPaceBin) -> Bool {
        bin.laps >= minLapsPerBin && bin.activities >= minActivitiesPerBin
    }

    static func analyse(_ runs: [FITCachedRun]) -> Result {
        var r = Result()
        r.runsFound = runs.count
        // Ultime N corse con almeno `minLapsPerActivity` giri validi.
        let usable = runs.filter { $0.laps.count >= minLapsPerActivity }
            .sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
            .prefix(maxRuns)
        r.runsUsed = usable.count
        struct Acc { var cadences: [Int] = []; var acts = Set<Int>() }
        var bins: [Int: Acc] = [:]
        for (index, run) in usable.enumerated() {
            for lap in run.laps {
                let key = Int(lap.pace) / binSeconds * binSeconds
                bins[key, default: Acc()].cadences.append(lap.cadence)
                bins[key, default: Acc()].acts.insert(index)
                r.lapsUsed += 1
            }
        }
        r.bins = bins.keys.sorted().map { k in
            let a = bins[k]!
            let sorted = a.cadences.sorted()
            let n = sorted.count
            let median = n % 2 == 1 ? Double(sorted[n / 2]) : Double(sorted[n / 2 - 1] + sorted[n / 2]) / 2
            return FITPaceBin(paceLow: k, laps: n, activities: a.acts.count, cadence: median, minCadence: sorted[0], maxCadence: sorted[n - 1])
        }
        return r
    }

    /// Cadenza suggerita per un passo (secondi/km). Il valore di ogni fascia vale per il suo centro: tra due fasce adiacenti
    /// utilizzabili (anche con una sola fascia mancante in mezzo) si interpola; con una sola fascia utilizzabile vale solo dentro la fascia. Nil oltre 8:30/km o senza dati.
    static func suggestion(pace: Double, bins: [FITPaceBin]) -> FITSuggestion? {
        guard pace > 0, pace <= maxSuggestPace else { return nil }
        let usable = bins.filter(isUsable)
        let half = Double(binSeconds) / 2
        func center(_ b: FITPaceBin) -> Double { Double(b.paceLow) + half }
        if let lo = usable.last(where: { center($0) <= pace }), let up = usable.first(where: { center($0) > pace }),
           up.paceLow - lo.paceLow <= 2 * binSeconds {
            let f = (pace - center(lo)) / Double(binSeconds)
            let c = lo.cadence + (up.cadence - lo.cadence) * f
            return FITSuggestion(cadence: Int(c.rounded()), laps: lo.laps + up.laps, activities: max(lo.activities, up.activities))
        }
        if let own = usable.first(where: { pace >= Double($0.paceLow) && pace < Double($0.paceLow + binSeconds) }) {
            return FITSuggestion(cadence: Int(own.cadence.rounded()), laps: own.laps, activities: own.activities)
        }
        return nil
    }

    static func paceText(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }
}

/// Lettura dei file FIT dal dispositivo (cartella `Garmin/SUMMARY`), uno alla volta, con file temporaneo.
enum FITDeviceReader {
    struct Outcome: Sendable {
        var folderFound = false
        var garminFolders: [String] = []
        var filesOnDevice = 0
        var failed = 0
        var activities: [FITActivity] = []
        /// Nome e dimensione dei file letti con successo (anche non di corsa): non si rileggono la volta dopo.
        var sizes: [String: UInt64] = [:]
    }

    /// `known`: file già letti (nome → dimensione); si saltano se la dimensione non è cambiata.
    static func read(mtp: MTPService, storageIDs: [UInt32], known: [String: UInt64] = [:]) async -> Outcome {
        var out = Outcome()
        for sid in storageIDs {
            guard let garmin = await mtp.findFolder(named: "Garmin", parentID: mtpRootParent, storageID: sid) else { continue }
            if let all = try? await mtp.list(storageID: sid, parentID: garmin) {
                out.garminFolders += all.filter { $0.isFolder }.map(\.name)
            }
            guard let sub = await mtp.findFolder(named: "SUMMARY", parentID: garmin, storageID: sid),
                  let items = try? await mtp.list(storageID: sid, parentID: sub) else { continue }
            out.folderFound = true
            let files = items.filter { !$0.isFolder && $0.name.lowercased().hasSuffix(".fit") }
            out.filesOnDevice += files.count
            for f in files {
                if known[f.name] == f.size { continue }
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("fit-\(UUID().uuidString).fit")
                defer { try? FileManager.default.removeItem(at: tmp) }
                do { try await mtp.download(itemID: f.id, to: tmp) } catch { out.failed += 1; continue }
                guard let data = try? Data(contentsOf: tmp), let a = FITReader.parse(data, name: f.name) else { out.failed += 1; continue }
                out.activities.append(a)
                out.sizes[f.name] = f.size
            }
        }
        return out
    }
}

/// Dati di un dispositivo nell'archivio.
struct FITDeviceCadence: Codable, Sendable {
    var seen: [String: UInt64] = [:]
    var runs: [FITCachedRun] = []
    var updated = Date()
}

/// Archivio `FITCadence.json` (cartella dati dell'app): per ogni dispositivo i file già letti e i giri validi delle ultime corse.
/// Esiste solo dopo che un dispositivo è stato collegato e il Wizard è stato aperto almeno una volta.
enum FITCadenceStore {
    private static var fileURL: URL { AppFolders.base.appendingPathComponent("FITCadence.json") }
    /// Corse tenute nell'archivio per dispositivo (l'analisi ne usa le ultime 30).
    static let maxStoredRuns = 60

    static func loadAll() -> [String: FITDeviceCadence] {
        guard let data = try? Data(contentsOf: fileURL) else { return [:] }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return (try? d.decode([String: FITDeviceCadence].self, from: data)) ?? [:]
    }

    /// Dati del dispositivo indicato; senza identificativo (nessun dispositivo collegato) quelli aggiornati per ultimi.
    static func data(for deviceID: String?) -> FITDeviceCadence? {
        let all = loadAll()
        if let id = deviceID, !id.isEmpty { return all[id] }
        return all.values.max { $0.updated < $1.updated }
    }

    static func bins(for deviceID: String?) -> [FITPaceBin] {
        FITCadenceAnalysis.analyse(data(for: deviceID)?.runs ?? []).bins
    }

    /// Aggiunge al dispositivo i file appena letti (le corse con la stessa data di un file riletto si sostituiscono).
    static func merge(deviceID: String, outcome: FITDeviceReader.Outcome) {
        var all = loadAll()
        var dev = all[deviceID] ?? FITDeviceCadence()
        for (name, size) in outcome.sizes { dev.seen[name] = size }
        dev.runs.removeAll { outcome.sizes.keys.contains($0.name) }
        dev.runs += outcome.activities.compactMap { FITCachedRun(activity: $0) }
        dev.runs.sort { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
        if dev.runs.count > maxStoredRuns { dev.runs = Array(dev.runs.prefix(maxStoredRuns)) }
        dev.updated = Date()
        all[deviceID] = dev
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        if let data = try? e.encode(all) { try? data.write(to: fileURL, options: .atomic) }
    }
}

/// Un file di attività completo (con la traccia GPS) trovato sull'orologio.
struct DeviceActivityFile: Identifiable, Hashable, Sendable {
    let id: UInt32
    let storageID: UInt32
    let name: String
    let size: UInt64
    let modified: Date
    /// Nella sottocartella `PendingHD` (significato non documentato: copia in attesa di sincronizzazione).
    let pending: Bool
    /// Letti dall'intestazione del file (messaggio di sessione) quando l'elenco si apre; nil se non letti.
    var sport: Int? = nil
    var subSport: Int? = nil
    var distance: Double? = nil   // metri
    var duration: Double? = nil   // secondi (timer)
    var sportName: String? = nil  // nome dato dall'orologio all'attività («Track Me»)
    var start: Date? = nil        // inizio della sessione (letto dal file)

    /// Data dell'attività: l'inizio letto dal file; se non letto, quella scritta nel nome («2026-10-04-08-24-53.fit», ora locale dell'orologio);
    /// in ultimo la data di modifica del file sul dispositivo (che per file copiati a mano è quella della copia, non dell'attività).
    var activityDate: Date { start ?? Self.dateFromName(name) ?? modified }

    static func dateFromName(_ name: String) -> Date? {
        let base = (name as NSString).deletingPathExtension
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HH-mm-ss"
        return f.date(from: base)
    }
}

/// Attività complete del dispositivo per Run Map (bozza di quello che sarà l'elenco delle attività della 2.7): cartella `Garmin/Activity` e la sua
/// sottocartella `PendingHD`. Sola lettura; i riepiloghi di `SUMMARY` non hanno la traccia e non servono qui.
enum FITDeviceActivities {
    static func list(mtp: MTPService, storageIDs: [UInt32]) async -> [DeviceActivityFile] {
        var out: [DeviceActivityFile] = []
        for sid in storageIDs {
            guard let garmin = await mtp.findFolder(named: "Garmin", parentID: mtpRootParent, storageID: sid),
                  let folder = await mtp.findFolder(named: "Activity", parentID: garmin, storageID: sid),
                  let items = try? await mtp.list(storageID: sid, parentID: folder) else { continue }
            for e in items where !e.isFolder && e.name.lowercased().hasSuffix(".fit") {
                out.append(DeviceActivityFile(id: e.id, storageID: sid, name: e.name, size: e.size, modified: e.modified, pending: false))
            }
            if let sub = items.first(where: { $0.isFolder && $0.name.lowercased() == "pendinghd" }),
               let more = try? await mtp.list(storageID: sid, parentID: sub.id) {
                for e in more where !e.isFolder && e.name.lowercased().hasSuffix(".fit") {
                    out.append(DeviceActivityFile(id: e.id, storageID: sid, name: e.name, size: e.size, modified: e.modified, pending: true))
                }
            }
        }
        return out.sorted { $0.activityDate > $1.activityDate }
    }

    /// Quante attività (le più recenti) ne leggono lo sport e i dati principali all'apertura dell'elenco.
    static let summaryLimit = 60

    /// Scarica il file in una cartella temporanea, ne legge sport, distanza e durata (senza i record) e cancella subito la copia.
    /// Se qualcosa non va restituisce il file com'era: la riga resta con l'icona neutra.
    static func withSummary(mtp: MTPService, file: DeviceActivityFile) async -> DeviceActivityFile {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("runmap-device-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else { return file }
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent(file.name)
        // Due tentativi: una lettura MTP isolata può fallire senza che il file sia rovinato.
        var lastError = ""
        var done = false
        for _ in 0..<2 where !done {
            do { try await mtp.download(itemID: file.id, to: url); done = true } catch { lastError = error.localizedDescription }
        }
        guard done else { AppLog.event("fit", "elenco attività: \(file.name) non scaricato (\(lastError))"); return file }
        guard let data = try? Data(contentsOf: url) else { AppLog.event("fit", "elenco attività: \(file.name) scaricato ma non leggibile"); return file }
        guard let act = FITReader.parse(data, name: file.name) else {
            AppLog.event("fit", "elenco attività: \(file.name) non è un FIT valido (\(data.count) byte)"); return file
        }
        var out = file
        out.sport = act.sport
        out.subSport = act.subSport
        out.distance = act.sessionDistance
        out.duration = act.sessionTimer
        out.sportName = act.sportName
        out.start = act.start
        AppLog.debug("[fit] elenco attività: \(file.name) sport \(act.sport.map(String.init) ?? "-") sotto \(act.subSport.map(String.init) ?? "-") nome «\(act.sportName ?? "-")» timer \(act.sessionTimer.map { String(Int($0)) } ?? "-") messaggi \(act.messageCounts.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: " "))")
        return out
    }

    /// Scarica il file in una cartella temporanea propria (`runmap-device-…`), che chi lo apre cancella appena l'ha letto.
    static func download(mtp: MTPService, file: DeviceActivityFile) async -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("runmap-device-\(UUID().uuidString)", isDirectory: true)
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) } catch { return nil }
        let url = dir.appendingPathComponent(file.name)
        do { try await mtp.download(itemID: file.id, to: url); return url } catch { try? FileManager.default.removeItem(at: dir); return nil }
    }
}
