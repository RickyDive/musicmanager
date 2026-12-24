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

/// Archivio dei BPM **rilevati da Music Manager** (2.6, Custom Wizard, passo 2): un solo file JSON, `BPMCache.json`, nella
/// cartella dati dell'app (`AppFolders.base`), **condiviso tra i profili** perché il BPM è una proprietà del brano, non
/// dell'utente. Music Manager non scrive mai nei file né in Musica: il tag BPM resta com'è e questo archivio integra solo
/// dove il tag manca (con quasi tutti i brani già provvisti di tag, serve poco).
///
/// - **Chiave:** `LocalTrack.id` (ID persistente di Musica per la libreria locale; con prefisso per librerie esterne e unità).
///   Se la dimensione del file cambia, il valore non vale più.
/// - **Priorità** (`value(for:)`): valore inserito a mano → tag → valore rilevato. Il rilevato vale solo con confidenza alta o
///   media; con confidenza bassa il valore è salvato ma segnato come incerto e il filtro BPM non lo usa.
/// - **Versione del rilevatore** (`detectorVersion`): se l'algoritmo cambia, i valori delle versioni precedenti non valgono e si
///   rifanno; i valori inseriti a mano restano.
/// - Senza isolamento a un actor (blocco con `NSLock`): serve sia alla finestra principale sia all'analisi in background.
final class BPMCache: @unchecked Sendable {
    static let shared = BPMCache()

    /// Versione dell'algoritmo di `BPMDetector` (da alzare se cambia).
    static let detectorVersion = 1

    struct Entry: Codable, Equatable {
        var bpm: Int
        var confidence: Double
        /// `high`, `medium` o `low` (`BPMDetector.Result.Level`).
        var level: String
        var detectedAt: Date
        var detectorVersion: Int
        /// Dimensione del file al momento dell'analisi (0 = sconosciuta).
        var fileSize: Int
        /// Valore corretto a mano (ha la priorità su tutto); nil = nessuna correzione.
        var manualBPM: Int?

        /// Rilevato con confidenza alta o media.
        var isReliable: Bool { level == "high" || level == "medium" }
    }

    enum Source { case manual, tag, detected }
    struct Value: Equatable {
        let bpm: Int
        let source: Source
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var saveWork: DispatchWorkItem?
    private let fileURL: URL
    private let saveQueue = DispatchQueue(label: "bpmcache.save", qos: .utility)

    init(fileURL: URL = AppFolders.base.appendingPathComponent("BPMCache.json")) {
        self.fileURL = fileURL
        entries = Self.load(from: fileURL)
    }

    /// Numero di brani nell'archivio.
    var count: Int { lock.lock(); defer { lock.unlock() }; return entries.count }

    /// Voce valida per il brano (dimensione del file ancora uguale), o nil.
    func entry(for track: LocalTrack) -> Entry? {
        lock.lock(); defer { lock.unlock() }
        guard let e = entries[track.id], Self.isValid(e, for: track) else { return nil }
        return e
    }

    /// BPM da usare per il brano secondo la priorità: manuale → tag → rilevato affidabile. nil = nessun valore utilizzabile.
    func value(for track: LocalTrack) -> Value? {
        let e = entry(for: track)
        if let manual = e?.manualBPM, manual > 0 { return Value(bpm: manual, source: .manual) }
        if track.bpm > 0 { return Value(bpm: track.bpm, source: .tag) }
        if let e, e.isReliable, e.detectorVersion == Self.detectorVersion { return Value(bpm: e.bpm, source: .detected) }
        return nil
    }

    /// Salva un rilevamento (si usa solo per brani senza tag). Mantiene l'eventuale correzione manuale già presente.
    func store(_ result: BPMDetector.Result, for track: LocalTrack, immediately: Bool = true) {
        lock.lock()
        let manual = entries[track.id]?.manualBPM
        entries[track.id] = Entry(bpm: result.bpm, confidence: result.confidence, level: result.level.rawValue,
                                  detectedAt: Date(), detectorVersion: Self.detectorVersion,
                                  fileSize: track.fileSize, manualBPM: manual)
        lock.unlock()
        immediately ? flush() : scheduleSave()
    }

    /// Imposta (o toglie, con nil) la correzione manuale. Se il brano non ha ancora una voce, ne crea una senza rilevamento.
    func setManual(_ bpm: Int?, for track: LocalTrack) {
        lock.lock()
        if var e = entries[track.id] {
            e.manualBPM = bpm
            entries[track.id] = e
        } else if let bpm {
            entries[track.id] = Entry(bpm: 0, confidence: 0, level: "low", detectedAt: Date(), detectorVersion: 0,
                                      fileSize: track.fileSize, manualBPM: bpm)
        }
        lock.unlock()
        flush()
    }

    /// Svuota l'archivio (anche le correzioni manuali) e il file.
    func clear() {
        lock.lock()
        entries = [:]
        saveWork?.cancel()
        lock.unlock()
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Scrive subito il file (scrittura atomica).
    func flush() {
        lock.lock()
        saveWork?.cancel()
        let snapshot = entries
        lock.unlock()
        Self.write(snapshot, to: fileURL)
    }

    /// Scrittura ritardata di 2 s: per analisi in blocco, che salvano molti brani di seguito.
    private func scheduleSave() {
        lock.lock()
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flush() }
        saveWork = work
        lock.unlock()
        saveQueue.asyncAfter(deadline: .now() + 2, execute: work)
    }

    // MARK: Disco

    private static func isValid(_ e: Entry, for track: LocalTrack) -> Bool {
        e.fileSize == 0 || track.fileSize == 0 || e.fileSize == track.fileSize
    }

    private static func load(from url: URL) -> [String: Entry] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([String: Entry].self, from: data)) ?? [:]
    }

    private static func write(_ entries: [String: Entry], to url: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
