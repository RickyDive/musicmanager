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
import Combine
import AVFoundation
import CoreLocation
import MapKit
import CoreText
import UniformTypeIdentifiers

// Run Map (2.6, versione 1): la traccia GPS di un'attività FIT (esportata dall'utente da Garmin Connect con «Esporta originale») disegnata
// su uno sfondo neutro, con un cursore del tempo. Tutto in locale, nessuna rete; le coordinate restano in memoria e non vanno in log né
// in file. Il file scelto non viene copiato né salvato.

/// Carattere Rajdhani Tabular Medium (derivato da Rajdhani, licenza SIL OFL 1.1; cifre a larghezza fissa) incluso nell'app, solo per il quadrante dei dati di Run Map: registrato una volta sola.
/// Se il file mancasse, si ripiega sul carattere di sistema.
private enum DialFont {
    static let registered: Bool = {
        guard let url = Bundle.main.url(forResource: "RajdhaniTabular-Medium", withExtension: "ttf")
                ?? Bundle.main.url(forResource: "RajdhaniTabular-Medium", withExtension: "ttf", subdirectory: "Fonts") else { return false }
        var error: Unmanaged<CFError>?
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
    }()
    static func font(_ size: CGFloat) -> Font {
        registered ? .custom("RajdhaniTabular-Medium", size: size) : .system(size: size, weight: .medium)
    }
}

@MainActor
final class RunMapModel: ObservableObject {
    static let shared = RunMapModel()

    private init() {
        // Il pannello PacePro è un oggetto a parte: ogni sua modifica aggiorna questa vista e, dopo una pausa, ricalcola la previsione.
        paceCancel = pacePro.objectWillChange.sink { [weak self] _ in
            MainActor.assumeIsolated { self?.objectWillChange.send(); self?.paceProChanged() }
        }
    }

    /// Un punto della traccia (solo registrazioni con coordinate). `t` = secondi dal primo punto (orologio da muro).
    struct Point {
        var t: Double
        var distance: Double?
        var speed: Double?
        var heartRate: Int?
        var cadence: Int?
        var elevation: Double? = nil
        var grade: Double? = nil
    }

    /// Punto di interesse di un percorso GPX (rifornimento, vetta…), con la posizione anche sullo sfondo semplificato.
    struct Waypoint: Sendable {
        var name: String
        var lat: Double
        var lon: Double
        var unit: CGPoint
    }

    struct Loaded: Sendable {
        var start: Date?
        var sport: Int?
        var subSport: Int?
        var times: [Double]
        var distances: [Double?]
        var speeds: [Double?]
        var heartRates: [Int?]
        var cadences: [Int?]
        var lats: [Double]
        var lons: [Double]
        var unit: [CGPoint]        // posizioni normalizzate (0…1 sul lato maggiore)
        var extent: CGSize         // dimensioni del riquadro della traccia, lato maggiore = 1
        // Solo per le previsioni su un percorso GPX
        var elevations: [Double?] = []
        var grades: [Double?] = []
        var waypoints: [Waypoint] = []
        var isPlan = false
        var title: String? = nil
        var ascent: Double? = nil
        var descent: Double? = nil
        var routeMeters = 0.0
        var paceMeters = 0.0
        // Dispositivo e sensori del file FIT («file_id», «device_info»)
        var fileId: FITDevice? = nil
        var devices: [FITDevice] = []
        var utcOffset: Int? = nil
    }

    /// Di che attività si tratta quando un FIT è un'attività ma non ha la traccia GPS (nuoto in piscina, tapis roulant, allenamento al chiuso…).
    struct FailedActivity: Sendable, Equatable {
        var sport: Int?
        var subSport: Int?
        var distance: Double?   // metri
        var timer: Double?      // secondi
    }

    /// Perché un file non si può mostrare: non leggibile (`invalid`), con estensione .fit ma che contiene un GPX (`wrongFormat`), FIT che non è un'attività (`notActivity`: riepilogo, configurazione, allenamento…),
    /// attività senza GPS (`noGPSActivity`), GPX senza un percorso utilizzabile (`noGPS`), previsione senza profilo PacePro (`noPace`).
    enum Failure: Error, Sendable, Equatable { case invalid, noGPS, noPace, notActivity, noGPSActivity(FailedActivity), wrongFormat(String) }

    @Published var fileName = ""
    @Published var start: Date?
    @Published var sport: Int?
    @Published var subSport: Int?
    /// Il file non dice che attività è (GPX o TCX «Other», o un percorso di gara): il tipo è dedotto dai dati e si può cambiare a mano (menu nelle opzioni).
    /// In una previsione conta solo strada o trail: cambia il quadrante (con o senza quota e pendenza).
    @Published var sportGuessed = false
    /// Scelta a mano: «auto» (dedotto), «run», «trail», «walk», «hike», «bike».
    @Published var sportChoice = "auto"
    /// Previsione su un percorso GPX: i tempi vengono da un profilo PacePro salvato, non dal file.
    @Published var isPlan = false
    @Published var planTitle: String?
    /// Dispositivo che ha creato il file FIT e dispositivi di «device_info» (orologio e sensori collegati); vuoti per un GPX.
    @Published var fileId: FITDevice?
    @Published var devices: [FITDevice] = []
    /// Fuso dell'attività (secondi dall'UTC) per l'ora del giorno del quadrante; nil = quello del Mac.
    var utcOffset: Int?
    /// Nomi dei prodotti Garmin dai codici (dall'elenco del Connect IQ Store, vedi `DeviceImageService.productNames`); si riempie dopo la lettura.
    @Published var productNames: [Int: String] = [:]
    @Published var waypoints: [Waypoint] = []
    @Published var ascent: Double?
    @Published var descent: Double?
    @Published var routeMeters = 0.0
    @Published var paceMeters = 0.0
    /// Profili PacePro salvati che si possono usare (almeno una frazione valida) e quello scelto.
    @Published var presets: [RunnerPreset] = []
    @Published var presetID: UUID?
    private var gpxFile: GPXFile?
    /// PacePro della Custom (finestra aperta dalla barra del runner): al posto dei profili salvati, frazioni in metri e secondi al metro e ritardo in secondi.
    struct LivePace {
        var segments: [(meters: Double, secPerMeter: Double)]
        var delay: Double
        var distanceUnit: String = "km"   // «km» o «mi», come nel PacePro della Custom
    }
    @Published var livePace: LivePace?
    /// Aperto dalla Custom Playlist (doppio clic sulla barra del runner): solo allora un'attività registrata si confronta con il PacePro del runner.
    @Published var openedFromCustom = false
    /// Un file registrato da un dispositivo (passo, cadenza, frequenza cardiaca) è un'attività già fatta: il PacePro non serve, salvo il confronto
    /// con quello della Custom. Mentre il file si legge, o senza file, il pulsante resta attivo.
    var paceProAvailable: Bool { !(hasTrack && !isPlan && !openedFromCustom) }
    /// PacePro del pannello «Running Tool» di Run Map (stesso formato dei profili salvati): quello che si scrive vale subito.
    let pacePro = PaceProState()
    private var paceTask: Task<Void, Never>?
    private var paceCancel: AnyCancellable?
    /// Firma dei dati del pannello già messi in uso: se non cambia, non si ricalcola niente (la calcolatrice o i profili salvati non contano).
    private var appliedSignature = ""
    /// Previsione già calcolata il cui PacePro è stato azzerato: la traccia resta, ma senza passo non si può riprodurre (la riga «Profilo PacePro» lo segnala).
    @Published var planNeedsPace = false
    /// Distanza raggiunta quando il PacePro è stato azzerato: con il nuovo passo si riprende da lì.
    private var pausedDistance: Double?
    /// Lunghezza del percorso del GPX aperto in metri (nil per un'attività registrata).
    private var gpxMeters: Double? { didSet { pacePro.routeMeters = gpxMeters } }   // il pannello PacePro segna in rosso le frazioni oltre il percorso

    /// Senza PacePro la distanza si conosce già dal file: va nel calcolatore del pannello, in aiuto a chi compila.
    private func suggestRouteDistance() {
        guard let meters = gpxMeters, meters > 10 else { return }
        pacePro.suggestCalcDistance(meters / (pacePro.unit == "mi" ? 1609.344 : 1000))
    }
    /// Chilometro (o miglio) completato lungo la traccia: capsula sulla mappa; `delta` = anticipo (positivo) o ritardo (negativo) sul PacePro, in secondi.
    struct KmMarker { var n: Int; var coordinate: CLLocationCoordinate2D; var canvas: CGPoint; var delta: Double? }
    @Published var kmMarkers: [KmMarker] = []
    /// Unità di Run Map: quella del PacePro in uso (della Custom o del profilo scelto), altrimenti quella delle Impostazioni.
    var distUnit: String {
        if let live = livePace { return live.distanceUnit }
        if planNeedsPace { return pacePro.unit == "mi" ? "mi" : "km" }
        if isPlan, let u = presets.first(where: { $0.id == presetID })?.unit { return u == "mi" ? "mi" : "km" }
        return AppSettings.shared.resolvedRunningUnit
    }
    var unitMeters: Double { distUnit == "mi" ? 1609.344 : 1000 }
    func formatDistance(_ meters: Double) -> String { String(format: "%.2f", meters / unitMeters) + " " + distUnit }

    /// Ricalcola le capsule dei km: una per ogni unità intera, nel punto in cui la traccia la raggiunge.
    func rebuildKmMarkers() {
        guard hasTrack, coordinates.count == points.count, unit.count == points.count, let total = totalDistance else { kmMarkers = []; return }
        var out: [KmMarker] = []
        var n = 1, i = 0
        while Double(n) * unitMeters <= total, n <= 500 {
            let target = Double(n) * unitMeters
            while i < points.count, (points[i].distance ?? -1) < target { i += 1 }
            if i >= points.count { break }
            var delta: Double?
            if livePace != nil, !isPlan, let planned = planSeconds(atMeters: target) { delta = planned - points[i].t }
            out.append(KmMarker(n: n, coordinate: coordinates[i], canvas: unit[i], delta: delta))
            n += 1
        }
        kmMarkers = out
    }
    private struct Launch { var playlistSeconds: Double; var live: LivePace }
    /// Apertura dalla Custom in corso: finito di leggere il file, si parte dal punto in cui era la Custom.
    private var pendingLaunch: Launch?
    /// Finestra aperta dalla Custom: alla chiusura la Custom riprende (dal punto raggiunto qui) e la musica torna al suo lettore.
    private var returnToCustom = false
    private var launchPlaylistSeconds = 0.0
    private static let lastFileKey = "runmap_last_file"
    /// Località di partenza (solo con la mappa di Apple accesa): si cerca una volta per file.
    @Published var place: String?
    @Published var points: [Point] = []
    @Published var unit: [CGPoint] = []
    /// Coordinate per la mappa di Apple (solo in memoria) e versione alleggerita della linea.
    private(set) var coordinates: [CLLocationCoordinate2D] = []
    private(set) var mapLine: [CLLocationCoordinate2D] = []
    private(set) var mapRect = MKMapRect.world
    @Published var extent = CGSize(width: 1, height: 1)
    @Published var isLoading = false
    @Published var failure: Failure?
    /// Richiesta dal menu File ▸ «Apri attività dal dispositivo…»: la vista, appena c'è, apre l'elenco delle attività dell'orologio.
    @Published var wantsDeviceList = false

    /// Prepara l'apertura dal dispositivo: senza una traccia in vista si toglie un eventuale messaggio rimasto (es. «serve un PacePro» di un
    /// percorso GPX precedente), così il pannello è quello neutro; con una traccia già aperta resta com'è e l'elenco si apre sopra.
    func requestDeviceList() {
        if !hasTrack && !isLoading { failure = nil }
        wantsDeviceList = true
    }
    @Published var position: Double = 0
    @Published var isPlaying = false
    @Published var playSpeed: Double = 60

    /// Un brano della playlist abbinata (solo brani con durata nota).
    struct Song: Sendable {
        var title: String
        var artist: String
        var duration: Double
        /// File da suonare a ×1; nil se il brano non è riproducibile (solo in streaming, protetto o sul dispositivo).
        var url: URL? = nil
        /// Brano segnato come PowerSong: nella riga del brano in ascolto il simbolo è il manubrio al posto della nota.
        var isPowerSong = false
    }

    /// Playlist abbinata (stima): ordine della playlist e durata dei brani, con partenza della musica = inizio dell'attività + `offset`.
    @Published var sourceID: String?
    @Published var sourceName = ""
    @Published var songs: [Song] = []
    @Published var offset: Double = 0
    /// Istante di inizio di ogni brano, in secondi dall'inizio della musica (somma delle durate precedenti).
    private(set) var songStarts: [Double] = []
    private(set) var songsTotal: Double = 0

    private var timer: Timer?
    private var lastTick: TimeInterval = 0
    /// Aggiornamenti al secondo del cursore: 30 normalmente, 60 quando la mappa scorre sotto il pallino (zoom stretto, senza inseguimento), dove
    /// a 30 lo scorrimento si vede a scatti. Si cambia al volo senza perdere la posizione (l'avanzamento è sul tempo reale).
    private(set) var tickRate: Double = 30

    func setTickRate(_ rate: Double) {
        guard rate != tickRate else { return }
        tickRate = rate
        if isPlaying { startTimer() }
    }

    // MARK: Musica a ×1
    /// 0 = spenta, 1 = suona, 2 = il brano di questo istante non è riproducibile.
    @Published private(set) var musicState = 0
    private var musicPlayer: AVPlayer?
    private var musicURL: URL?
    private var lastMusicSeek: TimeInterval = 0

    private func setMusicState(_ value: Int) {
        if musicState != value { musicState = value }
    }

    /// A ×1, con una playlist abbinata, suona il brano giusto dal punto giusto (posizione − scostamento − inizio del brano). Si richiama a ogni passo
    /// del timer: avvia il brano quando cambia, e si riallinea con un salto se lo scarto supera 1 s (spostamento del cursore, brano precedente).
    private func syncMusic() {
        guard isPlaying, playSpeed == 1, let i = songIndex(at: position) else { pauseMusic(); return }
        guard let url = songs[i].url else { pauseMusic(); setMusicState(2); return }
        let within = position - offset - songStarts[i]
        let now = ProcessInfo.processInfo.systemUptime
        if musicPlayer == nil { musicPlayer = AVPlayer() }
        guard let player = musicPlayer else { return }
        if musicURL != url || player.currentItem == nil {
            // Un solo lettore alla volta: si ferma quello del mini player.
            MenuState.shared.vm?.player.stop()
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            player.seek(to: CMTime(seconds: max(within, 0), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            player.play()
            musicURL = url
            lastMusicSeek = now
            setMusicState(1)
            return
        }
        if player.currentItem?.status == .failed { setMusicState(2); return }
        if now - lastMusicSeek > 1.5 {
            let current = player.currentTime().seconds
            if current.isFinite, abs(current - within) > 1.0 {
                player.seek(to: CMTime(seconds: max(within, 0), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                lastMusicSeek = now
            }
        }
        if player.timeControlStatus == .paused { player.play() }
        setMusicState(1)
    }

    private func pauseMusic() {
        musicPlayer?.pause()
        setMusicState(0)
    }

    var hasTrack: Bool { points.count >= 2 }
    var duration: Double { points.last?.t ?? 0 }
    var totalDistance: Double? { points.last?.distance }

    /// Cadenza in passi/min: nel file è «per un piede» (corsa e camminata): si raddoppia.
    var cadenceFactor: Int { (sport == 1 || sport == 11) ? 2 : 1 }

    /// Finestra di scelta del file dal Mac; restituisce vero se si è scelto un file (e ha avviato la lettura).
    static func chooseAndLoad() -> Bool {
        guard let url = chooseFile() else { return false }
        shared.load(url: url)
        return true
    }

    private static func chooseFile() -> URL? {
        let panel = NSOpenPanel()
        panel.title = t("runmap_open_title")
        panel.message = t("runmap_open_message")
        panel.prompt = t("runmap_open_prompt")
        panel.allowedContentTypes = [UTType(filenameExtension: "fit") ?? .data, UTType(filenameExtension: "gpx") ?? .xml, UTType(filenameExtension: "tcx") ?? .xml]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Doppio clic sulla barra del runner della Custom (con PacePro): ferma il lettore, apre l'ultimo file scelto (o lo chiede la prima volta) e
    /// parte in play a ×1 dal punto della Custom. Restituisce vero se la finestra va aperta (o portata davanti).
    @MainActor static func startFromCustom(info c: CustomPlayInfo, playlistSeconds p: Double) -> Bool {
        if shared.returnToCustom { return true }   // già aperta da qui (la Custom è ferma): basta portarla davanti
        let unitMeters = c.unit == "mi" ? 1609.344 : 1000.0
        var segments: [(meters: Double, secPerMeter: Double)] = []
        var i = 0
        while i + 1 < c.liveSegments.count {
            let d = c.liveSegments[i], s = c.liveSegments[i + 1]
            if d > 0, s > 0 { segments.append((d * unitMeters, s / unitMeters)) }
            i += 2
        }
        guard !segments.isEmpty else { return false }
        let vm = MenuState.shared.vm
        let wasPlaying = vm?.player.isPlaying ?? false
        if wasPlaying { vm?.player.togglePlayPause() }
        var url: URL?
        if let path = UserDefaults.standard.string(forKey: lastFileKey), FileManager.default.isReadableFile(atPath: path) { url = URL(fileURLWithPath: path) }
        if url == nil { url = chooseFile() }
        guard let url else {
            if wasPlaying { vm?.player.togglePlayPause() }
            return false
        }
        shared.load(url: url, launch: (p, LivePace(segments: segments, delay: c.liveDelay, distanceUnit: c.unit == "mi" ? "mi" : "km")))
        return true
    }

    /// Tempo previsto dal PacePro della Custom per arrivare a `meters` dal via (oltre l'ultima frazione si tiene l'ultimo passo, come nella previsione).
    func planSeconds(atMeters meters: Double) -> Double? {
        guard let live = livePace, let last = live.segments.last else { return nil }
        var rest = meters, t = 0.0
        for s in live.segments {
            if rest <= s.meters { return t + rest * s.secPerMeter }
            t += s.meters * s.secPerMeter
            rest -= s.meters
        }
        return t + rest * last.secPerMeter
    }

    /// Attività FIT aperta dalla Custom: anticipo (positivo) o ritardo (negativo), in secondi, rispetto al PacePro alla distanza raggiunta.
    var paceDelta: Double? {
        guard livePace != nil, !isPlan, hasTrack, let d = points[index(at: position)].distance, d > 5, let planned = planSeconds(atMeters: d) else { return nil }
        return planned - position
    }

    /// File letto: dal punto della Custom (posizione = secondi di playlist + scostamento), playlist = la Custom di adesso, play a ×1.
    private func finishLaunch() {
        guard let launch = pendingLaunch else { return }
        pendingLaunch = nil
        if let c = RunMapSource.make(from: MenuState.shared.vm).first(where: { $0.id == "custom" }) { select(c) }
        launchPlaylistSeconds = launch.playlistSeconds
        returnToCustom = true
        if !isPlan { offset = -launch.live.delay }   // FIT: stessa ipotesi della Custom (musica partita `ritardo` prima del via), campo scostamento nascosto
        position = min(max(0, launch.playlistSeconds + offset), max(0, duration - 1))
        playSpeed = 1
        if !isPlaying { togglePlay() }
    }

    /// File non utilizzabile: la Custom riprende dal punto in cui era e il file non viene più ricordato.
    private func failLaunch() {
        guard let launch = pendingLaunch else { return }
        pendingLaunch = nil
        UserDefaults.standard.removeObject(forKey: Self.lastFileKey)
        MenuState.shared.vm?.resumeCustom(atPlaylistSeconds: launch.playlistSeconds)
    }

    /// Chiusura della finestra: se era stata aperta dalla Custom, la Custom riprende dal punto raggiunto (se la playlist è ancora la Custom;
    /// altrimenti dal punto di partenza). Da chiamare prima di `stop()`.
    func returnToCustomIfNeeded() {
        guard returnToCustom else { return }
        returnToCustom = false
        var p = launchPlaylistSeconds
        if sourceID == "custom", hasTrack { p = max(0, position - offset) }
        MenuState.shared.vm?.resumeCustom(atPlaylistSeconds: p)
    }

    /// `disposable`: il file è una copia temporanea (attività scaricata dal dispositivo, in una cartella `runmap-device-…`): si cancella appena letta e non si
    /// ricorda come «ultimo file».
    func load(url: URL, launch: (playlistSeconds: Double, live: LivePace)? = nil, disposable: Bool = false) {
        stop()
        if !disposable { UserDefaults.standard.set(url.path, forKey: Self.lastFileKey) }   // il doppio clic sulla barra del runner riusa l'ultimo file scelto
        pendingLaunch = launch.map { Launch(playlistSeconds: $0.playlistSeconds, live: $0.live) }
        openedFromCustom = launch != nil
        if let live = launch?.live { pacePro.load(from: live) }   // il PacePro della Custom diventa quello del pannello
        livePace = launch?.live ?? pacePro.live
        appliedSignature = pacePro.signature
        isLoading = true
        failure = nil
        points = []
        unit = []
        coordinates = []
        kmMarkers = []
        mapLine = []
        position = 0
        offset = 0   // lo scostamento esiste solo nella previsione (ritardo del PacePro): un'attività FIT è già stata fatta e la musica parte con lei
        isPlan = false
        planNeedsPace = false
        pausedDistance = nil
        gpxMeters = nil
        planTitle = nil
        waypoints = []
        ascent = nil
        descent = nil
        gpxFile = nil
        fileName = url.lastPathComponent
        let name = url.lastPathComponent
        if url.pathExtension.lowercased() == "gpx" {
            Task.detached(priority: .userInitiated) {
                let file = (try? Data(contentsOf: url)).flatMap { GPXReader.parse($0) }
                // Con l'ora sui punti il GPX è un'attività registrata (come un FIT); senza è il percorso di una gara, da usare per la previsione.
                if let file, let act = GPXReader.activity(from: file, name: name) {
                    let result = Self.process(act)
                    await MainActor.run { RunMapModel.shared.apply(result) }
                } else {
                    await MainActor.run { RunMapModel.shared.gpxLoaded(file) }
                }
            }
            return
        }
        Task.detached(priority: .userInitiated) {
            let result = Self.read(url: url, name: name)
            if disposable, url.deletingLastPathComponent().lastPathComponent.hasPrefix("runmap-device-") {
                try? FileManager.default.removeItem(at: url.deletingLastPathComponent())   // la traccia GPS non resta nella cartella temporanea
            }
            await MainActor.run { RunMapModel.shared.apply(result) }
        }
    }

    // MARK: Previsione su un percorso GPX

    private func gpxLoaded(_ file: GPXFile?) {
        guard let file else { isLoading = false; failure = .invalid; failLaunch(); AppLog.debug("[runmap] GPX non leggibile"); return }
        guard file.lats.count >= 2 else { isLoading = false; failure = .noGPS; failLaunch(); return }
        if livePace != nil {   // aperto dalla Custom: il PacePro è quello della Custom, non un profilo salvato
            gpxFile = file
            gpxMeters = GPXRoute(file).length
            buildPlan(newFile: true)
            return
        }
        gpxFile = file
        gpxMeters = GPXRoute(file).length
        // Nessun PacePro nel pannello (app appena avviata, Custom non aperta): niente profilo scelto al posto dell'utente. Il file aspetta e si propone
        // di compilare il PacePro o richiamarne uno salvato; la distanza del percorso è già nel calcolatore.
        isLoading = false
        failure = .noPace
        suggestRouteDistance()
    }

    /// I dati del pannello PacePro sono cambiati: dopo una breve pausa (si sta scrivendo) la previsione o il confronto si ricalcolano.
    func paceProChanged() {
        paceTask?.cancel()
        paceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.applyPacePro()
        }
    }

    /// Mette il PacePro del pannello in uso adesso (anche alla chiusura del pannello).
    func applyPacePro() {
        paceTask?.cancel()
        guard pacePro.signature != appliedSignature else { return }
        appliedSignature = pacePro.signature
        guard let live = pacePro.live else {
            if gpxFile != nil, isPlan {
                // Percorso di gara senza più un passo (PacePro azzerato): la traccia resta ma si ferma, e la riga «Profilo PacePro» dice che serve un
                // PacePro per proseguire. Scritto il nuovo, la previsione si ricalcola e si riprende dalla distanza raggiunta.
                if !planNeedsPace { pausedDistance = points[index(at: position)].distance }
                stop()
                livePace = nil
                planNeedsPace = true
                suggestRouteDistance()
            } else if hasTrack, gpxFile == nil {   // attività registrata: resta com'è, senza il confronto con il PacePro
                livePace = nil
                rebuildKmMarkers()
            }
            return
        }
        livePace = live
        if gpxFile != nil {   // percorso di gara: previsione con il nuovo passo (o prima previsione, se il file aspettava un PacePro)
            let waiting = failure == .noPace
            if waiting { failure = nil }
            let resumeAt = planNeedsPace ? pausedDistance : nil
            planNeedsPace = false
            pausedDistance = nil
            buildPlan(newFile: waiting)
            if let d = resumeAt, let i = points.firstIndex(where: { ($0.distance ?? 0) >= d }) { position = points[i].t }
        } else if hasTrack {   // attività registrata: cambia il confronto con il PacePro (capsule e scritta)
            rebuildKmMarkers()
        }
    }

    /// Sceglie il profilo PacePro della previsione e la ricalcola (il cursore torna all'inizio, la musica parte dal ritardo del profilo).
    func selectPreset(_ id: UUID?) {
        presetID = id
        buildPlan(newFile: false)
    }

    private func buildPlan(newFile: Bool) {
        guard let file = gpxFile else { return }
        let segments: [(meters: Double, secPerMeter: Double)]
        let delay: Double
        if let live = livePace {
            segments = live.segments
            delay = live.delay
        } else if let preset = presets.first(where: { $0.id == presetID }) {
            segments = Self.planSegments(preset)
            delay = Self.delaySeconds(preset)
        } else { return }
        stop()
        position = 0
        guard let l = Self.buildPlan(file: file, segments: segments, unitName: distUnit, unitMeters: unitMeters) else { isLoading = false; failure = .noGPS; failLaunch(); return }
        offset = delay == 0 ? 0 : -delay   // mai -0,0
        apply(.success(l), keepPlace: !newFile)
    }

    /// Frazioni valide del profilo in metri e secondi al metro (distanza e passo compilati e maggiori di zero).
    nonisolated static func planSegments(_ p: RunnerPreset) -> [(meters: Double, secPerMeter: Double)] {
        let unitMeters = p.unit == "mi" ? 1609.344 : 1000.0
        var out: [(meters: Double, secPerMeter: Double)] = []
        for i in 0..<min(p.dist.count, p.pace.count) {
            guard let d = Double(p.dist[i].replacingOccurrences(of: ",", with: ".")), d > 0, let pace = Self.parsePacePro(p.pace[i]), pace > 0 else { continue }
            out.append((d * unitMeters, pace / unitMeters))
        }
        return out
    }

    /// Passo «m:ss» (o solo minuti) in secondi per unità.
    nonisolated private static func parsePacePro(_ text: String) -> Double? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 1, let m = Double(parts[0]) { return m * 60 }
        if parts.count == 2, let m = Int(parts[0]), let sec = Int(parts[1]), sec < 60 { return Double(m * 60 + sec) }
        return nil
    }

    /// Ritardo iniziale del PacePro (minuti → secondi): la musica parte questo tempo prima del via.
    nonisolated static func delaySeconds(_ p: RunnerPreset) -> Double {
        max(0, (Double(p.delay.replacingOccurrences(of: ",", with: ".")) ?? 0) * 60)
    }

    /// Fa «correre» il percorso con i passi del PacePro: un punto al secondo (come una registrazione). Oltre la distanza del PacePro si tiene
    /// l'ultimo passo; il percorso finisce quando finisce il file.
    nonisolated static func buildPlan(file: GPXFile, segments: [(meters: Double, secPerMeter: Double)], unitName: String = "km", unitMeters: Double = 1000) -> Loaded? {
        let route = GPXRoute(file)
        let length = route.length
        guard length >= 10, let lastPace = segments.last?.secPerMeter else { return nil }
        // Tempo per arrivare alla distanza `length`.
        var total = 0.0, covered = 0.0
        for s in segments {
            let rest = length - covered
            if rest <= s.meters { total += rest * s.secPerMeter; covered = length; break }
            total += s.meters * s.secPerMeter
            covered += s.meters
        }
        if covered < length { total += (length - covered) * lastPace }
        // Distanza e velocità all'istante t.
        func state(_ t: Double) -> (d: Double, v: Double) {
            var d = 0.0, tt = 0.0
            for s in segments {
                let segTime = s.meters * s.secPerMeter
                if t <= tt + segTime { return (min(d + (t - tt) / s.secPerMeter, length), 1 / s.secPerMeter) }
                d += s.meters
                tt += segTime
            }
            return (min(d + (t - tt) / lastPace, length), 1 / lastPace)
        }
        var times = Array(stride(from: 0.0, through: floor(total), by: 1.0))
        if let last = times.last, total - last > 0.01 { times.append(total) }
        guard times.count >= 2 else { return nil }
        var lats: [Double] = [], lons: [Double] = [], dist: [Double?] = [], speeds: [Double?] = []
        var eles: [Double?] = [], grades: [Double?] = []
        for t in times {
            let st = state(t)
            let c = route.coordinate(at: st.d)
            lats.append(c.lat); lons.append(c.lon)
            dist.append(st.d); speeds.append(st.v)
            eles.append(route.elevation(at: st.d)); grades.append(route.grade(at: st.d))
        }
        let minLat = lats.min() ?? 0, maxLat = lats.max() ?? 0, minLon = lons.min() ?? 0, maxLon = lons.max() ?? 0
        let kx = cos((minLat + maxLat) / 2 * .pi / 180)
        let w = max((maxLon - minLon) * kx, 1e-9), h = max(maxLat - minLat, 1e-9)
        let m = max(w, h)
        // Etichetta: «Km 4,9 · Ristoro»; senza nome, il tipo del punto («Energy Gel»); il chilometro manca se il punto è lontano dal percorso.
        let waypoints = file.waypoints.map { w -> Waypoint in
            var parts: [String] = []
            if let d = route.distanceAlong(lat: w.lat, lon: w.lon) { parts.append(unitName.capitalized + " " + (d / unitMeters).formatted(.number.precision(.fractionLength(1)))) }
            let text = w.name.isEmpty ? w.type.capitalized : w.name
            if !text.isEmpty { parts.append(text) }
            return Waypoint(name: parts.joined(separator: " · "), lat: w.lat, lon: w.lon,
                            unit: CGPoint(x: (w.lon - minLon) * kx / m, y: (maxLat - w.lat) / m))
        }
        let none = [Int?](repeating: nil, count: times.count)
        return Loaded(
            start: nil, sport: nil, subSport: nil,
            times: times, distances: dist, speeds: speeds, heartRates: none, cadences: none, lats: lats, lons: lons,
            unit: zip(lats, lons).map { CGPoint(x: ($1 - minLon) * kx / m, y: (maxLat - $0) / m) },
            extent: CGSize(width: w / m, height: h / m),
            elevations: eles, grades: grades, waypoints: waypoints, isPlan: true, title: file.name,
            ascent: route.ascent, descent: route.descent, routeMeters: length, paceMeters: segments.reduce(0) { $0 + $1.meters })
    }

    private func apply(_ result: Result<Loaded, Failure>, keepPlace: Bool = false) {
        isLoading = false
        switch result {
        case .failure(let f):
            failure = f
            failLaunch()
            AppLog.debug("[runmap] file non utilizzabile (\(f))")
        case .success(let l):
            start = l.start
            sport = l.sport
            subSport = l.subSport
            if !keepPlace { place = nil }
            isPlan = l.isPlan
            if !l.isPlan && !openedFromCustom { livePace = nil }   // attività registrata aperta a mano: nessun PacePro, nessun confronto
            planTitle = l.title
            fileId = l.fileId
            devices = l.devices
            utcOffset = l.utcOffset
            productNames = [:]
            waypoints = l.waypoints
            ascent = l.ascent
            descent = l.descent
            routeMeters = l.routeMeters
            paceMeters = l.paceMeters
            unit = l.unit
            extent = l.extent
            coordinates = zip(l.lats, l.lons).map { CLLocationCoordinate2D(latitude: $0, longitude: $1) }
            let step = max(1, coordinates.count / 3000)
            mapLine = stride(from: 0, to: coordinates.count, by: step).map { coordinates[$0] }
            if let last = coordinates.last, mapLine.last.map({ $0.latitude != last.latitude || $0.longitude != last.longitude }) ?? true { mapLine.append(last) }
            var rect = MKMapRect.null
            for c in mapLine { rect = rect.union(MKMapRect(origin: MKMapPoint(c), size: MKMapSize(width: 0, height: 0))) }
            mapRect = rect.isNull ? .world : rect.insetBy(dx: -max(rect.width, 400) * 0.15, dy: -max(rect.height, 400) * 0.15)
            points = (0..<l.times.count).map {
                Point(t: l.times[$0], distance: l.distances[$0], speed: l.speeds[$0], heartRate: l.heartRates[$0], cadence: l.cadences[$0],
                      elevation: l.elevations.isEmpty ? nil : l.elevations[$0], grade: l.grades.isEmpty ? nil : l.grades[$0])
            }
            sportGuessed = l.sport == nil
            if !keepPlace { sportChoice = "auto" }   // cambiando il profilo PacePro la scelta resta
            if sportGuessed { applySportChoice() }
            AppLog.debug("[runmap] \(l.isPlan ? "previsione GPX" : "attività") letta: \(l.times.count) punti, \(Int(l.times.last ?? 0)) s")   // mai le coordinate
            rebuildKmMarkers()
            finishLaunch()
        }
    }

    /// Imposta sport e sotto-sport dalla scelta (o dal tipo dedotto, se «auto»): cambia il quadrante e il tipo mostrato.
    func applySportChoice() {
        switch sportChoice {
        case "run": sport = 1; subSport = nil
        case "trail": sport = 1; subSport = 3
        case "walk": sport = 11; subSport = nil
        case "hike": sport = 17; subSport = nil
        case "bike": sport = 2; subSport = nil
        default: (sport, subSport) = guessSport()
        }
    }

    /// Deduce il tipo di attività da velocità media, dislivello e cadenza (un GPX non dice che attività è). È una stima: si corregge dal menu.
    /// Oltre 22 km/h bici; sotto 7,2 km/h camminata (escursione se sale molto); altrimenti corsa, trail se sale oltre 25 m per km.
    private func guessSport() -> (Int?, Int?) {
        guard let meters = totalDistance, meters > 100, duration > 30 else { return (1, nil) }
        var up = 0.0
        var ref: Double?
        for p in points {
            guard let e = p.elevation else { continue }
            if let r = ref {
                if e - r >= 3 { up += e - r; ref = e } else if r - e >= 3 { ref = e }
            } else { ref = e }
        }
        let speed = meters / duration
        let perKm = up / (meters / 1000)
        if isPlan { return (perKm > 25 || (ascent ?? 0) / (meters / 1000) > 25) ? (1, 3) : (1, nil) }   // previsione: il passo viene dal PacePro, resta strada o trail
        let cadences = points.compactMap(\.cadence).filter { $0 > 0 }.sorted()
        let walkCadence = cadences.isEmpty ? false : cadences[cadences.count / 2] < 62   // per piede: camminare ≈ 50–60, correre ≥ 75
        if speed > 6.1 { return (2, nil) }
        if speed < 2.0 || walkCadence { return perKm > 40 ? (17, nil) : (11, nil) }
        return perKm > 25 ? (1, 3) : (1, nil)
    }

    /// Lettura e normalizzazione fuori dal thread principale.
    nonisolated private static func read(url: URL, name: String) -> Result<Loaded, Failure> {
        // 1) Il file è un FIT leggibile?
        guard let data = try? Data(contentsOf: url) else { return .failure(.invalid) }
        // Un TCX (esportato da Garmin Connect o importato da altre app, anche con estensione .fit) si legge come un'attività FIT.
        let head = String(decoding: data.prefix(2048), as: UTF8.self)
        guard let act = FITReader.parse(data, name: name, withRecords: true)
                ?? (head.contains("<TrainingCenterDatabase") ? TCXReader.parse(data, name: name) : nil) else {
            if head.contains("<gpx") {   // GPX con estensione .fit: un'attività registrata si legge, un percorso di gara no (serve la previsione)
                if let file = GPXReader.parse(data), let act = GPXReader.activity(from: file, name: name) { return process(act) }
                return .failure(.wrongFormat("gpx"))
            }
            return .failure(.invalid)
        }
        return process(act)
    }

    /// Dalle registrazioni di un'attività (FIT, TCX o GPX con l'ora) ai dati della mappa.
    nonisolated private static func process(_ act: FITActivity) -> Result<Loaded, Failure> {
        // 2) Descrive un'attività (messaggio «sessione» o registrazioni)? Altrimenti è un file di riepilogo, di configurazione, un allenamento…
        guard (act.messageCounts[18] ?? 0) > 0 || !act.records.isEmpty else { return .failure(.notActivity) }
        // 3) Ha una traccia GPS? Altrimenti è un'attività al chiuso o senza segnale: si dice di che attività si tratta.
        let recs = act.records.filter { $0.latitude != nil && $0.longitude != nil }
        guard recs.count >= 2 else {
            return .failure(.noGPSActivity(FailedActivity(sport: act.sport, subSport: act.subSport, distance: act.sessionDistance, timer: act.sessionTimer)))
        }
        let lats = recs.compactMap(\.latitude), lons = recs.compactMap(\.longitude)
        let minLat = lats.min() ?? 0, maxLat = lats.max() ?? 0, minLon = lons.min() ?? 0
        let midLat = (minLat + maxLat) / 2
        let kx = cos(midLat * .pi / 180)
        let maxLon = lons.max() ?? 0
        let w = max((maxLon - minLon) * kx, 1e-9), h = max(maxLat - minLat, 1e-9)
        let m = max(w, h)
        let t0 = recs[0].time
        return .success(Loaded(
            start: act.start ?? t0, sport: act.sport, subSport: act.subSport,
            times: recs.map { $0.time.timeIntervalSince(t0) },
            distances: recs.map(\.distance), speeds: recs.map(\.speed),
            heartRates: recs.map(\.heartRate), cadences: recs.map(\.cadence),
            lats: recs.map { $0.latitude ?? 0 }, lons: recs.map { $0.longitude ?? 0 },
            unit: recs.map { CGPoint(x: (($0.longitude ?? minLon) - minLon) * kx / m, y: (maxLat - ($0.latitude ?? maxLat)) / m) },
            extent: CGSize(width: w / m, height: h / m),
            elevations: recs.contains { $0.altitude != nil } ? recs.map(\.altitude) : [],
            fileId: act.fileId, devices: act.devices, utcOffset: act.utcOffset))
    }

    /// Indice dell'ultimo punto con `t` ≤ tempo dato (ricerca binaria).
    func index(at time: Double) -> Int {
        guard !points.isEmpty else { return 0 }
        var lo = 0, hi = points.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if points[mid].t <= time { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// Indice e frazione verso il punto successivo: il marcatore scorre tra una registrazione e l'altra (circa una al secondo) invece di
    /// saltare di punto in punto. Con un buco di oltre 10 s tra due punti (pausa, galleria) resta fermo sul primo.
    private func blend(at time: Double) -> (i: Int, j: Int, f: Double) {
        let i = index(at: time)
        guard i + 1 < points.count else { return (i, i, 0) }
        let gap = points[i + 1].t - points[i].t
        guard gap > 0, gap <= 10 else { return (i, i, 0) }
        return (i, i + 1, min(max((time - points[i].t) / gap, 0), 1))
    }

    /// Mezza finestra (secondi di attività) della media che stabilizza il marcatore: cresce con la velocità di riproduzione, perché il rumore del GPS
    /// (±3–5 m da un punto all'altro) a ×30 o ×120 scorre sullo schermo come una vibrazione.
    private var smoothingHalfWindow: Double { min(max(playSpeed / 20, 1.5), 8) }

    /// Posizione interpolata sulla mappa di Apple, mediata su una breve finestra attorno all'istante per non mostrare il rumore del GPS.
    func coordinate(at time: Double) -> CLLocationCoordinate2D? {
        guard !coordinates.isEmpty else { return nil }
        let h = smoothingHalfWindow, n = 7
        var lat = 0.0, lon = 0.0
        for k in 0..<n {
            let t = min(max(time + h * (Double(k) / Double(n - 1) * 2 - 1), 0), duration)
            let b = blend(at: t)
            let a = coordinates[min(b.i, coordinates.count - 1)], c = coordinates[min(b.j, coordinates.count - 1)]
            lat += a.latitude + (c.latitude - a.latitude) * b.f
            lon += a.longitude + (c.longitude - a.longitude) * b.f
        }
        return CLLocationCoordinate2D(latitude: lat / Double(n), longitude: lon / Double(n))
    }

    /// Posizione interpolata sullo sfondo semplificato (stessa media).
    func unitPoint(at time: Double) -> CGPoint? {
        guard !unit.isEmpty else { return nil }
        let h = smoothingHalfWindow, n = 7
        var x = 0.0, y = 0.0
        for k in 0..<n {
            let t = min(max(time + h * (Double(k) / Double(n - 1) * 2 - 1), 0), duration)
            let b = blend(at: t)
            let a = unit[min(b.i, unit.count - 1)], c = unit[min(b.j, unit.count - 1)]
            x += a.x + (c.x - a.x) * b.f
            y += a.y + (c.y - a.y) * b.f
        }
        return CGPoint(x: x / Double(n), y: y / Double(n))
    }

    /// Passo in secondi/km attorno all'istante dato (finestra di ±10 s, per non seguire il rumore); nil se non disponibile.
    func paceSeconds(at time: Double) -> Double? {
        guard hasTrack else { return nil }
        let a = index(at: max(0, time - 10)), b = index(at: min(duration, time + 10))
        if b > a, let da = points[a].distance, let db = points[b].distance, points[b].t > points[a].t, db > da {
            let speed = (db - da) / (points[b].t - points[a].t)
            if speed > 0.3 { return 1000 / speed }
        }
        if let s = points[index(at: time)].speed, s > 0.3 { return 1000 / s }
        return nil
    }

    /// Sceglie la playlist abbinata (nil = nessuna).
    func select(_ source: RunMapSource?) {
        sourceID = source?.id
        sourceName = source?.name ?? ""
        let list = (source?.songs() ?? []).filter { $0.duration > 0 }
        songs = list
        var starts: [Double] = []
        var total = 0.0
        for s in list { starts.append(total); total += s.duration }
        songStarts = starts
        songsTotal = total
    }

    /// Indice del brano che suona all'istante dell'attività dato; nil prima dell'inizio della musica o dopo la fine della playlist.
    /// Il brano `i` si può raggiungere: parte prima della fine dell'attività e finisce dopo il suo inizio.
    func canJump(toSong i: Int) -> Bool {
        guard songs.indices.contains(i), songStarts.indices.contains(i) else { return false }
        let start = songStarts[i] + offset
        return start < duration && start + songs[i].duration > 0
    }

    /// Sposta il cursore all'inizio del brano `i` (o all'inizio dell'attività se il brano era già iniziato prima): il play o la pausa restano come sono,
    /// e a ×1 la musica si riallinea da sola al passo successivo.
    func jump(toSong i: Int) {
        guard canJump(toSong: i) else { return }
        position = min(max(songStarts[i] + offset, 0), duration)
    }

    func songIndex(at time: Double) -> Int? {
        let s = time - offset
        guard !songs.isEmpty, s >= 0, s < songsTotal else { return nil }
        var lo = 0, hi = songs.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if songStarts[mid] <= s { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// Statistiche del tratto percorso durante un brano (limitato all'attività): distanza, passo, FC e cadenza medie.
    func segmentStats(song i: Int) -> (distance: Double?, pace: Double?, heartRate: Int?, cadence: Int?)? {
        guard hasTrack, i >= 0, i < songs.count else { return nil }
        let from = max(0, songStarts[i] + offset)
        let to = min(duration, songStarts[i] + songs[i].duration + offset)
        guard to > from else { return nil }
        let a = index(at: from), b = index(at: to)
        guard b > a else { return nil }
        var distance: Double?
        var pace: Double?
        if let da = points[a].distance, let db = points[b].distance, db > da, points[b].t > points[a].t {
            distance = db - da
            pace = (points[b].t - points[a].t) / ((db - da) / 1000)
        }
        let hrs = points[a...b].compactMap(\.heartRate), cads = points[a...b].compactMap(\.cadence)
        let hr = hrs.isEmpty ? nil : hrs.reduce(0, +) / hrs.count
        let cad = cads.isEmpty ? nil : (cads.reduce(0, +) / cads.count) * cadenceFactor
        return (distance, pace, hr, cad)
    }

    func togglePlay() {
        if isPlaying { stop(); return }
        guard hasTrack, !planNeedsPace else { return }
        if position >= duration { position = 0 }
        isPlaying = true
        // 30 aggiornamenti al secondo; l'avanzamento è calcolato sul tempo reale trascorso (non su un passo fisso), così un ritardo del timer
        // non fa muovere il marcatore a scatti.
        lastTick = ProcessInfo.processInfo.systemUptime
        startTimer()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / tickRate, repeats: true) { _ in
            Task { @MainActor in
                let m = RunMapModel.shared
                let now = ProcessInfo.processInfo.systemUptime
                let dt = min(now - m.lastTick, 0.2)
                m.lastTick = now
                m.position = min(m.duration, m.position + dt * m.playSpeed)
                m.syncMusic()
                if m.position >= m.duration { m.stop() }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        tickRate = 30
        isPlaying = false
        pauseMusic()
    }
}

/// Una playlist che si può abbinare alla traccia; i brani si leggono solo alla scelta.
struct RunMapSource: Identifiable {
    let id: String
    let section: String
    let name: String
    let songs: () -> [RunMapModel.Song]

    /// File da suonare: solo brani con un file leggibile sul Mac (non in streaming, non protetti). Quelli del dispositivo (MTP) non hanno file locale.
    private static func playableURL(_ t: LocalTrack) -> URL? {
        guard !t.isCloud, !t.isDRMProtected, let url = t.url, FileManager.default.isReadableFile(atPath: url.path) else { return nil }
        return url
    }

    /// Custom aperta (se non è vuota), playlist di Music e playlist del dispositivo.
    @MainActor static func make(from vm: AppViewModel?) -> [RunMapSource] {
        guard let vm else { return [] }
        var list: [RunMapSource] = []
        let entries = vm.customPlaylistEntries
        if !entries.isEmpty {
            let name = vm.customPlaylistName.trimmingCharacters(in: .whitespaces)
            list.append(RunMapSource(id: "custom", section: t("runmap_src_custom"), name: name.isEmpty ? t("runmap_src_custom") : name,
                                     songs: { entries.map { .init(title: $0.track.title, artist: $0.track.artist, duration: $0.track.duration, url: Self.playableURL($0.track), isPowerSong: PowerSongStore.shared.contains($0.track)) } }))
        }
        for g in vm.playlists {
            let tracks = g.tracks
            list.append(RunMapSource(id: "music-" + g.id, section: t("runmap_src_music"), name: g.title,
                                     songs: { tracks.map { .init(title: $0.title, artist: $0.artist, duration: $0.duration, url: Self.playableURL($0), isPowerSong: PowerSongStore.shared.contains($0)) } }))
        }
        for g in vm.devicePlaylists {
            let tracks = g.tracks
            list.append(RunMapSource(id: "device-" + g.id, section: t("runmap_src_device"), name: g.title,
                                     songs: { tracks.map { .init(title: $0.title, artist: $0.artist, duration: $0.duration) } }))
        }
        return list
    }
}

/// Ultima telecamera riportata dalla mappa e ultima impostata da noi: serve a capire se l'utente ha cambiato zoom, inclinazione o centro.
/// Classe semplice, non osservata: aggiornarla non ridisegna la vista.
private final class RunMapCameraTracker {
    var reported: MapCamera?
    var lastSet: MapCamera?
    /// Zona visibile alla fine dell'ultimo gesto o spostamento: serve a capire quando il pallino si avvicina al bordo (senza inseguimento).
    var region: MKCoordinateRegion?
    /// Ultimo gesto dell'utente sulla mappa e ultima ricentratura nostra (per non combattere con un gesto in corso né ripeterla prima che la mappa risponda).
    var lastGesture = Date.distantPast
    var lastRecenter = Date.distantPast
    /// Lato lungo dell'area visibile (metri) all'ultimo movimento: serve a ridecidere quali brani mostrare quando cambia la playlist.
    var visibleMeters = 0.0
}

/// Inizio di un brano lungo la traccia, per il segno sulla mappa.
/// Cuore della frequenza cardiaca nel quadrante: multicolore con sfumatura (come in SF Symbols) che pulsa mentre si riproduce.
/// `.scale.up` è un effetto che sale e resta; per ottenere un impulso lo si attiva e disattiva a tempo (0,3 s su, 0,3 s giù, poi la pausa `delay`).
/// Per tornare indietro: icona fissa grigia come le altre.
private struct HeartBeatIcon: View {
    let size: CGFloat
    let delay: TimeInterval
    let playing: Bool
    @State private var beat = false
    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: size))
            .symbolRenderingMode(.multicolor)
            .symbolColorRenderingMode(.gradient)
            .symbolEffect(.scale.up.byLayer, isActive: beat)
            .task(id: "\(playing)-\(delay)") {
                beat = false
                guard playing else { return }
                while !Task.isCancelled {
                    beat = true
                    try? await Task.sleep(for: .seconds(0.3))
                    beat = false
                    try? await Task.sleep(for: .seconds(0.3 + delay))
                }
            }
    }
}

private struct RunMapSongTick {
    var index: Int
    var coordinate: CLLocationCoordinate2D
    var title: String
    var artist: String
    var power: Bool
    var dist: Double   // metri dal via
}

private struct RunMapBottomHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct RunMapView: View {
    @ObservedObject private var model = RunMapModel.shared
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var colorScheme
    /// Si mostrano solo le capsule dei km multipli di questo numero (1, 2, 5, 10…): più la mappa è lontana, meno ce ne sono.
    @State private var kmStep = 1
    /// Brani sulla mappa: distanza minima (metri lungo il percorso) tra due segni, 0 = tutti; il titolo solo da vicino.
    @State private var songGap = 0.0
    @State private var kmGap = 0.0   // distanza minima (m) tra due capsule dei km sulla mappa, a scalini
    @State private var songTitles = true
    /// Elenco dei brani della playlist (si apre dal brano in ascolto) per saltare a uno.
    @State private var showSongList = false
    @State private var sources: [RunMapSource] = []
    /// Mappa di Apple al posto dello sfondo semplificato: solo se l'utente la accende (richiede la rete); ricordata tra le aperture.
    @AppStorage("runmap_use_mapkit") private var useMapKit = false
    @State private var showMapOptions = false
    /// Capsule dei km e segni dei brani: si possono nascondere (sia sulla mappa di Apple sia nella vista semplice); ricordato tra le aperture.
    @AppStorage("runmap_show_km") private var showKm = true
    @AppStorage("runmap_show_songs") private var showSongs = true
    @AppStorage("runmap_show_line") private var showLine = true
    /// La linea della traccia si può nascondere solo con il seguimento (3D) e la vista Satellitare o Ibrida, dove si vede il terreno reale.
    private var lineToggleApplies: Bool { useMapKit && follow && mapStyleName != "standard" }
    @State private var showPacePro = false
    @State private var openHover = false
    // Attività dal dispositivo (bozza 2.6): elenco dei file di `Garmin/Activity` in un foglio; il pulsante vale solo con l'orologio collegato e l'app libera.
    @ObservedObject private var menu = MenuState.shared
    @State private var deviceHover = false
    @State private var deviceWorking = false
    @State private var showDeviceList = false
    @State private var deviceFiles: [DeviceActivityFile] = []
    @State private var deviceNote: String?
    /// Attività dell'elenco rimaste senza dettagli (lettura interrotta) e rilettura in corso: servono all'avviso nel foglio.
    @State private var deviceUnread = 0
    @State private var deviceInterrupted = false
    /// Elenco da completare: attività senza dettagli o lettura interrotta del tutto (orologio scollegato mentre si apriva l'elenco).
    private var deviceIncomplete: Bool { deviceUnread > 0 || deviceInterrupted }
    @State private var deviceRereading = false
    /// Vista della mappa di Apple: "standard", "imagery" (satellitare) o "hybrid" (satellitare con nomi di strade e luoghi).
    @AppStorage("runmap_map_style") private var mapStyleName = "standard"
    @State private var camera: MapCameraPosition = .automatic
    @State private var fitNudge = false   // alterna un'inquadratura di un punto mappa: riassegnare lo stesso rettangolo non fa nulla e al ridimensionamento la traccia resterebbe centrata ma non adattata
    /// «Segui la traccia» (solo con la mappa di Apple): telecamera sul marcatore, ruotata secondo la direzione di corsa, inclinata, con rilievo.
    @State private var follow = false
    @State private var tracker = RunMapCameraTracker()
    /// Altezza del contenuto della zona in basso (playlist, brano, note): la zona prende solo lo spazio che serve e il resto va alla mappa.
    @State private var bottomHeight: CGFloat = 190
    @State private var pausedByGesture = false
    /// Mappa che scorre sotto il pallino (zoom stretto, senza inseguimento, in play): il pallino si disegna fermo al centro della vista invece che
    /// come segno sulla mappa, perché i due aggiornamenti (telecamera e segno) non sono mai perfettamente simultanei e il pallino «vibrava».
    @State private var centerLocked = false
    /// Il seguimento è stato spento da un gesto sulla mappa: al prossimo play riprende da solo (ricentrando il marcatore).
    @State private var resumeFollowOnPlay = false
    @Namespace private var mapScope
    @State private var followHeading: Double = 0
    /// Inclinazione adottata dalla mappa dopo un gesto in pausa: non deve far ripartire l'inseguimento (che riporterebbe rotazione e centro).
    @State private var ignorePitchChange = false
    /// In pausa l'utente ha mosso la mappa a mano: finché non si rimette in play la telecamera non torna sul pallino.
    @State private var freeCamera = false
    @State private var lastFollowUpdate = Date.distantPast
    /// Distanza della telecamera (m) e inclinazione (gradi): si regolano con i controlli della mappa (zoom e inclinazione) senza interrompere
    /// il seguimento, e restano ricordate tra le aperture.
    @AppStorage("runmap_follow_distance") private var followDistance = 600.0
    /// Distanza minima e massima della telecamera durante l'inseguimento (metri): oltre, i pulsanti + e − si disattivano e anche i gesti in pausa si fermano.
    private static let followRange = 60.0...1500.0
    private var followDistanceClamped: Double { min(max(followDistance, Self.followRange.lowerBound), Self.followRange.upperBound) }
    @AppStorage("runmap_follow_pitch") private var followPitch = 60.0

    var body: some View {
        VStack(spacing: 12) {
            header
            if model.isLoading {
                placeholder { ProgressView(t("runmap_loading")) }
            } else if let f = model.failure {
                placeholder {
                    VStack(spacing: 10) {
                        Text(failureText(f)).multilineTextAlignment(.center).frame(maxWidth: 560)
                        if f == .noPace {
                            Button { showPacePro = true } label: { Label(t("runmap_pacepro_open"), systemImage: "figure.run") }
                        }
                        openButton
                        deviceButton
                    }
                }
            } else if model.hasTrack {
                track
                    .overlay(alignment: .topLeading) { if Self.showDial { watchFace.padding(10).allowsHitTesting(false) } }   // i 5 dati, a quadrante, sopra la mappa
                    .frame(minHeight: 180)   // la mappa cede spazio per prima: con una finestra bassa non esce nulla dallo schermo
                controls
                Divider()
                // Playlist, brano in ascolto e note: con poco spazio questa zona scorre invece di finire fuori dallo schermo.
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        if model.isPlan || model.livePace != nil { planRow }
                        musicRow
                        if model.sourceID != nil && !model.songs.isEmpty {
                            Text(t("runmap_estimate_note")).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(useMapKit
                             ? t("runmap_apple_note") + " " + t("runmap_place_note") + (mapStyleName == "standard" ? "" : " " + t("runmap_sat_note"))
                             : t("runmap_offline_note")).font(.caption).foregroundStyle(.secondary)
                        if model.isPlan { Text(t("runmap_plan_note")).font(.caption).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { g in Color.clear.preference(key: RunMapBottomHeightKey.self, value: g.size.height) })
                }
                .onPreferenceChange(RunMapBottomHeightKey.self) { bottomHeight = $0 }
                .frame(minHeight: 70, maxHeight: min(max(bottomHeight, 70), 260))
            } else {
                placeholder {
                    VStack(spacing: 10) {
                        Text(t("runmap_empty")).multilineTextAlignment(.center)
                        openButton
                        deviceButton
                    }
                }
            }
        }
        .padding(18)
        .frame(minWidth: 944, minHeight: 528)   // come la dimensione di apertura: sotto questa campi e testi della riga PacePro/Playlist si sovrapporrebbero; verso l'alto nessun limite
        .overlayPreferenceValue(PaceButtonKey.self) { paceProOverlay($0) }
        // Stesso vetro della finestra principale: materiale traslucido più uno strato di colore di finestra la cui opacità si regola in Impostazioni
        // («Opacità finestra»); senza, la finestra della Run Map era un fondo pieno e molto più scuro in modalità scura.
        .containerBackground(for: .window) {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(Color(nsColor: .windowBackgroundColor).opacity(settings.windowOpacity))
            }
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .sheet(isPresented: $showDeviceList) { deviceListSheet }
        // Orologio ricollegato con il foglio aperto e una lettura rimasta a metà: l'elenco si rilegge da solo.
        .onChange(of: menu.hasDevice) { _, now in
            // Orologio sparito con il foglio aperto e l'elenco vuoto: la lettura è fallita (la scomparsa può essere rilevata dopo la fine della lettura).
            if !now, showDeviceList, deviceFiles.isEmpty { deviceInterrupted = true }
            if now, showDeviceList, deviceIncomplete { Task { await rereadDeviceList() } }
        }
        .task(id: model.wantsDeviceList) {
            guard model.wantsDeviceList else { return }
            model.wantsDeviceList = false
            await openDeviceList()
        }
        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            guard let p = providers.first else { return false }
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url { Task { @MainActor in RunMapModel.shared.load(url: url) } }
            }
            return true
        }
        .onAppear { refreshSources(selectCustom: true); limitSpeedForView() }
        .onChange(of: mapStyleName) { _, _ in limitSpeedForView() }
        .onChange(of: follow) { _, _ in limitSpeedForView() }
        .onChange(of: model.playSpeed) { _, _ in limitSpeedForView() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refreshSources(selectCustom: false) }
        .onChange(of: useMapKit) { _, on in
            if !on { follow = false; resumeFollowOnPlay = false }
            limitSpeedForView()
        }
        .onChange(of: model.isPlaying) { _, playing in
            if playing && resumeFollowOnPlay && useMapKit {
                setFollow(true)   // rimesso in play dopo un gesto: la mappa torna a seguire il marcatore
            } else if playing && follow {
                freeCamera = false
                updateFollow(first: true)   // in pausa la mappa era libera: al play la telecamera torna sul pallino
            }
        }
        .onDisappear { model.returnToCustomIfNeeded(); model.stop() }
        // Titolo della finestra: «Run Map — nome del file» quando c'è un'attività caricata.
        .navigationTitle(model.fileName.isEmpty || !model.hasTrack ? t("runmap_window_title") : t("runmap_window_title") + " — " + model.fileName)
    }

    // MARK: Playlist abbinata (stima)

    /// Rilegge l'elenco delle playlist; all'apertura propone la Custom aperta se non c'è già una scelta. Se la playlist scelta esiste ancora
    /// la rilegge (potrebbe essere cambiata).
    private func refreshSources(selectCustom: Bool) {
        sources = RunMapSource.make(from: MenuState.shared.vm)
        if let id = model.sourceID {
            if let s = sources.first(where: { $0.id == id }) { model.select(s) }
        } else if selectCustom, let c = sources.first(where: { $0.id == "custom" }) {
            model.select(c)
        }
    }

    /// Voci del menu della playlist: «nessuna», poi per ogni sezione (Custom, Musica, dispositivo) il titolo e le sue playlist.
    private var playlistEntries: [RunMapPopUp.Entry] {
        var out: [RunMapPopUp.Entry] = [.choice(id: "", title: t("runmap_no_playlist"))]
        for section in sectionNames {
            out.append(.header(section))
            for src in sources where src.section == section { out.append(.choice(id: src.id, title: src.name)) }
        }
        return out
    }

    private var sectionNames: [String] {
        var seen: [String] = []
        for s in sources where !seen.contains(s.section) { seen.append(s.section) }
        return seen
    }

    /// Previsione: profilo PacePro (salvato nel pannello Runners della Custom Playlist) che dà il passo lungo il percorso.
    private var planRow: some View {
        HStack(spacing: 10) {
            Text(t("runmap_pacepro")).font(.callout).frame(width: Self.labelWidth, alignment: .leading)
            // Il PacePro è quello del pannello Running Tool (pulsante in alto): profilo richiamato o frazioni scritte a mano.
            if model.planNeedsPace {
                // PacePro azzerato: senza passo il percorso non si riproduce.
                Label(t("runmap_pacepro_needed"), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 6)
            } else {
                Text(model.pacePro.activeName ?? t("runmap_pacepro_custom")).font(.callout.bold()).foregroundStyle(settings.accentColor)   // colore di accento e grassetto: il profilo si sceglie dal pulsante in alto, non è un testo disattivato
                    .lineLimit(1).truncationMode(.tail)
                    .frame(width: Self.pickerWidth, alignment: .leading).padding(.leading, 6)
                    .help(t("runmap_pacepro_help"))
            }
            if !model.isPlan {
                // Attività FIT aperta dalla Custom: di quanto la corsa vera è avanti o indietro rispetto al PacePro, alla distanza raggiunta.
                if let d = model.paceDelta, Int(abs(d).rounded()) >= 1 { paceDeltaText(d) }   // se coincidono, nessuna scritta
            } else if model.planNeedsPace {
                EmptyView()
            } else if model.paceMeters > model.routeMeters + 50 {
                Text(t("runmap_plan_shorter", km(model.paceMeters), km(model.routeMeters))).font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else if model.routeMeters > model.paceMeters + 50 {
                Text(t("runmap_plan_longer", km(model.paceMeters), km(model.routeMeters))).font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if model.isPlan { offsetField }
        }
    }

    private func paceDeltaText(_ d: Double) -> some View {
        let text = t(d > 0 ? "runmap_vs_ahead" : "runmap_vs_behind", Self.minSec(Int(abs(d).rounded())))
        return Text(text).font(.caption).foregroundStyle(d > 0 ? Color.green : Color.orange)
    }

    private static func minSec(_ s: Int) -> String { s >= 60 ? "\(s / 60) min \(s % 60) s" : "\(s) s" }

    /// Larghezza comune di etichette e menu di «Profilo PacePro» e «Playlist», così le due righe sono allineate a sinistra.
    private static let labelWidth: CGFloat = 112
    private static let pickerWidth: CGFloat = 210

    private func km(_ meters: Double) -> String { model.formatDistance(meters) }

    /// Scostamento della musica: solo con una previsione GPX, sulla riga del profilo PacePro (da cui viene).
    private var offsetField: some View {
        HStack(spacing: 10) {
            Text(t("runmap_delay")).font(.callout)
            // Solo nella previsione GPX, in minuti come il ritardo del PacePro (il modello tiene i secondi). Con un'attività FIT non c'è scostamento.
            // Lo stesso dato del «Ritardo iniziale» del pannello PacePro: minuti tra l'inizio della musica e il via (il modello tiene lo scostamento in
            // secondi, col segno opposto). Mai «-0»: lo zero negativo si scrive «-0».
            TextField("0", value: Binding(get: { model.offset == 0 ? 0 : -model.offset / 60 }, set: { model.offset = $0 == 0 ? 0 : -$0 * 60 }), format: .number)
                .multilineTextAlignment(.trailing)
                .frame(width: 64)
                .textFieldStyle(.roundedBorder)
                .help(t("runmap_delay_help"))
            Text("min").font(.callout)   // stesso colore dell'etichetta «Ritardo iniziale»
        }
    }

    private var musicRow: some View {
        HStack(alignment: .top, spacing: 10) {
            HStack(spacing: 10) {
                Text(t("runmap_playlist")).font(.callout).frame(width: Self.labelWidth, alignment: .leading)
                RunMapPopUp(width: Self.pickerWidth, entries: playlistEntries, selected: model.sourceID ?? "") { id in
                    model.select(sources.first { $0.id == id })
                }
                .frame(width: Self.pickerWidth)
                .offset(x: -4)
            }
            nowPlaying
        }
    }

    /// Brano in ascolto secondo la stima, con le statistiche del suo tratto: sta sulla riga della playlist, a destra del menu.
    @ViewBuilder private var nowPlaying: some View {
        Group {
            if model.sourceID == nil || model.songs.isEmpty {
                Text(model.sourceID == nil ? t("runmap_pick_playlist") : t("runmap_no_durations")).font(.callout).foregroundStyle(.secondary)
                    .frame(height: 22, alignment: .leading)
            } else if let i = model.songIndex(at: model.position) {
                let song = model.songs[i]
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        // Tutta l'area del brano (simbolo, titolo, artista) è un pulsante: apre l'elenco della playlist per saltare a un altro brano.
                        Button { showSongList.toggle() } label: {
                            HStack(spacing: 6) {
                                Image(systemName: song.isPowerSong ? "dumbbell.fill" : "music.note").foregroundStyle(settings.accentColor)
                                    .frame(width: 20, alignment: .center)   // larghezza fissa, simbolo centrato: il manubrio è più largo della nota e spostava titolo e artista
                                Text(song.title).fontWeight(.semibold).lineLimit(1).truncationMode(.tail)
                                Text("— " + song.artist).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                            }
                            .frame(height: 22, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help((song.isPowerSong ? t("powersong_help") + "\n" : "") + t("runmap_song_list_help"))
                        .popover(isPresented: $showSongList, arrowEdge: .top) { songListPopover }
                    }
                    Spacer(minLength: 0)
                    Text(t("runmap_song_n", i + 1, model.songs.count)).font(.caption).foregroundStyle(.secondary)
                        .frame(height: 22, alignment: .trailing).fixedSize()
                }
            } else {
                Text(model.position - model.offset < 0 ? t("runmap_before") : t("runmap_after")).font(.callout).foregroundStyle(.secondary)
                    .frame(height: 22, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Playlist in uso: simbolo (nota, o manubrio per le PowerSong), titolo e artista. Un clic salta all'inizio del brano; quelli fuori dall'attività sono in grigio.
    private var songListPopover: some View {
        let current = model.songIndex(at: model.position)
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(model.songs.indices, id: \.self) { i in
                        let song = model.songs[i]
                        let reachable = model.canJump(toSong: i)
                        Button {
                            model.jump(toSong: i)
                            showSongList = false
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: song.isPowerSong ? "dumbbell.fill" : "music.note").foregroundStyle(settings.accentColor)
                                    .frame(width: 20, alignment: .center)
                                Text(song.title).fontWeight(.semibold).lineLimit(1).truncationMode(.tail)
                                Text("— " + song.artist).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(i == current ? settings.accentColor.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!reachable)
                        .opacity(reachable ? 1 : 0.4)
                        .id(i)
                    }
                }
                .padding(6)
            }
            .onAppear { if let c = current { proxy.scrollTo(c, anchor: .center) } }
        }
        .frame(width: 460, height: min(CGFloat(model.songs.count) * 28 + 12, 340))
    }

    /// Pulsante «Apri attività…» nello stile delle barre della finestra principale (fondo grigio chiaro arrotondato, icona e testo); con il puntatore sopra
    /// prende il colore di selezione.
    private var openButton: some View {
        Button { _ = RunMapModel.chooseAndLoad() } label: {
            HStack(spacing: 5) {
                Image(systemName: "folder")
                Text(t("menu_open_activity")).lineLimit(1)
            }
            .foregroundStyle(openHover ? settings.chromeOnHighlightColor : Color.primary)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(openHover ? settings.chromeHighlightColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { openHover = $0 }
        .padding(2)
        .frame(height: 28)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .fixedSize()
    }

    /// Attivo solo con l'orologio collegato e mentre la finestra principale non sta lavorando (`isBusy`, anche se la Run Map è a tutto schermo): l'app
    /// non apre mai due operazioni sul dispositivo insieme.
    private var deviceEnabled: Bool { menu.hasDevice && !menu.isBusy && !deviceWorking }

    private var deviceButton: some View {
        Button { Task { await openDeviceList() } } label: {
            HStack(spacing: 5) {
                Image(systemName: "applewatch")
                Text(t("runmap_device_button")).lineLimit(1)
            }
            .foregroundStyle(deviceHover && deviceEnabled ? settings.chromeOnHighlightColor : Color.primary)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(deviceHover && deviceEnabled ? settings.chromeHighlightColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!deviceEnabled)
        .opacity(deviceEnabled ? 1 : 0.4)
        .help(t("runmap_device_button_help"))
        .onHover { deviceHover = $0 }
        .padding(2)
        .frame(height: 28)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .fixedSize()
    }

    @MainActor private func openDeviceList() async {
        guard let vm = menu.vm, deviceEnabled else { return }
        deviceWorking = true
        defer { deviceWorking = false }
        guard let files = await vm.listDeviceActivities() else { return }
        deviceFiles = files
        deviceUnread = vm.deviceListUnread
        deviceInterrupted = vm.deviceListInterrupted || (files.isEmpty && !menu.hasDevice)   // elenco vuoto con l'orologio già sparito: lettura fallita, non «nessuna attività»
        deviceNote = nil
        showDeviceList = true
    }

    /// Rilegge l'elenco con il foglio aperto (pulsante «Rileggi» o ricollegamento dell'orologio). Al ricollegamento l'app può essere ancora occupata (lettura FIT di
    /// fondo): si attende fino a circa 20 secondi. Le attività già lette in questo collegamento arrivano dalla memoria.
    @MainActor private func rereadDeviceList() async {
        guard let vm = menu.vm else { return }
        var tries = 0
        while showDeviceList, !deviceWorking, !(menu.hasDevice && !menu.isBusy), tries < 40 {
            try? await Task.sleep(for: .milliseconds(500))
            tries += 1
        }
        guard showDeviceList, !deviceWorking, menu.hasDevice, !menu.isBusy else { return }
        deviceWorking = true
        deviceRereading = true
        defer { deviceWorking = false; deviceRereading = false }
        guard let files = await vm.listDeviceActivities() else { return }
        deviceFiles = files
        deviceUnread = vm.deviceListUnread
        deviceInterrupted = vm.deviceListInterrupted || (files.isEmpty && !menu.hasDevice)   // elenco vuoto con l'orologio già sparito: lettura fallita, non «nessuna attività»
    }

    /// Avviso sotto l'elenco: orologio scollegato, rilettura in corso o lettura incompleta (con il pulsante per rileggere).
    @ViewBuilder private var deviceListNotice: some View {
        if !menu.hasDevice {
            Label(t("runmap_device_disconnected"), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
        } else if deviceRereading {
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text(t("runmap_device_rereading")) }.font(.caption).foregroundStyle(.secondary)
        } else if deviceIncomplete {
            HStack(spacing: 8) {
                Label(deviceFiles.isEmpty ? t("runmap_device_interrupted") : String(format: t("runmap_device_incomplete"), deviceUnread), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                Button(t("runmap_device_reread")) { Task { await rereadDeviceList() } }.controlSize(.small).disabled(!deviceEnabled)
            }
        }
    }

    @MainActor private func openDeviceFile(_ file: DeviceActivityFile) async {
        guard let vm = menu.vm, deviceEnabled else { return }
        deviceWorking = true
        defer { deviceWorking = false }
        guard let url = await vm.downloadDeviceActivity(file) else { deviceNote = t("runmap_device_failed"); return }
        showDeviceList = false
        model.load(url: url, disposable: true)
    }

    /// Altezza dell'elenco: metà dello schermo disponibile, tra 220 e 640 punti (a risoluzione bassa non esce dalla finestra, su schermi grandi mostra più righe).
    private var deviceListHeight: CGFloat {
        min(640, max(220, (NSScreen.main?.visibleFrame.height ?? 800) * 0.5))
    }

    private var deviceListSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t("runmap_device_title")).font(.headline)
            if deviceFiles.isEmpty && deviceIncomplete {
                Color.clear.frame(maxWidth: .infinity, minHeight: 90)   // lettura interrotta: non si dice «nessuna attività», l'avviso è sotto
            } else if deviceFiles.isEmpty {
                Text(t("runmap_device_empty")).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 90, alignment: .center).multilineTextAlignment(.center)
            } else {
                List(deviceFiles) { file in
                    Button { Task { await openDeviceFile(file) } } label: {
                        HStack(spacing: 8) {
                            Image(systemName: file.symbolName)
                                .frame(width: 22)
                                .foregroundStyle(file.sport == nil ? .secondary : .primary)
                            VStack(alignment: .leading, spacing: 1) {
                                if let d = file.detailText {
                                    Text(d)   // descrizione · km · tempo
                                    Text(file.name).font(.caption).foregroundStyle(.secondary)
                                } else {
                                    Text(file.name)   // file non letto: resta solo il nome
                                }
                            }
                            if file.pending { Text("PendingHD").font(.caption2).foregroundStyle(.secondary) }
                            Spacer()
                            Text(file.activityDate.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)).foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!deviceEnabled)
                }
                .frame(minHeight: 220, idealHeight: deviceListHeight)
            }
            if let note = deviceNote { Text(note).font(.caption).foregroundStyle(.red) }
            deviceListNotice
            HStack {
                Text(t("runmap_device_note")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(t("runmap_device_close")) { showDeviceList = false }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 520)
    }

    private func placeholder<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content().frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    // MARK: Intestazione

    /// Pannello PacePro: dentro la finestra, sotto il pulsante, con la freccia che parte dal pulsante come in un popover. Un popover vero si centra sul
    /// pulsante e, essendo questo vicino al bordo destro, il pannello da 450 pt sporgeva dalla finestra; qui la posizione si limita ai bordi e la freccia
    /// resta sotto il pulsante (`CalloutShape`). Si chiude con un clic fuori, con Esc o ripremendo il pulsante.
    private func paceProOverlay(_ anchor: Anchor<CGRect>?) -> some View {
        GeometryReader { geo in
            if showPacePro, let anchor {
                let button = geo[anchor]
                let width: CGFloat = 450
                let left = min(max(button.midX - width / 2, 10), max(geo.size.width - width - 12, 10))
                let shape = CalloutShape(arrowX: button.midX - left)
                ZStack(alignment: .topLeading) {
                    Color.clear.contentShape(Rectangle()).onTapGesture { showPacePro = false }
                    PaceProPanel(state: model.pacePro)
                        .padding(.top, CalloutShape.arrowHeight)
                        // Opaco (un materiale traslucido sulla mappa satellitare sfocava e colorava il pannello). L'ombra sta solo sulla forma di sfondo:
                        // applicata a tutta la vista si disegnava anche sotto ogni campo e pulsante del pannello.
                        // Stesso materiale dei popover di sistema (quello del Running Tool della finestra principale), senza base piena: si intravede
                        // ciò che sta dietro, come nella finestra principale. L'ombra è solo quella esterna (l'interno è tolto con la maschera), così
                        // non scurisce il materiale.
                        .background {
                            ZStack {
                                shape.fill(Color.black)
                                    .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
                                    .mask {
                                        Rectangle().padding(-60)
                                            .overlay { shape.blendMode(.destinationOut) }
                                            .compositingGroup()
                                    }
                                PopoverMaterial().clipShape(shape)
                            }
                        }
                        .overlay(shape.stroke(Color.primary.opacity(0.12)))
                        .offset(x: left, y: button.maxY + 1)
                }
                .onExitCommand { showPacePro = false }
            }
        }
    }

    /// Pulsante del Running Tool (stessa forma e icona di quello della finestra principale): apre il pannello PacePro. Con un PacePro in uso ha il fondo
    /// nel colore di selezione. Quello che si scrive vale subito: la previsione del percorso o il confronto dell'attività si ricalcolano.
    private var paceProButton: some View {
        let active = model.livePace != nil
        return Button { showPacePro.toggle() } label: {
            Image(systemName: "figure.run")
                .foregroundStyle(active ? settings.chromeOnHighlightColor : Color.primary)
                .frame(width: 30, height: 24)
                .background(active ? settings.chromeHighlightColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(2)
        .frame(height: 28)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .fixedSize()
        .anchorPreference(key: PaceButtonKey.self, value: .bounds) { $0 }   // dove sta il pulsante: da lì parte la freccia del pannello
        .help(t(model.paceProAvailable ? "runmap_pacepro_button_help" : "runmap_pacepro_recorded_help"))
        .disabled(!model.paceProAvailable)
        .onChange(of: model.paceProAvailable) { _, ok in if !ok { showPacePro = false } }
        .onChange(of: showPacePro) { _, open in if !open { model.applyPacePro() } }
    }

    /// Un solo pulsante per la mappa di Apple e le sue opzioni (stessa forma del pulsante del Running Tool): con la mappa accesa ha il fondo nel colore di
    /// selezione; apre un piccolo pannello con l'interruttore della mappa, la vista (Standard, Satellitare, Ibrida) e «Segui la traccia».
    private var mapOptionsButton: some View {
        Button { showMapOptions.toggle() } label: {
            Image(systemName: "dot.circle.and.pointer.arrow")
                .foregroundStyle(useMapKit ? settings.chromeOnHighlightColor : Color.primary)
                .frame(width: 30, height: 24)
                .background(useMapKit ? settings.chromeHighlightColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(2)
        .frame(height: 28)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .fixedSize()
        .help(t("runmap_map_button_help"))
        .popover(isPresented: $showMapOptions, arrowEdge: .bottom) {
            // Una riga per opzione: nome a sinistra, selettore piccolo allineato a destra.
            VStack(spacing: 12) {
                HStack {
                    Text(t("runmap_use_map"))
                    Spacer(minLength: 16)
                    Toggle(t("runmap_use_map"), isOn: $useMapKit).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                }
                .help(t("runmap_use_map_help"))
                HStack {
                    Text(t("runmap_view"))
                    Spacer(minLength: 16)
                    Picker(t("runmap_view"), selection: $mapStyleName) {
                        Text(t("runmap_view_standard")).tag("standard")
                        Text(t("runmap_view_satellite")).tag("imagery")
                        Text(t("runmap_view_hybrid")).tag("hybrid")
                    }
                    .labelsHidden().pickerStyle(.menu).controlSize(.small).frame(width: 140, alignment: .trailing)   // stessa larghezza per i due menu del popover
                }
                .help(t("runmap_view_help"))
                .disabled(!useMapKit)
                HStack {
                    Text(t("runmap_follow"))
                    Spacer(minLength: 16)
                    Toggle(t("runmap_follow"), isOn: Binding(get: { follow }, set: { setFollow($0) })).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                }
                .help(t("runmap_follow_help"))
                .disabled(!useMapKit)
                Divider()
                HStack {
                    Text(t("runmap_show_km"))
                    Spacer(minLength: 16)
                    Toggle(t("runmap_show_km"), isOn: $showKm).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                }
                .help(t("runmap_show_km_help"))
                HStack {
                    Text(t("runmap_show_songs"))
                    Spacer(minLength: 16)
                    Toggle(t("runmap_show_songs"), isOn: $showSongs).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                }
                .help(t("runmap_show_songs_help"))
                .disabled(model.songs.isEmpty)
                HStack {
                    Text(t("runmap_show_line"))
                    Spacer(minLength: 16)
                    Toggle(t("runmap_show_line"), isOn: $showLine).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                }
                .help(t("runmap_show_line_help"))
                .disabled(!lineToggleApplies)
                if model.sportGuessed {
                    Divider()
                    HStack {
                        Text(t("runmap_sport_choice"))
                        Spacer(minLength: 16)
                        Picker(t("runmap_sport_choice"), selection: Binding(get: { model.sportChoice }, set: { model.sportChoice = $0; model.applySportChoice() })) {
                            Text(t("runmap_sport_auto")).tag("auto")
                            Divider()
                            Text(t(model.isPlan ? "runmap_sport_road" : "runmap_sport_running")).tag("run")
                            Text(t("runmap_sport_trail")).tag("trail")
                            if !model.isPlan {
                                Text(t("runmap_sport_walking")).tag("walk")
                                Text(t("runmap_sport_hiking")).tag("hike")
                                Text(t("runmap_sport_cycling")).tag("bike")
                            }
                        }
                        .labelsHidden().pickerStyle(.menu).controlSize(.small).frame(width: 140, alignment: .trailing)   // stessa larghezza per i due menu del popover
                    }
                    .help(t("runmap_sport_choice_help"))
                }
            }
            .padding(14)
            .frame(width: 270)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.hasTrack ? activityTitle : t("runmap_title")).font(.system(size: 20, weight: .bold)).tracking(-1.0).lineLimit(1).truncationMode(.tail)   // spaziatura tra le lettere ridotta: i titoli con partenza | arrivo sono più lunghi
                if model.hasTrack {
                    Text(headerLine).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                }
            }
            Spacer()
            paceProButton
            if model.hasTrack {
                mapOptionsButton
            }
            if model.hasTrack { openButton; deviceButton }   // con un messaggio d'errore bastano i pulsanti sotto il messaggio
        }
        .task(id: placeKey) { await loadPlace() }
        .task(id: deviceNamesKey) { await loadProductNames() }
    }

    private var deviceNamesKey: String { "\(model.fileName)-\(model.devices.count)-\(model.fileId?.product ?? 0)" }

    /// Nomi dei prodotti Garmin dal loro codice (orologio e sensori del file); nessun dato del file lascia il Mac, vedi `DeviceImageService.productNames`.
    private func loadProductNames() async {
        guard !model.isPlan, model.hasTrack else { return }
        var ids = Set<Int>()
        for d in model.devices + (model.fileId.map { [$0] } ?? []) where d.manufacturer == 1 { if let p = d.product { ids.insert(p) } }
        guard !ids.isEmpty else { return }
        let names = await DeviceImageService.productNames(forProducts: ids)
        guard !Task.isCancelled, !names.isEmpty else { return }
        model.productNames = names
    }

    /// Titolo: la gara (5K, 10K, Mezza Maratona, Maratona) se la distanza è ben definita, poi la località con la mappa di Apple accesa («Maratona · Nizza | Cannes»).
    /// Il tipo di attività (Corsa, Trail…) sta nella riga sotto il titolo, dopo la data. Senza gara e senza località il titolo è il tipo di attività (e la riga sotto non lo ripete).
    /// Un GPX mantiene il suo titolo, seguito dalla località.
    private var activityTitle: String {
        if model.isPlan {
            var parts = [model.planTitle ?? t("runmap_plan_label")]
            if titleShowsPlace, let place = model.place { parts.append(place) }
            return parts.joined(separator: " · ")
        }
        var parts: [String] = []
        if let race = raceLabel { parts.append(race) }
        if titleShowsPlace, let place = model.place { parts.append(place) }
        return parts.isEmpty ? sportName : parts.joined(separator: " · ")
    }

    private var titleShowsPlace: Bool { useMapKit && !(model.place ?? "").isEmpty }

    /// Gara per una corsa su strada o pista di distanza ben definita, dalla distanza nominale con 1% di tolleranza in meno per il GPS
    /// (fino a: 5K 5,5 km · 10K 10,6 km · mezza 22 km · maratona 43 km). Trail e tapis roulant non hanno gara.
    private var raceLabel: String? {
        guard !model.isPlan, let meters = model.totalDistance else { return nil }
        switch (model.sport, model.subSport) {
        case (1, 1), (1, 3): return nil
        case (1, _): break
        default: return nil
        }
        let km = meters / 1000
        let races: [(nominal: Double, upTo: Double, key: String)] = [
            (5, 5.5, "runmap_race_5k"), (10, 10.6, "runmap_race_10k"), (21.0975, 22, "runmap_race_half"), (42.195, 43, "runmap_race_marathon")]
        guard let race = races.first(where: { km >= $0.nominal * 0.99 && km < $0.upTo }) else { return nil }
        return t(race.key)
    }

    /// Messaggio del file che non si può mostrare (vedi `RunMapModel.Failure`).
    private func failureText(_ f: RunMapModel.Failure) -> String {
        switch f {
        case .invalid: return t("runmap_error_invalid")
        case .noPace: return t("runmap_error_nopace")
        case .noGPS: return t("runmap_error_nogps")
        case .notActivity: return t("runmap_error_notactivity")
        case .wrongFormat: return t("runmap_error_gpxfit")
        case .noGPSActivity(let a):
            var parts = [sportLabel(a.sport, a.subSport)]
            if let d = a.distance, d > 0 { parts.append(String(format: "%.2f %@", d / model.unitMeters, model.distUnit)) }
            if let s = a.timer, s > 0 { parts.append(Self.clock(s)) }
            return String(format: t("runmap_error_nogps_activity"), parts.joined(separator: " · "))
        }
    }

    private var sportName: String { sportLabel(model.sport, model.subSport) }

    private func sportLabel(_ sport: Int?, _ subSport: Int?) -> String {
        switch (sport, subSport) {
        case (1, 1): return t("runmap_sport_treadmill")
        case (1, 3): return t("runmap_sport_trail")
        case (1, 4): return t("runmap_sport_track")
        case (1, _): return t("runmap_sport_running")
        case (2, _): return t("runmap_sport_cycling")
        case (5, _): return t("runmap_sport_swimming")
        case (10, _): return t("runmap_sport_training")
        case (11, _): return t("runmap_sport_walking")
        case (17, _): return t("runmap_sport_hiking")
        default: return t("runmap_sport_other")
        }
    }

    private var placeKey: String { "\(useMapKit)-\(model.fileName)-\(model.start?.timeIntervalSince1970 ?? 0)-\(model.points.count)" }

    /// Località di partenza e, se l'arrivo è a più di 2 km dalla partenza e in un'altra località, anche quella di arrivo («Nice | Cannes»).
    /// Solo con la mappa di Apple accesa e una volta per file: ad Apple vanno solo il punto di partenza e quello di arrivo,
    /// arrotondati a 2 decimali (circa 1 km), mai il percorso; nulla finisce in log. Se la richiesta fallisce il titolo resta senza località.
    private func loadPlace() async {
        guard useMapKit, model.hasTrack, model.place == nil, let first = model.coordinates.first, let last = model.coordinates.last else { return }
        func city(_ c: CLLocationCoordinate2D) async -> String? {
            let rounded = CLLocation(latitude: (c.latitude * 100).rounded() / 100, longitude: (c.longitude * 100).rounded() / 100)
            guard let request = MKReverseGeocodingRequest(location: rounded) else { return nil }
            let items = try? await request.mapItems
            guard let rep = items?.first?.addressRepresentations else { return nil }
            return rep.cityName ?? rep.cityWithContext
        }
        let start = await city(first)
        guard !Task.isCancelled else { return }
        var text = start
        let apart = CLLocation(latitude: first.latitude, longitude: first.longitude).distance(from: CLLocation(latitude: last.latitude, longitude: last.longitude))
        if apart > 2000, let finish = await city(last), finish != start, !Task.isCancelled {
            text = [start, finish].compactMap { $0 }.joined(separator: " | ")
        }
        guard !Task.isCancelled, let text else { return }
        model.place = text
    }

    private var headerLine: String {
        var parts: [String] = []
        if model.isPlan { parts.append(t("runmap_plan_label")) }
        if let s = model.start {
            parts.append(s.formatted(date: .abbreviated, time: .shortened))
        }
        if !model.isPlan, raceLabel != nil || titleShowsPlace { parts.append(sportName) }   // il tipo di attività, quando il titolo non è già il tipo
        if let d = model.totalDistance { parts.append(model.formatDistance(d)) }
        if model.isPlan, let up = model.ascent, let down = model.descent {
            parts.append(String(format: "D+ %.0f m  D− %.0f m", up, down))
        }
        parts.append(Self.clock(model.duration))
        if let line = deviceSummary { parts.append(line) }
        return parts.joined(separator: "  ·  ")
    }

    // MARK: Dispositivo e sensori del file FIT

    private func manufacturerName(_ id: Int?) -> String? {
        guard let id else { return nil }
        switch id {
        case 1: return "Garmin"
        case 23: return "Suunto"
        case 63: return "Specialized"
        case 123: return "Polar"
        case 289: return "Hammerhead"
        case 294: return "COROS"
        default: return t("runmap_dev_maker", "\(id)")
        }
    }

    private func accessoryType(_ type: Int?) -> String {
        switch type {
        case 120: return t("runmap_dev_hr")
        case 124: return t("runmap_dev_footpod")
        case 11: return t("runmap_dev_power")
        case 121: return t("runmap_dev_speedcad")
        case 122: return t("runmap_dev_cadence")
        case 123: return t("runmap_dev_speed")
        case 31: return t("runmap_dev_muscle")
        case 30: return t("runmap_dev_rdpod")   // Running Dynamics Pod (il tipo 30 compare anche nella HRM-Pro, che ha la dinamica di corsa)
        default: return t("runmap_dev_sensor")
        }
    }

    /// Nome del dispositivo: la marca e, per un orologio Garmin, il nome del prodotto dall'elenco del Connect IQ Store; senza nome resta la sola marca
    /// (i codici numerici non si mostrano). Un sensore senza marca resta senza nome.
    private func deviceName(_ d: FITDevice) -> String? {
        guard let maker = manufacturerName(d.manufacturer) else { return d.name.isEmpty ? nil : d.name }
        if !d.name.isEmpty { return maker + " " + d.name }
        guard d.manufacturer == 1, let p = d.product, let name = model.productNames[p] else { return maker }   // niente codici numerici: senza nome resta la marca
        return maker + " " + name
    }

    /// Riga corta (dispositivo, versione del software, sensori esterni) da aggiungere alla riga sotto il titolo.
    /// Nel file ci sono solo codici numerici di costruttore e prodotto: il nome viene dall'elenco di Garmin (vedi `loadProductNames`).
    private var deviceSummary: String? {
        guard !model.isPlan else { return nil }
        var main = model.devices.first(where: { $0.index == 0 })
        if var f = model.fileId {
            // file_id e device_info 0 descrivono lo stesso dispositivo: si completano a vicenda.
            if let m = main { f.software = m.software; f.manufacturer = f.manufacturer ?? m.manufacturer; f.product = f.product ?? m.product; if f.name.isEmpty { f.name = m.name } }
            main = f
        }
        let accessories = model.devices.filter(\.isAccessory)
        guard main != nil || !accessories.isEmpty else { return nil }
        var line: [String] = []
        if let d = main {
            var s = deviceName(d) ?? t("runmap_dev_device")   // es. «Garmin Edge 530», o «Garmin»
            if let sw = d.software { s += " · sw " + String(format: "%g", sw) }
            line.append(s)
        }
        // Un sensore che il file elenca con più profili (una fascia cardio con anche footpod e dinamica di corsa) ha lo stesso numero di serie: è un solo
        // accessorio, descritto con il profilo più importante. Senza numero di serie ogni voce resta separata.
        func rank(_ type: Int?) -> Int { [120, 11, 121, 122, 123, 124, 30, 31].firstIndex(of: type ?? -1) ?? 99 }
        var merged: [FITDevice] = []
        for a in accessories {
            if let serial = a.serial, let i = merged.firstIndex(where: { $0.serial == serial }) {
                if rank(a.type) < rank(merged[i].type) { merged[i].type = a.type }
                if merged[i].manufacturer == nil { merged[i].manufacturer = a.manufacturer }
            } else {
                merged.append(a)
            }
        }
        for a in merged {
            let label = accessoryType(a.type)
            // «Fascia cardio Garmin», «Sensore di potenza Specialized»: tipo e, se il file la riporta, la marca (nel nome dell'accessorio si tiene solo la marca)
            line.append(manufacturerName(a.manufacturer).map { "\(label) \($0)" } ?? label)
        }
        return line.joined(separator: " · ")
    }

    // MARK: Traccia

    @ViewBuilder private var track: some View {
        if useMapKit { appleMap } else { offlineTrack }
    }

    /// Mappa di Apple (MapKit): richiede la rete, le tessere della zona sono richieste ad Apple. Stessa traccia e stessi segni dello sfondo semplificato.
    private var appleMap: some View {
        let last = max(model.coordinates.count - 1, 0)
        // Inizio di ogni brano lungo la traccia: pallino con la nota (o il manubrio per le PowerSong) e titolo a destra («7 · Titolo»), come i punti di interesse di Apple.
        let ticks: [RunMapSongTick] = model.songStarts.enumerated().compactMap { i, start in
            let time = start + model.offset
            guard time > 0, time < model.duration, !model.coordinates.isEmpty, i < model.songs.count else { return nil }
            let at = min(model.index(at: time), last)
            return RunMapSongTick(index: i, coordinate: model.coordinates[at], title: model.songs[i].title, artist: model.songs[i].artist,
                                  power: model.songs[i].isPowerSong, dist: model.points[min(at, model.points.count - 1)].distance ?? 0)
        }
        let shown = Set(Self.thinSongs(ticks.map { ($0.power, $0.dist) }, gap: songGap))
        // Con la mappa inclinata (3D) l'orizzonte arriva a qualche chilometro: i segni dei km, dei brani e dei punti ancora lontani lungo il percorso comparirebbero
        // in alto, ai bordi, molto prima di essere raggiunti (con un percorso che torna vicino a sé stesso sembrano fuori traccia). Con l'inseguimento inclinato si
        // mostrano solo quelli entro 2,5 volte la distanza della telecamera dal pallino.
        let hereNow = model.coordinate(at: model.position)
        let nearRadius: Double = follow && followPitch > 30 ? followDistanceClamped * 2.5 : .infinity
        func isNear(_ c: CLLocationCoordinate2D) -> Bool {
            guard nearRadius.isFinite, let h = hereNow else { return true }
            let dy = (c.latitude - h.latitude) * 111_320
            let dx = (c.longitude - h.longitude) * 111_320 * cos(h.latitude * .pi / 180)
            return dx * dx + dy * dy <= nearRadius * nearRadius
        }
        // Inseguimento in play: la mappa non risponde ai gesti (trackpad o mouse), si governa solo con i controlli disegnati dall'app: il pizzico
        // faceva saturare la CPU e la memoria. In pausa, o senza inseguimento, la mappa è libera (spostare, ruotare, zoom).
        return Map(position: $camera, interactionModes: follow && model.isPlaying ? [] : .all, scope: mapScope) {
            if showLine || !lineToggleApplies {
                MapPolyline(coordinates: model.mapLine).stroke(settings.accentColor, lineWidth: 6)
            }
            if let first = model.coordinates.first, isNear(first) {
                Annotation("", coordinate: first) { marker(.green, 10) }
            }
            if let end = model.coordinates.last, isNear(end) {
                Annotation("", coordinate: end) { marker(.red, 10) }
            }
            ForEach(Array(model.waypoints.enumerated()).filter { isNear(CLLocationCoordinate2D(latitude: $0.element.lat, longitude: $0.element.lon)) }, id: \.offset) { _, w in
                Annotation(w.name, coordinate: CLLocationCoordinate2D(latitude: w.lat, longitude: w.lon)) {
                    Circle().fill(Color.yellow).frame(width: 9, height: 9).overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 1.5))
                }
            }
            if showKm {
                ForEach(Self.thinKm(model.kmMarkers.filter { $0.n % kmStep == 0 }, gap: kmGap).filter { isNear($0.coordinate) }, id: \.n) { m in
                    Annotation("", coordinate: m.coordinate) { kmCapsule(m) }
                }
            }
            if showSongs {
                ForEach(ticks.enumerated().filter { shown.contains($0.offset) && isNear($0.element.coordinate) }.map(\.element), id: \.index) { tick in
                    Annotation("", coordinate: tick.coordinate) { songMarker(tick, titles: songTitles) }
                }
            }
            if !centerLocked, let here = model.coordinate(at: model.position) {
                Annotation("", coordinate: here) { marker(settings.accentColor, 20) }
            }
        }
        .overlay {
            if centerLocked { marker(settings.accentColor, 20).allowsHitTesting(false) }   // centro della mappa = centro della telecamera
        }
        // Edifici in 3D solo da vicino e a mappa ferma sotto le dita: da lontano, con l'inclinazione, sono centinaia di edifici da disegnare
        // a ogni fotogramma e MapKit può saturare la CPU e la memoria.
        .mapStyle(currentMapStyle(realistic: follow && (!camera.positionedByUser || !model.isPlaying) && followDistance <= 1200))   // in pausa il rilievo resta anche dopo un gesto: senza, le viste satellitari tornano in 2D
        // Controlli nativi (zoom, inclinazione, bussola) tutti in colonna a destra, dall'alto: quelli standard sono tolti e rimessi qui.
        .mapControls { }
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 10) {
                if follow {
                    followControls   // con il seguimento acceso zoom e inclinazione sono nostri: quelli di MapKit verrebbero sovrascritti a ogni passo
                } else {
                    MapZoomStepper(scope: mapScope)
                    MapPitchSlider(scope: mapScope)
                }
                MapCompass(scope: mapScope)
            }
            .tint(settings.accentColor)   // controlli nativi di MapKit (inclinazione 3D, zoom): proviamo a dare loro il colore dell'interfaccia invece di quello di Sistema
            .padding(10)
        }
        .mapScope(mapScope)   // la mappa (con `scope:`) e i controlli devono stare sotto lo stesso ambito
        .onMapCameraChange(frequency: .onEnd) { context in
            tracker.reported = context.camera
            tracker.region = context.region
            // Lato lungo dell'area visibile in metri; con la mappa inclinata la regione comprende l'orizzonte, quindi si usa anche la distanza della camera.
            let r = context.region
            let spanMeters = max(r.span.latitudeDelta * 111_000, r.span.longitudeDelta * 111_000 * cos(r.center.latitude * .pi / 180))
            updateKmStep(visibleMeters: min(spanMeters, context.camera.distance))
            adoptUserChange()
        }
        // Appena l'utente prende la mappa con un gesto, lo scorrimento va in pausa: il marcatore non scappa via mentre si guarda altrove.
        .onChange(of: camera) { _, new in
            if new.positionedByUser { tracker.lastGesture = Date() }
            if follow && new.positionedByUser && model.isPlaying {
                pausedByGesture = true
                model.stop()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12)))
        // Alla comparsa della mappa (anche dopo aver aperto un altro file): con il seguimento acceso si riparte seguendo la nuova traccia in
        // 3D, altrimenti si inquadra tutto il percorso.
        .onAppear { if follow { updateFollow(first: true) } else { camera = .rect(model.mapRect) } }
        .onChange(of: model.points.count) { _, _ in if follow { updateFollow(first: true) } else { camera = .rect(model.mapRect) } }
        // Cambiando le dimensioni della finestra (ingrandita, ridotta, schermo intero) la mappa mantiene lo zoom di prima: la traccia resterebbe
        // piccola in mezzo o tagliata. Senza il seguimento della traccia si inquadra di nuovo tutto il percorso, centrato, nella nuova area
        // (anche dopo uno zoom o uno spostamento fatti a mano: `positionedByUser` resta vero dopo un gesto e non si può usare come condizione).
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { _ in
            if !follow && model.hasTrack {
                fitNudge.toggle()
                let e = fitNudge ? 1.0 : -1.0
                camera = .rect(model.mapRect.insetBy(dx: e, dy: e))
            }
        }
        .onChange(of: model.position) { _, _ in
            updateFollow(first: false)
            recenterIfNeeded()
        }
        .onChange(of: model.offset) { _, _ in updateFollow(first: false) }
        .onChange(of: model.kmMarkers.count) { _, _ in updateKmStepFromRoute() }
        .onChange(of: model.songs.count) { _, _ in if tracker.visibleMeters > 0 { updateKmStep(visibleMeters: tracker.visibleMeters) } }
        .onChange(of: settings.runningUnit) { _, _ in model.rebuildKmMarkers() }   // cambio di unità nelle Impostazioni: capsule e misure seguono
        .onAppear { updateKmStepFromRoute() }
        .onChange(of: model.isPlaying) { _, playing in
            // Con l'inseguimento il pallino resta al centro anche in pausa (stessa posizione in play e in pausa); lo lascia solo se l'utente sposta la mappa.
            if !playing { setCenterLocked(follow && !freeCamera && !camera.positionedByUser) }
        }
    }

    // MARK: Brani sulla mappa (stile dei punti di interesse)

    private static let powerColor = Color(red: 0.93, green: 0.16, blue: 0.18)

    /// Posizioni dei brani da mostrare: mai due a meno di `gap` metri lungo il percorso; prima le PowerSong, poi gli altri brani dove resta posto.
    private static func thinSongs(_ items: [(power: Bool, dist: Double)], gap: Double) -> [Int] {
        guard gap > 0 else { return Array(items.indices) }
        var kept: [Int] = []
        for pass in [true, false] {
            for i in items.indices where items[i].power == pass && !kept.contains(where: { abs(items[$0].dist - items[i].dist) < gap }) { kept.append(i) }
        }
        return kept
    }

    private func songColor(_ power: Bool) -> Color { power ? Self.powerColor : settings.accentColor }

    /// Mappa scura (tema scuro, satellitare o ibrida): titoli bianchi con alone nero; altrimenti del colore del pallino con alone chiaro.
    private var onDarkMap: Bool { colorScheme == .dark || mapStyleName != "standard" }

    private func songBadge(power: Bool) -> some View {
        Image(systemName: power ? "dumbbell.fill" : "music.note")
            .font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white)
            .frame(width: 21, height: 21)
            .background(Circle().fill(songColor(power).gradient))
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))   // bordo bianco come i punti di interesse di Apple
            .shadow(color: .black.opacity(0.28), radius: 3, y: 1.5)   // ombra morbida sotto
    }

    private func songMarker(_ tick: RunMapSongTick, titles: Bool) -> some View {
        let halo = onDarkMap ? Color.black.opacity(0.85) : Color.white
        let textColor = onDarkMap ? Color.white : songColor(tick.power).mix(with: .black, by: 0.3)   // tono più scuro del pallino, come i POI
        return songBadge(power: tick.power)
            .overlay(alignment: .leading) {
                if titles {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(tick.title).font(.system(size: 12.5, weight: .semibold))
                        if !tick.artist.isEmpty { Text(tick.artist).font(.system(size: 11, weight: .medium)).opacity(0.85) }
                    }
                        .foregroundStyle(textColor)
                        // Contorno: quattro ombre senza sfocatura spostate in croce (si sommano in un bordo pieno), poi un'ombra morbida più larga.
                        .shadow(color: halo, radius: 0, x: 1.2, y: 0).shadow(color: halo, radius: 0, x: -1.2, y: 0)
                        .shadow(color: halo, radius: 0, x: 0, y: 1.2).shadow(color: halo, radius: 0, x: 0, y: -1.2)
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        .multilineTextAlignment(.leading)
                        .frame(width: 170, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .offset(x: 27)   // a destra del pallino (la sovrapposizione non sposta il pallino dal suo punto)
                }
            }
            .allowsHitTesting(false)
    }

    // MARK: Capsule dei chilometri

    private var kmTeal: Color { colorScheme == .dark ? Color.teal : Color(red: 0.0, green: 0.40, blue: 0.46) }

    /// «Km 3», con in coda «avanti 0:12» o «indietro 0:30» rispetto al PacePro (solo attività FIT aperta dalla Custom; se coincidono, nulla).
    private func kmLabel(_ m: RunMapModel.KmMarker) -> Text {
        let head = Text("\(model.distUnit.capitalized) \(m.n)").foregroundColor(kmTeal)
        guard let d = m.delta, Int(abs(d).rounded()) >= 1 else { return head.font(.system(size: 12.5, weight: .semibold).monospacedDigit()) }
        let sec = Int(abs(d).rounded())
        let tail = Text(" · " + t(d > 0 ? "runmap_km_ahead" : "runmap_km_behind", String(format: "%d:%02d", sec / 60, sec % 60)))
            .foregroundColor(d > 0 ? Color.green : Color.orange)
        return Text("\(head)\(tail)").font(.system(size: 12.5, weight: .semibold).monospacedDigit())
    }

    /// Stessa capsula turchese dell'elenco della Custom, con un fondo sfocato sotto perché sulla mappa si legga.
    private func kmCapsule(_ m: RunMapModel.KmMarker) -> some View {
        kmLabel(m).lineLimit(1).fixedSize()
            .padding(.horizontal, 8).frame(height: 20)
            .background {
                Capsule().fill(.regularMaterial)
                Capsule().fill(Color.teal.opacity(colorScheme == .dark ? 0.18 : 0.28))
            }
            .allowsHitTesting(false)
    }

    private static func kmStep(visibleMeters: Double, unitMeters: Double) -> Int {
        for s in [1, 2, 5, 10, 20, 50, 100] where Double(s) * unitMeters >= visibleMeters / 8 { return s }
        return 200
    }

    /// Aggiorna il passo delle capsule (solo se cambia: la vista non va ridisegnata a ogni movimento della mappa).
    private func updateKmStep(visibleMeters: Double) {
        let s = Self.kmStep(visibleMeters: visibleMeters, unitMeters: model.unitMeters)
        if s != kmStep { kmStep = s }
        // Brani: da lontano ne resta uno ogni tanti (le PowerSong sempre), il titolo compare solo da vicino.
        tracker.visibleMeters = visibleMeters
        let raw = visibleMeters / 10
        let gap = raw < 40 ? 0 : pow(2, ceil(log2(raw)))   // a scalini (potenze di 2): lo stato cambia solo ogni tanto
        if gap != songGap { songGap = gap }
        let titles = visibleMeters <= 1500
        if titles != songTitles { songTitles = titles }
        // Capsule dei km: due capsule non più vicine di circa 1/12 del lato lungo visibile (in percorsi di andata e ritorno km lontani cadono nello stesso punto).
        let rawKm = visibleMeters / 12
        let gapKm = rawKm < 30 ? 0 : pow(2, (log2(rawKm) * 2).rounded(.up) / 2)   // scalini di √2: lo stato cambia solo ogni tanto
        if gapKm != kmGap { kmGap = gapKm }
    }

    /// Toglie le capsule che ne coprirebbero un'altra: precedenza ai multipli di 10 km, poi di 5, poi agli altri in ordine.
    private static func thinKm(_ all: [RunMapModel.KmMarker], gap: Double) -> [RunMapModel.KmMarker] {
        guard gap > 0, all.count > 1 else { return all }
        func rank(_ n: Int) -> Int { n % 10 == 0 ? 0 : (n % 5 == 0 ? 1 : 2) }
        let order = all.sorted { rank($0.n) != rank($1.n) ? rank($0.n) < rank($1.n) : $0.n < $1.n }
        var kept: [(m: RunMapModel.KmMarker, loc: CLLocation)] = []
        for m in order {
            let loc = CLLocation(latitude: m.coordinate.latitude, longitude: m.coordinate.longitude)
            if !kept.contains(where: { $0.loc.distance(from: loc) < gap }) { kept.append((m, loc)) }
        }
        return kept.map(\.m).sorted { $0.n < $1.n }
    }

    private func updateKmStepFromRoute() {
        guard let c = model.coordinates.first else { return }
        let rect = model.mapRect
        guard !rect.isNull, rect.size.width > 0 else { return }
        updateKmStep(visibleMeters: max(rect.size.width, rect.size.height) / MKMapPointsPerMeterAtLatitude(c.latitude))
    }

    private func setCenterLocked(_ on: Bool) {
        if centerLocked != on { centerLocked = on }   // si scrive solo se cambia: a 60 aggiornamenti al secondo ridisegnerebbe la vista a ogni passo
    }

    /// Con la vista satellitare o ibrida (immagini e edifici in 3D molto più pesanti) la mappa non fa a tempo a disegnare sopra ×30: ×60 e ×120
    /// restano disponibili solo con la vista standard o senza la mappa di Apple.
    /// Il limite vale solo per le viste satellitari con «Segui la traccia» acceso: è il 3D fotorealistico, ridisegnato a ogni passo, a non fare in tempo
    /// (e a dare problemi) a ×60 e ×120. Senza inseguimento la mappa non è in 3D e tutte le velocità sono ammesse.
    private var maxSpeedForView: Double { useMapKit && follow && mapStyleName != "standard" ? 30 : 120 }

    private func limitSpeedForView() {
        if model.playSpeed > maxSpeedForView { model.playSpeed = maxSpeedForView }
    }

    /// Stile della mappa scelto nel menu «Vista»; il rilievo in 3D (solo da vicino e a mappa ferma sotto le dita) vale per tutti e tre.
    private func currentMapStyle(realistic: Bool) -> MapStyle {
        let elevation: MapStyle.Elevation = realistic ? .realistic : .flat
        switch mapStyleName {
        case "imagery": return .imagery(elevation: elevation)
        case "hybrid": return .hybrid(elevation: elevation)
        default: return .standard(elevation: elevation)
        }
    }

    // MARK: Pallino al centro senza inseguimento

    /// Senza «Segui la traccia», in play, se l'utente ha ingrandito la mappa (il percorso non è più tutto in vista) il pallino resta sempre al centro e
    /// la mappa scorre sotto di lui in modo continuo, come con l'inseguimento ma senza rotazione né inclinazione: stesso zoom, stessa orientazione
    /// e inclinazione scelti dall'utente. Con il percorso tutto in vista la mappa non si muove. Aggiornamenti senza animazione (con l'animazione la
    /// mappa restava indietro e andava a scatti), diradati come nell'inseguimento; non interviene durante un gesto dell'utente.
    private func recenterIfNeeded() {
        guard !follow else { model.setTickRate(30); return }   // con l'inseguimento (3D) il pallino fisso lo gestisce `updateFollow`; il 60 al secondo è solo per la mappa 2D
        guard useMapKit, model.isPlaying, let seen = tracker.reported, let region = tracker.region,
              let here = model.coordinate(at: model.position) else { model.setTickRate(30); setCenterLocked(false); return }
        // Zoom: la zona visibile è più piccola di quella che inquadra tutta la traccia (con il suo margine).
        let whole = MKCoordinateRegion(model.mapRect)
        guard region.span.latitudeDelta < whole.span.latitudeDelta * 0.9 || region.span.longitudeDelta < whole.span.longitudeDelta * 0.9 else {
            model.setTickRate(30)
            setCenterLocked(false)
            return
        }
        // La mappa scorre sotto il pallino: cursore a 60 aggiornamenti al secondo (a 30 lo scorrimento si vedeva a scatti).
        model.setTickRate(seen.distance <= 1200 ? 40 : 30)   // PROVA scatti: era 60 (più dello schermo?); stesso ritmo dell'inseguimento 3D
        let now = Date()
        // Durante un gesto il pallino torna sul suo punto della mappa (l'utente può averla spostata); a gesto finito si ricentra.
        guard now.timeIntervalSince(tracker.lastGesture) > 1.0 else { setCenterLocked(false); return }
        setCenterLocked(true)
        let interval = seen.distance <= 1200 ? 0.022 : (seen.distance <= 2000 ? 0.045 : 0.08)   // PROVA scatti: era 0.014 (circa 70 al secondo)
        guard now.timeIntervalSince(tracker.lastRecenter) >= interval else { return }
        tracker.lastRecenter = now
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            camera = .camera(MapCamera(centerCoordinate: here, distance: seen.distance, heading: seen.heading, pitch: seen.pitch))
        }
    }

    // MARK: Segui la traccia

    /// A fine gesto: zoom e inclinazione scelti dall'utente si adottano (il seguimento riprende da lì); centro spostato o direzione
    /// ruotata di molto = ha preso il controllo e il seguimento si spegne.
    private func adoptUserChange() {
        guard follow, camera.positionedByUser, let seen = tracker.reported, let mine = tracker.lastSet else { return }
        // In pausa la mappa è libera (zoom, spostamento, rotazione, inclinazione): nulla si ricentra al rilascio del mouse. Si ricordano solo zoom e
        // inclinazione scelti, per quando si rimette in play; lì la telecamera torna sul pallino (`onChange(of: model.isPlaying)`).
        if !model.isPlaying && !pausedByGesture {
            freeCamera = true
            setCenterLocked(false)   // la mappa è stata spostata a mano: il pallino torna sul suo punto reale
            followDistance = min(max(seen.distance, Self.followRange.lowerBound), Self.followRange.upperBound)
            let pitch = min(max(seen.pitch, 0), 85)
            if abs(followPitch - pitch) > 0.01 {
                ignorePitchChange = true   // `onChange(of: followPitch)` richiamerebbe `updateFollow` e la rotazione tornerebbe sulla direzione della traccia
                followPitch = pitch
            }
            return
        }
        let away = CLLocation(latitude: seen.centerCoordinate.latitude, longitude: seen.centerCoordinate.longitude)
            .distance(from: CLLocation(latitude: mine.centerCoordinate.latitude, longitude: mine.centerCoordinate.longitude))
        let turned = abs((seen.heading - mine.heading + 540).truncatingRemainder(dividingBy: 360) - 180)
        if away > max(80, mine.distance * 0.2) || turned > 25 {
            follow = false           // mappa spostata o ruotata: seguimento spento, lo scorrimento resta in pausa
            pausedByGesture = false
            resumeFollowOnPlay = true
            return
        }
        followDistance = min(max(seen.distance, Self.followRange.lowerBound), Self.followRange.upperBound)
        followPitch = min(max(seen.pitch, 0), 85)
        updateFollow(first: false, force: true)
        if pausedByGesture {          // solo zoom o inclinazione: il seguimento riprende da dove era
            pausedByGesture = false
            model.togglePlay()
        }
    }

    /// Zoom (+ e −) del seguimento: cambia la distanza della telecamera dal marcatore.
    private func zoomFollow(by factor: Double) {
        followDistance = min(max(followDistanceClamped * factor, Self.followRange.lowerBound), Self.followRange.upperBound)
        if !applyFreeCamera() { updateFollow(first: false, force: true) }
    }

    /// In pausa, dopo che l'utente ha mosso la mappa, i pulsanti + / − e il cursore dell'inclinazione cambiano solo zoom e inclinazione della
    /// telecamera com'è adesso (centro e rotazione scelti dall'utente restano). Vero se l'ha applicato; falso negli altri casi (in play, o mappa mai toccata).
    private func applyFreeCamera() -> Bool {
        guard follow, !model.isPlaying, freeCamera, let seen = tracker.reported else { return false }
        camera = .camera(MapCamera(centerCoordinate: seen.centerCoordinate, distance: followDistanceClamped, heading: seen.heading, pitch: followPitch))
        return true
    }

    /// Zoom e inclinazione per il seguimento, con lo stesso aspetto dei controlli di MapKit (colonna a destra).
    private var followControls: some View {
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                Button { zoomFollow(by: 1 / 1.4) } label: { Image(systemName: "plus").frame(width: 30, height: 30).contentShape(Rectangle()) }
                    .disabled(followDistanceClamped <= Self.followRange.lowerBound + 0.5)
                    .help(t("runmap_zoom_in"))
                Divider().frame(width: 20)
                Button { zoomFollow(by: 1.4) } label: { Image(systemName: "minus").frame(width: 30, height: 30).contentShape(Rectangle()) }
                    .disabled(followDistanceClamped >= Self.followRange.upperBound - 0.5)
                    .help(t("runmap_zoom_out"))
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            VStack(spacing: 2) {
                Text(followPitch < 5 ? "2D" : "3D").font(.caption.weight(.semibold))
                RunMapVerticalSlider(value: $followPitch, range: 0...85)   // minimo in alto (2D), come il cursore di MapKit
                    .frame(width: 22, height: 80)
                    .onChange(of: followPitch) { _, _ in
                        if ignorePitchChange { ignorePitchChange = false; return }
                        if !applyFreeCamera() { updateFollow(first: false, force: true) }
                    }
                    .help(t("runmap_tilt_help"))
            }
            .padding(.vertical, 6).padding(.horizontal, 4)
            .frame(width: 32)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func setFollow(_ on: Bool) {
        resumeFollowOnPlay = false
        freeCamera = false
        follow = on
        if on {
            updateFollow(first: true)
            // Anche un attimo dopo: a mappa ferma la prima inquadratura può arrivare mentre la vista si sta ancora aggiornando e restare decentrata.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 200_000_000)
                if follow { updateFollow(first: true) }
            }
        } else {
            tracker.lastSet = nil
            setCenterLocked(false)
            withAnimation { camera = .rect(model.mapRect) }   // ritorno alla panoramica in 2D
        }
    }

    /// Porta la telecamera sul marcatore, senza animazione, a ogni passo dello scorrimento (30 al secondo). La direzione è quella tra i punti a ±15 s dall'istante
    /// corrente, ammorbidita per non ruotare a scatti.
    private func updateFollow(first: Bool, force: Bool = false) {
        guard follow, !model.coordinates.isEmpty else { return }
        let now = Date()
        // Più la telecamera è lontana, più la mappa ha da disegnare: gli aggiornamenti si diradano (30, 20 o 12 al secondo).
        let interval = followDistanceClamped <= 1200 ? 0.025 : (followDistance <= 2000 ? 0.045 : 0.08)
        if !first && !force && now.timeIntervalSince(lastFollowUpdate) < interval { return }
        lastFollowUpdate = now
        // Mentre l'utente muove la mappa (zoom, inclinazione, spostamento) non si tocca la telecamera: si riprende a fine gesto.
        if !first && !force && (camera.positionedByUser || freeCamera) { setCenterLocked(false); return }
        // In play la telecamera è sul pallino a ogni passo: il pallino si disegna fisso al centro della vista (anche in 3D), senza vibrare.
        // Pallino fisso al centro in tutte le viste: il segno sulla mappa, nel 3D fotorealistico, sparisce sotto il rilievo e gli edifici (provato il 7/12).
        setCenterLocked(true)   // inseguimento attivo e telecamera sul pallino: sempre al centro, in play come in pausa (la posizione misurata sul rilievo 3D non è affidabile)
        let last = model.coordinates.count - 1
        guard let center = model.coordinate(at: model.position) else { return }
        let a = model.coordinates[min(model.index(at: max(0, model.position - 15)), last)]
        let b = model.coordinates[min(model.index(at: min(model.duration, model.position + 15)), last)]
        let apart = CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
        if apart > 5 {
            let target = Self.bearing(from: a, to: b)
            if first {
                followHeading = target
            } else {
                let delta = (target - followHeading + 540).truncatingRemainder(dividingBy: 360) - 180
                followHeading = (followHeading + delta * 0.15 + 360).truncatingRemainder(dividingBy: 360)
            }
        }
        let cam = MapCamera(centerCoordinate: center, distance: followDistanceClamped, heading: followHeading, pitch: followPitch)
        // Senza animazione: con l'animazione la telecamera restava indietro rispetto al marcatore (a ×30 usciva dal bordo alto).
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { camera = .camera(cam) }
        tracker.lastSet = cam
        if first { tracker.reported = nil }   // finché la mappa non riporta la nuova telecamera non si confronta nulla
    }

    /// Direzione (gradi dal nord, in senso orario) da un punto all'altro.
    private static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let p1 = a.latitude * .pi / 180, p2 = b.latitude * .pi / 180, dl = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dl) * cos(p2)
        let x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    private func marker(_ color: Color, _ size: CGFloat) -> some View {
        Circle().fill(color).frame(width: size, height: size).overlay(Circle().strokeBorder(.white, lineWidth: 2))
    }

    private var offlineTrack: some View {
        Canvas { ctx, size in
            let margin: CGFloat = 28
            let ext = model.extent
            let scale = min((size.width - 2 * margin) / max(ext.width, 0.0001), (size.height - 2 * margin) / max(ext.height, 0.0001))
            let ox = (size.width - ext.width * scale) / 2, oy = (size.height - ext.height * scale) / 2
            func p(_ u: CGPoint) -> CGPoint { CGPoint(x: ox + u.x * scale, y: oy + u.y * scale) }
            guard model.unit.count >= 2 else { return }
            var path = Path()
            path.move(to: p(model.unit[0]))
            for u in model.unit.dropFirst() { path.addLine(to: p(u)) }
            ctx.stroke(path, with: .color(settings.accentColor), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            func dot(_ c: CGPoint, _ r: CGFloat, _ color: Color, ring: Bool) {
                let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
                ctx.fill(Path(ellipseIn: rect), with: .color(color))
                if ring { ctx.stroke(Path(ellipseIn: rect), with: .color(.white), lineWidth: 2) }
            }
            dot(p(model.unit[0]), 5, .green, ring: true)
            dot(p(model.unit[model.unit.count - 1]), 5, .red, ring: true)
            // Punti di interesse del percorso GPX (solo quelli dentro il riquadro della traccia), con il nome.
            for w in model.waypoints where w.unit.x > -0.05 && w.unit.x < ext.width + 0.05 && w.unit.y > -0.05 && w.unit.y < ext.height + 0.05 {
                dot(p(w.unit), 4, .yellow, ring: false)
                if !w.name.isEmpty {
                    ctx.draw(Text(w.name).font(.caption2).foregroundColor(.secondary), at: CGPoint(x: p(w.unit).x + 7, y: p(w.unit).y - 7), anchor: .bottomLeading)
                }
            }
            // Inizio dei brani lungo la traccia (stima): pallino con la nota (manubrio rosso per le PowerSong) e, se c'è posto, il titolo a destra.
            var songItems: [(i: Int, idx: Int)] = []
            for (i, start) in model.songStarts.enumerated() {
                let t = start + model.offset
                guard t > 0, t < model.duration, i < model.songs.count else { continue }
                songItems.append((i, min(model.index(at: t), model.unit.count - 1)))
            }
            // Distanza minima tra due segni: circa 1/12 del lato lungo del riquadro in percorso; i titoli solo se i segni sono pochi.
            let maxBadges = max(6, Int((size.width + size.height) / 45))
            let songGapMeters = (model.totalDistance ?? 0) / Double(maxBadges)
            let keep = Self.thinSongs(songItems.map { (model.songs[$0.i].isPowerSong, model.points[min($0.idx, model.points.count - 1)].distance ?? 0) }, gap: songGapMeters)
            let showTitles = keep.count <= max(3, Int(size.width / 170)) && keep.count == songItems.count
            for pos in (showSongs ? keep : []) {
                let i = songItems[pos].i
                let power = model.songs[i].isPowerSong
                let c = p(model.unit[songItems[pos].idx])
                let color = songColor(power)
                dot(c, 10, color, ring: true)
                ctx.draw(ctx.resolve(Text(Image(systemName: power ? "dumbbell.fill" : "music.note")).font(.system(size: 10.5, weight: .bold)).foregroundColor(.white)), at: c, anchor: .center)
                if showTitles {
                    let artist = model.songs[i].artist
                    let name = artist.isEmpty ? model.songs[i].title : model.songs[i].title + "\n" + artist
                    ctx.draw(Text(name).font(.caption.weight(.semibold)).foregroundColor(color), at: CGPoint(x: c.x + 15, y: c.y), anchor: .leading)
                }
            }
            // Capsule dei chilometri: tante quante ce ne stanno nel riquadro (1, 2, 5, 10… km).
            let maxShown = max(4, Int((size.width + size.height) / 90))
            let step = [1, 2, 5, 10, 20, 50, 100].first { (model.kmMarkers.count + $0 - 1) / $0 <= maxShown } ?? 200
            // Una capsula che ne coprirebbe un'altra già disegnata si salta (precedenza ai multipli di 10 e di 5 km).
            var drawnKm: [CGRect] = []
            let kmOrder = model.kmMarkers.filter { $0.n % step == 0 }.sorted {
                let a = $0.n % 10 == 0 ? 0 : ($0.n % 5 == 0 ? 1 : 2), b = $1.n % 10 == 0 ? 0 : ($1.n % 5 == 0 ? 1 : 2)
                return a != b ? a < b : $0.n < $1.n
            }
            for m in (showKm ? kmOrder : []) {
                let c = p(m.canvas)
                let label = ctx.resolve(kmLabel(m))
                let sz = label.measure(in: CGSize(width: 260, height: 30))
                let rect = CGRect(x: c.x - sz.width / 2 - 8, y: c.y - 10, width: sz.width + 16, height: 20)
                if drawnKm.contains(where: { $0.insetBy(dx: -2, dy: -2).intersects(rect) }) { continue }
                drawnKm.append(rect)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 10), with: .color(Color(nsColor: .windowBackgroundColor)))
                ctx.fill(Path(roundedRect: rect, cornerRadius: 10), with: .color(Color.teal.opacity(colorScheme == .dark ? 0.18 : 0.28)))
                ctx.draw(label, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
            }
            if let u = model.unitPoint(at: model.position) { dot(p(u), 10, settings.accentColor, ring: true) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12)))
    }

    // MARK: Comandi

    private var controls: some View {
        HStack(spacing: 12) {
            Button { model.togglePlay() } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").frame(width: 22, height: 22)
            }
            .help(t(model.isPlaying ? "runmap_pause" : "runmap_play"))
            .keyboardShortcut(.space, modifiers: [])   // barra spaziatrice = avvia/ferma (non scatta mentre si scrive in un campo)
            .disabled(model.planNeedsPace)
            Slider(value: Binding(get: { model.position }, set: { model.position = $0 }), in: 0...max(model.duration, 1))
                .disabled(model.planNeedsPace)
            // Il valore mostrato non supera mai il limite della vista: passando a Satellitare con «Segui la traccia» il menu perde ×60 e ×120 prima che
            // `limitSpeedForView` abbassi la velocità, e SwiftUI segnalava «selection "60.0" is invalid» (risultati indefiniti) in quel fotogramma.
            Picker(t("runmap_speed"), selection: Binding(get: { min(model.playSpeed, maxSpeedForView) }, set: { model.playSpeed = $0 })) {
                // Le velocità non consentite non compaiono proprio (il menu del Mac non rispetta `.disabled` sulle voci).
                ForEach([1.0, 10.0, 30.0, 60.0, 120.0].filter { $0 <= maxSpeedForView }, id: \.self) { Text("×\(Int($0))").tag($0) }
            }
            .labelsHidden()
            .frame(width: 80)
            .help(t("runmap_speed_help"))
            if model.playSpeed == 1 && model.sourceID != nil {
                Image(systemName: model.musicState == 1 ? "speaker.wave.2.fill" : (model.musicState == 2 ? "speaker.slash.fill" : "speaker.fill"))
                    .foregroundStyle(model.musicState == 1 ? AnyShapeStyle(settings.accentColor) : AnyShapeStyle(.secondary))
                    .frame(width: 18)
                    .help(t(model.musicState == 2 ? "runmap_music_unavailable" : "runmap_music_on"))
            }
        }
    }

    /// I 5 dati dell'attività come nel quadrante a 5 campi del Garmin (Fenix 9 Pro 51 mm, layout8): alto e basso con icona accanto al valore, centro
    /// grande con etichetta, due metà con etichetta e una linea verticale tra loro. Niente anelli colorati delle zone: dipendono dai dati di
    /// prestazione dell'utente. FIT: frequenza cardiaca, distanza, timer, passo, cadenza. GPX: passo, distanza, quota, pendenza, timer.
    /// Interruttore di prova: `false` toglie del tutto il quadrante dall'overlay della mappa.
    private static let showDial = true

    private var watchFace: some View {
        typealias Slot = (label: String?, value: String, icon: String?)
        let i = model.index(at: model.position)
        let point = model.points[min(i, model.points.count - 1)]
        let unitName = model.distUnit.uppercased()
        let time = Self.clock(model.position)
        let dist = point.distance.map { String(format: "%.2f", $0 / model.unitMeters) } ?? "—"
        // Prima della partenza (timer a 0:00 e distanza zero) il passo è 0:00, come sul Garmin; poi sale con la corsa.
        let atStart = model.position < 0.5 && (point.distance ?? 0) < 5   // 5 m = ancora «0.00» in distanza (il primo punto del FIT può essere già a qualche metro)
        let paceText = atStart ? "0:00" : (model.paceSeconds(at: model.position).map { pace($0, withUnit: false) } ?? "—")
        let distSlot: Slot = (t("runmap_distance").uppercased() + " (\(unitName))", dist, nil)
        let paceLabel = t("runmap_pace").uppercased() + " /" + unitName
        let slots: [Slot]
        if model.isPlan, !(model.sport == 1 && model.subSport == 3) {
            // Previsione su strada: senza quota e pendenza, la distanza che manca e il tempo che manca all'arrivo.
            let toGo = max((model.totalDistance ?? 0) - (point.distance ?? 0), 0)
            slots = [(nil, paceText, "speedometer"), distSlot,
                     (t("runmap_to_go").uppercased() + " (\(unitName))", String(format: "%.2f", toGo / model.unitMeters), nil),
                     (t("runmap_time_left").uppercased(), Self.clock(max(model.duration - model.position, 0)), nil),
                     (nil, time, "timer")]
        } else if model.isPlan {
            slots = [(nil, paceText, "speedometer"), distSlot,
                     (t("runmap_elevation").uppercased(), point.elevation.map { String(format: "%.0f", $0) } ?? "—", nil),
                     (t("runmap_grade").uppercased(), point.grade.map { abs($0) < 0.05 ? "0.0%" : String(format: "%+.1f%%", $0) } ?? "—", nil),   // niente «-0.0 %»
                     (nil, time, "timer")]
        } else if model.sport == 2 {
            // Bicicletta: al posto di passo e cadenza, velocità (km/h o mph come la distanza) e quota in metri.
            let mps = model.paceSeconds(at: model.position).map { 1000 / $0 } ?? 0
            let speed = atStart ? 0 : mps * (model.distUnit == "mi" ? 2.236936 : 3.6)
            let speedLabel = t("runmap_bike_speed").uppercased() + (model.distUnit == "mi" ? " (MPH)" : " (KM/H)")
            // Velocità al centro (grande) e distanza nella metà di destra.
            slots = [(nil, point.heartRate.map { "\($0)" } ?? "—", "heart.fill"), (speedLabel, String(format: "%.1f", speed), nil),
                     (t("runmap_timer").uppercased(), time, nil), distSlot,
                     (nil, point.elevation.map { String(format: "%.0f", $0) } ?? "—", "mountain.2.fill")]
        } else {
            // Trail ed escursione: al posto della cadenza la quota in metri (come in bici); le altre attività mantengono la cadenza.
            let lastSlot: Slot = ((model.sport == 1 && model.subSport == 3) || model.sport == 17)
                ? (nil, point.elevation.map { String(format: "%.0f", $0) } ?? "—", "mountain.2.fill")
                : (nil, point.cadence.map { "\($0 * model.cadenceFactor)" } ?? "—", "shoe.running.and.shadow.fill")
            if model.sport == 11 {
                // Camminata: FC, distanza, passo, timer e ora del giorno (inizio dell'attività + timer, nel fuso dell'attività).
                slots = [(nil, point.heartRate.map { "\($0)" } ?? "—", "heart.fill"), distSlot,
                         (paceLabel, paceText, nil), (t("runmap_timer").uppercased(), time, nil),
                         (nil, Self.timeOfDay(start: model.start, seconds: model.position, utcOffset: model.utcOffset), "clock.fill")]
            } else {
                slots = [(nil, point.heartRate.map { "\($0)" } ?? "—", "heart.fill"), distSlot,
                         (t("runmap_timer").uppercased(), time, nil), (paceLabel, paceText, nil),
                         lastSlot]
            }
        }
        // Rettangoli di layout8.svg (quadrante di 466 × 466 punti), riportati in scala.
        let rects: [CGRect] = [CGRect(x: 0, y: 0, width: 466, height: 116), CGRect(x: 0, y: 119, width: 466, height: 112),
                               CGRect(x: 0, y: 234, width: 231, height: 115), CGRect(x: 234, y: 234, width: 231, height: 115),
                               CGRect(x: 0, y: 352, width: 466, height: 114)]
        let diameter: CGFloat = 160, k = diameter / 466
        return ZStack(alignment: .topLeading) {
            Circle().fill(Color.black)
            ForEach(0..<5, id: \.self) { n in
                let r = rects[n], slot = slots[n]
                let half = n == 2 || n == 3
                let wideGrade = n == 3 && model.isPlan
                let centerValue = slot.icon == "speedometer"
                let gradeExtra: CGFloat = 12
                // Centro 34, tutti gli altri valori 23 (cuore, timer, passo, cadenza).
                // Con un GPX alto e basso (contagiri e cronometro) hanno valori lunghi fino a «0:00:00»: un po' più piccoli, per non toccare il bordo del cerchio.
                let wideIcon = slot.icon == "timer" || slot.icon == "speedometer" || slot.icon == "clock.fill"
                let size: CGFloat = n == 1 ? 34 : (wideIcon ? 21 : 23)
                VStack(spacing: -size * 0.18) {   // spazio negativo: il carattere ha un po' di aria sopra le cifre, la didascalia si avvicina al valore
                    if let label = slot.label {
                        Text(label).font(DialFont.font(8.5)).foregroundStyle(Color.white.opacity(0.6)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    HStack(spacing: 4) {
                        if let icon = slot.icon {
                            // Il cuore è a colori con sfumatura e pulsa solo in riproduzione (HeartBeatIcon); le altre icone restano piccole, grigie, accanto al valore.
                            if icon == "heart.fill" {
                                HeartBeatIcon(size: size * 0.48, delay: Self.heartDelay(point.heartRate), playing: model.isPlaying)
                            } else if icon == "shoe.running.and.shadow.fill" {
                                // Scarpa in tavolozza come in SF Symbols: primario grigio chiaro, dettaglio (l'ombra sotto la suola) azzurro.
                                Image(systemName: icon).font(.system(size: size * 0.48)).symbolRenderingMode(.palette)
                                    .foregroundStyle(Color.white.opacity(0.6), Color.blue)
                            } else {
                                Image(systemName: icon).font(.system(size: size * 0.48)).foregroundStyle(Color.white.opacity(0.6))
                            }
                        }
                        if slot.icon != nil {
                            // Icona ferma a sinistra e numero allineato a destra: la larghezza è quella del valore più lungo possibile, così
                            // passando da 2 a 3 cifre (o da 0 a 174) l'icona non si sposta.
                            let widest = wideIcon ? "0:00:00" : "000"   // stessa larghezza per i due campi: icone incolonnate e numeri sullo stesso bordo destro
                            ZStack(alignment: .trailing) {
                                Text(widest).font(DialFont.font(size)).monospacedDigit().hidden()
                                dialValue(slot.value, size: size).lineLimit(1).minimumScaleFactor(0.5).opacity(centerValue ? 0 : 1)
                            }
                        } else {
                            dialValue(slot.value, size: size).lineLimit(1).minimumScaleFactor(0.5)
                        }
                    }
                    // Passo del PacePro (GPX, campo in alto): icona dov'è, valore al centro del campo (il blocco icona + numero è centrato nel campo).
                    .overlay { if centerValue { dialValue(slot.value, size: size).lineLimit(1).minimumScaleFactor(0.5).offset(x: 2) } }   // 2 pt a destra del centro
                }
                .foregroundStyle(Color.white)
                // Altezza naturale del testo: senza, il campo (basso) costringeva `minimumScaleFactor` a rimpicciolire i numeri per farli stare in altezza,
                // e la distanza risultava grande quanto gli altri valori. Il ridimensionamento resta solo in larghezza.
                .fixedSize(horizontal: false, vertical: true)
                // Le due metà sono un po' più strette e scostate dal bordo del cerchio, che lì si restringe.
                // Pendenza di un GPX (metà destra): resta a destra (bordo destro invariato) ma il campo si allarga a sinistra, dove c'è posto,
                // così valori lunghi come «+40.6%» non si rimpiccioliscono.
                .frame(width: r.width * k - (half ? 16 : 0) + (wideGrade ? gradeExtra : 0), height: r.height * k, alignment: wideGrade ? .trailing : .center)
                .offset(x: r.minX * k + (n == 2 ? 9.8 : (n == 3 ? 6.8 - (wideGrade ? gradeExtra : 0) : 0)), y: r.minY * k - (n == 4 ? 3 : 0))   // campo in basso 3 pt più in alto: centrato tra la linea verticale e il bordo del cerchio
            }
            // Linea verticale tra le due metà.
            Rectangle().fill(Color.white).frame(width: 1, height: 88 * k).offset(x: 232 * k - 0.5, y: 248 * k)
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.white.opacity(0.4), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.55), radius: 9, y: 3)   // ombra che stacca il quadrante dalla mappa
    }

    /// Pausa (secondi) tra un impulso e l'altro del cuore, a fasce di frequenza: 0-80 → 1,0 · 80-120 → 0,7 · 120-140 → 0,4 · 140-180 → 0,2 · oltre 180 → 0,1.
    private static func heartDelay(_ heartRate: Int?) -> TimeInterval {
        switch heartRate ?? 0 {
        case ..<80: return 1.0
        case ..<120: return 0.7
        case ..<140: return 0.4
        case ..<180: return 0.2
        default: return 0.1
        }
    }

    /// Valore del quadrante nel carattere dei dati; un «%» finale (pendenza) è più piccolo e attaccato al numero, così il valore non si rimpicciolisce.
    private func dialValue(_ text: String, size: CGFloat) -> Text {
        let font = DialFont.font(size)
        guard text.hasSuffix("%") else { return Text(text).font(font).monospacedDigit() }
        let number = Text(String(text.dropLast())).font(font).monospacedDigit()
        let percent = Text("%").font(DialFont.font(size * 0.6))
        return Text("\(number)\(percent)")
    }

    private func value(_ label: String, _ text: String) -> some View {
        VStack(spacing: 2) {
            Text(text).font(.system(size: 18, weight: .semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// Ora del giorno (HH:mm, 24 ore) dell'istante `start + seconds`, nel fuso dell'attività se il file lo indica, altrimenti in quello del Mac.
    private static func timeOfDay(start: Date?, seconds: Double, utcOffset: Int?) -> String {
        guard let start else { return "—" }
        let date = start.addingTimeInterval(seconds)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utcOffset.flatMap { TimeZone(secondsFromGMT: $0) } ?? .current
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private static func clock(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    private func pace(_ secondsPerKm: Double, withUnit: Bool = true) -> String {
        let s = Int((secondsPerKm * model.unitMeters / 1000).rounded())   // secondi per chilometro → per l'unità in uso
        return String(format: "%d:%02d", s / 60, s % 60) + (withUnit ? " /" + model.distUnit : "")
    }
}

/// Cursore verticale (minimo in alto) disegnato a mano: lo `Slider` di sistema ruotato di 90° sul Mac risponde al clic solo nel quadrato centrale,
/// perché l'area sensibile resta quella del controllo non ruotato.
private struct RunMapVerticalSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    private let knob: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            let travel = max(geo.size.height - knob, 1)
            let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            let knobY = CGFloat(fraction) * travel
            ZStack(alignment: .top) {
                Capsule().fill(.quaternary).frame(width: 4).frame(maxHeight: .infinity)
                Capsule().fill(.tint).frame(width: 4, height: knobY + knob / 2)   // `.tint` segue il colore dell'interfaccia; `Color.accentColor` restava quello di Sistema
                Circle().fill(.white).shadow(radius: 1, y: 0.5)
                    .overlay(Circle().strokeBorder(.black.opacity(0.15), lineWidth: 0.5))
                    .frame(width: knob, height: knob)
                    .offset(y: knobY)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let f = min(max(Double((drag.location.y - knob / 2) / travel), 0), 1)
                value = range.lowerBound + f * (range.upperBound - range.lowerBound)
            })
        }
    }
}


/// Menu a tendina di sistema (NSPopUpButton) con larghezza fissa: quello di SwiftUI si adatta alla voce più lunga e non si lascia allargare, così
/// due menu non risultavano né uguali né allineati. Voci con spunta su quella scelta e, se serve, titoli di sezione.
private struct RunMapPopUp: NSViewRepresentable {
    enum Entry: Equatable {
        case header(String)
        case choice(id: String, title: String)
    }
    var width: CGFloat
    var entries: [Entry]
    var selected: String?
    var onSelect: (String) -> Void

    final class Coordinator: NSObject {
        var onSelect: (String) -> Void = { _ in }
        var entries: [Entry] = []
        @objc func changed(_ sender: NSPopUpButton) {
            if let id = sender.selectedItem?.representedObject as? String { onSelect(id) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.autoenablesItems = false
        button.target = context.coordinator
        button.action = #selector(Coordinator.changed(_:))
        button.lineBreakMode = .byTruncatingTail
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.onSelect = onSelect
        if context.coordinator.entries != entries {
            context.coordinator.entries = entries
            button.removeAllItems()
            for e in entries {
                switch e {
                case .header(let title):
                    button.menu?.addItem(NSMenuItem.sectionHeader(title: title))
                case .choice(let id, let title):
                    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                    item.representedObject = id
                    item.isEnabled = true
                    button.menu?.addItem(item)
                }
            }
        }
        if let i = button.menu?.items.firstIndex(where: { ($0.representedObject as? String) == selected }), button.indexOfSelectedItem != i {
            button.selectItem(at: i)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        CGSize(width: width, height: nsView.intrinsicContentSize.height)
    }
}


/// Posizione del pulsante PacePro nella finestra.
private struct PaceButtonKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// Riquadro arrotondato con una freccia in alto, a `arrowX` dal bordo sinistro: la forma di un popover, fatta a mano per poter tenere il pannello dentro la finestra.
private struct CalloutShape: Shape {
    static let arrowHeight: CGFloat = 9
    var arrowX: CGFloat
    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = 14, arrowWidth: CGFloat = 20
        let body = CGRect(x: rect.minX, y: rect.minY + Self.arrowHeight, width: rect.width, height: max(rect.height - Self.arrowHeight, 0))
        let x = min(max(arrowX, radius + arrowWidth / 2), rect.width - radius - arrowWidth / 2)
        var arrow = Path()
        arrow.move(to: CGPoint(x: rect.minX + x - arrowWidth / 2, y: body.minY + 1))
        arrow.addLine(to: CGPoint(x: rect.minX + x, y: rect.minY))
        arrow.addLine(to: CGPoint(x: rect.minX + x + arrowWidth / 2, y: body.minY + 1))
        arrow.closeSubpath()
        return RoundedRectangle(cornerRadius: radius).path(in: body).union(arrow)
    }
}


/// Materiale dei popover di sistema (NSVisualEffectView, `.popover`): stesso aspetto del pannello Running Tool della finestra principale.
private struct PopoverMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .withinWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}


// MARK: Icona e dettagli di un'attività dell'orologio (elenco «Dal dispositivo…»)

extension DeviceActivityFile {
    /// Simbolo SF per lo sport dell'attività (numeri del campo `sport`/`sub_sport` del file FIT); neutro se non letto o sconosciuto.
    var symbolName: String {
        guard let sport else { return "figure.mixed.cardio" }
        if sport == 0 && subSport == 51 { return "location.circle" }                  // «Track Me» (tracciamento in tempo reale)
        switch sport {
        case 1:   return subSport == 3 ? "figure.hiking" : "figure.run"            // corsa (3 = trail)
        case 2:   return (subSport == 5 || subSport == 6) ? "figure.indoor.cycle" : "figure.outdoor.cycle"
        case 4:   return "figure.mixed.cardio"                                      // attrezzi fitness
        case 5:   return "figure.pool.swim"
        case 60, 67: return "figure.mind.and.body"                                  // 60: «Health Snapshot» di Garmin (2 minuti; confermato dal nome nel file), 67 meditazione
        case 62:  return "figure.highintensity.intervaltraining"
        case 47:  return "figure.boxing"
        case 31:  return "figure.climbing"
        case 21:  return "figure.outdoor.cycle"
        case 16:  return "figure.hiking"
        case 10:  return subSport == 62 ? "figure.mind.and.body" : "figure.strengthtraining.traditional"   // allenamento (62 = respirazione)
        case 11:  return "figure.walk"
        case 12:  return "figure.skiing.crosscountry"
        case 13:  return "figure.skiing.downhill"
        case 15:  return "figure.rower"
        case 17:  return "figure.hiking"
        default:  return "figure.mixed.cardio"
        }
    }

    /// Nome dell'attività: quello scritto dall'orologio nel file; se manca, un'etichetta ricavata da sport e sotto-sport (nelle lingue dell'app).
    var displayName: String? {
        if let sportName, !sportName.isEmpty { return sportName }
        guard let sport else { return nil }
        let key: String
        switch sport {
        case 0:  key = subSport == 51 ? "track_me" : "generic"
        case 1:  key = subSport == 3 ? "trail" : subSport == 1 ? "treadmill" : "run"
        case 2:  key = (subSport == 5 || subSport == 6) ? "indoor_bike" : "bike"
        case 4:  key = "fitness"
        case 5:  key = "swim"
        case 10: key = subSport == 62 ? "mind" : "strength"
        case 11: key = "walk"
        case 12, 13: key = "ski"
        case 15: key = "row"
        case 16, 17: key = "hike"
        case 60: key = "health_snapshot"
        case 67: key = "mind"
        default: return nil
        }
        return t("runmap_devsport_" + key)
    }

    /// «Track Me · 234,6 km · 4:07:24» (nome dato dall'orologio, distanza se c'è, durata); nil se il file non è stato letto.
    var detailText: String? {
        var parts: [String] = []
        if let displayName { parts.append(displayName) }
        if let duration {
            let secs = Int(duration.rounded())
            let time = secs >= 3600 ? String(format: "%d:%02d:%02d", secs / 3600, (secs % 3600) / 60, secs % 60)
                                    : String(format: "%d:%02d", secs / 60, secs % 60)
            if let distance, distance >= 50 { parts.append(String(format: "%.1f km", distance / 1000).replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ".")) }
            parts.append(time)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
