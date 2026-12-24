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

/// Parametri della composizione automatica della Custom Playlist (Custom Wizard, 2.6, passo 4).
struct WizardParameters {
    /// Durata obiettivo (secondi).
    var targetSeconds: Double = 3600
    /// BPM da cercare (cadenza di corsa) e tolleranza (±).
    var bpm: Int = 170
    var bpmTolerance: Int = 5
    /// Falso = il BPM non conta (nessuna fascia, nessuna analisi dei file, niente metà e doppio): si sceglie solo per genere, parole
    /// chiave, durata e limiti. Se il BPM di un brano è noto si mostra comunque nel risultato.
    var useBPM = true
    /// Accetta anche il doppio e la metà del BPM del brano (un brano a 85 vale per 170 passi al minuto).
    var allowDoubleHalf = true
    /// Generi cercati (il genere del brano deve contenere uno dei testi; vuoto = tutti).
    var genreTerms: [String] = []
    /// Generi scelti nell'elenco del Wizard (chiavi `WizardEngine.key`, uguaglianza esatta; la chiave vuota è «senza genere»).
    /// nil = nessun filtro. Se presente ha la precedenza su `genreTerms`.
    var genreKeys: Set<String>?
    /// Parole chiave (chiavi `WizardEngine.key`) per il titolo e per l'artista: dentro ogni elenco basta una parola (alternative tra loro,
    /// la virgola vale «o»); tra i due elenchi valgono entrambi (E): con parole nel titolo e nell'artista il brano deve avere almeno una
    /// parola del titolo nel titolo e almeno una parola dell'artista nell'artista. Elenco vuoto = nessun filtro. Si somma ai generi.
    var keywords: [String] = []
    var artistKeywords: [String] = []
    var maxTracks = 100
    var maxPerArtist = 1
    var maxPerAlbum = 1
    /// Brani più corti (intro, sketch) esclusi.
    var minTrackSeconds: Double = 60
    /// La durata finale sta entro ± questo valore dall'obiettivo.
    var durationToleranceSeconds: Double = 60
    /// Tetti di sicurezza: brani analizzati e tempo totale.
    var maxAnalysed = 300
    var timeLimitSeconds: Double = 60
    /// Letture contemporanee (8 bloccano l'analisi: tetto di 4, vedi `Custom Wizard - risultati delle prove BPM`).
    var parallelReads = 4
    /// Brani già nella Custom che contano nei limiti per artista e album (solo con «La durata comprende i brani già presenti»).
    var countedExisting: [LocalTrack] = []
    /// Falso se la libreria è lenta o i suoi file non sono raggiungibili: non si analizza niente, si usano solo i BPM già noti.
    var allowAnalysis = true
    /// PowerSong da inserire (0 = nessuna) e quelle segnate dall'utente (id dei brani). Con almeno una richiesta, le PowerSong
    /// si scelgono a caso, non seguono BPM, generi, parole chiave né limiti per artista e album, ma contano nella durata e nel massimo
    /// di brani; tutte le PowerSong restano fuori dalla pesca normale (niente doppioni, e quelle non scelte non rientrano come brani comuni).
    var powerSongCount = 0
    var powerSongIDs: Set<String> = []
    /// PowerSong fisse dall'ultima composizione (con «Componi di nuovo»): restano le stesse e al loro posto (indice nel risultato).
    /// Vengono prima delle estrazioni a caso; se sono più del numero chiesto restano le prime per posizione (le ultime si tolgono).
    /// Stesso numero: ognuna torna nella sua posizione. Numero diverso: tutte si ridistribuiscono a intervalli regolari mantenendo
    /// l'ordine che avevano (le nuove si aggiungono di seguito alle vecchie).
    var powerSongFixed: [FixedPowerSong] = []
    /// Numero di brani del risultato da cui derivano `powerSongFixed` (0 = non noto). Se il totale cambia (durata o massimo diversi) le
    /// posizioni delle PowerSong si scalano in proporzione, così restano distribuite nello stesso modo sulla nuova lunghezza.
    var powerSongFixedTotal: Int = 0
}

/// Una PowerSong da tenere dov'era (id del brano e posizione, da 0, nel risultato precedente).
struct FixedPowerSong {
    let id: String
    let index: Int
}

/// Velocità di lettura della libreria sorgente (misurata all'apertura del Wizard per le librerie che non sono locali).
enum LibrarySpeed: Equatable {
    /// Libreria locale, oppure nessun brano da analizzare: non si misura.
    case notNeeded
    case fast
    case slow
    /// I file non si possono leggere (volume non montato o rete assente).
    case unreachable
}

/// Esito di una composizione: i brani scelti e i numeri per capire come ci si è arrivati.
struct WizardReport {
    enum Stop { case durationReached, trackLimit, exhausted, noFit, analysisLimit, timeLimit, cancelled }
    var picked: [LocalTrack] = []
    var totalSeconds = 0.0
    /// Brani candidati dopo filtri (trasferibili, genere, durata minima) e duplicati.
    var candidates = 0
    /// Brani presi in esame (pescati e arrivati al controllo del BPM).
    var evaluated = 0
    var knownBPM = 0
    var analysed = 0
    var outOfBand = 0
    var lowConfidence = 0
    var failed = 0
    /// Brani senza BPM noto che non si sono analizzati perché la libreria è lenta o non raggiungibile.
    var notAnalysed = 0
    /// Brani senza BPM che restano da analizzare quando la composizione si ferma per il tempo o per il tetto di analisi
    /// (senza contare quelli che i limiti di artista e album scarterebbero comunque).
    var toAnalyseLeft = 0
    var skippedRepeats = 0
    var skippedDuration = 0
    /// Ritocchi finali (brano sostituito o aggiunto per avvicinarsi all'obiettivo).
    var swaps = 0
    /// Brani scelti a metà tempo o al doppio (con «doppio e metà» attivo si prendono prima quelli al BPM scelto).
    var alternatePicked = 0
    /// PowerSong inserite e PowerSong scartate perché non ci stavano nella durata.
    var powerPicked = 0
    var powerSkipped = 0
    var stop: Stop = .exhausted
    var elapsed = 0.0
}

/// Anteprima di disponibilità (passo 5): brani in fascia con i soli BPM già noti.
struct WizardAvailability {
    /// Candidati dopo filtri e duplicati.
    var candidates = 0
    /// Candidati mai analizzati e senza BPM nel tag (non contati: si analizzano solo componendo), senza quelli di artisti o
    /// album già al limite, che la composizione salta prima di analizzarli.
    var unknownBPM = 0
    /// Candidati già analizzati con esito incerto (confidenza bassa): non si rifanno e non si usano.
    var uncertainBPM = 0
    /// Brani in fascia e loro durata totale (senza limiti di ripetizione).
    var inBand = 0
    var inBandSeconds = 0.0
    /// Di quelli in fascia, i brani al BPM scelto (senza metà e doppio) e la loro durata.
    var direct = 0
    var directSeconds = 0.0
    /// Stima di quanti ne restano con i limiti per artista e album (e durata).
    var usable = 0
    var usableSeconds = 0.0
    /// Brani già nella Custom (esclusi dalla pesca).
    var alreadyInCustom = 0
    /// Brani con BPM noto che entrerebbero in fascia accettando doppio e metà (0 se è già accettato).
    var extraHalfDouble = 0
    /// Brani con BPM noto che entrerebbero in fascia allargando la tolleranza a `widerTolerance`.
    var extraTolerance = 0
    var widerTolerance = 0
}

/// Motore di composizione (Custom Wizard, 2.6, passo 4). Senza interfaccia: riceve i brani e i parametri e restituisce un
/// `WizardReport`. Non scrive in Musica né nei file; i BPM rilevati vanno nell'archivio (`BPMCache`).
///
/// 1. Candidati: brani trasferibili e non solo-dispositivo, di durata minima, del genere cercato, senza duplicati (stesso titolo
///    e stesso artista, ignorando maiuscole, accenti e spazi doppi; tra due copie resta quella con BPM noto).
/// 2. Pesca a caso, in modo uniforme, a gruppi (`parallelReads`). Prima i controlli senza costo (durata che ci sta, ripetizioni
///    di artista e album), poi il BPM: valore manuale → tag → archivio; se manca si analizza (e si salva nell'archivio).
///    Confidenza bassa = scartato. Il BPM deve stare nella fascia (anche a metà e al doppio, se permesso).
/// 3. Si ferma a durata raggiunta (entro la tolleranza), al limite di brani, ai tetti di analisi e di tempo o se i candidati
///    finiscono.
enum WizardEngine {
    /// Valori della tendina «Tolleranza» (condivisi con il modello: i suggerimenti citano solo questi).
    nonisolated static let toleranceSteps = [5, 6, 8, 10, 12, 15]

    /// Chiave di confronto: senza maiuscole, accenti e spazi doppi.
    /// Vero se il brano passa il filtro delle parole chiave (nessuna parola = passa).
    nonisolated static func matchesKeywords(_ track: LocalTrack, _ p: WizardParameters) -> Bool {
        if !p.keywords.isEmpty {
            let title = key(track.title)
            guard p.keywords.contains(where: { title.contains($0) }) else { return false }
        }
        if !p.artistKeywords.isEmpty {
            let artist = key(track.artist)
            guard p.artistKeywords.contains(where: { artist.contains($0) }) else { return false }
        }
        return true
    }

    nonisolated static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Chiave per il limite sull'album: la coppia artista del brano + album (vuota se il brano non ha album).
    /// Due brani dello stesso album con artisti diversi (collaborazioni, compilation) non si bloccano a vicenda.
    nonisolated static func albumKey(_ t: LocalTrack) -> String {
        let album = key(t.album)
        return album.isEmpty ? "" : key(t.artist) + "\u{1}" + album
    }

    nonisolated static func compose(from tracks: [LocalTrack], excluding excluded: Set<String>,
                                    parameters p: WizardParameters,
                                    progress: (@Sendable (WizardReport) -> Void)? = nil) async -> WizardReport {
        let started = Date()
        var report = WizardReport()
        let terms = p.genreTerms.map { key($0) }.filter { !$0.isEmpty }

        // 0. PowerSong (a caso tra quelle segnate, fuori da filtri e limiti; contano nella durata e nel massimo di brani).
        let usePower = p.powerSongCount > 0 && !p.powerSongIDs.isEmpty
        var powerPicked: [LocalTrack] = []
        var fixedPlaced: [(track: LocalTrack, index: Int)] = []   // le fisse messe, con la posizione da rispettare
        var powerKeys = Set<String>()
        if usePower {
            let fixedIndex = Dictionary(p.powerSongFixed.map { ($0.id, $0.index) }, uniquingKeysWith: { a, _ in a })
            var pool: [LocalTrack] = [], poolKeys = Set<String>()
            // Le fisse per prime (così, a parità di titolo e artista, resta proprio la loro copia).
            let eligible = tracks.filter { p.powerSongIDs.contains($0.id) && !$0.isDeviceOnly && $0.isTransferable && !excluded.contains($0.id) }
                .sorted { fixedIndex[$0.id] != nil && fixedIndex[$1.id] == nil }
            for track in eligible {
                let k = key(track.title) + "\u{1}" + key(track.artist)
                if poolKeys.insert(k).inserted { pool.append(track) }
            }
            func take(_ c: LocalTrack) -> Bool {
                if powerPicked.count >= p.powerSongCount || report.picked.count >= p.maxTracks { return false }
                if report.totalSeconds + c.duration > p.targetSeconds + p.durationToleranceSeconds { report.powerSkipped += 1; return false }
                report.picked.append(c)
                report.totalSeconds += c.duration
                powerPicked.append(c)
                powerKeys.insert(key(c.title) + "\u{1}" + key(c.artist))
                return true
            }
            // 1) le PowerSong fisse, nell'ordine delle posizioni; 2) le altre, a caso, fino al numero chiesto.
            for c in pool.filter({ fixedIndex[$0.id] != nil }).sorted(by: { fixedIndex[$0.id]! < fixedIndex[$1.id]! }) {
                if take(c) { fixedPlaced.append((c, fixedIndex[c.id]!)) }
            }
            for c in pool.filter({ fixedIndex[$0.id] == nil }).shuffled() {
                if powerPicked.count >= p.powerSongCount || report.picked.count >= p.maxTracks { break }
                _ = take(c)
            }
            report.powerPicked = powerPicked.count
        }
        let powerIDs = Set(powerPicked.map(\.id))

        // 1. Candidati.
        var bestByKey: [String: LocalTrack] = [:]
        for track in tracks {
            guard !track.isDeviceOnly, track.isTransferable, track.duration >= p.minTrackSeconds,
                  !excluded.contains(track.id), !(usePower && p.powerSongIDs.contains(track.id)) else { continue }
            if p.genreKeys != nil || !terms.isEmpty {
                let genre = key(track.genre)
                guard p.genreKeys?.contains(genre) ?? terms.contains(where: { genre.contains($0) }) else { continue }
            }
            guard matchesKeywords(track, p) else { continue }
            let k = key(track.title) + "\u{1}" + key(track.artist)
            guard !powerKeys.contains(k) else { continue }
            if let current = bestByKey[k] {
                if BPMCache.shared.value(for: current) == nil, BPMCache.shared.value(for: track) != nil { bestByKey[k] = track }
            } else {
                bestByKey[k] = track
            }
        }
        let target = Double(p.bpm), tolerance = Double(p.bpmTolerance)
        func inBand(_ bpm: Int) -> Bool {
            guard p.useBPM else { return true }
            let b = Double(bpm)
            if abs(b - target) <= tolerance { return true }
            guard p.allowDoubleHalf else { return false }
            return abs(2 * b - target) <= tolerance || abs(b / 2 - target) <= tolerance
        }

        // Al BPM scelto (nella tolleranza), senza metà e doppio.
        func isDirect(_ bpm: Int) -> Bool { !p.useBPM || abs(Double(bpm) - target) <= tolerance }
        // Con «doppio e metà» i brani a metà tempo o al doppio non si pescano subito: restano di riserva e servono solo a
        // completare la durata quando quelli al BPM scelto sono finiti.
        var reserve: [LocalTrack] = []

        // Con una libreria grande (55.000 brani) pescare a caso su tutto è lento: i brani al BPM scelto sono lo 0,3 % e ogni brano senza
        // BPM va analizzato. Quindi si parte dai brani in fascia con BPM già noto (nessuna analisi), poi si completa con la riserva a
        // metà e doppio tempo e solo se la durata non basta si passa ai brani senza BPM, da analizzare. I brani con BPM noto fuori
        // fascia o con esito incerto non si pescano nemmeno.
        let all = bestByKey.values.shuffled()
        report.candidates = all.count
        var knownBand: [LocalTrack] = [], unknownBPM: [LocalTrack] = []
        for c in all {
            if !p.useBPM {
                knownBand.append(c)   // senza BPM tutti i candidati sono già «buoni»: nessuna analisi
            } else if let v = BPMCache.shared.value(for: c) {
                if inBand(v.bpm) { knownBand.append(c) }
            } else if let e = BPMCache.shared.entry(for: c), e.detectorVersion == BPMCache.detectorVersion, e.bpm > 0 {
                report.lowConfidence += 1   // già analizzato e incerto: non si rifà
            } else {
                unknownBPM.append(c)
            }
        }
        let candidates = knownBand + unknownBPM
        var phaseEnd = knownBand.count   // fine della fase dei brani con BPM noto

        var artistCount: [String: Int] = [:]
        var albumCount: [String: Int] = [:]
        for t in p.countedExisting {
            artistCount[key(t.artist), default: 0] += 1
            let a = albumKey(t)
            if !a.isEmpty { albumCount[a, default: 0] += 1 }
        }
        // Completamento con i brani a metà tempo o al doppio (riserva), se quelli al BPM scelto non sono bastati.
        func completeFromReserve() {
            for c in reserve {
                if report.picked.count >= p.maxTracks || report.totalSeconds >= p.targetSeconds - p.durationToleranceSeconds { break }
                let remaining = p.targetSeconds - report.totalSeconds
                if c.duration > remaining + p.durationToleranceSeconds { report.skippedDuration += 1; continue }
                let artist = key(c.artist), album = albumKey(c)
                if artistCount[artist, default: 0] >= p.maxPerArtist
                    || (!album.isEmpty && albumCount[album, default: 0] >= p.maxPerAlbum) {
                    report.skippedRepeats += 1
                    continue
                }
                report.picked.append(c)
                report.totalSeconds += c.duration
                artistCount[artist, default: 0] += 1
                if !album.isEmpty { albumCount[album, default: 0] += 1 }
            }
            reserve.removeAll()
        }

        var index = 0
        var stop: WizardReport.Stop?

        while index < candidates.count {
            if Task.isCancelled { stop = .cancelled; break }
            // La durata (o il limite di brani) si controlla prima del tetto di tempo: se è raggiunta, l'esito è «durata raggiunta».
            if report.picked.count >= p.maxTracks || report.totalSeconds >= p.targetSeconds - p.durationToleranceSeconds { break }
            if Date().timeIntervalSince(started) > p.timeLimitSeconds { stop = .timeLimit; break }
            // Finiti i brani con BPM noto: prima la riserva a metà e doppio tempo; solo se non basta si analizzano i brani senza BPM.
            if index >= phaseEnd, phaseEnd < candidates.count {
                completeFromReserve()
                phaseEnd = candidates.count
                if report.picked.count >= p.maxTracks || report.totalSeconds >= p.targetSeconds - p.durationToleranceSeconds { break }
            }

            // Gruppo di brani da valutare: prima i controlli che non costano niente.
            var batch: [LocalTrack] = []
            while batch.count < p.parallelReads, index < phaseEnd {
                let c = candidates[index]
                index += 1
                let remaining = p.targetSeconds - report.totalSeconds
                if c.duration > remaining + p.durationToleranceSeconds { report.skippedDuration += 1; continue }
                let artist = key(c.artist), album = albumKey(c)
                if artistCount[artist, default: 0] >= p.maxPerArtist
                    || (!album.isEmpty && albumCount[album, default: 0] >= p.maxPerAlbum) {
                    report.skippedRepeats += 1
                    continue
                }
                batch.append(c)
            }
            report.evaluated += batch.count

            // BPM: già noto (manuale, tag, archivio) o da analizzare.
            var resolved: [String: Int] = [:]
            var toAnalyse: [LocalTrack] = []
            for c in batch {
                if !p.useBPM {
                    resolved[c.id] = BPMCache.shared.value(for: c)?.bpm ?? 0   // il BPM non serve: nessuna analisi
                } else if let value = BPMCache.shared.value(for: c) {
                    resolved[c.id] = value.bpm
                    report.knownBPM += 1
                } else if let e = BPMCache.shared.entry(for: c), e.detectorVersion == BPMCache.detectorVersion, e.bpm > 0 {
                    report.lowConfidence += 1   // già analizzato e incerto: non si rifà
                } else if c.url != nil {
                    if p.allowAnalysis { toAnalyse.append(c) } else { report.notAnalysed += 1 }
                }
            }
            var analysisCapReached = false
            if report.analysed + toAnalyse.count > p.maxAnalysed {
                toAnalyse = Array(toAnalyse.prefix(max(0, p.maxAnalysed - report.analysed)))
                analysisCapReached = true
            }
            if !toAnalyse.isEmpty {
                let results = await withTaskGroup(of: (String, BPMDetector.Result?).self) { group -> [(String, BPMDetector.Result?)] in
                    for c in toAnalyse {
                        let url = c.url!, id = c.id
                        group.addTask {
                            let detected = await BPMDetector.detect(url: url)
                            return (id, detected)
                        }
                    }
                    var out: [(String, BPMDetector.Result?)] = []
                    for await r in group { out.append(r) }
                    return out
                }
                report.analysed += toAnalyse.count
                for (id, result) in results {
                    guard let track = toAnalyse.first(where: { $0.id == id }) else { continue }
                    guard let result else { report.failed += 1; continue }
                    BPMCache.shared.store(result, for: track, immediately: false)
                    if result.level == .low { report.lowConfidence += 1 } else { resolved[id] = result.bpm }
                }
            }

            // Scelta, nell'ordine di pesca (ricontrollando durata e ripetizioni: nel gruppo qualcosa può essere cambiato).
            for c in batch {
                guard let bpm = resolved[c.id] else { continue }
                guard inBand(bpm) else { report.outOfBand += 1; continue }
                if p.allowDoubleHalf, !isDirect(bpm) { reserve.append(c); continue }
                let remaining = p.targetSeconds - report.totalSeconds
                if report.picked.count >= p.maxTracks || c.duration > remaining + p.durationToleranceSeconds {
                    report.skippedDuration += 1
                    continue
                }
                let artist = key(c.artist), album = albumKey(c)
                if artistCount[artist, default: 0] >= p.maxPerArtist
                    || (!album.isEmpty && albumCount[album, default: 0] >= p.maxPerAlbum) {
                    report.skippedRepeats += 1
                    continue
                }
                report.picked.append(c)
                report.totalSeconds += c.duration
                artistCount[artist, default: 0] += 1
                if !album.isEmpty { albumCount[album, default: 0] += 1 }
            }
            var snapshot = report
            snapshot.elapsed = Date().timeIntervalSince(started)
            progress?(snapshot)
            if analysisCapReached || report.analysed >= p.maxAnalysed { stop = .analysisLimit; break }
        }

        // Brani senza BPM ancora da analizzare, se ci si è fermati per il tempo o per il tetto di analisi (quelli che i limiti di
        // artista e album scarterebbero comunque non si contano).
        if stop == .timeLimit || stop == .analysisLimit, p.allowAnalysis {
            func isUnknown(_ c: LocalTrack) -> Bool {
                if BPMCache.shared.value(for: c) != nil { return false }
                if let e = BPMCache.shared.entry(for: c), e.detectorVersion == BPMCache.detectorVersion, e.bpm > 0 { return false }
                return c.url != nil
            }
            let remainingSeconds = p.targetSeconds - report.totalSeconds
            var left = 0
            for c in candidates[min(index, candidates.count)...] where isUnknown(c) {
                if c.duration > remainingSeconds + p.durationToleranceSeconds { continue }
                let artist = key(c.artist), album = albumKey(c)
                if artistCount[artist, default: 0] >= p.maxPerArtist
                    || (!album.isEmpty && albumCount[album, default: 0] >= p.maxPerAlbum) { continue }
                left += 1
            }
            report.toAnalyseLeft = left
        }

        // Completamento finale con la riserva rimasta.
        if stop != .cancelled, !reserve.isEmpty { completeFromReserve() }

        // Ritocco finale: se la durata resta sotto l'obiettivo oltre la tolleranza, si prova a sostituire un brano scelto con uno in
        // fascia non usato (o ad aggiungerne uno) per avvicinarsi. Solo brani col BPM già noto (compresi quelli appena analizzati).
        var spareFits = false
        if stop != .cancelled, !report.picked.isEmpty {
            let goal = p.targetSeconds, tol = p.durationToleranceSeconds
            let pickedIDs = Set(report.picked.map(\.id))
            var spare: [LocalTrack] = []
            for c in candidates where !pickedIDs.contains(c.id) {
                if !p.useBPM { spare.append(c) }
                else if let v = BPMCache.shared.value(for: c), inBand(v.bpm) { spare.append(c) }
            }
            // Le chiavi di artista e album costano (normalizzazione del testo): si calcolano una volta sola per brano.
            var keyCache: [String: (artist: String, album: String)] = [:]
            func keys(_ t: LocalTrack) -> (artist: String, album: String) {
                if let k = keyCache[t.id] { return k }
                let k = (artist: key(t.artist), album: albumKey(t))
                keyCache[t.id] = k
                return k
            }
            // Il brano `s` ci sta nei limiti di artista e album (togliendo prima `r`, se c'è)?
            func capsAllow(_ s: LocalTrack, removing r: LocalTrack?) -> Bool {
                let (sa, sl) = keys(s)
                var ac = artistCount[sa, default: 0], lc = albumCount[sl, default: 0]
                if let r {
                    let rk = keys(r)
                    if rk.artist == sa { ac -= 1 }
                    if !sl.isEmpty, rk.album == sl { lc -= 1 }
                }
                return ac < p.maxPerArtist && (sl.isEmpty || lc < p.maxPerAlbum)
            }
            func isDirectTrack(_ t: LocalTrack) -> Bool {
                guard p.allowDoubleHalf, let v = BPMCache.shared.value(for: t) else { return true }
                return isDirect(v.bpm)
            }
            var passes = 0
            while report.totalSeconds < goal - tol, passes < 12 {
                if Task.isCancelled { stop = .cancelled; break }
                passes += 1
                let gap = abs(goal - report.totalSeconds)
                var best: (index: Int?, spareIndex: Int, total: Double)?
                for (si, s) in spare.enumerated() {
                    if Task.isCancelled { break }
                    if report.picked.count < p.maxTracks, capsAllow(s, removing: nil) {
                        let newTotal = report.totalSeconds + s.duration
                        if newTotal <= goal + tol, abs(goal - newTotal) < gap,
                           best == nil || abs(goal - newTotal) < abs(goal - best!.total) {
                            best = (nil, si, newTotal)
                        }
                    }
                    for (i, r) in report.picked.enumerated() where !powerIDs.contains(r.id) && capsAllow(s, removing: r) && (!isDirectTrack(r) || isDirectTrack(s)) {
                        let newTotal = report.totalSeconds - r.duration + s.duration
                        if newTotal <= goal + tol, abs(goal - newTotal) < gap,
                           best == nil || abs(goal - newTotal) < abs(goal - best!.total) {
                            best = (i, si, newTotal)
                        }
                    }
                }
                if Task.isCancelled { stop = .cancelled; break }
                guard let move = best else { break }
                let s = spare[move.spareIndex]
                if let i = move.index {
                    let r = report.picked[i]
                    artistCount[key(r.artist), default: 0] -= 1
                    if !albumKey(r).isEmpty { albumCount[albumKey(r), default: 0] -= 1 }
                    report.picked[i] = s
                    spare[move.spareIndex] = r
                } else {
                    report.picked.append(s)
                    spare.remove(at: move.spareIndex)
                }
                artistCount[key(s.artist), default: 0] += 1
                if !albumKey(s).isEmpty { albumCount[albumKey(s), default: 0] += 1 }
                report.totalSeconds = move.total
                report.swaps += 1
            }
            spareFits = report.picked.count < p.maxTracks && spare.contains { capsAllow($0, removing: nil) }
        }

        // Ordine del risultato: prima i brani comuni (con l'alternanza al BPM scelto / metà / doppio, se attiva), poi le PowerSong
        // distribuite a intervalli regolari tra loro (il gruppo meno numeroso si distribuisce tra gli altri; si parte da un brano comune).
        var normalPicked = report.picked.filter { !powerIDs.contains($0.id) }
        if p.useBPM, p.allowDoubleHalf {
            // Ordine dei brani comuni: i brani al BPM scelto e quelli a metà o doppio tempo si alternano a intervalli regolari
            // (il gruppo meno numeroso è distribuito in modo uniforme tra gli altri); si parte sempre con un brano al BPM scelto.
            func isDirectNow(_ t: LocalTrack) -> Bool {
                guard let v = BPMCache.shared.value(for: t) else { return true }
                return isDirect(v.bpm)
            }
            normalPicked = spreadEvenly(normalPicked.filter { isDirectNow($0) }, normalPicked.filter { !isDirectNow($0) })
            report.alternatePicked = normalPicked.filter { t in
                guard let v = BPMCache.shared.value(for: t) else { return false }
                return !isDirect(v.bpm)
            }.count
        }
        // PowerSong: con lo stesso numero di prima e tutte rimesse, ognuna torna nella posizione che aveva (ordinate per posizione, così
        // ogni inserimento rispetta l'indice del risultato precedente; oltre la fine vanno in coda). Altrimenti (numero aumentato o
        // diminuito, o prima composizione) si distribuiscono a intervalli regolari: le fisse nell'ordine di prima, le nuove di seguito.
        let fixedOrdered: [LocalTrack] = fixedPlaced.sorted(by: { $0.index < $1.index }).map { $0.track }
        let fixedIDs = Set(fixedOrdered.map(\.id))
        let freePower = powerPicked.filter { !fixedIDs.contains($0.id) }
        let keepPositions = !fixedOrdered.isEmpty && freePower.isEmpty
            && p.powerSongFixed.count == p.powerSongCount && fixedPlaced.count == p.powerSongFixed.count
        if keepPositions {
            var ordered = normalPicked
            // Totale diverso da quello di prima: le posizioni si scalano in proporzione (sempre crescenti, mai due nello stesso punto).
            let newTotal = normalPicked.count + fixedPlaced.count
            let scale = (p.powerSongFixedTotal > 0 && p.powerSongFixedTotal != newTotal) ? Double(newTotal) / Double(p.powerSongFixedTotal) : 1.0
            var previous = -1
            for f in fixedPlaced.sorted(by: { $0.index < $1.index }) {
                var index = scale == 1.0 ? f.index : Int((Double(f.index) * scale).rounded())
                index = max(index, previous + 1)
                ordered.insert(f.track, at: min(index, ordered.count))
                previous = index
            }
            report.picked = ordered
        } else {
            let sequence = fixedOrdered + freePower   // le vecchie nell'ordine di prima, le nuove di seguito
            report.picked = sequence.isEmpty ? normalPicked : spreadEvenly(normalPicked, sequence)
        }
        BPMCache.shared.flush()
        if let stop {
            report.stop = stop
        } else if report.picked.count >= p.maxTracks {
            report.stop = .trackLimit
        } else if report.totalSeconds >= p.targetSeconds - p.durationToleranceSeconds {
            report.stop = .durationReached
        } else if spareFits {
            report.stop = .noFit   // ci sono brani in fascia, ma nessuno entra nel tempo che manca
        } else {
            report.stop = .exhausted
        }
        report.elapsed = Date().timeIntervalSince(started)
        return report
    }

    /// Mette in ordine i brani al BPM scelto (`direct`) e quelli a metà o doppio tempo (`other`): il gruppo meno numeroso si
    /// distribuisce a intervalli regolari tra gli altri e il primo brano è sempre uno al BPM scelto (se ce ne sono). Dentro ogni
    /// gruppo l'ordine resta quello di pesca. Se un gruppo è vuoto l'ordine non cambia.
    nonisolated static func spreadEvenly(_ direct: [LocalTrack], _ other: [LocalTrack]) -> [LocalTrack] {
        guard !direct.isEmpty, !other.isEmpty else { return direct + other }
        let n = direct.count + other.count
        let directIsMinority = direct.count <= other.count
        let minority = directIsMinority ? direct : other
        let majority = directIsMinority ? other : direct
        var slots = Set<Int>()
        for i in 0..<minority.count {
            // Brani al BPM scelto in minoranza: il primo è in posizione 0. Altrimenti i brani a metà tempo stanno a metà di ogni intervallo.
            slots.insert(directIsMinority ? (i * n) / minority.count : ((2 * i + 1) * n) / (2 * minority.count))
        }
        var result: [LocalTrack] = []
        var mi = 0, ji = 0
        for k in 0..<n {
            if slots.contains(k), mi < minority.count { result.append(minority[mi]); mi += 1 }
            else { result.append(majority[ji]); ji += 1 }
        }
        return result
    }

    /// Quanti brani ci sono in fascia, solo con i BPM già noti (manuale, tag o archivio): conta senza analizzare niente, quindi è
    /// immediata. `usable` tiene conto anche dei limiti per artista e album (pesca casuale: è una stima, «circa»).
    /// Soglie della misura di velocità (passo 6): primo brano veloce fino a 0,8 s; media oltre 1,5 s per brano = libreria lenta;
    /// tetto di 10 s per tutta la misura (oltre, lenta).
    nonisolated static let speedFirstFastSeconds = 0.8
    nonisolated static let speedSlowSeconds = 1.5
    nonisolated static let speedCapSeconds = 10.0

    /// Legge in sequenza fino a 3 brani senza BPM noto (i risultati restano nell'archivio) e giudica la libreria.
    nonisolated static func measureSpeed(from tracks: [LocalTrack]) async -> (speed: LibrarySpeed, perTrack: Double) {
        let pool = tracks.filter {
            $0.url != nil && !$0.isDeviceOnly && $0.isTransferable
                && BPMCache.shared.value(for: $0) == nil && BPMCache.shared.entry(for: $0) == nil
        }
        guard !pool.isEmpty else { return (.notNeeded, 0) }
        let started = Date()
        var times: [Double] = []
        var unreachable = 0
        for track in pool.shuffled().prefix(3) {
            if Task.isCancelled { break }
            if Date().timeIntervalSince(started) > speedCapSeconds { break }
            guard let url = track.url, FileManager.default.isReadableFile(atPath: url.path) else { unreachable += 1; continue }
            let t0 = Date()
            let result = await BPMDetector.detect(url: url)
            let dt = Date().timeIntervalSince(t0)
            times.append(dt)
            if let result { BPMCache.shared.store(result, for: track, immediately: false) }
            if times.count == 1, dt <= speedFirstFastSeconds { BPMCache.shared.flush(); return (.fast, dt) }
        }
        BPMCache.shared.flush()
        if times.isEmpty { return (unreachable > 0 ? .unreachable : .fast, 0) }
        let average = times.reduce(0, +) / Double(times.count)
        if Date().timeIntervalSince(started) > speedCapSeconds || average > speedSlowSeconds { return (.slow, average) }
        return (.fast, average)
    }

    nonisolated static func availability(from tracks: [LocalTrack], excluding excluded: Set<String>,
                                         parameters p: WizardParameters) async -> WizardAvailability {
        var result = WizardAvailability()
        result.alreadyInCustom = excluded.count
        let terms = p.genreTerms.map { key($0) }.filter { !$0.isEmpty }
        var bestByKey: [String: LocalTrack] = [:]
        for track in tracks {
            guard !track.isDeviceOnly, track.isTransferable, track.duration >= p.minTrackSeconds,
                  !excluded.contains(track.id), !(p.powerSongCount > 0 && p.powerSongIDs.contains(track.id)) else { continue }
            if p.genreKeys != nil || !terms.isEmpty {
                let genre = key(track.genre)
                guard p.genreKeys?.contains(genre) ?? terms.contains(where: { genre.contains($0) }) else { continue }
            }
            guard matchesKeywords(track, p) else { continue }
            let k = key(track.title) + "\u{1}" + key(track.artist)
            if let current = bestByKey[k] {
                if BPMCache.shared.value(for: current) == nil, BPMCache.shared.value(for: track) != nil { bestByKey[k] = track }
            } else {
                bestByKey[k] = track
            }
        }
        result.candidates = bestByKey.count
        let target = Double(p.bpm), tolerance = Double(p.bpmTolerance)
        // Il suggerimento usa il valore successivo della tendina (mai un valore non selezionabile); a 15 non c'è un rimedio.
        let widerValue = toleranceSteps.first(where: { $0 > p.bpmTolerance }) ?? 0
        let wide = widerValue > 0 ? Double(widerValue) : tolerance
        result.widerTolerance = widerValue
        var inBand: [LocalTrack] = []
        var unknown: [LocalTrack] = []
        for track in bestByKey.values {
            if !p.useBPM {
                // Senza BPM tutti i candidati sono disponibili: niente fascia, niente brani da analizzare, niente rimedi sul BPM.
                inBand.append(track)
                result.direct += 1
                result.directSeconds += track.duration
                continue
            }
            guard let value = BPMCache.shared.value(for: track) else {
                if let e = BPMCache.shared.entry(for: track), e.detectorVersion == BPMCache.detectorVersion, e.bpm > 0 {
                    result.uncertainBPM += 1
                } else {
                    unknown.append(track)
                }
                continue
            }
            let b = Double(value.bpm)
            var ok = abs(b - target) <= tolerance
            if !ok, p.allowDoubleHalf { ok = abs(2 * b - target) <= tolerance || abs(b / 2 - target) <= tolerance }
            if ok { inBand.append(track) }
            if !ok {
                // Quanti brani entrerebbero in fascia con un rimedio (per il suggerimento dopo una composizione incompleta).
                if !p.allowDoubleHalf, abs(2 * b - target) <= tolerance || abs(b / 2 - target) <= tolerance {
                    result.extraHalfDouble += 1
                } else {
                    var okWide = abs(b - target) <= wide
                    if !okWide, p.allowDoubleHalf { okWide = abs(2 * b - target) <= wide || abs(b / 2 - target) <= wide }
                    if okWide { result.extraTolerance += 1 }
                }
            }
            if abs(b - target) <= tolerance { result.direct += 1; result.directSeconds += track.duration }
        }
        result.inBand = inBand.count
        result.inBandSeconds = inBand.reduce(0) { $0 + $1.duration }
        var artistCount: [String: Int] = [:]
        var albumCount: [String: Int] = [:]
        for t in p.countedExisting {
            artistCount[key(t.artist), default: 0] += 1
            let a = albumKey(t)
            if !a.isEmpty { albumCount[a, default: 0] += 1 }
        }
        for track in inBand.shuffled() {
            let artist = key(track.artist), album = albumKey(track)
            if artistCount[artist, default: 0] >= p.maxPerArtist
                || (!album.isEmpty && albumCount[album, default: 0] >= p.maxPerAlbum) { continue }
            artistCount[artist, default: 0] += 1
            if !album.isEmpty { albumCount[album, default: 0] += 1 }
            result.usable += 1
            result.usableSeconds += track.duration
        }
        // I brani senza BPM di un artista o di un album già al limite non si analizzeranno (la composizione li salta prima di
        // analizzarli): non si contano.
        result.unknownBPM = unknown.filter { t in
            let album = albumKey(t)
            return artistCount[key(t.artist), default: 0] < p.maxPerArtist
                && (album.isEmpty || albumCount[album, default: 0] < p.maxPerAlbum)
        }.count
        return result
    }
}

/// Posizione del BPM di un brano rispetto al BPM scelto: al BPM scelto, a metà tempo (85 per 170) o al doppio.
enum WizardTempo: Equatable { case direct, half, double }

/// Un brano che può prendere il posto di uno del risultato (passo 8).
struct WizardReplacement: Identifiable {
    let track: LocalTrack
    let bpm: Int
    let tempo: WizardTempo
    /// Durata totale del risultato dopo la sostituzione.
    let newTotal: Double
    /// Solo per le PowerSong: il candidato è già nel risultato, quindi le due PowerSong si scambiano di posto.
    var swap = false
    var id: String { track.id }
}

/// Esito della ricerca di candidati per una sostituzione.
struct WizardReplacementResult {
    var list: [WizardReplacement] = []
    var available = 0
    /// Brani con BPM noto in fascia (senza i duplicati e quelli già nel risultato) e quanti di questi sono stati scartati dai limiti
    /// di artista e album e dalla durata (servono a spiegare una lista vuota).
    var inBand = 0
    var blockedByLimits = 0
    var blockedByDuration = 0
}

extension WizardEngine {
    /// Dove cade `bpm` rispetto al BPM scelto; nil se fuori fascia.
    nonisolated static func tempo(of bpm: Int, parameters p: WizardParameters) -> WizardTempo? {
        guard p.useBPM else { return .direct }
        let b = Double(bpm), target = Double(p.bpm), tol = Double(p.bpmTolerance)
        if abs(b - target) <= tol { return .direct }
        guard p.allowDoubleHalf else { return nil }
        if abs(2 * b - target) <= tol { return .half }
        if abs(b / 2 - target) <= tol { return .double }
        return nil
    }

    /// Candidati per sostituire il brano `index` del risultato (passo 8). Stesse regole della composizione: trasferibile, genere e
    /// durata minima, BPM **già noto** (nessuna analisi: la sostituzione è immediata anche su librerie lente) dentro la fascia,
    /// nessun duplicato (titolo + artista) del risultato, limiti di artista e album contando gli altri brani; la durata totale resta
    /// entro la tolleranza dall'obiettivo (o, se era già fuori, non peggiora). Ordine: prima i brani al BPM scelto, poi quelli a metà
    /// o doppio tempo (con il segno ½ o ×2: i brani al BPM scelto sono pochi e spesso non entrano nei limiti o nella durata); dentro
    /// ogni gruppo i più vicini al BPM scelto e poi la durata più simile. Restituisce i primi `limit`, quanti erano in tutto e, per
    /// spiegare una lista vuota, quanti brani in fascia sono stati scartati dai limiti e dalla durata.
    nonisolated static func replacements(for index: Int, in picked: [LocalTrack], total: Double, from tracks: [LocalTrack],
                                         excluding excluded: Set<String>, parameters p: WizardParameters,
                                         limit: Int = 10) async -> WizardReplacementResult {
        var result = WizardReplacementResult()
        guard picked.indices.contains(index) else { return result }
        let old = picked[index]
        let terms = p.genreTerms.map { key($0) }.filter { !$0.isEmpty }
        let goal = p.targetSeconds, tol = p.durationToleranceSeconds
        let currentGap = abs(goal - total)
        let target = Double(p.bpm)

        var artistCount: [String: Int] = [:], albumCount: [String: Int] = [:]
        func count(_ t: LocalTrack) {
            artistCount[key(t.artist), default: 0] += 1
            let a = albumKey(t)
            if !a.isEmpty { albumCount[a, default: 0] += 1 }
        }
        for t in p.countedExisting { count(t) }
        // Le PowerSong non contano nei limiti di artista e album (come nella composizione).
        for (i, t) in picked.enumerated() where i != index && !(p.powerSongCount > 0 && p.powerSongIDs.contains(t.id)) { count(t) }

        func songKey(_ t: LocalTrack) -> String { key(t.title) + "\u{1}" + key(t.artist) }
        let pickedIDs = Set(picked.map(\.id))
        let usedKeys = Set(picked.map(songKey))
        var seen = Set<String>()
        var found: [(item: WizardReplacement, distance: Double, durationGap: Double)] = []
        for c in tracks.shuffled() {
            guard !c.isDeviceOnly, c.isTransferable, c.duration >= p.minTrackSeconds,
                  !excluded.contains(c.id), !pickedIDs.contains(c.id),
                  !(p.powerSongCount > 0 && p.powerSongIDs.contains(c.id)) else { continue }
            if p.genreKeys != nil || !terms.isEmpty {
                let genre = key(c.genre)
                guard p.genreKeys?.contains(genre) ?? terms.contains(where: { genre.contains($0) }) else { continue }
            }
            guard matchesKeywords(c, p) else { continue }
            let k = songKey(c)
            guard !usedKeys.contains(k), !seen.contains(k) else { continue }
            let known = BPMCache.shared.value(for: c)
            let tp: WizardTempo
            if p.useBPM {
                guard let known, let tpFound = tempo(of: known.bpm, parameters: p) else { continue }
                tp = tpFound
            } else {
                tp = .direct   // senza BPM ogni brano vale; il BPM, se noto, si mostra soltanto
            }
            let knownBPM = known?.bpm ?? 0
            seen.insert(k)
            result.inBand += 1
            let al = albumKey(c)
            guard artistCount[key(c.artist), default: 0] < p.maxPerArtist,
                  al.isEmpty || albumCount[al, default: 0] < p.maxPerAlbum else { result.blockedByLimits += 1; continue }
            let newTotal = total - old.duration + c.duration
            let gap = abs(goal - newTotal)
            guard gap <= tol || gap <= currentGap else { result.blockedByDuration += 1; continue }
            let b = Double(knownBPM)
            let distance: Double
            switch tp {
            case .direct: distance = p.useBPM ? abs(b - target) : 0
            case .half: distance = abs(2 * b - target)
            case .double: distance = abs(b / 2 - target)
            }
            found.append((WizardReplacement(track: c, bpm: knownBPM, tempo: tp, newTotal: newTotal), distance.rounded(), abs(c.duration - old.duration)))
        }
        func rank(_ t: WizardTempo) -> Int { t == .direct ? 0 : 1 }
        found.sort {
            if rank($0.item.tempo) != rank($1.item.tempo) { return rank($0.item.tempo) < rank($1.item.tempo) }
            return $0.distance != $1.distance ? $0.distance < $1.distance : $0.durationGap < $1.durationGap
        }
        result.list = found.prefix(limit).map(\.item)
        result.available = found.count
        return result
    }
}
