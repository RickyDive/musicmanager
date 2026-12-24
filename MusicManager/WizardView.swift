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


import SwiftUI

/// Un genere della libreria sorgente con il numero di brani trasferibili (id = chiave di confronto).
struct WizardGenre: Identifiable, Equatable {
    let id: String
    let name: String
    let count: Int
}

/// Stato e azioni della finestra del Custom Wizard (2.6, passo 5). Grafica minima: la veste definitiva viene al passo 9.
/// La finestra non scrive niente da sola: i brani scelti vanno alla Custom solo con «Aggiungi alla Custom».
@MainActor
final class WizardModel: ObservableObject {
    let source: [LocalTrack]
    /// Brani già nella Custom (nell'ordine): esclusi dalla pesca e, con la casella accesa, contati nei limiti e nella durata.
    let existingTracks: [LocalTrack]
    let existing: Set<String>
    /// Durata già presente e ripetizioni già presenti (per artista e per coppia artista + album).
    let existingSeconds: Double
    let existingArtistCounts: [String: Int]
    let existingAlbumCounts: [String: Int]

    @Published var durationText: String
    @Published var bpmText: String
    @Published var toleranceText: String
    /// Generi presenti nella libreria sorgente (solo brani trasferibili), in ordine alfabetico, «senza genere» in fondo.
    let genres: [WizardGenre]
    /// Generi scelti (chiavi `WizardEngine.key`); vuoto = tutti.
    @Published var selectedGenres: Set<String>
    /// Ricerca per parole chiave (separate da virgola, alternative tra loro) nel titolo o nell'artista. Non si ricorda tra le aperture.
    /// Capsule già confermate e testo in corso: il testo in corso conta già come parola chiave (l'anteprima si aggiorna scrivendo).
    /// Capsule del campo di ricerca: quelle dell'ambito scelto (Titolo o Artista). Le capsule dell'altro ambito restano in `otherKeywordTags`
    /// (si scambiano cambiando ambito) e valgono comunque: la ricerca è titolo E artista.
    @Published var keywordTags: [String] = []
    @Published var otherKeywordTags: [String] = []
    @Published var keywordDraft = ""
    @Published var keywordInArtist = false
    @Published var maxTracksText: String
    /// PowerSong da inserire (tendina; 0 = nessuna). Quelle segnate dall'utente e presenti nella libreria sorgente, trasferibili e non
    /// già nella Custom, sono `powerSongAvailable`: senza nessuna la tendina è disattivata.
    @Published var powerSongsText: String
    let powerSongAvailable: Int
    /// Brani della libreria sorgente che sono PowerSong (segnati con quel id o, in un'altra libreria, con lo stesso titolo e artista).
    let powerSongSourceIDs: Set<String>
    @Published var repeatsText: String
    @Published var minLengthText: String
    @Published var allowDouble: Bool
    /// Interruttore del BPM (icona prima di «Track BPM»): spento, il BPM non conta (nessuna fascia né analisi) e si sceglie solo per
    /// generi, parole chiave, durata e limiti.
    @Published var useBPM: Bool
    /// «La durata comprende i brani già presenti»: la durata chiesta è il totale della Custom (si compone la differenza).
    @Published var includeExisting: Bool
    /// Libreria sorgente: locale oppure una libreria remota o «Unità esterna» (nome mostrato nella finestra).
    let isLocalLibrary: Bool
    let libraryName: String?
    /// Velocità della libreria (nil = non ancora misurata). Se lenta o non raggiungibile non si analizza niente.
    @Published var speed: LibrarySpeed?
    @Published var speedMeasuring = false
    @Published var speedPerTrack = 0.0
    private var speedTask: Task<Void, Never>?
    /// «Richiama PacePro» (2.6, passo 6): profili salvati del Running Tool con almeno una frazione valida (letti all'apertura).
    let paceProfiles: [RunnerPreset]
    /// Margine in percentuale sul tempo di gara (la giornata «no» allunga la gara); si ricorda tra le aperture.
    @Published var paceMarginText: String
    /// Profilo richiamato e valore con cui ha compilato la durata: se la durata viene cambiata a mano la riga di riepilogo sparisce.
    @Published private(set) var paceUsed: ActivePaceInfo?
    /// PacePro attivo nella finestra principale all'apertura del Wizard (se c'era): si propone con il pulsante «Usa».
    let activePace: ActivePaceInfo?
    /// Elenco dei profili aperto sotto il pulsante (in linea nel pannello: un menu a tendina non consegnava la scelta dal pannello modale).
    @Published var showPaceList = false
    /// Valori ammessi per margine PacePro (%) e tolleranza BPM (±): niente valori liberi.
    static let marginValues = [4, 5, 6, 7, 8, 9, 10]
    static let toleranceValues = WizardEngine.toleranceSteps
    /// Massimo di brani, durata minima del brano (secondi) e massimo per artista e album (0 = nessun limite): valori fissi.
    static let maxTracksValues = [75, 100, 125, 150]
    static let minLengthValues = [45, 60, 90]
    static let repeatsValues = [1, 2, 3, 4, 5, 0]
    /// PowerSong: tetto della tendina (anche con più PowerSong segnate).
    static let powerSongMax = 10
    /// Candidati mostrati nella sostituzione di una PowerSong: prima quelle già nel risultato (scambio), poi le altre più vicine per durata.
    static let powerSongReplacementLimit = 15
    /// Valori della tendina: da 0 a quante PowerSong ci sono (al massimo `powerSongMax`).
    var powerSongValues: [Int] { Array(0...min(powerSongAvailable, Self.powerSongMax)) }

    /// «0:45», «1:30».
    static func minuteSecond(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

    /// Riporta i valori ricordati (o scritti in passato a mano) al valore ammesso più vicino.
    func snapDropdownValues() {
        func snap(_ text: String, _ allowed: [Int]) -> String {
            guard let v = Int(text.trimmingCharacters(in: .whitespaces)) else { return String(allowed[allowed.count / 2]) }
            return String(allowed.min { abs($0 - v) < abs($1 - v) } ?? v)
        }
        let m = snap(paceMarginText, Self.marginValues)
        if m != paceMarginText { paceMarginText = m }
        let tol = snap(toleranceText, Self.toleranceValues)
        if tol != toleranceText { toleranceText = tol }
        let mt = snap(maxTracksText, Self.maxTracksValues)
        if mt != maxTracksText { maxTracksText = mt }
        let ml = snap(minLengthText, Self.minLengthValues)
        if ml != minLengthText { minLengthText = ml }
        // PowerSong: da 0 a quelle disponibili (se la libreria è cambiata, il valore ricordato si riporta al massimo).
        let ps = String(min(max(Int(powerSongsText.trimmingCharacters(in: .whitespaces)) ?? 0, 0), min(powerSongAvailable, Self.powerSongMax)))
        if ps != powerSongsText { powerSongsText = ps }
        // Ripetizioni: 1–5 oppure 0 (nessun limite); un valore più alto torna a 5.
        let rp: String
        if let v = Int(repeatsText.trimmingCharacters(in: .whitespaces)), v >= 0 { rp = String(min(v, 5)) } else { rp = "1" }
        if rp != repeatsText { repeatsText = rp }
    }

    /// Tendina aperta tra i campi della prima riga: «margin» o «tolerance» (nil = nessuna).
    @Published var openDropdown: String?

    // Sostituzione di un brano del risultato (passo 8).
    @Published var replacingID: String?
    @Published private(set) var replacementOptions: [WizardReplacement] = []
    @Published private(set) var replacementAvailable = 0
    @Published private(set) var replacementResult = WizardReplacementResult()
    @Published private(set) var replacementLoading = false
    /// Brani tolti dal risultato con una sostituzione: non si riproporranno fino alla prossima composizione.
    private var replacedOut = Set<String>()
    /// Parametri dell'ultima composizione (servono alla sostituzione e ai segni di metà e doppio tempo).
    private(set) var lastParameters: WizardParameters?

    /// PowerSong del risultato attuale con la loro posizione: con «Componi di nuovo» restano le stesse e al loro posto. Derivano dal
    /// risultato com'è ora, quindi tengono conto di sostituzioni e scambi fatti a mano.
    private func fixedPowerSongs() -> [FixedPowerSong] {
        guard let r = report else { return [] }
        return r.picked.enumerated().filter { isPowerSong($0.element) }.map { FixedPowerSong(id: $0.element.id, index: $0.offset) }
    }

    /// Il brano del risultato è una PowerSong (inserita dal Wizard nell'ultima composizione).
    func isPowerSong(_ track: LocalTrack) -> Bool {
        (lastParameters?.powerSongCount ?? 0) > 0 && (lastParameters?.powerSongIDs.contains(track.id) ?? false)
    }

    /// Apre o chiude l'elenco dei candidati per un brano del risultato.
    func toggleReplacement(for track: LocalTrack) {
        if replacingID == track.id { replacingID = nil; return }
        guard !running, let r = report, let p = lastParameters, let index = r.picked.firstIndex(where: { $0.id == track.id }) else { return }
        // PowerSong: i candidati sono tutte le altre PowerSong segnate (nessun filtro, nessun limite). Se il candidato è già nel risultato
        // le due PowerSong si scambiano di posto; altrimenti prende il posto di questa.
        if isPowerSong(track) {
            replacingID = track.id
            let inResult = Set(r.picked.map(\.id))
            var seen: Set<String> = [WizardEngine.key(track.title) + "\u{1}" + WizardEngine.key(track.artist)]
            let pool = source.filter { p.powerSongIDs.contains($0.id) && $0.id != track.id && !$0.isDeviceOnly && $0.isTransferable
                                        && !existing.contains($0.id) }
                .sorted { inResult.contains($0.id) && !inResult.contains($1.id) }   // prima le copie già nel risultato (nessun doppione)
            var list: [WizardReplacement] = []
            for c in pool {
                guard seen.insert(WizardEngine.key(c.title) + "\u{1}" + WizardEngine.key(c.artist)).inserted else { continue }
                let swap = inResult.contains(c.id)
                list.append(WizardReplacement(track: c, bpm: BPMCache.shared.value(for: c)?.bpm ?? 0, tempo: .direct,
                                              newTotal: swap ? r.totalSeconds : r.totalSeconds - track.duration + c.duration, swap: swap))
            }
            // Al massimo `powerSongReplacementLimit` candidati: prima quelle già nel risultato (scambio), poi, finché c'è posto, le altre con
            // la durata più vicina a quella da sostituire. L'elenco va dalla differenza di durata più negativa alla più positiva.
            func gap(_ o: WizardReplacement) -> Double { abs(o.track.duration - track.duration) }
            let swaps = list.filter(\.swap).sorted { gap($0) < gap($1) }
            let others = list.filter { !$0.swap }.sorted { gap($0) < gap($1) }
            var chosen = Array(swaps.prefix(Self.powerSongReplacementLimit))
            chosen += others.prefix(max(0, Self.powerSongReplacementLimit - chosen.count))
            chosen.sort {
                let a = $0.track.duration - track.duration, b = $1.track.duration - track.duration
                return a != b ? a < b : $0.track.title.localizedCaseInsensitiveCompare($1.track.title) == .orderedAscending
            }
            replacementOptions = chosen
            replacementAvailable = list.count
            replacementResult = WizardReplacementResult()
            replacementLoading = false
            return
        }
        replacingID = track.id
        replacementOptions = []
        replacementAvailable = 0
        replacementLoading = true
        let tracks = source, excluded = existing.union(replacedOut), picked = r.picked, total = r.totalSeconds
        Task { [weak self] in
            let result = await WizardEngine.replacements(for: index, in: picked, total: total, from: tracks, excluding: excluded, parameters: p)
            guard let self, self.replacingID == track.id else { return }
            self.replacementOptions = result.list
            self.replacementAvailable = result.available
            self.replacementResult = result
            self.replacementLoading = false
        }
    }

    /// Mette il brano scelto al posto di `track`, nella stessa posizione.
    func applyReplacement(_ option: WizardReplacement, for track: LocalTrack) {
        guard var r = report, let p = lastParameters, let i = r.picked.firstIndex(where: { $0.id == track.id }) else { return }
        // Scambio tra due PowerSong già nel risultato: cambiano solo le posizioni (durata e conteggi non cambiano).
        if option.swap, let j = r.picked.firstIndex(where: { $0.id == option.track.id }) {
            r.picked.swapAt(i, j)
            NSLog("[wizard] scambio di PowerSong: posizioni %d e %d", i + 1, j + 1)
            report = r
            replacingID = nil
            replacementOptions = []
            return
        }
        replacedOut.insert(track.id)
        r.picked[i] = option.track
        r.totalSeconds = r.picked.reduce(0) { $0 + $1.duration }
        r.alternatePicked = r.picked.filter { t in
            if isPowerSong(t) { return false }   // le PowerSong non fanno parte dell'alternanza al BPM
            guard let v = BPMCache.shared.value(for: t), let tp = WizardEngine.tempo(of: v.bpm, parameters: p) else { return false }
            return tp != .direct
        }.count
        // Se la sostituzione porta la durata entro la tolleranza, l'esito non è più «brani esauriti» o simili.
        if abs(p.targetSeconds - r.totalSeconds) <= p.durationToleranceSeconds,
           [.exhausted, .noFit, .timeLimit, .analysisLimit].contains(r.stop) {
            r.stop = .durationReached
        }
        NSLog("[wizard] sostituzione: posizione %d, %.0f → %.0f s, totale %.0f s", i + 1, track.duration, option.track.duration, r.totalSeconds)
        report = r
        replacingID = nil
        replacementOptions = []
    }

    // Cadenza dai file FIT del dispositivo (2.6, passo 7): tabella passo → cadenza e passo al km scelto.
    @Published var cadenceBins: [FITPaceBin]
    /// Passo scritto nel campo, nell'unità `paceUnit` (min:sec al km o al miglio).
    @Published var paceKmText = ""
    /// Unità del passo («km» o «mi»): quella del PacePro in uso o attivo nella finestra principale, altrimenti la scelta in Impostazioni.
    @Published private(set) var paceUnit = AppSettings.shared.resolvedRunningUnit
    var paceUnitFactor: Double { paceUnit == "mi" ? 1.609344 : 1 }

    /// Cambia l'unità del passo riscrivendo il valore già nel campo (se valido) nella nuova unità.
    func setPaceUnit(_ new: String) {
        guard new != paceUnit else { return }
        let converted = paceUnitSeconds.map { $0 / paceUnitFactor }   // secondi al km
        paceUnit = new
        if let km = converted { paceKmText = Self.paceText(km * paceUnitFactor) }
    }

    /// Vero se l'archivio FIT ha almeno una fascia di passo utilizzabile (altrimenti la riga non compare).
    var hasCadenceData: Bool { cadenceBins.contains(where: FITCadenceAnalysis.isUsable) }

    /// Passo al km (sempre al km: le fasce dei file FIT sono al km), ricavato dal campo nell'unità scelta; nil se non valido.
    var paceKmSeconds: Double? { paceUnitSeconds.map { $0 / paceUnitFactor } }

    /// Passo letto dal campo («m:ss» o solo minuti), in secondi per km o per miglio secondo `paceUnit`; nil se non valido.
    var paceUnitSeconds: Double? {
        let parts = paceKmText.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 1, let m = Double(parts[0].replacingOccurrences(of: ",", with: ".")), m > 0 { return m * 60 }
        if parts.count == 2, let m = Int(parts[0]), let s = Int(parts[1]), s < 60, m * 60 + s > 0 { return Double(m * 60 + s) }
        return nil
    }

    var cadenceSuggestion: FITSuggestion? {
        guard let p = paceKmSeconds else { return nil }
        return FITCadenceAnalysis.suggestion(pace: p, bins: cadenceBins)
    }

    func useCadenceSuggestion() {
        if let s = cadenceSuggestion { bpmText = String(s.cadence) }
    }

    static func paceText(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
    private var paceAppliedDuration: String?

    @Published var availability: WizardAvailability?
    /// Ultima composizione terminata (o interrotta) e avanzamento di quella in corso.
    @Published var report: WizardReport?
    @Published var progress: WizardReport?
    @Published var running = false
    @Published var invalidValues = false
    /// Parametri usati per l'ultima composizione (per mostrare l'obiettivo giusto anche se poi i campi cambiano).
    @Published var lastTarget = 0.0

    private var composeTask: Task<Void, Never>?
    private var availabilityTask: Task<Void, Never>?

    init(source: [LocalTrack], existingTracks: [LocalTrack], isLocalLibrary: Bool = true, libraryName: String? = nil,
         activePace: ActivePaceInfo? = nil, cadenceBins: [FITPaceBin] = []) {
        self.source = source
        self.activePace = activePace
        if let unit = activePace?.unit { paceUnit = unit }
        self.cadenceBins = cadenceBins
        self.isLocalLibrary = isLocalLibrary
        self.libraryName = libraryName
        self.existingTracks = existingTracks
        self.existing = Set(existingTracks.map(\.id))
        self.existingSeconds = existingTracks.reduce(0) { $0 + $1.duration }
        var artists: [String: Int] = [:], albums: [String: Int] = [:]
        for t in existingTracks {
            artists[WizardEngine.key(t.artist), default: 0] += 1
            let a = WizardEngine.albumKey(t)
            if !a.isEmpty { albums[a, default: 0] += 1 }
        }
        self.existingArtistCounts = artists
        self.existingAlbumCounts = albums
        let d = UserDefaults.standard
        func stored(_ key: String, _ fallback: String) -> String { d.string(forKey: "wizard." + key) ?? fallback }
        durationText = stored("duration", "1:00")
        bpmText = stored("bpm", "170")
        toleranceText = stored("tolerance", "5")
        // Elenco dei generi della libreria: chiave senza maiuscole e accenti, nome della prima occorrenza, numero di brani.
        var genreCounts: [String: (name: String, count: Int)] = [:]
        for t in source where !t.isDeviceOnly && t.isTransferable {
            let k = WizardEngine.key(t.genre)
            if let e = genreCounts[k] { genreCounts[k] = (e.name, e.count + 1) }
            else { genreCounts[k] = (t.genre.trimmingCharacters(in: .whitespacesAndNewlines), 1) }
        }
        let genreList = genreCounts.map { WizardGenre(id: $0.key, name: $0.value.name, count: $0.value.count) }
            .sorted {
                if $0.id.isEmpty != $1.id.isEmpty { return !$0.id.isEmpty }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        genres = genreList
        // Scelta ricordata; dal testo libero delle versioni precedenti (es. «rock, metal») si passa ai generi che lo contengono.
        var chosen = Set<String>()
        if let saved = d.array(forKey: "wizard.genreKeys") as? [String] {
            chosen = Set(saved)
        } else if let old = d.string(forKey: "wizard.genres"), !old.isEmpty {
            let terms = old.split(separator: ",").map { WizardEngine.key(String($0)) }.filter { !$0.isEmpty }
            chosen = Set(genreList.filter { g in terms.contains { g.id.contains($0) } }.map(\.id))
        }
        selectedGenres = chosen.intersection(Set(genreList.map(\.id)))
        maxTracksText = stored("maxTracks", "100")
        powerSongsText = stored("powerSongs", "0")
        let powerIDs = Set(source.filter { PowerSongStore.shared.contains($0) }.map(\.id))
        powerSongSourceIDs = powerIDs
        let inCustom = Set(existingTracks.map(\.id))
        powerSongAvailable = source.filter { powerIDs.contains($0.id) && !$0.isDeviceOnly && $0.isTransferable
                                                && !inCustom.contains($0.id) }.count
        repeatsText = stored("repeats", "1")
        minLengthText = stored("minLength", "60")
        allowDouble = d.object(forKey: "wizard.double") as? Bool ?? true
        useBPM = d.object(forKey: "wizard.useBPM") as? Bool ?? true
        // Non si ricorda tra una sessione e l'altra: parte spenta e si accende da sola con «Usa» (durata di un PacePro = totale della Custom).
        includeExisting = false
        paceMarginText = stored("paceMargin", "8")
        paceProfiles = RunnerPresetStore.load().filter { $0.plannedSeconds != nil }
    }

    /// Margine letto dal campo (0–100 %); nil se non valido.
    var paceMargin: Double? {
        guard let m = Double(paceMarginText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")),
              m >= 0, m <= 100 else { return nil }
        return m
    }

    /// Compila la durata con il profilo scelto: ritardo + gara × (1 + margine), arrotondata al minuto superiore, più 1 minuto
    /// (così, con la tolleranza di ±1 minuto, la playlist non resta mai sotto il tempo con il margine).
    func applyPaceProfile(_ profile: RunnerPreset) {
        guard let plan = profile.plannedSeconds else { return }
        usePace(ActivePaceInfo(raceSeconds: plan.race, delaySeconds: plan.delay, name: profile.name,
                               distance: plan.distance, unit: profile.unit ?? "km"))
    }

    /// Usa un PacePro (richiamato da un profilo o attivo nella finestra principale): compila la durata.
    func usePace(_ info: ActivePaceInfo) {
        paceUsed = info
        setPaceUnit(info.unit)
        // La durata del PacePro è il totale della corsa: con brani già nella Custom si compone solo quello che manca.
        if !existingTracks.isEmpty { includeExisting = true }
        if let p = info.avgPaceSecondsPerUnit { paceKmText = Self.paceText(p) }
        paceAppliedDuration = nil
        recomputePaceDuration()
    }

    /// Durata proposta per un PacePro con il margine attuale («h:mm»); nil se il margine non è valido.
    func suggestedDurationText(for info: ActivePaceInfo) -> String? {
        guard let margin = paceMargin else { return nil }
        let total = info.delaySeconds + info.raceSeconds * (1 + margin / 100)
        let minutes = Int((total / 60).rounded(.up)) + 1
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    /// Ricalcola la durata dopo un cambio di margine, ma solo se la durata è ancora quella scritta dal profilo (non modificata a mano).
    func recomputePaceDuration() {
        guard let info = paceUsed, let text = suggestedDurationText(for: info) else { return }
        if let applied = paceAppliedDuration, applied != durationText { return }
        paceAppliedDuration = text
        durationText = text
    }

    /// Riga di riepilogo sotto la durata; nil se non c'è un profilo o la durata è stata cambiata a mano.
    var paceNote: String? {
        guard let info = paceUsed, let applied = paceAppliedDuration, applied == durationText,
              let margin = paceMargin else { return nil }
        let r = Int(info.raceSeconds.rounded())
        let race = String(format: "%d:%02d:%02d", r / 3600, (r % 3600) / 60, r % 60)
        let marginText = margin.formatted(.number.precision(.fractionLength(0...1))) + " %"
        return t("wizard_pace_note", info.name ?? "", race, marginText, Int((info.delaySeconds / 60).rounded()))
    }

    /// Versione breve della nota (una riga); la spiegazione completa è `paceNote`, usata come suggerimento.
    var paceNoteShort: String? {
        guard let info = paceUsed, let applied = paceAppliedDuration, applied == durationText,
              let margin = paceMargin else { return nil }
        let r = Int(info.raceSeconds.rounded())
        let race = String(format: "%d:%02d:%02d", r / 3600, (r % 3600) / 60, r % 60)
        let marginText = margin.formatted(.number.precision(.fractionLength(0...1))) + " %"
        return t("wizard_pace_note_short", info.name ?? "", race, marginText, Int((info.delaySeconds / 60).rounded()))
    }

    /// Vero se si possono analizzare i brani senza BPM (libreria locale o veloce).
    var allowAnalysis: Bool { speed != .slow && speed != .unreachable }

    /// Misura la velocità della libreria all'apertura, solo se non è locale e ci sono brani da analizzare (soglie in `WizardEngine`).
    func measureSpeedIfNeeded() {
        // Con il BPM spento la misura non serve (e in VPN legge file audio dalla rete): parte quando si accende il BPM.
        guard useBPM, !isLocalLibrary, speed == nil, !speedMeasuring else { return }
        speedMeasuring = true
        let tracks = source
        speedTask = Task { [weak self] in
            let m = await WizardEngine.measureSpeed(from: tracks)
            if Task.isCancelled { return }
            guard let self else { return }
            self.speed = m.speed
            self.speedPerTrack = m.perTrack
            self.speedMeasuring = false
            AppLog.debug("[wizard] velocità della libreria «\(self.libraryName ?? "")»: \(m.speed) (\(String(format: "%.2f", m.perTrack)) s per brano)")
            self.refreshAvailability()
        }
    }

    /// Vale solo con la casella accesa e la Custom non vuota.
    var usesExisting: Bool { includeExisting && !existingTracks.isEmpty }

    /// Durata richiesta letta dal campo (secondi); nil se non valida.
    var requestedSeconds: Double? {
        let parts = durationText.split(separator: ":").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        if parts.count == 2, let h = parts[0], let m = parts[1] { return Double(h * 3600 + m * 60) }
        if parts.count == 1, let m = parts[0] { return Double(m * 60) }
        return nil
    }

    /// Riscrive la durata nel formato «h:mm» quando il testo è valido: «1» (1 minuto) diventa «0:01», «90» diventa «1:30»,
    /// «1:5» diventa «1:05». Un testo non valido resta com'è (compare il messaggio arancione). Si chiama uscendo dal campo.
    func normalizeDuration() {
        guard let seconds = requestedSeconds, seconds > 0 else { return }
        let minutes = Int((seconds / 60).rounded())
        let text = "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        if text != durationText { durationText = text }
    }

    /// Con la casella accesa la Custom ha già la durata chiesta (entro ±1 minuto): non c'è niente da comporre.
    var nothingToAdd: Bool {
        guard usesExisting, let requested = requestedSeconds else { return false }
        return requested - existingSeconds <= WizardParameters().durationToleranceSeconds
    }

    /// Parole chiave pulite (chiavi di confronto), senza voci vuote.
    var keywordList: [String] {
        (keywordTags + [keywordDraft]).map { WizardEngine.key($0.replacingOccurrences(of: ",", with: " ")) }.filter { !$0.isEmpty }
    }

    private static func cleanKeywords(_ items: [String]) -> [String] {
        items.map { WizardEngine.key($0.replacingOccurrences(of: ",", with: " ")) }.filter { !$0.isEmpty }
    }

    /// Parole chiave per il titolo e per l'artista (la lista dell'ambito attivo include il testo in corso).
    var titleKeywordList: [String] { keywordInArtist ? Self.cleanKeywords(otherKeywordTags) : keywordList }
    var artistKeywordList: [String] { keywordInArtist ? keywordList : Self.cleanKeywords(otherKeywordTags) }

    /// Cambia l'ambito del campo (Titolo o Artista): il testo in corso diventa capsula, le capsule dell'ambito lasciato restano memorizzate
    /// e il campo mostra quelle dell'altro ambito (vuoto la prima volta) pronto a ricevere nuovo testo.
    func setKeywordScope(artist: Bool) {
        guard artist != keywordInArtist else { return }
        commitKeywordDraft()
        let shown = otherKeywordTags
        otherKeywordTags = keywordTags
        keywordTags = shown
        keywordInArtist = artist
    }

    /// Trasforma il testo in corso in capsule (le virgole separano più parole); una parola o frase già presente non si ripete.
    func commitKeywordDraft() {
        let parts = keywordDraft.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        keywordDraft = ""
        for part in parts where !keywordTags.contains(where: { WizardEngine.key($0) == WizardEngine.key(part) }) {
            keywordTags.append(part)
        }
    }

    func removeKeyword(_ index: Int) {
        guard keywordTags.indices.contains(index) else { return }
        keywordTags.remove(at: index)
    }

    /// Con la ricerca per artista il limite per artista e album non vale (come «∞»): la tendina conserva il valore scelto, che torna
    /// svuotando la ricerca o cercando nel titolo.
    var repeatsForced: Bool { !artistKeywordList.isEmpty }

    /// Quanti artisti della Custom sono già al limite scelto (non possono ricevere altri brani).
    var existingArtistsAtLimit: Int {
        guard !repeatsForced, let limit = Int(repeatsText.trimmingCharacters(in: .whitespaces)), limit > 0 else { return 0 }
        return existingArtistCounts.values.filter { $0 >= limit }.count
    }

    /// Cambia quando cambia uno dei parametri: serve a ricalcolare l'anteprima di disponibilità.
    var parametersKey: String {
        [durationText, bpmText, toleranceText, selectedGenres.sorted().joined(separator: "|"), (keywordTags + [keywordDraft]).joined(separator: "\u{1}"), otherKeywordTags.joined(separator: "\u{1}"), keywordInArtist ? "1" : "0", maxTracksText, repeatsText, minLengthText, allowDouble ? "1" : "0", useBPM ? "1" : "0", includeExisting ? "1" : "0"]
            .joined(separator: "|")
    }

    func toggleGenre(_ id: String) {
        if selectedGenres.contains(id) { selectedGenres.remove(id) } else { selectedGenres.insert(id) }
    }

    func genreName(_ g: WizardGenre) -> String { g.id.isEmpty ? t("wizard_genres_none") : g.name }

    /// Riepilogo per il campo «Generi»: «Tutti i generi» oppure i nomi scelti separati da virgola (usato nel tooltip; nel campo i generi sono capsule).
    var genreSummary: String {
        if selectedGenres.isEmpty { return t("wizard_genres_all") }
        return genres.filter { selectedGenres.contains($0.id) }.map(genreName).joined(separator: ", ")
    }

    func saveDefaults() {
        let d = UserDefaults.standard
        d.set(durationText, forKey: "wizard.duration")
        d.set(bpmText, forKey: "wizard.bpm")
        d.set(toleranceText, forKey: "wizard.tolerance")
        d.set(selectedGenres.sorted(), forKey: "wizard.genreKeys")
        d.removeObject(forKey: "wizard.genres")
        d.set(maxTracksText, forKey: "wizard.maxTracks")
        d.set(powerSongsText, forKey: "wizard.powerSongs")
        d.set(repeatsText, forKey: "wizard.repeats")
        d.set(minLengthText, forKey: "wizard.minLength")
        d.set(allowDouble, forKey: "wizard.double")
        d.set(useBPM, forKey: "wizard.useBPM")
        d.set(paceMarginText, forKey: "wizard.paceMargin")
    }

    /// Parametri letti dai campi (durata «h:mm» o solo minuti); nil se qualcosa non è valido.
    func parameters() -> WizardParameters? {
        func number(_ text: String) -> Int? { Int(text.trimmingCharacters(in: .whitespaces)) }
        let parts = durationText.split(separator: ":").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        var parsedSeconds: Double?
        if parts.count == 2, let h = parts[0], let m = parts[1] { parsedSeconds = Double(h * 3600 + m * 60) }
        else if parts.count == 1, let m = parts[0] { parsedSeconds = Double(m * 60) }
        // Con il BPM spento i campi BPM e Tolleranza non contano (anche se vuoti o non validi).
        let bpmValue = useBPM ? number(bpmText) : (number(bpmText) ?? 170)
        let toleranceValue = useBPM ? number(toleranceText) : (number(toleranceText) ?? 5)
        guard let seconds = parsedSeconds, seconds > 0, let bpm = bpmValue, bpm > 0,
              let tolerance = toleranceValue, tolerance >= 0,
              let maxTracks = number(maxTracksText), maxTracks > 0,
              let repeats = number(repeatsText), repeats >= 0,
              let minLength = number(minLengthText), minLength >= 0 else { return nil }
        var p = WizardParameters()
        p.targetSeconds = seconds
        p.bpm = bpm
        p.bpmTolerance = tolerance
        p.allowDoubleHalf = allowDouble
        p.useBPM = useBPM
        p.genreKeys = selectedGenres.isEmpty ? nil : selectedGenres
        p.keywords = titleKeywordList
        p.artistKeywords = artistKeywordList
        p.maxTracks = maxTracks
        let powerCount = min(number(powerSongsText) ?? 0, powerSongAvailable)
        if powerCount > 0 {
            p.powerSongCount = powerCount
            p.powerSongIDs = powerSongSourceIDs
        }
        let limit = repeatsForced ? 0 : repeats
        p.maxPerArtist = limit == 0 ? 1_000_000 : limit   // 0 = nessun limite
        p.maxPerAlbum = limit == 0 ? 1_000_000 : limit
        p.minTrackSeconds = Double(minLength)
        p.allowAnalysis = allowAnalysis
        if usesExisting {
            // La durata chiesta è il totale della Custom: si compone solo quello che manca, e i brani presenti contano nei limiti.
            p.targetSeconds = max(seconds - existingSeconds, 0)
            p.countedExisting = existingTracks
        }
        return p
    }

    /// Ricalcola l'anteprima (con un breve ritardo mentre si scrive). Usa solo BPM già noti: non analizza niente.
    func refreshAvailability() {
        availabilityTask?.cancel()
        guard let p = parameters() else { invalidValues = true; return }
        invalidValues = false
        let tracks = source, excluded = existing
        availabilityTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            let started = Date()
            let result = await WizardEngine.availability(from: tracks, excluding: excluded, parameters: p)
            if Task.isCancelled { return }
            AppLog.debug("[wizard] anteprima: \(result.candidates) candidati su \(tracks.count) brani, \(Int(Date().timeIntervalSince(started) * 1000)) ms")
            self?.availability = result
        }
    }

    func compose() {
        guard !running, !nothingToAdd else { return }
        guard var p = parameters() else { invalidValues = true; return }
        // PowerSong già inserite: restano quelle. Stesso numero: al loro posto. Numero maggiore: se ne estraggono altre a caso e tutte si
        // ridistribuiscono nell'ordine di prima. Numero minore: si tolgono le ultime per posizione e si ridistribuiscono. Con 0 si
        // azzera e la composizione dopo ne estrae di nuove (il motore taglia la lista fissa al numero chiesto).
        p.powerSongFixed = fixedPowerSongs()
        p.powerSongFixedTotal = report?.picked.count ?? 0
        invalidValues = false
        saveDefaults()
        running = true
        report = nil
        progress = nil
        lastTarget = p.targetSeconds
        lastParameters = p
        replacedOut = []
        replacingID = nil
        let tracks = source, excluded = existing
        NSLog("[wizard] composizione: %.0f s, %d BPM ±%d, %d brani di partenza", p.targetSeconds, p.bpm, p.bpmTolerance, tracks.count)
        composeTask = Task { [weak self] in
            let result = await WizardEngine.compose(from: tracks, excluding: excluded, parameters: p, progress: { snapshot in
                Task { @MainActor in self?.progress = snapshot }
            })
            NSLog("[wizard] fine: %d brani, %.0f s, valutati %d, analizzati %d, %.1f s", result.picked.count, result.totalSeconds,
                  result.evaluated, result.analysed, result.elapsed)
            self?.report = result
            self?.progress = nil
            self?.running = false
            self?.refreshAvailability()   // l'analisi può aver aggiunto BPM all'archivio
        }
    }

    /// «Interrompi»: ferma la composizione dopo il gruppo di brani in corso; i brani già scelti restano nell'elenco.
    func stop() { composeTask?.cancel() }

    func cancelAll() {
        composeTask?.cancel()
        availabilityTask?.cancel()
        speedTask?.cancel()
        saveDefaults()
    }
}

struct WizardSheet: View {
    /// Opacità fissa dello sfondo del pannello (0–1), indipendente dall'impostazione «opacità della finestra»: il Wizard ha molto
    /// testo piccolo e con l'impostazione al minimo si leggeva ciò che stava sotto. Per cambiare la leggibilità basta questo valore.
    static let backgroundOpacity: Double = 0.65
    @ObservedObject var model: WizardModel
    /// Per l'ascolto dei brani (passo 9): brano in ascolto (`vm.playerTrack`) e stato del player.
    @ObservedObject var vm: AppViewModel
    @ObservedObject var player: PlayerService
    let onAdd: ([LocalTrack]) -> Void
    let onCancel: () -> Void

    @ObservedObject private var settings = AppSettings.shared
    @FocusState private var durationFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var genreSearchFocused: Bool
    /// Ascissa (nel blocco dei parametri) della tendina «Max per artista e album»: serve ad allineare la tendina della ricerca.
    @State private var filterColumnX: CGFloat = 0
    @State private var genreQuery = ""

    /// Larghezza uguale per tutti i campi di inserimento manuale (tranne i generi) e per le etichette della prima colonna.
    private static let fieldWidth: CGFloat = 60
    private static let firstLabelWidth: CGFloat = 76
    /// Larghezza della seconda etichetta («Margine» in alto, «Durata min.» sotto): i due campi partono alla stessa x.
    private static let secondLabelWidth: CGFloat = 66

    /// Nome di un simbolo SF se esiste in questo sistema, altrimenti quello di riserva.
    private static func symbol(_ name: String, fallback: String) -> String {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil ? name : fallback
    }
    /// Larghezza fissa di Componi / Componi di nuovo / Interrompi.
    private static let composeButtonWidth: CGFloat = 190
    /// Larghezza di «Annulla» e «Aggiungi» in basso (uguale per i due). Con lo spazio tra i due pulsanti (8 pt) la coppia è larga
    /// quanto «Componi di nuovo» (`composeButtonWidth`): 2 × 91 + 8 = 190, così i bordi destro e sinistro si allineano.
    private static let footerButtonWidth: CGFloat = (Self.composeButtonWidth - 8) / 2

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Intestazione. Riga 1: titolo a sinistra e richiamo PacePro a destra. Riga 2: le due righe introduttive a sinistra e, a destra,
            // la nota sul PacePro caricato (o «PacePro attivo… [Usa]»), allineata a destra e sulle stesse due righe del testo di sinistra.
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(t("wizard_title")).font(.title3.weight(.semibold))
                    Spacer(minLength: 8)
                    // Stesso stile del Running Tool (titolo a sinistra, richiamo dei parametri a destra, icona del runner).
                    // Pulsante e non Menu: il Menu non funziona nel pannello modale.
                    Button { model.showPaceList.toggle() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "figure.run")
                            Text(t("wizard_pace_recall"))
                            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                        }
                    }
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .disabled(model.paceProfiles.isEmpty)
                    .help(model.paceProfiles.isEmpty ? t("wizard_pace_none") : t("wizard_pace_recall_help"))
                }
                HStack(alignment: .top, spacing: 8) {
                    Text(model.isLocalLibrary || (model.libraryName ?? "").isEmpty
                         ? t("wizard_intro", model.source.count)
                         : t("wizard_intro_library", model.libraryName ?? "", model.source.count))
                        .font(.caption).foregroundStyle(Color.wizardSecondary)
                        .layoutPriority(1)
                    Spacer(minLength: 8)
                    paceInfo
                        .frame(maxWidth: 330, alignment: .trailing)
                }
            }

            parameters

            // Anteprima a sinistra e, sulla stessa riga, Componi / Interrompi a destra (allineato a destra come «Richiama PacePro»).
            // Durante la composizione a sinistra c'è l'avanzamento al posto dell'anteprima.
            HStack(alignment: .center, spacing: 10) {
                if model.running {
                    ProgressView().controlSize(.small)
                    Text(progressText).font(.caption).monospacedDigit().foregroundStyle(Color.wizardSecondary)
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 8)
                } else {
                    availabilityLine
                    Spacer(minLength: 8)
                }
                if model.running {
                    // Componi, Componi di nuovo e Interrompi hanno la stessa larghezza fissa: il pulsante non cambia misura.
                    Button { model.stop() } label: {
                        Label(t("wizard_stop_button"), systemImage: "stop.fill").frame(maxWidth: .infinity)
                    }
                    .frame(width: Self.composeButtonWidth)
                } else {
                    Button { model.normalizeDuration(); model.compose() } label: {
                        Label(t(model.report == nil ? "wizard_compose" : "wizard_compose_again"), systemImage: "wand.and.stars")
                            .frame(maxWidth: .infinity)
                    }
                    .frame(width: Self.composeButtonWidth)
                    .disabled(model.invalidValues || model.nothingToAdd || (model.speedMeasuring && model.useBPM))
                }
            }
            .frame(minHeight: 36)

            resultArea

            // Il messaggio principale occupa tutta la larghezza; sotto, a sinistra, i messaggi di contorno e a destra i pulsanti.
            // L'altezza della fascia si adatta al testo: è l'elenco sopra a cedere o prendere spazio.
            VStack(alignment: .leading, spacing: 6) {
                resultHeadline
                HStack(alignment: .center, spacing: 8) {
                    // Il riempitivo trasparente tiene i pulsanti a destra anche quando non c'è ancora nessun risultato.
                    // La colonna dei messaggi è centrata sui pulsanti: con una sola riga di contatori non resta un vuoto sotto il messaggio.
                    ZStack(alignment: .leading) {
                        Color.clear.frame(height: 1)
                        resultDetails
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(role: .cancel, action: onCancel) {
                        Text(t("button_cancel")).frame(maxWidth: .infinity)
                    }
                        .frame(width: Self.footerButtonWidth)
                        .keyboardShortcut(.cancelAction)
                        .disabled(model.running)   // durante la composizione l'unica uscita è «Interrompi»
                    Button { onAdd(model.report?.picked ?? []) } label: {
                        Text(t("wizard_add")).frame(maxWidth: .infinity)
                    }
                        .frame(width: Self.footerButtonWidth)   // stessa larghezza di «Annulla»
                        .buttonStyle(.flatProminentRoomy)
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.running || (model.report?.picked.isEmpty ?? true))
                }
            }
        }
        .padding(16)
        .overlay(alignment: .topTrailing) { paceMenu }
        .overlayPreferenceValue(WizardDropdownAnchorKey.self) { anchors in dropdownLayer(anchors) }
        .modifier(SheetFrame(width: 760, height: 780, heightFraction: 1.0))
        .onAppear { model.snapDropdownValues(); model.refreshAvailability(); model.measureSpeedIfNeeded() }
        .onChange(of: model.parametersKey) { _, _ in model.refreshAvailability() }
        .onChange(of: model.useBPM) { _, _ in model.measureSpeedIfNeeded() }
        .onChange(of: model.paceMarginText) { _, _ in model.recomputePaceDuration() }
        .onDisappear { model.cancelAll() }
    }

    // MARK: Richiama PacePro (tendina sovrapposta)

    /// Elenco dei profili come tendina sopra la finestra, sotto il pulsante in alto a destra: non allunga il pannello.
    /// (Un `Menu` SwiftUI non funziona nel pannello modale, quindi la tendina è disegnata qui.) Un tocco fuori la chiude.
    @ViewBuilder private var paceMenu: some View {
        if model.showPaceList {
            ZStack(alignment: .topTrailing) {
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { model.showPaceList = false }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(model.paceProfiles) { profile in
                            PaceMenuRow(title: profile.name) {
                                model.applyPaceProfile(profile)
                                model.showPaceList = false
                            }
                        }
                    }
                    .padding(6)
                }
                .frame(width: 220)
                .frame(maxHeight: 220)
                .fixedSize(horizontal: false, vertical: true)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12)))
                .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
                .padding(.top, 46)
                .padding(.trailing, 16)
            }
        }
    }

    // MARK: Tendine di margine e tolleranza

    /// Valori proposti, dalle prove: il margine 8 % porta il PacePro di 4:59:56 a 5:25; la tolleranza ±5 dà pochi brani veri,
    /// ±8–±10 è il compromesso, ±15 arriva a musica da corsa ancora credibile (157–178 BPM nelle prove a 170).
    /// Campo a tendina: mostra il valore e una freccia, si apre sopra il resto (stesso aspetto dei campi di testo).
    private func dropdownButton(id: String, text: String, width: CGFloat, help: String, dot: Color? = nil) -> some View {
        Button {
            model.showPaceList = false
            model.openDropdown = model.openDropdown == id ? nil : id
        } label: {
            HStack(spacing: 2) {
                if let dot { Circle().fill(dot).frame(width: 7, height: 7).padding(.trailing, 2) }
                Text(text).monospacedDigit()
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(Color.wizardSecondary)
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .frame(width: width + 12)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.2)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .anchorPreference(key: WizardDropdownAnchorKey.self, value: .bounds) { [id: $0] }
    }

    @ViewBuilder private func dropdownLayer(_ anchors: [String: Anchor<CGRect>]) -> some View {
        if let id = model.openDropdown, let anchor = anchors[id] {
            GeometryReader { proxy in
                let r = proxy[anchor]
                // La tendina del «Tempo» è larga e il pulsante è vicino al bordo destro: si allinea il suo bordo destro a quello
                // del pulsante (le altre partono dal bordo sinistro).
                let rightAligned = id == "tempo" || id == "powerSongs"   // vicini al bordo destro
                ZStack(alignment: rightAligned ? .topTrailing : .topLeading) {
                    Color.black.opacity(0.001).contentShape(Rectangle())
                        .onTapGesture { model.openDropdown = nil }
                    if id == "genres" {
                        // Dal campo fino al fondo del pannello (almeno 180 pt).
                        genresPanel(maxHeight: max(proxy.size.height - r.maxY - 12, 180))
                            .offset(x: r.minX, y: r.maxY + 4)
                    } else if rightAligned {
                        dropdownList(id)
                            .padding(.trailing, max(proxy.size.width - r.maxX, 0))
                            .offset(y: r.maxY + 4)
                    } else {
                        dropdownList(id)
                            .offset(x: r.minX, y: r.maxY + 4)
                    }
                }
            }
        }
    }

    /// I generi scelti, uno per capsula (carattere un po' più piccolo), in ordine alfabetico come nel pannello. Se non ci stanno tutti
    /// nel campo, le ultime capsule lasciano il posto a «+N» (l'elenco completo è nel suggerimento).
    private var genreCapsules: some View {
        let names = model.genres.filter { model.selectedGenres.contains($0.id) }.map { model.genreName($0) }
        return GenreCapsuleLayout {
            ForEach(names.indices, id: \.self) { i in genreCapsule(names[i], secondary: false) }
            // Le varianti «+1»…«+N»: il layout mostra solo quella giusta.
            ForEach(names.indices, id: \.self) { i in genreCapsule("+\(i + 1)", secondary: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }

    private func genreCapsule(_ text: String, secondary: Bool) -> some View {
        Text(text)
            .font(.system(size: 11, weight: secondary ? .semibold : .regular))
            .foregroundStyle(secondary ? Color.wizardSecondary : Color.primary)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 1)
            .background(Capsule().fill(Color.primary.opacity(secondary ? 0.06 : 0.12)))
    }

    /// Campo «Generi»: riepilogo della scelta, apre il pannello con la lista a spunte.
    private var genresButton: some View {
        Button {
            model.showPaceList = false
            genreQuery = ""
            model.openDropdown = model.openDropdown == "genres" ? nil : "genres"
        } label: {
            HStack(spacing: 4) {
                if model.selectedGenres.isEmpty {
                    Text(model.genreSummary).lineLimit(1).truncationMode(.tail).foregroundStyle(Color.wizardSecondary)
                    Spacer(minLength: 0)
                } else {
                    genreCapsules
                }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(Color.wizardSecondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: 24)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.2)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(model.selectedGenres.isEmpty ? t("wizard_field_genres") : model.genreSummary)
        .anchorPreference(key: WizardDropdownAnchorKey.self, value: .bounds) { ["genres": $0] }
    }

    /// Una voce della lista del pannello: un genere oppure (genere nil) la linea di separazione tra scelti e non scelti.
    private struct GenreListItem: Identifiable {
        let id: String
        let genre: WizardGenre?
    }

    /// Generi scelti, linea (solo se ci sono entrambi i gruppi), poi i non scelti; ogni voce ha un identificatore unico.
    private func genreListItems(_ visible: [WizardGenre]) -> [GenreListItem] {
        let chosen = visible.filter { model.selectedGenres.contains($0.id) }
        let others = visible.filter { !model.selectedGenres.contains($0.id) }
        var items = chosen.map { GenreListItem(id: "g:" + $0.id, genre: $0) }
        if !chosen.isEmpty, !others.isEmpty { items.append(GenreListItem(id: "separator", genre: nil)) }
        items += others.map { GenreListItem(id: "g:" + $0.id, genre: $0) }
        return items
    }

    /// Pannello dei generi: ricerca, lista con spunte libere (con il numero di brani), «Seleziona i visibili» (con una ricerca in corso),
    /// «Nessuno» e «Chiudi». Resta aperto mentre si spunta; un clic fuori lo chiude.
    private func genresPanel(maxHeight: CGFloat) -> some View {
        let q = WizardEngine.key(genreQuery)
        let visible = model.genres.filter { q.isEmpty || WizardEngine.key(model.genreName($0)).contains(q) }
        return VStack(alignment: .leading, spacing: 6) {
            TextField(t("wizard_genres_search"), text: $genreQuery)
                .textFieldStyle(.roundedBorder)
                .focused($genreSearchFocused)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // In alto i generi scelti, sotto gli altri (entrambi in ordine alfabetico, «senza genere» in fondo al proprio gruppo):
                    // togliendo la spunta il genere torna tra quelli non scelti, spuntandolo sale tra i scelti.
                    // Un solo ForEach con identificatori unici (due ForEach con gli stessi id nella stessa lista pigra riusavano le righe
                    // sbagliate: spunte mancanti o rimaste dopo il reset); la spunta si legge sempre dalla scelta attuale.
                    ForEach(genreListItems(visible)) { item in
                        if let g = item.genre {
                            GenreRow(name: model.genreName(g), count: g.count, checked: model.selectedGenres.contains(g.id)) {
                                model.toggleGenre(g.id)
                            }
                        } else {
                            // Linea più scura del Divider di sistema, che sul fondo del pannello quasi non si vedeva.
                            Rectangle().fill(Color.primary.opacity(0.4)).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 5)
                        }
                    }
                    if visible.isEmpty {
                        Text(t("wizard_genres_nomatch")).font(.caption).foregroundStyle(Color.wizardSecondary).padding(8)
                    }
                }
            }
            Divider()
            HStack(spacing: 8) {
                Text(t("wizard_genres_selected", model.selectedGenres.count)).font(.caption).foregroundStyle(Color.wizardSecondary)
                Spacer(minLength: 4)
                if !q.isEmpty, !visible.isEmpty {
                    Button(t("wizard_genres_select_visible")) { for g in visible { model.selectedGenres.insert(g.id) } }
                        .controlSize(.small)
                }
                Button(t("wizard_genres_clear")) { model.selectedGenres = [] }
                    .controlSize(.small)
                    .disabled(model.selectedGenres.isEmpty)
                Button(t("wizard_genres_close")) { model.openDropdown = nil }
                    .controlSize(.small)
            }
        }
        .padding(8)
        .frame(width: 400)
        .frame(maxHeight: maxHeight)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        .onAppear { genreSearchFocused = true }
    }

    private func dropdownList(_ id: String) -> some View {
        // Ogni riga: titolo, se è il valore attuale, cosa fare alla scelta.
        var rows: [(title: String, checked: Bool, pick: () -> Void)] = []
        if id == "maxTracks" || id == "minLength" || id == "repeats" || id == "powerSongs" {
            let values = id == "maxTracks" ? WizardModel.maxTracksValues
                : (id == "minLength" ? WizardModel.minLengthValues : (id == "powerSongs" ? model.powerSongValues : WizardModel.repeatsValues))
            let current = (id == "maxTracks" ? model.maxTracksText : (id == "minLength" ? model.minLengthText
                           : (id == "powerSongs" ? model.powerSongsText : model.repeatsText)))
                .trimmingCharacters(in: .whitespaces)
            for v in values {
                let title = id == "minLength" ? WizardModel.minuteSecond(v) : (id == "repeats" && v == 0 ? t("wizard_repeats_none") : "\(v)")
                rows.append((title, String(v) == current, {
                    switch id {
                    case "maxTracks": model.maxTracksText = String(v)
                    case "minLength": model.minLengthText = String(v)
                    case "powerSongs": model.powerSongsText = String(v)
                    default: model.repeatsText = String(v)
                    }
                }))
            }
        } else if id == "keywordScope" {
            // Accanto a ogni voce, il numero di parole già inserite per quell'ambito (le capsule dell'altro ambito non si vedono nel campo).
            let titleCount = model.keywordInArtist ? model.otherKeywordTags.count : model.keywordTags.count
            let artistCount = model.keywordInArtist ? model.keywordTags.count : model.otherKeywordTags.count
            func label(_ key: String, _ n: Int) -> String { n > 0 ? "\(t(key))  (\(n))" : t(key) }
            rows = [
                (label("wizard_search_in_title", titleCount), !model.keywordInArtist, { model.setKeywordScope(artist: false) }),
                (label("wizard_search_in_artist", artistCount), model.keywordInArtist, { model.setKeywordScope(artist: true) })
            ]
        } else if id == "tempo" {
            rows = [
                (t("wizard_tempo_single"), !model.allowDouble, { model.allowDouble = false }),
                (t("wizard_tempo_double"), model.allowDouble, { model.allowDouble = true })
            ]
        } else {
            let isMargin = id == "margin"
            let current = (isMargin ? model.paceMarginText : model.toleranceText).trimmingCharacters(in: .whitespaces)
            let bpm = Int(model.bpmText.trimmingCharacters(in: .whitespaces))
            for v in (isMargin ? WizardModel.marginValues : WizardModel.toleranceValues) {
                let title: String = {
                    if isMargin { return "\(v) %" }
                    if let b = bpm, b > 0 { return "± \(v)   (\(b - v)–\(b + v))" }
                    return "± \(v)"
                }()
                rows.append((title, String(v) == current, {
                    if isMargin { model.paceMarginText = String(v) } else { model.toleranceText = String(v) }
                }))
            }
        }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                PaceMenuRow(title: rows[i].title, checked: rows[i].checked) {
                    rows[i].pick()
                    model.openDropdown = nil
                }
            }
        }
        .padding(6)
        .fixedSize()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
    }

    // MARK: Parametri

    private var parameters: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            // Una sola riga: durata, margine PacePro, BPM e tolleranza (etichette brevi, il testo completo è nel suggerimento).
            GridRow {
                HStack(spacing: 6) {
                    Text(t("wizard_short_duration")).font(.callout)
                        .frame(width: Self.firstLabelWidth, alignment: .leading)
                    durationField
                    Text(t("wizard_short_margin")).font(.callout).lineLimit(1)
                        .frame(width: Self.secondLabelWidth, alignment: .leading).padding(.leading, 6)   // stessa larghezza di «Durata min.»
                    // Il «%» sta dentro il campo («5 %»): l'etichetta a parte occupava circa 17 pt che servono al testo «Margine».
                    dropdownButton(id: "margin", text: model.paceMarginText + " %", width: Self.fieldWidth - 12, help: t("wizard_short_margin_help"))
                    // Lo spazio libero della riga sta qui, tra Margine e il gruppo «BPM brani» · Tolleranza · Tempo, che è compatto e resta a destra
                    // (il bordo destro di «Tempo» è allineato a quello di «Richiama PacePro»): 4 pt tra etichetta e campo, 8 pt tra i tre gruppi.
                    Spacer(minLength: 0)
                    // Interruttore del BPM: tasto a destra e pieno = BPM attivo, tasto a sinistra = BPM spento (BPM, Tolleranza, Tempo e cadenza
                    // si attenuano e non contano: nessuna fascia, nessuna analisi dei file).
                    Button { model.useBPM.toggle() } label: {
                        Image(systemName: Self.symbol(model.useBPM ? "button.vertical.right.fill" : "button.vertical.left",
                                                      fallback: model.useBPM ? "switch.2" : "circle.slash"))
                            .font(.system(size: 15))
                            .foregroundStyle(model.useBPM ? settings.accentColor : Color.wizardSecondary)
                            .frame(width: 18, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, -6)   // vicino a «Track BPM», così si capisce che fa parte del gruppo (spaziatura 6 → 0 pt; il simbolo ha margine interno)
                    .help(t(model.useBPM ? "wizard_usebpm_on_help" : "wizard_usebpm_off_help"))
                    HStack(spacing: 4) {
                        Text(t("wizard_short_bpm")).font(.callout).fixedSize()
                        field($model.bpmText, width: Self.fieldWidth).help(t("wizard_field_bpm"))
                        Text(t("wizard_short_tolerance")).font(.callout).fixedSize().padding(.leading, 4)
                        dropdownButton(id: "tolerance", text: model.toleranceText, width: Self.fieldWidth - 12, help: t("wizard_field_tolerance"))
                        Text(t("wizard_short_tempo")).font(.callout).fixedSize().padding(.leading, 4)
                        dropdownButton(id: "tempo", text: model.allowDouble ? t("wizard_tempo_double_short") : t("wizard_tempo_single_short"),
                                       width: 90, help: t("wizard_tempo_help"))
                    }
                    .disabled(!model.useBPM).opacity(model.useBPM ? 1 : 0.4)
                }
                .gridCellColumns(4)
            }
            if model.hasCadenceData {
                GridRow {
                    HStack(spacing: 6) {
                        Text(t(model.paceUnit == "mi" ? "wizard_fit_pace_mi" : "wizard_fit_pace")).font(.callout)
                            .lineLimit(1).minimumScaleFactor(0.85)
                            .frame(width: Self.firstLabelWidth, alignment: .leading)
                        field($model.paceKmText, width: Self.fieldWidth)
                            .help(t(model.paceUnit == "mi" ? "wizard_pace_mi_help" : "wizard_pace_km_help"))
                        if let s = model.cadenceSuggestion {
                            // Con il BPM già uguale al suggerimento il pulsante «Usa» non serve più: resta la nota (con la spunta) che dice da dove viene.
                            // «Applicato» anche con la metà della cadenza (±1 per l'arrotondamento) se i brani a metà tempo sono ammessi.
                            let chosen = Int(model.bpmText.trimmingCharacters(in: .whitespaces))
                            let applied = chosen == s.cadence || (model.allowDouble && chosen.map { abs($0 * 2 - s.cadence) <= 1 } == true)
                            // Il simbolo ha una colonna fissa (freccia arancione prima, spunta verde dopo): il testo non si sposta passando dall'uno all'altro.
                            Image(systemName: applied ? "checkmark" : "arrow.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(applied ? Color.green : Color.orange)
                                .frame(width: 14)
                                .padding(.leading, 6)   // stessa distanza dal campo di «Margine» e «Durata min.»: i testi partono allineati
                            Text(t("wizard_fit_suggest", s.cadence, s.laps, s.activities))
                                .font(.caption).foregroundStyle(Color.wizardSecondary).lineLimit(1).truncationMode(.tail)
                            if !applied {
                                Button(t("wizard_fit_use")) { model.useCadenceSuggestion() }
                                    .controlSize(.small)
                            }
                        } else {
                            Text(fitHint).font(.caption).foregroundStyle(Color.wizardSecondary).lineLimit(1).truncationMode(.tail)
                                .padding(.leading, 6)
                                .help(fitHintFull)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(height: 26)
                    .disabled(!model.useBPM).opacity(model.useBPM ? 1 : 0.4)
                    .gridCellColumns(4)
                }
            }
            // Parametri di selezione dei brani: etichette brevi nella prima colonna (stessa larghezza di Durata e Passo), campi incolonnati.
            GridRow {
                HStack(spacing: 6) {
                    Text(t("wizard_short_max_tracks")).font(.callout)
                        .frame(width: Self.firstLabelWidth, alignment: .leading)
                    dropdownButton(id: "maxTracks", text: model.maxTracksText, width: Self.fieldWidth - 12, help: t("wizard_field_max_tracks"))
                    Text(t("wizard_short_min_length")).font(.callout).lineLimit(1)
                        .frame(width: Self.secondLabelWidth, alignment: .leading).padding(.leading, 6)
                    dropdownButton(id: "minLength", text: WizardModel.minuteSecond(Int(model.minLengthText) ?? 45), width: Self.fieldWidth - 12,
                                   help: t("wizard_field_min_length"))
                    Text(t("wizard_field_repeats")).font(.callout).padding(.leading, 8)
                    dropdownButton(id: "repeats", text: model.repeatsForced || model.repeatsText == "0" ? "∞" : model.repeatsText,
                                   width: Self.fieldWidth - 12,
                                   help: model.repeatsForced ? t("wizard_repeats_forced_help") : t("wizard_repeats_help"))
                        .disabled(model.repeatsForced)
                    Spacer(minLength: 0)
                    // PowerSong: il campo finisce allineato a destra con quello delle parole chiave (riga sotto).
                    Text(t("wizard_short_powersong")).font(.callout)
                    dropdownButton(id: "powerSongs", text: model.powerSongsText, width: Self.fieldWidth - 12,
                                   help: model.powerSongAvailable == 0 ? t("wizard_powersong_none_help") : t("wizard_powersong_help"))
                        .disabled(model.powerSongAvailable == 0)
                }
                .gridCellColumns(4)
            }
            GridRow {
                HStack(spacing: 6) {
                    Text(t("wizard_short_genres")).font(.callout)
                        .frame(width: Self.firstLabelWidth, alignment: .leading)
                    // Il campo dei generi si ferma in modo che la tendina «Titolo/Artista» cominci alla stessa x di «Max per artista e album»
                    // (misurata sul pulsante sopra); a destra, il campo delle parole chiave occupa tutto lo spazio che resta.
                    Group {
                        if filterColumnX > 0 {
                            genresButton.frame(width: max(filterColumnX - Self.firstLabelWidth - 12, 120))
                        } else {
                            genresButton
                        }
                    }
                    // Il pallino ha il colore delle capsule dell'ambito (verde acqua = titolo, corallo = artista).
                    dropdownButton(id: "keywordScope", text: model.keywordInArtist ? t("wizard_search_artist") : t("wizard_search_title"),
                                   width: 64, help: t("wizard_search_help"),
                                   dot: Color.keywordScope(artist: model.keywordInArtist))
                    KeywordTagField(model: model, placeholder: t("wizard_search_placeholder"), help: t("wizard_search_help"))
                }
                .gridCellColumns(4)
            }
            if !model.existingTracks.isEmpty {
                GridRow {
                    Toggle(t("wizard_field_include_existing"), isOn: $model.includeExisting)
                        .padding(.leading, Self.firstLabelWidth + 6)
                        .gridCellColumns(4)
                }
            }
        }
        .disabled(model.running)
        .backgroundPreferenceValue(WizardDropdownAnchorKey.self) { anchors in
            GeometryReader { proxy in
                Color.clear.preference(key: WizardFilterColumnKey.self, value: anchors["repeats"].map { proxy[$0].minX } ?? 0)
            }
        }
        .onPreferenceChange(WizardFilterColumnKey.self) { filterColumnX = $0 }
    }

    /// «PacePro attivo nella finestra principale («Nome»): gara 4:59:56 + ritardo 0 min. Con il margine indicato la durata sarebbe 5:25.»
    private func paceActiveText(_ info: ActivePaceInfo) -> String {
        let r = Int(info.raceSeconds.rounded())
        let race = String(format: "%d:%02d:%02d", r / 3600, (r % 3600) / 60, r % 60)
        let name = (info.name ?? "").isEmpty ? "" : " («\(info.name ?? "")»)"
        return t("wizard_pace_active", name, race, Int((info.delaySeconds / 60).rounded()),
                 model.suggestedDurationText(for: info) ?? "–")
    }

    /// Sotto il pulsante «Richiama PacePro», allineata a destra: «PacePro attivo… [Usa]» se nella finestra principale c'è un PacePro
    /// non ancora usato, altrimenti la nota breve del profilo richiamato (testo completo nel suggerimento).
    @ViewBuilder private var paceInfo: some View {
        if let active = model.activePace, model.paceUsed != active || model.paceNote == nil {
            // Come la nota del profilo richiamato: due righe fisse allineate a destra (stesse righe del testo introduttivo);
            // «Usa» sta a sinistra del testo, centrato sulle due righe, così il testo mantiene lo stesso bordo destro.
            HStack(alignment: .center, spacing: 8) {
                Button(t("wizard_pace_use")) { model.usePace(active) }
                    .controlSize(.small)
                    .disabled(model.suggestedDurationText(for: active) == nil)
                Text(paceActiveShort(active)).font(.caption).foregroundStyle(Color.wizardSecondary)
                    .multilineTextAlignment(.trailing).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .help(paceActiveText(active))
            }
        } else if let note = model.paceNoteShort {
            Text(note).font(.caption).foregroundStyle(Color.wizardSecondary)
                .multilineTextAlignment(.trailing).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                .help(model.paceNote ?? note)
        }
    }

    private func paceActiveShort(_ info: ActivePaceInfo) -> String {
        let r = Int(info.raceSeconds.rounded())
        let race = String(format: "%d:%02d:%02d", r / 3600, (r % 3600) / 60, r % 60)
        let name = (info.name ?? "").isEmpty ? "" : " «\(info.name ?? "")»"
        return t("wizard_pace_active_short", name, race, Int((info.delaySeconds / 60).rounded()),
                 model.suggestedDurationText(for: info) ?? "–")
    }

    /// Perché non c'è un suggerimento (testo completo, per il suggerimento al passaggio del mouse).
    private var fitHintFull: String {
        guard let p = model.paceKmSeconds else { return t("wizard_fit_hint_empty") }
        return p > FITCadenceAnalysis.maxSuggestPace ? t("wizard_fit_hint_slow", slowLimitText) : t("wizard_fit_hint_none")
    }

    /// Perché non c'è un suggerimento: passo mancante o non valido, oltre 8:30/km, oppure dati insufficienti a quel passo.
    private var fitHint: String {
        guard let p = model.paceKmSeconds else { return t("wizard_fit_hint_empty_short") }
        return p > FITCadenceAnalysis.maxSuggestPace ? t("wizard_fit_hint_slow", slowLimitText) : t("wizard_fit_hint_none")
    }

    /// Il passo oltre il quale non ci sono dati sufficienti, nell'unità in uso: «8:30/km» o «13:41/mi».
    private var slowLimitText: String {
        WizardModel.paceText(FITCadenceAnalysis.maxSuggestPace * model.paceUnitFactor) + "/" + model.paceUnit
    }

    private func label(_ key: String) -> some View {
        Text(t(key)).font(.callout).gridColumnAlignment(.trailing)
    }

    /// Campo della durata: uscendo dal campo (o con Invio) il testo viene riscritto come «h:mm», così si vede quanto è stato inserito.
    private var durationField: some View {
        TextField("", text: $model.durationText)
            .wizardInputStyle().frame(width: Self.fieldWidth)
            .focused($durationFocused)
            .onSubmit { model.normalizeDuration() }
            .onChange(of: durationFocused) { _, focused in if !focused { model.normalizeDuration() } }
            .help(t("wizard_duration_help"))
    }

    private func field(_ text: Binding<String>, width: CGFloat) -> some View {
        TextField("", text: text).wizardInputStyle().frame(width: width)
    }

    // MARK: Anteprima di disponibilità

    /// Anteprima compatta: a numero di righe fisso, una riga ciascuna (tagliata con «…» se serve), con le frasi complete nel suggerimento.
    /// 1) numeri (in fascia, al BPM scelto, con i limiti); 2) note (limite di brani, brani senza BPM o incerti), riga sempre riservata;
    /// 3) stato della Custom, solo se non è vuota. Gli avvisi di rete e di valori non validi restano in arancione.
    @ViewBuilder private var availabilityLine: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Misura e avviso di rete lenta riguardano solo l'analisi BPM: con il BPM spento non servono (resta l'avviso di libreria non raggiungibile).
            if model.speedMeasuring, model.useBPM {
                Text(t("wizard_speed_measuring")).lineLimit(1)
            } else if model.speed == .slow, model.useBPM {
                Text(t("wizard_speed_slow", model.speedPerTrack)).foregroundStyle(.orange).lineLimit(1).help(t("wizard_speed_slow", model.speedPerTrack))
            } else if model.speed == .unreachable {
                Text(t("wizard_speed_unreachable")).foregroundStyle(.orange).lineLimit(1).help(t("wizard_speed_unreachable"))
            }
            if model.invalidValues {
                Text(t("wizard_test_invalid")).foregroundStyle(.orange).lineLimit(1)
            } else if let a = model.availability {
                Text(availabilitySummary(a)).lineLimit(1).truncationMode(.tail).help(availabilitySummaryFull(a))
                let notes = availabilityNotes(a)
                Text(notes.short.isEmpty ? " " : notes.short).lineLimit(1).truncationMode(.tail).help(notes.full)
            } else {
                Text(t("wizard_avail_calculating")).lineLimit(1)
            }
            if model.existing.count > 0 {
                Text(customSummary).lineLimit(1).truncationMode(.tail).help(customSummaryFull)
            }
        }
        .font(.caption).foregroundStyle(Color.wizardSecondary)
    }

    private func availabilitySummary(_ a: WizardAvailability) -> String {
        if a.inBand == 0 { return t(model.useBPM ? "wizard_avail_none" : "wizard_avail_none_nobpm") }
        if !model.useBPM {
            return [t("wizard_av_available", a.inBand, hours(a.inBandSeconds)), t("wizard_av_usable", a.usable, hours(a.usableSeconds))]
                .joined(separator: "  ·  ")
        }
        var parts = [t("wizard_av_band", a.inBand, hours(a.inBandSeconds))]
        if model.allowDouble, a.inBand > a.direct { parts.append(t("wizard_av_direct", a.direct, hours(a.directSeconds))) }
        parts.append(t("wizard_av_usable", a.usable, hours(a.usableSeconds)))
        return parts.joined(separator: "  ·  ")
    }

    private func availabilitySummaryFull(_ a: WizardAvailability) -> String {
        if a.inBand == 0 { return t(model.useBPM ? "wizard_avail_none" : "wizard_avail_none_nobpm") }
        if !model.useBPM {
            return [tn("wizard_avail_available", a.inBand, a.inBand, hours(a.inBandSeconds)),
                    tn("wizard_avail_usable", a.usable, a.usable, hours(a.usableSeconds))].joined(separator: "\n")
        }
        var lines = [tn("wizard_avail_band", a.inBand, a.inBand, hours(a.inBandSeconds))]
        if model.allowDouble, a.inBand > a.direct { lines.append(tn("wizard_avail_direct", a.direct, a.direct, hours(a.directSeconds))) }
        lines.append(tn("wizard_avail_usable", a.usable, a.usable, hours(a.usableSeconds)))
        return lines.joined(separator: "\n")
    }

    /// Note brevi sulla stessa riga, e le frasi complete per il suggerimento.
    private func availabilityNotes(_ a: WizardAvailability) -> (short: String, full: String) {
        var short: [String] = [], full: [String] = []
        if let maxTracks = model.parameters()?.maxTracks, a.usable > maxTracks {
            short.append(t("wizard_av_note_max", maxTracks))
            full.append(t("wizard_avail_max_tracks", maxTracks))
        }
        if a.unknownBPM > 0 {
            short.append(t(model.allowAnalysis ? "wizard_av_note_unknown" : "wizard_av_note_unknown_no_analysis", a.unknownBPM))
            full.append(model.allowAnalysis ? tn("wizard_avail_unknown", a.unknownBPM, a.unknownBPM)
                                            : tn("wizard_avail_unknown_no_analysis", a.unknownBPM, a.unknownBPM))
        }
        if a.uncertainBPM > 0 {
            short.append(t("wizard_av_note_uncertain", a.uncertainBPM))
            full.append(tn("wizard_avail_uncertain", a.uncertainBPM, a.uncertainBPM))
        }
        // PowerSong segnate nella libreria (a seguire, dopo «non usati»).
        if model.powerSongAvailable > 0 {
            short.append(tn("wizard_av_note_powersong", model.powerSongAvailable, model.powerSongAvailable))
            full.append(tn("wizard_avail_powersong", model.powerSongAvailable, model.powerSongAvailable))
        }
        return (short.joined(separator: "  ·  "), full.joined(separator: "\n"))
    }

    private var customSummary: String {
        let maxArtist = model.existingArtistCounts.values.max() ?? 0, maxAlbum = model.existingAlbumCounts.values.max() ?? 0
        var parts = [tn("wizard_av_custom", model.existing.count, model.existing.count, formatDuration(model.existingSeconds),
                        maxArtist, maxAlbum)]
        if model.usesExisting {
            // «Niente da aggiungere» non sta qui (troppo nascosto): compare in evidenza nella fascia in basso (`resultHeadline`).
            if !model.nothingToAdd, let requested = model.requestedSeconds {
                parts.append(t("wizard_existing_missing", hours(max(requested - model.existingSeconds, 0)), hours(requested)))
            }
            if model.existingArtistsAtLimit > 0 { parts.append(t("wizard_av_custom_atlimit", model.existingArtistsAtLimit)) }
        }
        return parts.joined(separator: "  ·  ")
    }

    private var customSummaryFull: String {
        var lines = [tn("wizard_in_custom", model.existing.count, model.existing.count),
                     t("wizard_existing_duration", formatDuration(model.existingSeconds)),
                     t("wizard_existing_repeats", model.existingArtistCounts.values.max() ?? 0, model.existingAlbumCounts.values.max() ?? 0)]
        if model.usesExisting {
            if model.nothingToAdd {
                lines.append(t("wizard_existing_none", formatDuration(model.existingSeconds)))
            } else if let requested = model.requestedSeconds {
                lines.append(t("wizard_existing_missing", hours(max(requested - model.existingSeconds, 0)), hours(requested)))
            }
            if model.existingArtistsAtLimit > 0 {
                lines.append(t("wizard_existing_atlimit", Int(model.repeatsText.trimmingCharacters(in: .whitespaces)) ?? 1,
                               model.existingArtistsAtLimit))
            }
        }
        return lines.joined(separator: "\n")
    }

    /// «4 h 40 min» (senza secondi: l'anteprima è approssimata).
    private func hours(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    // MARK: Avanzamento e risultato

    private var progressText: String {
        guard let p = model.progress else { return "" }
        return t("wizard_progress", p.evaluated, p.analysed, p.picked.count, formatDuration(p.totalSeconds))
    }

    /// Pulsante di ascolto: play per un brano diverso da quello in ascolto, pausa/play per quello in corso (icona e colore
    /// dell'accento). Parte dal brano, con la coda indicata per i pulsanti avanti/indietro del mini player.
    @ViewBuilder private func playButton(_ track: LocalTrack, queue: [LocalTrack]) -> some View {
        let isCurrent = vm.playerTrack?.id == track.id
        Button {
            if isCurrent { vm.togglePlayPause() } else { vm.play(track, queue: queue) }
        } label: {
            Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 11))
                .foregroundStyle(isCurrent ? settings.accentColor : Color.wizardSecondary)
                .frame(width: Self.playColumnWidth, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(track.url == nil)
        .help(isCurrent && player.isPlaying ? t("wizard_pause_help") : t("wizard_play_help"))
    }

    // Colonne della lista (come nella finestra principale: larghezze fisse, cifre a larghezza fissa, allineate a destra).
    private static let playColumnWidth: CGFloat = 22
    private static let bpmColumnWidth: CGFloat = 42
    private static let markerColumnWidth: CGFloat = 20
    private static let durationColumnWidth: CGFloat = 44
    private static let actionColumnWidth: CGFloat = 44

    /// Colore del BPM per un colpo d'occhio: turchese se il brano è al BPM scelto, arancione se è a metà tempo (BPM intero ÷ 2),
    /// viola se è al doppio. Grigio se il BPM non rientra o non c'è un risultato.
    private func tempoColor(_ tempo: WizardTempo?) -> Color {
        switch tempo {
        case .direct: return colorScheme == .dark ? Color.teal : Color(red: 0.0, green: 0.40, blue: 0.46)
        case .half: return colorScheme == .dark ? Color.orange : Color(red: 0.72, green: 0.38, blue: 0.0)
        case .double: return colorScheme == .dark ? Color(red: 0.74, green: 0.58, blue: 1.0) : Color(red: 0.42, green: 0.22, blue: 0.78)
        case nil: return Color.secondary
        }
    }

    private func tempoOf(_ bpm: Int) -> WizardTempo? {
        guard let p = model.lastParameters, p.useBPM else { return nil }
        return WizardEngine.tempo(of: bpm, parameters: p)
    }

    /// Capsula del BPM, di larghezza fissa (anche vuota, quando il BPM non è noto) e, accanto, colonna fissa per «½» e «×2».
    @ViewBuilder private func bpmColumns(_ bpm: Int?, power: Bool = false) -> some View {
        HStack(spacing: 4) {
            if let bpm {
                // PowerSong: il BPM resta (neutro, non è quello cercato) e nella colonna di «½» e «×2» c'è il manubrio.
                let tempo = power ? nil : tempoOf(bpm)
                let color = tempoColor(tempo)
                Text("\(bpm)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(color)
                    .frame(width: Self.bpmColumnWidth, height: 16)
                    .background(color.opacity(colorScheme == .dark ? 0.18 : 0.22), in: Capsule())
                    .help(t("wizard_row_bpm", bpm))
                Group {
                    if power {
                        Image(systemName: "dumbbell.fill").font(.system(size: 14)).foregroundStyle(settings.accentColor).help(t("powersong_help"))
                    } else {
                        switch tempo {
                        case .half: Text("½").help(t("wizard_tempo_half_help"))
                        case .double: Text("×2").help(t("wizard_tempo_double_help"))
                        default: Text("")
                        }
                    }
                }
                .font(.caption.weight(.semibold)).foregroundStyle(color)
                .frame(width: Self.markerColumnWidth, height: 16, alignment: .leading)
            } else {
                Color.clear.frame(width: Self.bpmColumnWidth, height: 16)
                Group {
                    if power { Image(systemName: "dumbbell.fill").font(.system(size: 14)).foregroundStyle(settings.accentColor).help(t("powersong_help")) }
                }
                .frame(width: Self.markerColumnWidth, height: 16, alignment: .leading)
            }
        }
    }

    /// Differenza di durata con il segno, in minuti:secondi («+3:43», «-0:35»).
    private func signedDuration(_ seconds: Double) -> String {
        let whole = Int(abs(seconds).rounded())
        return (seconds < 0 ? "-" : "+") + formatDuration(Double(whole))
    }

    /// Candidati per sostituire un brano: scegliendone uno prende il suo posto.
    @ViewBuilder private func replacementList(for track: LocalTrack) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.replacementLoading {
                ProgressView().controlSize(.small)
            } else if model.isPowerSong(track) {
                // PowerSong: tutte le altre PowerSong segnate; quelle già nel risultato si scambiano di posto.
                if model.replacementOptions.isEmpty {
                    Text(t("wizard_replace_power_none")).font(.caption).foregroundStyle(Color.wizardSecondary)
                } else {
                    Text(model.replacementAvailable > model.replacementOptions.count
                         ? t("wizard_replace_power_count_more", model.replacementOptions.count, model.replacementAvailable)
                         : t("wizard_replace_power_count", model.replacementOptions.count))
                        .font(.caption).foregroundStyle(Color.wizardSecondary)
                    ForEach(model.replacementOptions) { option in
                        HStack(spacing: 8) {
                            playButton(option.track, queue: [option.track])
                            Button { model.applyReplacement(option, for: track) } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(option.track.title).font(.system(size: settings.listTextSize.points)).lineLimit(1)
                                        Text("\(option.track.artist) — \(option.track.album)")
                                            .font(.system(size: settings.listTextSize.secondaryPoints)).foregroundStyle(Color.wizardSecondary).lineLimit(1)
                                    }
                                    Spacer()
                                    bpmColumns(option.bpm > 0 ? option.bpm : nil, power: true)
                                    Text(formatDuration(option.track.duration)).font(.caption.monospacedDigit()).foregroundStyle(Color.wizardSecondary)
                                        .frame(width: Self.durationColumnWidth, alignment: .trailing)
                                    Group {
                                        if option.swap {
                                            Image(systemName: "arrow.left.arrow.right").help(t("wizard_replace_power_swap_help"))
                                        } else {
                                            Text(signedDuration(option.track.duration - track.duration))
                                                .help(t("wizard_replace_delta_help"))
                                        }
                                    }
                                    .font(.caption.monospacedDigit()).foregroundStyle(Color.wizardSecondary)
                                    .frame(width: Self.actionColumnWidth, alignment: .trailing)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else if model.replacementOptions.isEmpty {
                Text(t((model.lastParameters?.useBPM ?? model.useBPM) ? "wizard_replace_none" : "wizard_replace_none_nobpm", model.replacementResult.inBand, model.replacementResult.blockedByLimits,
                           model.replacementResult.blockedByDuration)).font(.caption).foregroundStyle(Color.wizardSecondary).fixedSize(horizontal: false, vertical: true)
            } else {
                let shown = model.replacementOptions.count, all = model.replacementAvailable
                Text(all > shown ? t("wizard_replace_count_more", shown, all) : tn("wizard_replace_count", all, all))
                    .font(.caption).foregroundStyle(Color.wizardSecondary)
                ForEach(model.replacementOptions) { option in
                  HStack(spacing: 8) {
                    playButton(option.track, queue: [option.track])
                    Button { model.applyReplacement(option, for: track) } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(option.track.title).font(.system(size: settings.listTextSize.points)).lineLimit(1)
                                Text("\(option.track.artist) — \(option.track.album)")
                                    .font(.system(size: settings.listTextSize.secondaryPoints)).foregroundStyle(Color.wizardSecondary).lineLimit(1)
                            }
                            Spacer()
                            bpmColumns(option.bpm > 0 ? option.bpm : nil)
                            Text(formatDuration(option.track.duration)).font(.caption.monospacedDigit()).foregroundStyle(Color.wizardSecondary)
                                .frame(width: Self.durationColumnWidth, alignment: .trailing)
                            Text(signedDuration(option.track.duration - track.duration))
                                .font(.caption.monospacedDigit()).foregroundStyle(Color.wizardSecondary)
                                .frame(width: Self.actionColumnWidth, alignment: .trailing)
                                .help(t("wizard_replace_delta_help"))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                  }
                }
            }
        }
        .padding(.leading, 32)
        .padding(.vertical, 4)
    }

    /// «La Custom ha già 5:44:01 (31 min più dei 5:13 richiesti): nessun brano da aggiungere.»; senza la parte in parentesi se l'eccesso è sotto il minuto.
    private var nothingToAddText: String {
        let have = formatDuration(model.existingSeconds)
        guard let requested = model.requestedSeconds, model.existingSeconds - requested >= 60 else { return t("wizard_existing_none", have) }
        return t("wizard_existing_none_more", have, hours(model.existingSeconds - requested), model.durationText.trimmingCharacters(in: .whitespaces))
    }

    /// Messaggi del risultato (frase, rimedio, brani da analizzare, trasferimento lento, contatori): nella fascia in basso, a sinistra
    /// dei pulsanti Annulla e Aggiungi, che era vuota. Ogni messaggio ha il testo intero nel suggerimento.
    /// Primo messaggio del risultato: la frase intera (mai ridotta), a tutta larghezza sopra i pulsanti. In arancione, come gli
    /// altri avvisi, quando la durata non è stata raggiunta (o non c'è niente da aggiungere).
    @ViewBuilder private var resultHeadline: some View {
        if model.nothingToAdd && !model.running {
            Label(nothingToAddText, systemImage: "exclamationmark.circle.fill")
                .font(.callout.weight(.semibold)).foregroundStyle(.orange).lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(nothingToAddText + "\n" + t("wizard_existing_none_hint"))
        } else if let r = model.report {
            let resultText = tn("wizard_result", r.picked.count, r.picked.count, r.totalSeconds > 0 ? formatDuration(r.totalSeconds) : "0:00", formatDuration(model.lastTarget),
                                stopText(r))
            let alert = r.stop != .durationReached && r.stop != .trackLimit && r.stop != .cancelled
            Group {
                if alert {
                    Label(resultText, systemImage: "exclamationmark.circle.fill").font(.callout.weight(.semibold)).foregroundStyle(.orange)
                } else {
                    Text(resultText).font(.callout)
                }
            }
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(resultText)
        }
    }

    /// Messaggi di contorno del risultato (rimedio, brani da analizzare, trasferimento lento, contatori): a sinistra dei pulsanti,
    /// ognuno su una riga con il testo intero nel suggerimento.
    @ViewBuilder private var resultDetails: some View {
        if model.nothingToAdd && !model.running {
            Text(t("wizard_existing_none_hint")).font(.caption).foregroundStyle(Color.wizardSecondary).lineLimit(2)
        } else if let r = model.report {
            VStack(alignment: .leading, spacing: 3) {
                // Se la durata non è stata raggiunta: il rimedio che avrebbe più effetto (limiti di artista e album, doppio e metà,
                // tolleranza più larga).
                if r.stop != .durationReached, r.stop != .trackLimit, r.stop != .cancelled,
                   let a = model.availability, let remedy = remedyText(a) {
                    Text(remedy).font(.caption).foregroundStyle(Color.wizardSecondary).lineLimit(1).truncationMode(.tail).help(remedy)
                }
                if r.notAnalysed > 0 {
                    let text = tn("wizard_not_analysed", r.notAnalysed, r.notAnalysed)
                    Text(text).font(.caption).foregroundStyle(Color.wizardSecondary).lineLimit(1).truncationMode(.tail).help(text)
                }
                if model.speed == .slow {
                    Text(t("wizard_transfer_slow")).font(.caption).foregroundStyle(Color.wizardSecondary)
                        .lineLimit(1).truncationMode(.tail).help(t("wizard_transfer_slow"))
                }
                // Contatori: fino a due righe (con tutte le voci, PowerSong e tempo compresi, una riga non basta); l'altezza della fascia si adatta.
                Text(detailsShort(r)).font(.caption2).foregroundStyle(Color.wizardSecondary).lineLimit(2).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(t("wizard_details", r.evaluated, r.knownBPM, r.analysed, r.outOfBand, r.lowConfidence, r.failed,
                            r.skippedRepeats, r.skippedDuration, r.swaps, r.alternatePicked, String(format: "%.1f", r.elapsed)))
            }
        }
    }

    @ViewBuilder private var resultArea: some View {
        if let r = model.report ?? (model.running ? model.progress : nil) {
            if r.picked.isEmpty {
                Text(t("wizard_empty_result")).foregroundStyle(Color.wizardSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(Array(r.picked.enumerated()), id: \.element.id) { index, track in
                        let isPower = model.isPowerSong(track)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                playButton(track, queue: r.picked)
                                Text("\(index + 1)").font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundStyle(Color.wizardSecondary).frame(width: 24, alignment: .trailing)
                                VStack(alignment: .leading, spacing: settings.listTextSize.lineSpacing) {
                                    Text(track.title).font(.system(size: settings.listTextSize.points)).lineLimit(1)
                                    Text("\(track.artist) — \(track.album)")
                                        .font(.system(size: settings.listTextSize.secondaryPoints)).foregroundStyle(Color.wizardSecondary).lineLimit(1)
                                }
                                // Doppio click sul titolo: ascolta il brano (come nella finestra principale).
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) { vm.play(track, queue: r.picked) }
                                Spacer()
                                bpmColumns(BPMCache.shared.value(for: track)?.bpm, power: isPower)
                                Text(formatDuration(track.duration)).font(.caption.monospacedDigit()).foregroundStyle(Color.wizardSecondary)
                                    .frame(width: Self.durationColumnWidth, alignment: .trailing)
                                // Colonna sempre riservata (anche durante il calcolo, senza pulsante): le altre colonne non si spostano.
                                ZStack {
                                    if !model.running {
                                        Button { model.toggleReplacement(for: track) } label: {
                                            Image(systemName: "arrow.triangle.2.circlepath")
                                        }
                                        .buttonStyle(.borderless)
                                        .help(t("wizard_replace_help"))
                                    }
                                }
                                .frame(width: Self.actionColumnWidth)
                            }
                            if model.replacingID == track.id { replacementList(for: track) }
                        }
                        // PowerSong: sfondo leggero nel colore dell'interfaccia, così si vedono a colpo d'occhio.
                        .listRowBackground(isPower ? RoundedRectangle(cornerRadius: 6).fill(settings.accentColor.opacity(colorScheme == .dark ? 0.20 : 0.14)) : nil)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        } else {
            Spacer(minLength: 0)
        }
    }

    /// Contatori in forma breve, solo quelli diversi da zero (valutati e tempo sempre); la forma completa è nel suggerimento.
    private func detailsShort(_ r: WizardReport) -> String {
        var parts = [t("wizard_d_eval", r.evaluated)]
        if r.knownBPM > 0 { parts.append(t("wizard_d_known", r.knownBPM)) }
        if r.analysed > 0 { parts.append(t("wizard_d_analysed", r.analysed)) }
        if r.outOfBand > 0 { parts.append(t("wizard_d_out", r.outOfBand)) }
        if r.lowConfidence > 0 { parts.append(t("wizard_d_low", r.lowConfidence)) }
        if r.failed > 0 { parts.append(t("wizard_d_failed", r.failed)) }
        if r.skippedRepeats > 0 { parts.append(t("wizard_d_rep", r.skippedRepeats)) }
        if r.skippedDuration > 0 { parts.append(t("wizard_d_len", r.skippedDuration)) }
        if r.swaps > 0 { parts.append(t("wizard_d_swaps", r.swaps)) }
        if r.alternatePicked > 0 { parts.append(t("wizard_d_alt", r.alternatePicked)) }
        // PowerSong: «N» se sono entrate tutte quelle chieste, «N/M» se qualcuna non ci stava nel tempo (o nel massimo di brani).
        let powerAsked = model.lastParameters?.powerSongCount ?? 0
        if powerAsked > r.powerPicked { parts.append(t("wizard_d_power_of", r.powerPicked, powerAsked)) }
        else if r.powerPicked > 0 { parts.append(t("wizard_d_power", r.powerPicked)) }
        parts.append(String(format: "%.1f s", r.elapsed))
        return parts.joined(separator: " · ")
    }

    /// Il rimedio che aggiungerebbe più brani in fascia: limiti di artista e album (brani esclusi dai limiti), doppio e metà BPM
    /// (se non è già accettato) o tolleranza più larga. Nessun testo se nessuno dei tre aggiunge brani.
    private func remedyText(_ a: WizardAvailability) -> String? {
        let repeats = max(0, a.inBand - a.usable)
        let half = a.extraHalfDouble, wider = a.widerTolerance > 0 ? a.extraTolerance : 0
        let best = max(repeats, half, wider)
        guard best > 0 else { return nil }
        if half == best { return tn("wizard_remedy_half_double", half, half) }
        if wider == best { return tn("wizard_remedy_tolerance", wider, a.widerTolerance, wider) }
        return tn("wizard_remedy_repeats", repeats, repeats)
    }

    private func stopText(_ report: WizardReport) -> String {
        switch report.stop {
        case .durationReached: return t("wizard_stop_duration")
        case .trackLimit: return t("wizard_stop_track_limit")
        // Con il BPM spento non c'è nessuna fascia: i messaggi parlano di filtri e ripetizioni.
        case .exhausted: return t((model.lastParameters?.useBPM ?? model.useBPM) ? "wizard_stop_exhausted" : "wizard_stop_exhausted_nobpm")
        case .noFit: return t((model.lastParameters?.useBPM ?? model.useBPM) ? "wizard_stop_no_fit" : "wizard_stop_no_fit_nobpm", formatDuration(max(0, model.lastTarget - report.totalSeconds)))
        case .analysisLimit:
            return report.toAnalyseLeft > 0
                ? tn("wizard_stop_analysis_limit_left", report.toAnalyseLeft, report.toAnalyseLeft)
                : t("wizard_stop_analysis_limit")
        case .timeLimit:
            return report.toAnalyseLeft > 0
                ? tn("wizard_stop_time_limit_left", report.toAnalyseLeft, report.toAnalyseLeft)
                : t("wizard_stop_time_limit")
        case .cancelled: return t("wizard_stop_cancelled")
        }
    }
}

// MARK: - Durata da un profilo PacePro (2.6, passo 6)

/// PacePro attivo nella finestra principale (o richiamato da un profilo): tempo di gara e ritardo iniziale in secondi, nome del profilo.
struct ActivePaceInfo: Equatable {
    var raceSeconds: Double
    var delaySeconds: Double
    var name: String?
    /// Distanza totale nell'unità del profilo («km» o «mi»): serve al passo medio per il suggerimento della cadenza (passo 7).
    var distance: Double = 0
    var unit: String = "km"

    /// Passo medio del PacePro in secondi per km (il passo dei profili in miglia è al miglio); nil senza distanza.
    /// Passo medio del PacePro nell'unità del profilo («km» o «mi»), in secondi; nil senza distanza.
    var avgPaceSecondsPerUnit: Double? {
        guard distance > 0, raceSeconds > 0 else { return nil }
        return raceSeconds / distance
    }

    var avgPaceSecondsPerKm: Double? {
        guard distance > 0, raceSeconds > 0 else { return nil }
        let perUnit = raceSeconds / distance
        return unit == "mi" ? perUnit / 1.609344 : perUnit
    }
}

extension RunnerPreset {
    /// Tempo di gara (somma di distanza × passo per unità, qualunque sia l'unità) e ritardo iniziale in secondi.
    /// nil se il profilo non ha nessuna frazione valida (distanza e passo entrambi compilati e maggiori di zero).
    /// Stessa lettura dei numeri del pannello Running Tool: virgola decimale e passo «m:ss» o solo minuti.
    var plannedSeconds: (race: Double, delay: Double, distance: Double)? {
        func number(_ text: String) -> Double? { Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) }
        func pace(_ text: String) -> Double? {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false)
            if parts.count == 1, let m = Double(parts[0]) { return m * 60 }
            if parts.count == 2, let m = Int(parts[0]), let sec = Int(parts[1]), sec < 60 { return Double(m * 60 + sec) }
            return nil
        }
        var race = 0.0, total = 0.0
        for i in 0..<min(dist.count, self.pace.count) {
            guard let d = number(dist[i]), d > 0, let p = pace(self.pace[i]), p > 0 else { continue }
            race += d * p
            total += d
        }
        guard race > 0 else { return nil }
        return (race, max(0, (number(delay) ?? 0) * 60), total)
    }
}

/// Riga della tendina «Richiama PacePro»: evidenziata al passaggio del mouse nel colore dell'interfaccia.
/// Ascissa della tendina «Max per artista e album» (per allinearle quella della ricerca nella riga Filtri).
private struct WizardFilterColumnKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct WizardDropdownAnchorKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

private struct PaceMenuRow: View {
    let title: String
    /// nil = nessuna colonna della spunta; true/false = colonna presente, spunta sul valore attuale.
    var checked: Bool? = nil
    let action: () -> Void
    @ObservedObject private var settings = AppSettings.shared
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let checked { Image(systemName: "checkmark").font(.caption.weight(.semibold)).opacity(checked ? 1 : 0) }
                Text(title).monospacedDigit().lineLimit(1).truncationMode(.tail)
            }
                .foregroundStyle(hovering ? settings.chromeOnHighlightColor : Color.primary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(hovering ? settings.chromeHighlightColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Riga della lista dei generi: spunta libera, nome e numero di brani; evidenziata al passaggio del mouse.
private struct GenreRow: View {
    let name: String
    let count: Int
    let checked: Bool
    let action: () -> Void
    @ObservedObject private var settings = AppSettings.shared
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                Text(name).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                Text("\(count)").font(.caption.monospacedDigit()).opacity(0.7)
            }
            .foregroundStyle(hovering ? settings.chromeOnHighlightColor : Color.primary)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering ? settings.chromeHighlightColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}


// MARK: - Capsule dei generi (2.6, passo 9)

/// Dispone in una riga le capsule dei generi scelti. I primi `n` elementi sono i generi; i successivi `n` sono le varianti «+1»…«+n»:
/// si mostrano quanti generi ci stanno nella larghezza disponibile e, se non bastano tutti, la capsula «+N» con i restanti.
/// Gli elementi non usati vengono messi fuori dal campo (che ritaglia).
struct GenreCapsuleLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let n = subviews.count / 2
        guard n > 0 else { return }
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        // Il massimo numero di generi `m` che, con l'eventuale «+(n−m)», entra nella larghezza.
        var shown = 0
        for m in stride(from: n, through: 1, by: -1) {
            var w: CGFloat = 0
            for i in 0..<m { w += widths[i] + (i > 0 ? spacing : 0) }
            if m < n { w += spacing + widths[n + (n - m - 1)] }
            if w <= bounds.width { shown = m; break }
        }
        var x = bounds.minX
        var placed = Set<Int>()
        for i in 0..<shown {
            subviews[i].place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            placed.insert(i)
            x += widths[i] + spacing
        }
        if shown < n {
            let index = n + (n - shown - 1)
            subviews[index].place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            placed.insert(index)
        }
        for i in subviews.indices where !placed.contains(i) {
            subviews[i].place(at: CGPoint(x: bounds.minX - 10_000, y: bounds.midY), anchor: .leading, proposal: .zero)
        }
    }
}


// MARK: - Parole chiave a capsule (2.6, passo 9)

/// Campo delle parole chiave: ogni parola (o frase) confermata è una capsula con la × per toglierla; il testo in corso sta in fondo.
/// Si conferma con virgola, Invio, uscendo dal campo, oppure con uno spazio finale seguito da una breve pausa (così una frase
/// come «love sign» resta una capsula sola mentre la si scrive). Backspace sul campo vuoto toglie l'ultima capsula.
/// Se non ci stanno tutte, le più vecchie lasciano il posto a «+N» (l'elenco è nel suggerimento).
private struct KeywordTagField: View {
    @ObservedObject var model: WizardModel
    let placeholder: String
    let help: String
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var settings = AppSettings.shared
    @FocusState private var focused: Bool
    @State private var pendingCommit: Task<Void, Never>?
    /// Monitor dei tasti, attivo solo mentre il campo ha il focus: il campo di testo di macOS consuma Backspace anche quando è vuoto,
    /// per cui `onKeyPress` non lo riceve.
    @State private var keyMonitor: Any?

    /// Pausa dopo lo spazio finale prima di creare la capsula.
    private static let commitDelay: UInt64 = 900_000_000

    private var borderColor: Color { focused ? settings.accentColor : Color.primary.opacity(0.2) }

    private var helpText: String {
        let tags = model.keywordTags
        if tags.isEmpty { return help }
        return tags.joined(separator: ", ") + "\n\n" + help
    }

    // Il corpo è diviso in tre parti: una catena unica di modificatori può far scadere il controllo dei tipi sul compilatore della CI.
    private var fieldContent: some View {
        let tags = model.keywordTags
        return KeywordFieldLayout {
            ForEach(tags.indices, id: \.self) { i in tag(tags[i], index: i) }
            // Varianti «+1»…«+N» (le capsule più vecchie nascoste): il layout mostra solo quella giusta.
            ForEach(tags.indices, id: \.self) { i in
                Text("+\(i + 1)")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.wizardSecondary)
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 7).padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
            }
            TextField(tags.isEmpty ? placeholder : "", text: $model.keywordDraft)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($focused)
                .onSubmit { model.commitKeywordDraft() }
        }
    }

    private var framedField: some View {
        fieldContent
            .padding(.horizontal, 8).padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: 24)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(borderColor, lineWidth: focused ? 2 : 1))
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
            .help(helpText)
    }

    var body: some View {
        framedField
        .onChange(of: model.keywordDraft) { _, text in draftChanged(text) }
        .onChange(of: focused) { _, isFocused in
            if isFocused {
                installKeyMonitor()
            } else {
                removeKeyMonitor()
                pendingCommit?.cancel()
                model.commitKeywordDraft()
            }
        }
        .onDisappear { pendingCommit?.cancel(); removeKeyMonitor() }
    }

    /// Backspace con il campo di testo vuoto: toglie l'ultima capsula.
    private func installKeyMonitor() {
        removeKeyMonitor()
        let model = self.model
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 51,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).isDisjoint(with: [.command, .control, .option]) else { return event }
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard model.keywordDraft.isEmpty, !model.keywordTags.isEmpty else { return false }
                model.removeKeyword(model.keywordTags.count - 1)
                return true
            }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func tag(_ text: String, index: Int) -> some View {
        let tint: Color = Color.keywordScope(artist: model.keywordInArtist).opacity(colorScheme == .dark ? 0.5 : 0.18)
        return HStack(spacing: 3) {
            Text(text).font(.system(size: 11)).lineLimit(1)
            Button { model.removeKeyword(index) } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.wizardSecondary)
            }
            .buttonStyle(.plain)
        }
        .fixedSize()
        .padding(.leading, 7).padding(.trailing, 6).padding(.vertical, 1)
        // Tinta tenue: 18 % in tema chiaro, 50 % in tema scuro (sul fondo scuro il 18 % quasi non si vede).
        .background(Capsule().fill(tint))
    }

    /// Virgola = conferma subito (quello che precede); spazio finale = conferma dopo una breve pausa, se non si continua a scrivere.
    private func draftChanged(_ text: String) {
        pendingCommit?.cancel()
        if text.contains(",") {
            // Le parti complete (prima dell'ultima virgola) diventano capsule, il resto resta in corso.
            let pieces = text.components(separatedBy: ",")
            let rest = pieces.last ?? ""
            model.keywordDraft = pieces.dropLast().joined(separator: ",")
            model.commitKeywordDraft()
            model.keywordDraft = rest
            return
        }
        guard text.hasSuffix(" "), !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        pendingCommit = Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.commitDelay)
            guard !Task.isCancelled, model.keywordDraft == text else { return }
            model.commitKeywordDraft()
        }
    }
}

/// Dispone le capsule delle parole chiave e il campo di testo in una riga. Gli elementi sono: `n` capsule, `n` varianti «+1»…«+n» e,
/// per ultimo, il campo di testo. Si mostrano le capsule più recenti che ci stanno (dopo un eventuale «+N» per le più vecchie) e il
/// campo prende lo spazio che resta (almeno 60 pt). Gli elementi non usati vanno fuori dal campo, che ritaglia.
private struct KeywordFieldLayout: Layout {
    var spacing: CGFloat = 4
    var fieldMinWidth: CGFloat = 60

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let field = subviews.last else { return }
        let n = (subviews.count - 1) / 2
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        // Quante capsule recenti (`m`) ci stanno insieme al «+(n−m)» e al campo.
        var shown = 0
        for m in stride(from: n, through: 0, by: -1) {
            var w = fieldMinWidth
            if m < n { w += widths[n + (n - m - 1)] + spacing }
            for i in (n - m)..<n { w += widths[i] + spacing }
            if w <= bounds.width || m == 0 { shown = m; break }
        }
        var x = bounds.minX
        var placed = Set<Int>()
        if shown < n {
            let index = n + (n - shown - 1)
            subviews[index].place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            placed.insert(index)
            x += widths[index] + spacing
        }
        for i in (n - shown)..<n {
            subviews[i].place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            placed.insert(i)
            x += widths[i] + spacing
        }
        field.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                    proposal: ProposedViewSize(width: max(bounds.maxX - x, 40), height: nil))
        placed.insert(subviews.count - 1)
        for i in subviews.indices where !placed.contains(i) {
            subviews[i].place(at: CGPoint(x: bounds.minX - 10_000, y: bounds.midY), anchor: .leading, proposal: .zero)
        }
    }
}


/// Stesso aspetto dei campi a scelta (tendine): fondo chiaro, angoli arrotondati e bordo sottile, invece del grigio dei campi di testo di sistema.
private struct WizardInputStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .monospacedDigit()
            .foregroundStyle(Color.primary)   // stesso nero delle tendine: nel pannello di vetro il testo dei campi risultava più chiaro
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.2)))
    }
}

private extension View {
    func wizardInputStyle() -> some View { modifier(WizardInputStyle()) }
}

extension Color {
    /// Grigio dei testi secondari del Wizard. Nel pannello di vetro il `.secondary` di sistema risulta più tenue che nella finestra
    /// principale (è una vibrancy sul vetro): qui è un neutro che segue il tema ed è leggibile come il resto dell'interfaccia.
    static let wizardSecondary = Color.primary.opacity(0.65)

    /// Colore delle parole chiave per ambito: verde acqua per il titolo, corallo per l'artista (tinte tenui, usate a bassa opacità).
    static func keywordScope(artist: Bool) -> Color {
        artist ? Color(red: 0.847, green: 0.353, blue: 0.188) : Color(red: 0.114, green: 0.620, blue: 0.459)
    }
}
