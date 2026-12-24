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
import AppKit

// PacePro nella Run Map (2.6): il pannello del Running Tool della finestra principale ridotto alla parte di calcolo e inserimento dati
// (calcolatore distanza / tempo / passo, fino a 12 frazioni, ritardo iniziale, profili salvati). Quello che si scrive vale subito in Run Map:
// il percorso di gara (GPX) diventa una previsione con questo passo e un'attività registrata si confronta con lui. Stesso formato dei profili
// salvati (`RunnerPreset`), quindi i profili si scambiano con il Running Tool. Lo stato è a parte: non tocca quello della Custom Playlist.

@MainActor
final class PaceProState: ObservableObject {
    @Published var dist = [String](repeating: "", count: 12)
    @Published var pace = [String](repeating: "", count: 12)
    /// Minuti tra l'inizio della musica e il via della gara.
    @Published var delay = "0"
    /// «km» o «mi»; iniziale dalla zona del Mac (Impostazioni ▸ Unità del Running Tool).
    @Published var unit: String = AppSettings.shared.resolvedRunningUnit
    @Published var presets: [RunnerPreset] = []
    @Published var activeName: String?
    @Published var calcDist = ""
    @Published var calcTime = ""
    @Published var calcPace = ""
    @Published var savingPreset = false
    @Published var presetName = ""
    /// Vero mentre si applica un profilo: i meccanismi automatici (spostamento nel campo 1) non devono intervenire.
    var applying = false
    private var calcRecent: [Int] = []
    private var calcComputed: (index: Int, text: String)?
    private var calcOwn: [Int: String] = [:]
    private var suggestedDistance: String?
    private struct Conversion { var fromUnit: String, toUnit: String; var fromDist: [String], fromPace: [String]; var toDist: [String], toPace: [String] }
    private var conversion: Conversion?
    private static let kmPerMile = 1.609344

    /// Lunghezza del percorso del GPX aperto in metri (solo previsione di gara; nil con un'attività registrata o senza file): le frazioni che la superano
    /// si segnano in rosso. È un avviso, non blocca nulla.
    @Published var routeMeters: Double?

    /// Frazioni oltre la distanza del percorso: per ogni riga se la sua fine supera il percorso (con 50 m di tolleranza, per gli arrotondamenti del
    /// calcolatore), di quanto si supera in tutto e il percorso, nell'unità del pannello. nil se non si supera.
    var overflow: (rows: [Bool], over: Double, route: Double)? {
        guard let meters = routeMeters, meters > 10 else { return nil }
        let unitMeters = unit == "mi" ? 1609.344 : 1000.0
        let route = meters / unitMeters, tolerance = 50 / unitMeters
        var total = 0.0
        var rows = [Bool](repeating: false, count: dist.count)
        for i in dist.indices {
            guard let d = Self.parseKm(dist[i]), d > 0 else { continue }
            total += d
            rows[i] = total > route + tolerance
        }
        guard total > route + tolerance else { return nil }
        return (rows, total - route, route)
    }

    /// «Adegua»: la prima frazione che supera il percorso prende la distanza che resta dopo le precedenti (fino all'arrivo) e quelle successive si
    /// azzerano (distanza e passo). Se le precedenti arrivano già al traguardo, anche questa si azzera.
    func fitToRoute() {
        guard let o = overflow, let k = o.rows.firstIndex(of: true) else { return }
        var before = 0.0
        for i in 0..<k { if let d = Self.parseKm(dist[i]), d > 0 { before += d } }
        let rest = o.route - before
        if rest > 0.005 {
            dist[k] = Self.distanceText(rest)
        } else {
            dist[k] = ""; pace[k] = ""
        }
        for i in (k + 1)..<dist.count { dist[i] = ""; pace[i] = "" }
    }

    /// Cambia a ogni modifica dei dati (per ricalcolare la previsione).
    var signature: String { (dist + pace + [delay, unit]).joined(separator: "|") }

    /// Il PacePro per Run Map (frazioni in metri e secondi al metro, ritardo in secondi); nil senza frazioni valide.
    var live: RunMapModel.LivePace? {
        let k = unit == "mi" ? Self.kmPerMile * 1000 : 1000.0
        var segments: [(meters: Double, secPerMeter: Double)] = []
        for i in 0..<dist.count {
            guard let d = Self.parseKm(dist[i]), d > 0, let p = Self.parsePace(pace[i]), p > 0 else { continue }
            segments.append((d * k, p / k))
        }
        guard !segments.isEmpty else { return nil }
        return RunMapModel.LivePace(segments: segments, delay: max(0, (Self.parseKm(delay) ?? 0) * 60), distanceUnit: unit == "mi" ? "mi" : "km")
    }

    /// Riga di riepilogo: distanza e tempo della gara secondo le frazioni.
    var summary: String {
        var km = 0.0, sec = 0.0
        for i in 0..<dist.count {
            guard let d = Self.parseKm(dist[i]), d > 0, let p = Self.parsePace(pace[i]), p > 0 else { continue }
            km += d; sec += d * p
        }
        guard km > 0 else { return "" }
        return t("runmap_pacepro_summary", km.formatted(.number.precision(.fractionLength(1))), unit, formatDuration(sec))
    }

    // MARK: Lettura e controllo dei numeri (come nel Running Tool)

    static func parseKm(_ text: String) -> Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }
    static func parsePace(_ text: String) -> Double? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 1, let m = Double(parts[0]) { return m * 60 }
        if parts.count == 2, let m = Int(parts[0]), let sec = Int(parts[1]), sec < 60 { return Double(m * 60 + sec) }
        return nil
    }
    static func parseClock(_ text: String) -> Double? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard let h = Double(parts[0].isEmpty ? "0" : String(parts[0])) else { return nil }
        if parts.count == 1 { return h * 3600 }
        let m = parts[1].isEmpty ? 0 : (Double(parts[1]) ?? 0)
        return h * 3600 + m * 60
    }
    /// Solo cifre e un due punti, al massimo due cifre per i minuti e due per i secondi, secondi da 00 a 59; se non è ammesso resta il valore precedente.
    static func cleanPace(_ text: String, previous: String) -> String {
        let filtered = text.filter { $0.isNumber || $0 == ":" }
        let parts = filtered.split(separator: ":", omittingEmptySubsequences: false)
        var valid = parts.count <= 2 && parts[0].count <= 2
        if valid, parts.count == 2 { valid = parts[1].count <= 2 && (parts[1].isEmpty || (Int(parts[1]) ?? 99) < 60) }
        if valid { return filtered }
        return previous == text ? "" : previous
    }
    /// «6:8» → «6:08», «6:» → «6:00», «7» → «7:00», «:30» → «0:30».
    static func completedPace(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        let m = parts[0].isEmpty ? 0 : (Int(parts[0]) ?? 0)
        let sec = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
        return "\(m):" + String(format: "%02d", min(sec, 59))
    }
    /// Numero decimale (distanza, minuti di attesa): solo cifre e un separatore («,» o «.»).
    static func cleanDecimal(_ text: String, previous: String, maxLength: Int) -> String {
        let filtered = text.filter { $0.isNumber || $0 == "," || $0 == "." }
        if filtered.count <= maxLength, filtered.filter({ $0 == "," || $0 == "." }).count <= 1 { return filtered }
        return previous == text ? "" : String(previous.prefix(maxLength))
    }
    static func distanceText(_ value: Double) -> String {
        for digits in [3, 2, 1, 0] {
            let f = NumberFormatter()
            f.locale = .current
            f.usesGroupingSeparator = false
            f.minimumFractionDigits = 0
            f.maximumFractionDigits = digits
            if let text = f.string(from: NSNumber(value: value)), text.count <= 6 { return text }
        }
        return String(Int(value.rounded()))
    }
    private static func minSec(_ seconds: Int) -> String { "\(seconds / 60):" + String(format: "%02d", seconds % 60) }

    func completePaceFields(except editing: Int? = nil) {
        var done = pace
        for j in done.indices where j != editing { done[j] = Self.completedPace(done[j]) }
        if done != pace { pace = done }
    }

    /// Le frazioni compilate salgono in ordine, senza righe vuote in mezzo.
    static func compactedRows(_ dist: [String], _ pace: [String]) -> ([String], [String]) {
        let rows = dist.indices.compactMap { i -> (String, String)? in dist[i].isEmpty && pace[i].isEmpty ? nil : (dist[i], pace[i]) }
        let n = dist.count
        return (rows.map(\.0) + Array(repeating: "", count: n - rows.count), rows.map(\.1) + Array(repeating: "", count: n - rows.count))
    }
    func compactRows() {
        let (d, p) = Self.compactedRows(dist, pace)
        if d != dist { dist = d }
        if p != pace { pace = p }
    }

    // MARK: Da e verso Run Map

    /// Il PacePro arrivato dalla Custom (frazioni in metri) diventa le righe del pannello.
    func load(from live: RunMapModel.LivePace) {
        let k = live.distanceUnit == "mi" ? Self.kmPerMile * 1000 : 1000.0
        applying = true
        unit = live.distanceUnit
        var d = [String](repeating: "", count: 12), p = [String](repeating: "", count: 12)
        for (i, s) in live.segments.prefix(12).enumerated() {
            d[i] = Self.distanceText(s.meters / k)
            p[i] = Self.minSec(Int((s.secPerMeter * k).rounded()))
        }
        dist = d; pace = p
        delay = Self.distanceText(live.delay / 60)
        activeName = nil
        calcDist = ""; calcTime = ""; calcPace = ""
        calcRecent = []; calcComputed = nil; calcOwn = [:]
        endApplying()
    }

    func clearAll() {
        dist = [String](repeating: "", count: 12)
        pace = [String](repeating: "", count: 12)
        delay = "0"
        activeName = nil
        clearCalc()
    }

    private func endApplying() { Task { try? await Task.sleep(nanoseconds: 400_000_000); applying = false } }

    // MARK: Calcolatore

    private func calcValue(_ i: Int) -> Double? {
        let v: Double?
        switch i {
        case 0: v = Self.parseKm(calcDist)
        case 1: v = Self.parseClock(calcTime)
        default: v = Self.parsePace(calcPace)
        }
        if let v, v > 0 { return v }
        return nil
    }
    private func setCalc(_ i: Int, _ text: String) {
        calcOwn[i] = text
        switch i {
        case 0: calcDist = text
        case 1: calcTime = text
        default: calcPace = text
        }
    }
    /// Un campo del calcolatore è cambiato: con due valori validi (i due modificati per ultimi) si ricalcola il terzo.
    func calcEdited(_ i: Int) {
        let text = [calcDist, calcTime, calcPace][i]
        if calcOwn[i] == text { calcOwn[i] = nil; return }
        calcOwn[i] = nil
        if calcComputed?.index == i { calcComputed = nil }
        calcRecent.removeAll { $0 == i }
        if text.isEmpty {
            if let c = calcComputed { calcComputed = nil; setCalc(c.index, "") }
            return
        }
        calcRecent = Array(([i] + calcRecent).prefix(2))
        guard calcRecent.count == 2, calcValue(calcRecent[0]) != nil, calcValue(calcRecent[1]) != nil else { return }
        let target = 3 - calcRecent[0] - calcRecent[1]
        let d = calcValue(0), T = calcValue(1), p = calcValue(2)
        var result: String?
        switch target {
        case 0: if let T, let p { result = Self.distanceText(T / p) }
        case 1:
            if let d, let p {
                let minutes = Int((d * p / 60).rounded())
                result = "\(minutes / 60):" + String(format: "%02d", minutes % 60)
            }
        default:
            if let d, let T { result = Self.minSec(Int((T / d).rounded())) }
        }
        guard let result else { return }
        calcComputed = (target, result)
        setCalc(target, result)
    }
    var canCopyCalc: Bool { (Self.parseKm(calcDist).map { $0 > 0 } ?? false) && (Self.parsePace(calcPace).map { $0 > 0 } ?? false) }
    /// Copia distanza e passo del calcolatore nel campo 1.
    /// Se la distanza è quella del percorso del GPX (suggerita e non toccata) il campo 1 è già tutta la gara: le frazioni 2–12 si azzerano, altrimenti
    /// la distanza del percorso si sommerebbe a quelle di un PacePro precedente. Con una distanza scritta dall'utente le altre righe restano.
    func copyCalcToFirstRow() {
        guard canCopyCalc else { return }
        let wholeRoute = suggestedDistance != nil && calcDist == suggestedDistance
        dist[0] = calcDist
        pace[0] = Self.completedPace(calcPace)
        if wholeRoute {
            for i in 1..<dist.count { dist[i] = ""; pace[i] = "" }
        }
    }
    /// Aiuto all'utente: la lunghezza del percorso del GPX va nel campo distanza del calcolatore (se è vuoto). Conta come un valore appena scritto, così
    /// scrivendo il passo il calcolatore dà il tempo di gara; poi sta all'utente usarlo o compilare le frazioni a mano.
    func suggestCalcDistance(_ value: Double) {
        // Un valore suggerito per un altro file e non toccato si sostituisce; uno scritto dall'utente no.
        guard calcDist.isEmpty || calcDist == suggestedDistance, value > 0 else { return }
        let text = Self.distanceText(value)
        suggestedDistance = text
        setCalc(0, text)
        calcRecent = [0]
        calcComputed = nil
    }
    func clearCalc() {
        calcOwn = [:]; calcComputed = nil; calcRecent = []
        calcDist = ""; calcTime = ""; calcPace = ""
    }

    // MARK: Unità

    /// Cambio di unità dal selettore: converte i valori già scritti (distanza ÷ 1,609344 in miglia, passo × 1,609344); tornando indietro senza toccarli
    /// si rimettono gli originali.
    func setUnit(_ new: String) {
        let old = unit
        guard old != new else { return }
        let toMiles = old == "km" && new == "mi"
        if let d = Self.parseKm(calcDist), d > 0 {
            let text = Self.distanceText(toMiles ? d / Self.kmPerMile : d * Self.kmPerMile)
            setCalc(0, text)
            if calcComputed?.index == 0 { calcComputed = (0, text) }
        }
        if let p = Self.parsePace(calcPace), p > 0 {
            let text = Self.minSec(Int((toMiles ? p * Self.kmPerMile : p / Self.kmPerMile).rounded()))
            setCalc(2, text)
            if calcComputed?.index == 2 { calcComputed = (2, text) }
        }
        unit = new
        if let b = conversion, b.fromUnit == new, b.toUnit == old, b.toDist == dist, b.toPace == pace {
            dist = b.fromDist; pace = b.fromPace; conversion = nil
            return
        }
        let oldDist = dist, oldPace = pace
        let newDist = oldDist.map { text -> String in
            guard let d = Self.parseKm(text), d > 0 else { return text }
            return Self.distanceText(toMiles ? d / Self.kmPerMile : d * Self.kmPerMile)
        }
        let newPace = oldPace.map { text -> String in
            guard let p = Self.parsePace(text), p > 0 else { return text }
            return Self.minSec(Int((toMiles ? p * Self.kmPerMile : p / Self.kmPerMile).rounded()))
        }
        dist = newDist; pace = newPace
        conversion = Conversion(fromUnit: old, toUnit: new, fromDist: oldDist, fromPace: oldPace, toDist: newDist, toPace: newPace)
    }

    // MARK: Profili salvati

    func loadPresets() { presets = RunnerPresetStore.load() }

    /// Salva con il nome scritto (stesso nome = sostituisce, conservando gli altri settaggi del profilo: sequenza, interruttori della Custom).
    func commitPreset() {
        let name = presetName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        loadPresets()
        let (d, p) = Self.compactedRows(dist, pace.map { Self.completedPace($0) })
        let existing = presets.firstIndex { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        var preset = RunnerPreset(name: name, sequence: existing.map { presets[$0].sequence } ?? [String](repeating: "", count: 6),
                                  showMid: existing.map { presets[$0].showMid } ?? false,
                                  rolling: existing.map { presets[$0].rolling } ?? true, showKm: existing.map { presets[$0].showKm } ?? true,
                                  dist: d, pace: p, delay: delay, unit: unit)
        if let existing { preset.id = presets[existing].id; presets[existing] = preset } else { presets.append(preset) }
        RunnerPresetStore.save(presets)
        activeName = presets.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.name ?? name
        savingPreset = false
    }

    func applyPreset(_ p: RunnerPreset) {
        applying = true
        activeName = p.name
        func padded(_ a: [String]) -> [String] { Array((a + Array(repeating: "", count: 12)).prefix(12)) }
        dist = padded(p.dist)
        pace = padded(p.pace)
        delay = p.delay
        unit = p.unit ?? "km"
        conversion = nil
        endApplying()
    }

    func deletePreset(_ p: RunnerPreset) {
        presets.removeAll { $0.id == p.id }
        if activeName == p.name { activeName = nil }
        RunnerPresetStore.save(presets)
    }
}

/// Il pannello: titolo con i profili salvati, calcolatore, frazioni, ritardo iniziale.
struct PaceProPanel: View {
    @ObservedObject var state: PaceProState
    /// 0…11 = passo n. 1…12; 100…111 = distanza; 200 = ritardo.
    @FocusState private var focused: Int?
    private var pendingIndex: Int? { focused.flatMap { $0 < 100 ? $0 : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(state.activeName.map { t("custom_sequence_title") + " – " + $0 } ?? t("custom_sequence_title"))
                    .font(.headline).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                presetControls
            }
            ZStack {
                HStack(alignment: .center, spacing: 8) {
                    Text(t("custom_pace_title")).font(.headline)
                    Spacer(minLength: 4)
                    Picker("", selection: Binding(get: { state.unit }, set: { state.setUnit($0) })) {
                        Text("km").tag("km")
                        Text("mi").tag("mi")
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                    .help(t("custom_pace_unit_help"))
                }
                calculator
            }
            .padding(.top, 12)   // aria tra il titolo e la scritta «Calcolatore passo», che sporge sopra i tre campi
            Text(t(state.unit == "mi" ? "custom_pace_hint_mi" : "custom_pace_hint")).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // 4 righe da 3 frazioni: il tasto Tab segue l'ordine di lettura (distanza 1, passo 1, distanza 2…).
            VStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { row in
                    HStack(spacing: 10) { ForEach(0..<3, id: \.self) { col in cell(row * 3 + col) } }
                }
            }
            HStack(spacing: 6) {
                Text(t("custom_pace_delay")).font(.caption)
                TextField("0", text: $state.delay)
                    .focused($focused, equals: 200)
                    .multilineTextAlignment(.center)
                    .font(.caption.monospacedDigit()).controlSize(.small)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 46)
                Spacer()
                if state.overflow != nil {
                    Button(t("runmap_pacepro_fit")) { state.fitToRoute() }
                        .controlSize(.small).font(.caption)   // piccolo, in tono con i campi del pannello
                        .help(t("runmap_pacepro_fit_help"))
                }
                Button(t("custom_pace_clear")) { state.clearAll() }
                    .controlSize(.small).font(.caption)
                    .disabled(state.live == nil && state.delay == "0" && state.calcDist.isEmpty && state.calcTime.isEmpty && state.calcPace.isEmpty
                              && state.dist.allSatisfy(\.isEmpty) && state.pace.allSatisfy(\.isEmpty))
            }
            // Altezza fissa (una riga, anche vuota): se il pannello cambiasse altezza mentre si scrive, macOS lo riposizionerebbe.
            let over = state.overflow
            Text(over.map { t("runmap_pacepro_over", PaceProState.distanceText($0.over), state.unit, PaceProState.distanceText($0.route), state.unit) }
                 ?? (state.summary.isEmpty ? " " : state.summary))
                .font(.caption).foregroundStyle(over == nil ? Color.secondary : Color.red)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 15, maxHeight: 15, alignment: .topLeading)
        }
        .padding(14)
        .frame(width: 450)
        .onChange(of: state.dist) { old, new in
            let cleaned = new.indices.map { PaceProState.cleanDecimal(new[$0], previous: $0 < old.count ? old[$0] : "", maxLength: 6) }
            if cleaned != new { state.dist = cleaned; return }
            if state.applying { state.completePaceFields(); return }
            // Primo valore scritto in un campo che non è il primo: sale nel campo 1 e il cursore lo segue.
            if old.allSatisfy(\.isEmpty), let e = new.firstIndex(where: { !$0.isEmpty }), e != 0 {
                var moved = new; moved[0] = new[e]; moved[e] = ""
                state.dist = moved
                Self.focusFirstField(placeholder: state.unit)
            }
            state.completePaceFields(except: pendingIndex)
        }
        .onChange(of: state.pace) { old, new in
            let cleaned = new.indices.map { PaceProState.cleanPace(new[$0], previous: $0 < old.count ? old[$0] : "") }
            if cleaned != new { state.pace = cleaned; return }
            if old.allSatisfy(\.isEmpty), let e = new.firstIndex(where: { !$0.isEmpty }), e != 0 {
                var moved = new; moved[0] = new[e]; moved[e] = ""
                state.pace = moved
                Self.focusFirstField(placeholder: "m:ss")
                return
            }
            let edited = new.indices.first { $0 < old.count && new[$0] != old[$0] }
            if let edited { state.completePaceFields(except: edited) }
        }
        .onChange(of: state.delay) { old, new in
            let cleaned = PaceProState.cleanDecimal(new, previous: old, maxLength: 4)
            if cleaned != new { state.delay = cleaned }
        }
        .onChange(of: state.calcDist) { old, new in
            let c = PaceProState.cleanDecimal(new, previous: old, maxLength: 6)
            if c != new { state.calcDist = c } else { state.calcEdited(0) }
        }
        .onChange(of: state.calcTime) { old, new in
            let c = PaceProState.cleanPace(new, previous: old)
            if c != new { state.calcTime = c } else { state.calcEdited(1) }
        }
        .onChange(of: state.calcPace) { old, new in
            let c = PaceProState.cleanPace(new, previous: old)
            if c != new { state.calcPace = c } else { state.calcEdited(2) }
        }
        .onChange(of: focused) { _, new in state.completePaceFields(except: new.flatMap { $0 < 100 ? $0 : nil }) }
        .onAppear {
            state.loadPresets()
            if let n = state.activeName, !state.presets.contains(where: { $0.name == n }) { state.activeName = nil }
        }
        .onDisappear {
            state.completePaceFields()
            state.compactRows()
        }
    }

    // MARK: Parti

    /// Menù «Salvati» (salva, richiama, elimina) oppure, durante il salvataggio, il campo del nome con ✓ e ✕.
    @ViewBuilder private var presetControls: some View {
        if state.savingPreset {
            HStack(spacing: 6) {
                TextField(t("preset_name"), text: $state.presetName)
                    .textFieldStyle(.roundedBorder).frame(width: 150)
                    .onSubmit { state.commitPreset() }
                    .onChange(of: state.presetName) { _, new in if new.count > 30 { state.presetName = String(new.prefix(30)) } }
                Button { state.commitPreset() } label: { Image(systemName: "checkmark") }
                    .help(t("preset_confirm"))
                    .disabled(state.presetName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button { state.savingPreset = false } label: { Image(systemName: "xmark") }
                    .help(t("preset_cancel"))
            }
        } else {
            Menu {
                Button(t("preset_save")) { state.presetName = state.activeName ?? ""; state.savingPreset = true }
                if !state.presets.isEmpty {
                    Divider()
                    ForEach(state.presets) { preset in Button(preset.name) { state.applyPreset(preset) } }
                    Divider()
                    Menu(t("preset_delete")) {
                        ForEach(state.presets) { preset in Button(preset.name, role: .destructive) { state.deletePreset(preset) } }
                    }
                }
            } label: {
                Label(t("preset_menu"), systemImage: "bookmark")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(t("runmap_preset_menu_help"))
        }
    }

    /// Tre campi stretti (distanza, tempo, passo) e il pulsante che copia distanza e passo nel campo 1; al centro esatto del pannello.
    private var calculator: some View {
        HStack(spacing: 2) {
            calcField(placeholder: state.unit, text: $state.calcDist, width: 58)
            calcField(placeholder: "hh:mm", text: $state.calcTime, width: 46)
            calcField(placeholder: "m:ss", text: $state.calcPace, width: 53)
        }
        .overlay(alignment: .top) {
            Text(t("calc_title")).font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize().offset(y: -15).allowsHitTesting(false)
        }
        .overlay(alignment: .trailing) {
            Button { state.copyCalcToFirstRow() } label: { Image(systemName: "doc.on.clipboard") }
                .buttonStyle(.plain)
                .foregroundStyle(state.canCopyCalc ? Color.accentColor : Color.secondary.opacity(0.5))
                .alignmentGuide(.trailing) { d in d[.leading] - 8 }
                .disabled(!state.canCopyCalc)
                .help(t("calc_copy_help"))
        }
        .help(t("calc_help"))
    }

    private func calcField(placeholder: String, text: Binding<String>, width: CGFloat) -> some View {
        TextField(placeholder, text: text)
            .font(.caption.monospacedDigit()).controlSize(.small)
            .multilineTextAlignment(.center)
            .textFieldStyle(.roundedBorder)
            .frame(width: width)
    }

    private func cell(_ i: Int) -> some View {
        HStack(spacing: 4) {
            Text("\(i + 1)").font(.caption).foregroundStyle(.secondary).frame(width: 16, alignment: .trailing)
            let beyond = state.overflow?.rows[i] ?? false   // frazione oltre la fine del percorso: in rosso, si può comunque scrivere
            TextField(state.unit, text: $state.dist[i])
                .focused($focused, equals: 100 + i)
                .multilineTextAlignment(.center)
                .font(.caption.monospacedDigit()).controlSize(.small)
                .textFieldStyle(.roundedBorder)
                .foregroundStyle(beyond ? Color.red : Color.primary)
                .frame(width: 56)
            TextField("m:ss", text: $state.pace[i])
                .multilineTextAlignment(.center)
                .font(.caption.monospacedDigit()).controlSize(.small)
                .focused($focused, equals: i)
                .textFieldStyle(.roundedBorder)
                .foregroundStyle(beyond ? Color.red : Color.primary)
                .frame(width: 50)
        }
    }

    /// Mette il cursore nel primo campo delle frazioni con quel segnaposto («km», «mi» o «m:ss»), in alto a sinistra. Con AppKit perché dentro un
    /// popover il focus di SwiftUI non cambia il campo che ha davvero il cursore; i campi si riconoscono per segnaposto e larghezza (56 e 50 pt).
    private static func focusFirstField(placeholder: String, attempt: Int = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0.05 : 0.15)) {
            let width: CGFloat = placeholder == "m:ss" ? 50 : 56
            var best: (win: NSWindow, field: NSTextField)?
            var wins: [NSWindow] = []
            for w in NSApp.windows { wins.append(w); wins.append(contentsOf: w.childWindows ?? []) }
            for win in wins {
                guard win.isVisible, let root = win.contentView else { continue }
                var all: [NSTextField] = []
                func walk(_ v: NSView) {
                    if let f = v as? NSTextField, f.isEditable { all.append(f) }
                    v.subviews.forEach(walk)
                }
                walk(root)
                var found = all.filter { $0.placeholderString == placeholder && abs($0.bounds.width - width) < 1.5 }
                if found.isEmpty { found = all.filter { abs($0.bounds.width - width) < 1.5 } }
                let top = found.min {
                    let a = $0.convert($0.bounds, to: nil), b = $1.convert($1.bounds, to: nil)
                    if abs(a.maxY - b.maxY) > 4 { return a.maxY > b.maxY }
                    return a.minX < b.minX
                }
                if let top, found.count > 1 || best == nil { best = (win, top) }
            }
            guard let best else { return }
            if best.win.makeFirstResponder(best.field) {
                best.field.currentEditor()?.selectedRange = NSRange(location: (best.field.stringValue as NSString).length, length: 0)
            } else if attempt == 0 {
                focusFirstField(placeholder: placeholder, attempt: 1)
            }
        }
    }
}
