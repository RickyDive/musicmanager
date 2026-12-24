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
import AppKit

/// Archivio delle **PowerSong** 💪 (2.6, Custom Wizard): i brani che il runner vuole sentire indipendentemente da ritmo,
/// genere o artista, e che il Wizard userà così come sono. Un file JSON **per profilo utente** nella cartella dati
/// dell'app (`AppFolders.base`): `PowerSongs.json` per il primo utente (prefisso vuoto), `PowerSongs.user.<UUID>.json`
/// per gli altri. Music Manager non scrive mai nei file né in Musica: il segno vive solo qui.
///
/// - **Chiave:** `LocalTrack.id`, come `BPMCache` (ID persistente di Musica; con prefisso per librerie esterne e unità).
/// - **Riconoscimento tra librerie:** lo stesso brano ha id diversi nella libreria locale e in quelle remote o esterne, quindi un
///   brano vale come PowerSong anche se coincidono **titolo, artista e album** (stessa normalizzazione del Wizard: senza maiuscole,
///   accenti e spazi doppi) con uno segnato. L'album serve a non scambiare una versione per un'altra: lo stesso titolo in un'altra
///   edizione (rimasterizzata, dal vivo, raccolta) non è la stessa PowerSong. Per questo titolo, artista e album sono salvati nel file.
///   Le voci scritte prima che l'album fosse salvato (`album` assente) valgono solo per il loro id, finché non si segnano di nuovo.
/// - Il file seguito è quello dell'utente attivo (`ProfileStorage.activePrefix`): a ogni accesso si controlla se il prefisso
///   è cambiato e, in tal caso, si scrive l'archivio precedente e si legge quello nuovo (nessun aggancio al cambio utente).
final class PowerSongStore: @unchecked Sendable {
    static let shared = PowerSongStore()

    struct Entry: Codable, Equatable {
        var title: String
        var artist: String
        /// Album del brano (assente nelle voci più vecchie: valgono solo per id).
        var album: String?
        var addedAt: Date
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    /// Chiavi titolo+artista dei brani segnati (si ricalcolano a ogni modifica) e, per non rifare la normalizzazione, la chiave di ogni
    /// brano già controllato (per id: titolo e artista di un id non cambiano).
    private var keySet = Set<String>()
    private var keyCache: [String: String] = [:]
    /// Cambia a ogni modifica dell'archivio (e a ogni lettura di un altro utente): chi tiene elenchi in memoria lo usa per sapere se
    /// rifarli (filtro «solo PowerSong»).
    private var revisionValue = 0
    private var loadedPrefix: String?
    private let folder: URL?   // nil = cartella dati dell'app (solo i test ne passano un'altra)

    init(folder: URL? = nil) { self.folder = folder }

    // MARK: Accesso

    /// Numero di revisione dell'archivio (vedi `revisionValue`).
    var revision: Int { sync { revisionValue } }

    /// Brani a cui il segno è stato tolto con il doppio clic sulla copertina del player: con il filtro «solo PowerSong» attivo
    /// restano in elenco (come con «Togli» del menu) finché il filtro non si accende o si spegne. L'elenco li legge insieme ai suoi.
    private var removedByPlayerValue: Set<String> = []
    var removedByPlayer: Set<String> { sync { removedByPlayerValue } }
    func noteRemovedByPlayer(_ id: String) { _ = sync { removedByPlayerValue.insert(id) } }
    func clearRemovedByPlayer() { sync { removedByPlayerValue = [] } }

    /// Numero di PowerSong dell'utente attivo.
    var count: Int { sync { entries.count } }

    /// Il brano è una PowerSong dell'utente attivo: lo è se è segnato con quel id oppure se in un'altra libreria (locale, remota,
    /// unità) è segnato un brano con lo stesso titolo, artista e album (la stessa edizione: una versione diversa non vale).
    func contains(_ track: LocalTrack) -> Bool { sync { matches(track) } }

    /// Segna i brani come PowerSong (quelli già segnati, anche in un'altra libreria, restano com'erano).
    func add(_ tracks: [LocalTrack]) {
        guard !tracks.isEmpty else { return }
        sync {
            for t in tracks where !matches(t) {
                entries[t.id] = Entry(title: t.title, artist: t.artist, album: t.album, addedAt: Date())
            }
            rebuildKeys()
        }
        flush()
    }

    /// Toglie il segno ai brani indicati e alle loro copie segnate in altre librerie (stesso titolo, artista e album).
    func remove(_ tracks: [LocalTrack]) {
        guard !tracks.isEmpty else { return }
        sync {
            let ids = Set(tracks.map(\.id))
            let keys = Set(tracks.map { songKey(of: $0) })
            entries = entries.filter { !ids.contains($0.key) && !(Self.key(of: $0.value).map { keys.contains($0) } ?? false) }
            rebuildKeys()
        }
        flush()
    }

    /// Se tutti i brani sono già PowerSong li toglie, altrimenti segna quelli che mancano. Restituisce `true` se ora sono
    /// segnati, `false` se sono stati tolti.
    @discardableResult
    func toggle(_ tracks: [LocalTrack]) -> Bool {
        guard !tracks.isEmpty else { return false }
        let allMarked = sync { tracks.allSatisfy { matches($0) } }
        if allMarked { remove(tracks); return false }
        add(tracks)
        return true
    }

    // MARK: Utenti

    /// Cancella il file di un utente eliminato (il prefisso è quello del profilo, `UserProfile.prefix`).
    static func removeFile(forPrefix prefix: String) {
        try? FileManager.default.removeItem(at: fileURL(prefix: prefix, in: AppFolders.base))
        // Se l'archivio caricato era di quell'utente, la prossima lettura lo rilegge.
        shared.sync { if shared.loadedPrefix == prefix { shared.loadedPrefix = nil; shared.entries = [:]; shared.keySet = [] } }
    }

    // MARK: Confronto tra librerie

    /// Chiave di confronto titolo+artista+album (come il Wizard: senza maiuscole, accenti e spazi doppi).
    static func songKey(title: String, artist: String, album: String) -> String {
        WizardEngine.key(title) + "\u{1}" + WizardEngine.key(artist) + "\u{1}" + WizardEngine.key(album)
    }

    /// Chiave di una voce dell'archivio; nil se non ha l'album (voce vecchia: vale solo per id) o il titolo.
    private static func key(of entry: Entry) -> String? {
        guard let album = entry.album, !entry.title.isEmpty else { return nil }
        return songKey(title: entry.title, artist: entry.artist, album: album)
    }

    /// Con il lock già preso.
    private func songKey(of track: LocalTrack) -> String {
        if let cached = keyCache[track.id] { return cached }
        let k = Self.songKey(title: track.title, artist: track.artist, album: track.album)
        keyCache[track.id] = k
        return k
    }

    /// Con il lock già preso: segnato con questo id, oppure con lo stesso titolo, artista e album (se il brano ha il titolo).
    private func matches(_ track: LocalTrack) -> Bool {
        if entries[track.id] != nil { return true }
        guard !keySet.isEmpty, !track.title.isEmpty else { return false }
        return keySet.contains(songKey(of: track))
    }

    private func rebuildKeys() {
        keySet = Set(entries.values.compactMap { Self.key(of: $0) })
        revisionValue += 1
    }

    // MARK: Disco

    /// `PowerSongs.json` (prefisso vuoto) oppure `PowerSongs.user.<UUID>.json` (prefisso `user.<UUID>.`).
    static func fileURL(prefix: String, in folder: URL) -> URL {
        let suffix = prefix.hasSuffix(".") ? String(prefix.dropLast()) : prefix
        let name = suffix.isEmpty ? "PowerSongs.json" : "PowerSongs.\(suffix).json"
        return folder.appendingPathComponent(name)
    }

    /// Scrive subito l'archivio dell'utente attivo (scrittura atomica).
    func flush() {
        let (snapshot, url): ([String: Entry], URL) = sync { (entries, currentURL()) }
        Self.write(snapshot, to: url)
    }

    /// Esegue `body` con il lock preso, dopo aver riletto l'archivio se l'utente attivo è cambiato.
    private func sync<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        let prefix = ProfileStorage.activePrefix
        if loadedPrefix != prefix {
            // Il cambio utente è già avvenuto: ogni modifica è stata scritta subito (`flush`), quindi non c'è nulla da salvare.
            entries = Self.load(from: currentURL())
            rebuildKeys()
            loadedPrefix = prefix
        }
        return body()
    }

    /// Chiamata con il lock già preso (da `sync`).
    private func currentURL() -> URL {
        Self.fileURL(prefix: ProfileStorage.activePrefix, in: folder ?? AppFolders.base)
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
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

/// Icona del manubrio **barrato** per la voce «Togli da PowerSong»: il simbolo di sistema non ha una variante con la barra e
/// i menu di macOS ignorano `.symbolVariant(.slash)`, quindi la si disegna: manubrio, uno scavo sottile lungo la diagonale
/// e la barra. È un'immagine «template» (prende il colore del menu come le altre icone).
@MainActor
enum PowerSongIcon {
    static let slashed: NSImage = {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        guard let base = NSImage(systemSymbolName: "dumbbell.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config)
        else { return NSImage() }
        let size = NSSize(width: base.size.width + 2, height: base.size.height + 2)
        let image = NSImage(size: size, flipped: false) { rect in
            base.draw(in: NSRect(x: 1, y: 1, width: base.size.width, height: base.size.height))
            let path = NSBezierPath()
            path.move(to: NSPoint(x: rect.minX + 1, y: rect.maxY - 1))
            path.line(to: NSPoint(x: rect.maxX - 1, y: rect.minY + 1))
            path.lineCapStyle = .round
            NSColor.black.setStroke()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            path.lineWidth = 3.5
            path.stroke()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            path.lineWidth = 1.4
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
