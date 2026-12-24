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
import SwiftUI

// MARK: - Lingue supportate

enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    /// Inglese è la lingua principale (ripiego di default); italiano l'unica alternativa.
    case en, it

    var id: String { rawValue }

    var nativeName: String {
        switch self {
        case .en: return "English"
        case .it: return "Italiano"
        }
    }

    /// Lingua da usare alla prima apertura (nessuna impostazione salvata): italiano se la lingua preferita del
    /// sistema è l'italiano, inglese per tutte le altre.
    static var systemDefault: AppLanguage {
        (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("it") ? .it : .en
    }

    var flag: String {
        switch self {
        case .en: return "🇬🇧"
        case .it: return "🇮🇹"
        }
    }
}

// MARK: - Archivio globale della lingua

/// Tiene la lingua corrente in modo accessibile da qualunque punto del codice — viste SwiftUI,
/// `AppViewModel` (Main Actor), ma anche `MTPError` e l'actor `MTPService` — senza vincoli di
/// isolamento, perché quei tipi non sono legati al Main Actor. La lingua si cambia dal pannello
/// Impostazioni (menu dell'app); le letture da altri contesti sono innocue anche se colgono per
/// un istante il valore precedente durante un cambio, dato che non è mai un dato critico (nel
/// peggiore dei casi un singolo messaggio resta nella lingua precedente).
enum LocalizationStore {

    /// Predefinita: inglese. È un'impostazione globale dell'app (vedi `AppSettings.Profile`), uguale per ogni dispositivo.
    nonisolated(unsafe) static var language: AppLanguage = .en

    /// I menu standard di macOS (File, Modifica, Vista, Finestra, Aiuto, Copia, Incolla…) sono tradotti dal sistema in base
    /// alle lingue dell'app all'AVVIO: non si possono cambiare a programma già aperto. Si salva quindi la lingua scelta come
    /// lingua dell'app (`AppleLanguages`) perché dal prossimo avvio anche quei menu la seguano.
    static func applySystemMenuLanguage() {
        UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
    }
}

/// Wrapper `@MainActor`/`ObservableObject` attorno a `LocalizationStore`, usato dalle viste
/// SwiftUI (il selettore è nel pannello Impostazioni): cambiare `language` qui aggiorna sia
/// l'archivio globale sia, tramite `@Published`, ogni vista che osserva questa istanza condivisa
/// (`SettingsView` per il Picker, `ContentView` — da cui dipende tutta la gerarchia — per il
/// resto dell'interfaccia).
@MainActor
final class LocalizationManager: ObservableObject {
    static let shared = LocalizationManager()

    @Published var language: AppLanguage = LocalizationStore.language {
        didSet {
            LocalizationStore.language = language
            LocalizationStore.applySystemMenuLanguage()
            AppSettings.shared.saveActiveProfile()
        }
    }

    private init() {}
}

/// Testo di una chiave in una lingua precisa (non quella corrente): serve a misurare le larghezze dei pulsanti in modo
/// che non cambino al cambio di lingua.
func tFor(_ lang: AppLanguage, _ key: String) -> String {
    L.table[key]?[lang] ?? L.table[key]?[.en] ?? key
}

/// Traduce una chiave nella lingua correntemente selezionata. Se la chiave prevede argomenti
/// (`%@`, `%d`, o le forme posizionali `%1$@`/`%2$d`…), passarli qui; altrimenti restituisce il
/// testo cosi com'è. In assenza di lingua o chiave, ripiega sull'inglese e infine sulla chiave
/// stessa, cosi l'interfaccia non mostra mai una stringa vuota.
func t(_ key: String, _ args: CVarArg...) -> String {
    let lang = LocalizationStore.language
    let template = L.table[key]?[lang] ?? L.table[key]?[.en] ?? key
    guard !args.isEmpty else { return template }
    return String(format: template, arguments: args)
}

/// Come `t`, ma con la forma singolare (`<chiave>_one`) quando `n == 1` e la chiave esiste. Gli argomenti sono gli stessi
/// per le due forme: `n` va ripetuto tra gli argomenti se il testo lo mostra (`%d`).
func tn(_ key: String, _ n: Int, _ args: CVarArg...) -> String {
    let lang = LocalizationStore.language
    let chosen = (n == 1 && L.table[key + "_one"] != nil) ? key + "_one" : key
    let template = L.table[chosen]?[lang] ?? L.table[chosen]?[.en] ?? chosen
    guard !args.isEmpty else { return template }
    return String(format: template, arguments: args)
}

// MARK: - Tabella traduzioni

private enum L {
    static let table: [String: [AppLanguage: String]] = [

        // Pannello Apple Music
        "settings_confirm_music_changes": [
            .it: "Chiedi conferma prima di aggiungere a Music", .en: "Ask before adding to Music"
        ],
        "settings_confirm_music_changes_hint": [
            .it: "Prima di aggiungere brani alla libreria di Music (file trascinati dal Finder, brani di una libreria esterna salvati in una playlist di Music) viene chiesta una conferma. Se è spento, i brani si aggiungono senza chiedere.",
            .en: "Before songs are added to your Music library (files dragged from Finder, songs of an external library saved into a Music playlist) a confirmation is asked. When off, songs are added without asking."
        ],
        "alert_music_add_title": [
            .it: "Aggiungere a Music?", .en: "Add to Music?"
        ],
        "alert_music_add_message_drop": [
            .it: "%d brani non sono nella libreria di Music. Puoi aggiungerli a Music (compariranno anche lì) oppure inviarli solo all'orologio, senza toccare la libreria. L'aggiunta a Music può richiedere del tempo.",
            .en: "%d songs are not in your Music library. You can add them to Music (they will appear there too) or send them only to the watch, leaving the library untouched. Adding them to Music may take some time."
        ],
        "alert_music_add_message_custom": [
            .it: "%d brani della Custom Playlist non sono nella libreria di Music. Salvando la playlist in Music verrebbero aggiunti anche alla libreria: puoi aggiungerli oppure salvare la playlist senza questi brani. L'aggiunta a Music può richiedere del tempo (circa un secondo per brano).",
            .en: "%d songs of the Custom Playlist are not in your Music library. Saving the playlist to Music would add them to the library too: you can add them, or save the playlist without them. Adding them to Music may take some time (about a second per song)."
        ],
        "alert_music_add_message_playlist": [
            .it: "Verrà creata la playlist «%@» nella cartella «≡♪ Music Manager» di Music. Vuoi continuare?",
            .en: "The playlist “%@” will be created in the “≡♪ Music Manager” folder of Music. Do you want to continue?"
        ],
        "button_save_to_music_short": [
            .it: "Salva in Music", .en: "Save to Music"
        ],
        "button_add_to_music": [
            .it: "Aggiungi a Music", .en: "Add to Music"
        ],
        "button_watch_only": [
            .it: "Solo sull'orologio", .en: "Only to the watch"
        ],
        "button_save_without_them": [
            .it: "Salva senza questi brani", .en: "Save without them"
        ],
        "settings_show_only_transferable": [
            .it: "Mostra solo i brani trasferibili", .en: "Show only transferable songs"
        ],
        "settings_show_only_transferable_hint": [
            .it: "Nasconde in Music i brani che non si possono trasferire (es. solo in cloud, protetti) e le playlist che ne restano senza.",
            .en: "Hides songs that cannot be transferred (e.g. cloud-only, protected) in Music, and playlists left with none."
        ],
        "settings_text_size": [
            .it: "Dimensione testo negli elenchi", .en: "Text size in list"
        ],
        "settings_text_size_xs": [.it: "Molto piccolo", .en: "Extra small"],
        "settings_text_size_medium": [.it: "Medio", .en: "Medium"],
        "settings_text_size_large": [.it: "Grande", .en: "Large"],
        "settings_text_size_hint": [
            .it: "Cambia le due righe di ogni voce: titolo di playlist, artista, album e brano, e il sottotitolo sotto di essi (che segue in proporzione). Le icone e i pannelli restano come sono.",
            .en: "Changes both lines of each item: playlist, artist, album and song titles, and the subtitle below them (which scales along). Icons and panels stay as they are."
        ],
        "settings_text_size_sample": [
            .it: "Blue in Green", .en: "Blue in Green"
        ],
        "settings_opacity_sample_search": [
            .it: "Cerca", .en: "Search"
        ],
        "settings_volume_music": [
            .it: "Musica su dischi esterni e schede SD (sperimentale)",
            .en: "Music on external drives and SD cards (experimental)"
        ],
        "settings_volume_music_hint": [
            .it: "Per i dispositivi Garmin visti come disco (archiviazione di massa), le schede SD e le immagini disco: accanto a Espelli compare Connetti, che apre il volume come un dispositivo (catalogo, invio, playlist, eliminazione nella cartella Music). Vale solo per i volumi che dichiarano la musica in GarminDevice.xml. Sul volume non c'è il Cestino: le eliminazioni sono definitive. Durata e numero di traccia si ricavano dalla libreria Music.",
            .en: "For Garmin devices seen as a disk (mass storage), SD cards and disk images: Connect appears next to Eject and opens the volume as a device (catalog, sending, playlists, deleting in the Music folder). Only for volumes that declare music in GarminDevice.xml. There is no Trash on the volume: deletions are permanent. Duration and track number come from the Music library."
        ],
        "settings_library_threads": [ .it: "Thread per leggere la libreria di Music", .en: "Threads to read the Music library" ],
        "settings_library_threads_multi": [ .it: "Multi thread (8)", .en: "Multi thread (8)" ],
        "settings_library_threads_single": [ .it: "Single thread (1)", .en: "Single thread (1)" ],
        "settings_library_threads_hint": [
            .it: "Come si legge la libreria di Music. «Multi thread» (predefinito) fa fino a 8 richieste insieme: è la scelta più veloce. «Single thread» ne fa una alla volta: più lento, ma più leggero per Music; usalo se Music rallenta o si blocca durante la lettura.",
            .en: "How the Music library is read. “Multi thread” (default) makes up to 8 requests at once: the fastest choice. “Single thread” makes one at a time: slower, but lighter for Music; use it if Music slows down or stalls while the library is read."
        ],
        "settings_detailed_log": [ .it: "Registro dettagliato (diagnostica)", .en: "Detailed log (diagnostics)" ],
        "settings_detailed_log_hint": [
            .it: "Scrive nel file di registro anche le righe di diagnostica (per esempio i dettagli del volume AirPlay e dei volumi usati come dispositivo). Può citare nomi di dispositivi e titoli di brani; il file resta sul Mac e non viene inviato a nessuno. Da accendere solo per cercare un problema.",
            .en: "Also writes diagnostic lines to the log file (for example details of AirPlay volume and of volumes used as a device). It may mention device names and song titles; the file stays on this Mac and is not sent anywhere. Turn it on only when looking for a problem."
        ],
        "settings_airplay_audio": [ .it: "AirPlay come audio", .en: "AirPlay as audio" ],
        "settings_airplay_audio_hint": [
            .it: "Attivo di default. L'audio va al dispositivo come a un ampli AirPlay, invece di far riprodurre il file all'Apple TV: il volume resta regolabile e il cursore resta nel pannello AirPlay di sistema. Disattivalo per usare la riproduzione esterna dell'Apple TV. Dopo averlo cambiato, scegli di nuovo il dispositivo dal pulsante AirPlay.",
            .en: "On by default. Audio is sent to the device like to an AirPlay amplifier, instead of having the Apple TV play the file itself: the volume stays adjustable and the slider stays in the system AirPlay panel. Turn it off to use the Apple TV's own external playback. After changing it, choose the device again from the AirPlay button."
        ],
        "settings_show_log":[ .it: "Mostra il file di registro", .en: "Show Log File" ],
        "settings_clean_log": [ .it: "Pulisci il registro", .en: "Clean Log" ],
        "settings_log_cleaned": [ .it: "Registro cancellato", .en: "Log file cleaned" ],
        "settings_tools": [ .it: "Strumenti", .en: "Tools" ],
        "settings_device_file_manager": [ .it: "File Manager del dispositivo", .en: "Device File Manager" ],
        "settings_device_file_manager_hint": [
            .it: "Mostra il pulsante con la cartella accanto a Connetti/Disconnetti, che apre il navigatore dei file del dispositivo: tabella ordinabile, percorso cliccabile, marcature dei file noti e copia dei file sul Mac. Sul dispositivo si legge soltanto: non si modifica nulla.",
            .en: "Shows the folder button next to Connect/Disconnect, which opens the device file browser: sortable table, clickable path, marks on known files and copying files to the Mac. The device is only read: nothing is modified."
        ],
        "settings_check_device_updates": [
            .it: "Controlla gli aggiornamenti di software e mappe del dispositivo", .en: "Check for device Software and Maps updates"
        ],
        "settings_check_device_updates_hint": [
            .it: "Una volta all'apertura dell'app interroga i server Garmin (come fa Garmin Express) per sapere se esiste un aggiornamento per gli orologi registrati, anche a orologio scollegato, usando la copia di GarminDevice.xml salvata sul Mac a ogni collegamento. Se c'è, mostra una finestra e «Upgrade Available» nel pannello. Con lo stesso interruttore l'app chiede a Garmin anche le mappe installate e quelle offerte per il dispositivo (icona della mappa). Attenzione: viene inviato a Garmin il contenuto di GarminDevice.xml (modello, numero di unità e codici di sblocco). Usa un servizio non documentato da Garmin, che potrebbe cambiare o smettere di funzionare; l'app non installa nulla.",
            .en: "Once at app launch it queries Garmin's servers (as Garmin Express does) to find out whether an update exists for your registered watches, even with the watch unplugged, using the copy of GarminDevice.xml saved on this Mac at each connection. If there is one, it shows a dialog and “Upgrade Available” in the panel. The same switch also asks Garmin for the maps installed on and offered for the device (map icon). Note: this sends the contents of GarminDevice.xml (model, unit number and unlock codes) to Garmin. It uses an undocumented Garmin service that may change or stop working; the app installs nothing."
        ],
        "tooltip_update_available": [
            .it: "Disponibile la versione %@", .en: "Version %@ is available"
        ],
        "menu_choose_device_image": [.it: "Scegli l'immagine del prodotto…", .en: "Choose Product Image…"],
        "menu_auto_device_image": [.it: "Usa l'immagine automatica", .en: "Use Automatic Image"],
        "image_picker_title": [.it: "Immagine del prodotto", .en: "Product Image"],
        "image_picker_hint": [
            .it: "Elenco dei prodotti Garmin (Connect IQ Store), aggiornato al massimo ogni 7 giorni. Scegli quello che corrisponde al tuo dispositivo: l'immagine verrà ricordata.",
            .en: "List of Garmin products (Connect IQ Store), refreshed at most every 7 days. Pick the one that matches your device: the image will be remembered."
        ],
        "image_picker_search": [.it: "Cerca per nome o part number", .en: "Search by name or part number"],
        "image_picker_loaded": [
            .it: "%d prodotti caricati", .en: "%d products loaded"
        ],
        "image_picker_empty": [.it: "Elenco non disponibile: serve una connessione a Internet.", .en: "List not available: an Internet connection is needed."],
        "settings_language_note": [
            .it: "Le voci dei menu standard di macOS (File, Modifica, Vista…) seguono la lingua scelta dal prossimo avvio dell'app.",
            .en: "The standard macOS menu names (File, Edit, View…) follow the chosen language from the next launch of the app."
        ],
        "tooltip_routes_only": [
            .it: "Nessuna mappa per questo dispositivo, ma accetta percorsi (corse da seguire).",
            .en: "No maps for this device, but it supports routes (courses to follow)."
        ],
        "tooltip_maps_info": [
            .it: "Mappe del dispositivo: presenti e offerte da Garmin",
            .en: "Device maps: installed and offered by Garmin"
        ],
        "maps_title": [ .it: "Mappe", .en: "Maps" ],
        "maps_installed": [ .it: "Mappe presenti sul dispositivo", .en: "Maps on the device" ],
        "maps_available": [ .it: "Aree offerte da Garmin", .en: "Areas offered by Garmin" ],
        "maps_none_installed": [ .it: "Nessuna mappa installata.", .en: "No maps installed." ],
        "maps_other_region": [ .it: "Altre", .en: "Other" ],
        "maps_update_tooltip": [ .it: "Installata %@, disponibile %@", .en: "Installed %@, available %@" ],
        "maps_updated_tooltip": [ .it: "La mappa è alla versione corrente (%@)", .en: "The map is at the current version (%@)" ],
        "maps_unavailable": [
            .it: "Garmin non ha restituito le informazioni sulle mappe. Controlla la connessione e ricollega il dispositivo.",
            .en: "Garmin did not return the map information. Check your connection and reconnect the device."
        ],
        "maps_disabled_hint": [
            .it: "Per vedere le mappe attiva «Controlla gli aggiornamenti di software e mappe del dispositivo» in Impostazioni → Avanzate: l'app interroga Garmin inviando l'XML del dispositivo (codici di sblocco compresi).",
            .en: "To see the maps, turn on “Check for device Software and Maps updates” in Settings → Advanced: the app queries Garmin sending the device XML (unlock codes included)."
        ],
        "maps_refresh_tooltip": [
            .it: "Ricontrolla le mappe sui server Garmin",
            .en: "Check the maps again on Garmin's servers"
        ],
        "alert_maps_recheck_title": [
            .it: "Controllare le nuove mappe?",
            .en: "Check for new maps?"
        ],
        "alert_maps_recheck_message": [
            .it: "Le mappe del dispositivo sono state controllate %@ giorni fa. Garmin ne pubblica di nuove a più riprese: vuoi controllare ora se ce ne sono?",
            .en: "The device maps were last checked %@ days ago. Garmin releases new ones from time to time: do you want to check now?"
        ],
        "button_check_now": [
            .it: "Controlla ora",
            .en: "Check Now"
        ],
        "button_later": [
            .it: "Più tardi",
            .en: "Later"
        ],
        "maps_stale_tooltip": [
            .it: "Ultimo controllo %@ giorni fa: ricontrolla per sapere se ci sono aggiornamenti.",
            .en: "Last checked %@ days ago: check again to see if there are updates."
        ],
        "alert_installed_update_title": [
            .it: "Aggiornamento installato",
            .en: "Update installed"
        ],
        "alert_installed_update_message": [
            .it: "Music Manager ha rilevato che il software di «%@» è stato aggiornato dalla versione %@ alla %@ (fuori da Music Manager, ad esempio con Garmin Express).",
            .en: "Music Manager noticed that the software of “%@” was updated from version %@ to %@ (outside Music Manager, for example with Garmin Express)."
        ],
        "alert_maps_changed_title": [
            .it: "Mappe cambiate sul dispositivo",
            .en: "Maps changed on the device"
        ],
        "alert_maps_changed_message": [
            .it: "Le mappe presenti sul dispositivo non corrispondono più all'ultimo controllo (ne è stata aggiunta, rimossa o aggiornata qualcuna). Vuoi controllare ora i server Garmin per aggiornare l'elenco?",
            .en: "The maps on the device no longer match the last check (some were added, removed or updated). Do you want to check Garmin's servers now to refresh the list?"
        ],
        "maps_checked_today": [
            .it: "Checked Today",
            .en: "Checked Today"
        ],
        "maps_checked_days": [
            .it: "Checked %@ days ago",
            .en: "Checked %@ days ago"
        ],
        "maps_footer_title": [
            .it: "Attenzione:",
            .en: "Attention:"
        ],
        "maps_footer": [
            .it: "Questa finestra serve solo a consultare le mappe. Per aggiungerle, aggiornarle o rimuoverle usa Garmin Express o le funzioni del dispositivo: Music Manager non gestisce le mappe.",
            .en: "This window is for viewing maps only. To add, update or remove them, use Garmin Express or the device's own features: Music Manager does not manage maps."
        ],
        "tooltip_release_beta": [
            .it: "Versione del software arrivata dal programma Garmin Beta (il server l'aveva proposta come beta pubblica)",
            .en: "Software version that came from the Garmin Beta program (the server offered it as a public beta)"
        ],
        "update_notes_more": [.it: "Altre versioni…", .en: "More…"],
        "update_notes_less": [.it: "Mostra meno", .en: "Show less"],
        "update_notes_none": [
            .it: "Garmin non ha pubblicato note per la versione %@.", .en: "Garmin has not published notes for version %@."
        ],
        "tooltip_installed_whats_new": [
            .it: "Novità della versione %@ (da Garmin):", .en: "What's new in version %@ (from Garmin):"
        ],
        "tooltip_software_updated": [
            .it: "Il software del dispositivo è aggiornato", .en: "The device software is up to date"
        ],
        "tooltip_reload_library": [
            .it: "Ricarica la libreria", .en: "Reload library"
        ],
        "tooltip_refresh_server_changed": [
            .it: "La libreria sul server è cambiata: aggiorna per rileggerla", .en: "The library on the server has changed: refresh to read it again"
        ],
        "tooltip_album_order_alpha": [
            .it: "Album in ordine alfabetico: clic per ordinarli per data di aggiunta", .en: "Albums in alphabetical order: click to sort them by date added"
        ],
        "tooltip_album_order_date": [
            .it: "Album per data di aggiunta: clic per l'ordine alfabetico", .en: "Albums by date added: click for alphabetical order"
        ],
        "search_placeholder": [
            .it: "Cerca", .en: "Search"
        ],
        "button_select": [
            .it: "Seleziona", .en: "Select"
        ],
        "button_send_to_watch": [
            .it: "Invia all'orologio", .en: "Send to watch"
        ],
        // Pulsante di conferma della finestra di controllo prima dell'invio (il titolo dice già «Invio al dispositivo»).
        "button_proceed": [.it: "Procedi", .en: "Proceed"],
        "button_to_device": [
            .it: "Al dispositivo", .en: "To Device"
        ],
        "button_send_to_playlist": [
            .it: "A Custom", .en: "To Custom"
        ],
        "button_clear_selection": [
            .it: "Pulisci selezione", .en: "Clear Selection"
        ],
        "no_playlists": [
            .it: "Nessuna Playlist Presente", .en: "No Playlists Found"
        ],
        "device_no_playlists": [
            .it: "Nessuna Playlist Trovata", .en: "No Playlist Found"
        ],
        "device_no_artists": [
            .it: "Nessun Artista Trovato", .en: "No Artists Found"
        ],
        "device_no_albums": [
            .it: "Nessun Album Trovato", .en: "No Albums Found"
        ],
        "device_no_songs": [
            .it: "Nessun Brano Trovato", .en: "No Songs Found"
        ],
        "no_results": [
            .it: "Nessun risultato", .en: "No results"
        ],
        "wizard_replace_power_count": [
            .it: "%d PowerSong tra cui scegliere. Una già nel risultato (⇄) si scambia di posto con questa.",
            .en: "%d PowerSongs to choose from. One already in the result (⇄) swaps places with this one."
        ],
        "wizard_replace_delta_help": [
            .it: "Differenza di durata rispetto al brano che sostituisce, in minuti:secondi: la playlist diventa più lunga (+) o più corta (−) di tanto.",
            .en: "Duration difference from the track it replaces, in minutes:seconds: the playlist gets longer (+) or shorter (−) by that much."
        ],
        "wizard_replace_power_count_more": [
            .it: "%d di %d PowerSong (quelle già nel risultato, ⇄, per prime; poi le più vicine per durata). Una già nel risultato si scambia di posto con questa.",
            .en: "%d of %d PowerSongs (the ones already in the result, ⇄, first; then the closest in length). One already in the result swaps places with this one."
        ],
        "wizard_replace_power_none": [
            .it: "Nessun'altra PowerSong segnata da usare.", .en: "No other marked PowerSong to use."
        ],
        "wizard_replace_power_swap_help": [
            .it: "Già nel risultato: le due PowerSong si scambiano di posto.", .en: "Already in the result: the two PowerSongs swap places."
        ],
        "tooltip_powersong_filter": [
            .it: "Mostra solo le PowerSong", .en: "Show only PowerSongs"
        ],
        "tooltip_powersong_filter_on": [
            .it: "Solo PowerSong (clicca per mostrare tutti i brani). Un brano a cui togli il segno resta in elenco finché non spegni il filtro.",
            .en: "PowerSongs only (click to show all tracks). A track you remove from the PowerSongs stays in the list until you turn the filter off."
        ],
        "wizard_short_powersong": [
            .it: "PowerSong", .en: "PowerSong"
        ],
        "wizard_powersong_help": [
            .it: "Quante PowerSong inserire nella playlist. Sono scelte a caso tra quelle che hai segnato: non seguono BPM, generi, parole chiave né limiti per artista e album, ma contano nella durata e nel massimo di brani. Si distribuiscono a intervalli regolari tra gli altri brani. Con «Componi di nuovo» restano le stesse (anche dopo una sostituzione): al loro posto se il numero non cambia; se lo aumenti se ne aggiungono altre e si ridistribuiscono a intervalli regolari nell'ordine di prima; se lo riduci si tolgono le ultime e si ridistribuiscono. Per estrarne di nuove porta il numero a 0 e ricomponi.",
            .en: "How many PowerSongs to put in the playlist. They are picked at random among the ones you marked: they ignore BPM, genres, keywords and the artist and album limits, but they count in the duration and in the maximum number of tracks. They are spread at regular intervals among the other tracks. With «Compose again» they stay the same (also after a replacement): in the same place if the number does not change; if you raise it more are added and all are spread again at regular intervals in the previous order; if you lower it the last ones are dropped and the rest are spread again. To draw new ones set the number to 0 and compose again."
        ],
        "wizard_powersong_none_help": [
            .it: "Nessuna PowerSong segnata in questa libreria. Segna un brano dal menu del brano («Segna come PowerSong»).",
            .en: "No PowerSong marked in this library. Mark a track from its menu («Mark as PowerSong»)."
        ],
        "wizard_av_note_powersong": [
            .it: "%d PowerSong", .en: "%d PowerSong"
        ],
        "wizard_av_note_powersong_one": [
            .it: "%d PowerSong", .en: "%d PowerSong"
        ],
        "wizard_avail_powersong": [
            .it: "%d PowerSong segnate nella libreria: si inseriscono con la tendina «PowerSong».",
            .en: "%d PowerSongs marked in the library: they are inserted with the «PowerSong» drop-down."
        ],
        "wizard_avail_powersong_one": [
            .it: "%d PowerSong segnata nella libreria: si inserisce con la tendina «PowerSong».",
            .en: "%d PowerSong marked in the library: it is inserted with the «PowerSong» drop-down."
        ],
        "wizard_d_power": [
            .it: "PowerSong %d", .en: "PowerSong %d"
        ],
        "wizard_d_power_of": [
            .it: "PowerSong %d/%d", .en: "PowerSong %d/%d"
        ],
        "tooltip_player_powersong": [
            .it: "Doppio clic: segna o togli come PowerSong", .en: "Double-click: mark or remove as PowerSong"
        ],
        "powersong_help": [
            .it: "PowerSong", .en: "PowerSong"
        ],
        "menu_powersong_add": [
            .it: "Segna come PowerSong", .en: "Mark as PowerSong"
        ],
        "menu_powersong_remove": [
            .it: "Togli da PowerSong", .en: "Remove from PowerSongs"
        ],
        "menu_powersong_add_n": [
            .it: "Segna come PowerSong (%d brani)", .en: "Mark as PowerSong (%d tracks)"
        ],
        "menu_powersong_remove_n": [
            .it: "Togli da PowerSong (%d brani)", .en: "Remove from PowerSongs (%d tracks)"
        ],
        "wizard_test_invalid": [
            .it: "Valori non validi: durata come h:mm (o minuti), BPM, tolleranza, massimo brani, ripetizioni e durata minima come numeri interi.",
            .en: "Invalid values: duration as h:mm (or minutes), BPM, tolerance, maximum tracks, repeats and minimum length as whole numbers."
        ],
        "wizard_field_bpm": [
            .it: "BPM dei brani (tempo musicale). Per correre a una cadenza di X passi/min scegli X; con ½ e ×2 vanno bene anche i brani a metà o al doppio.",
            .en: "BPM of the tracks (musical tempo). To run at a cadence of X steps/min choose X; with ½ and ×2 tracks at half or double tempo also match."
        ],
        "wizard_field_tolerance": [
            .it: "Tolleranza BPM (±)", .en: "BPM tolerance (±)"
        ],
        "wizard_field_genres": [
            .it: "Generi: scegli uno o più generi della libreria; senza scelte valgono tutti",
            .en: "Genres: pick one or more genres of the library; with none picked, all count"
        ],
        "wizard_pace_mi_help": [
            .it: "Passo di corsa previsto, in min:sec per miglio (es. 8:50). Serve a suggerire la cadenza dai tuoi allenamenti registrati nei file FIT",
            .en: "Expected running pace, in min:sec per mile (e.g. 8:50). Used to suggest a cadence from your workouts recorded in FIT files"
        ],
        "wizard_pace_km_help": [
            .it: "Passo di corsa previsto, in min:sec per chilometro (es. 5:30). Serve a suggerire la cadenza dai tuoi allenamenti registrati nei file FIT",
            .en: "Expected running pace, in min:sec per kilometre (e.g. 5:30). Used to suggest a cadence from your workouts recorded in FIT files"
        ],
        "wizard_play_help": [.it: "Ascolta il brano", .en: "Play the track"],
        "wizard_pause_help": [.it: "Metti in pausa", .en: "Pause"],
        "wizard_search_title": [.it: "Titolo", .en: "Title"],
        "wizard_search_artist": [.it: "Artista", .en: "Artist"],
        "wizard_search_in_title": [.it: "Cerca nel titolo", .en: "Search in the title"],
        "wizard_search_in_artist": [.it: "Cerca nell'artista", .en: "Search in the artist"],
        "wizard_search_placeholder": [.it: "Parole chiave", .en: "Keywords"],
        "wizard_search_help": [
            .it: "Scrivi una parola o una frase e confermala con virgola, Invio o uno spazio seguito da una breve pausa: diventa una capsula (× per toglierla). Il Wizard usa solo i brani il cui titolo contiene almeno una parola del titolo. Cambiando con «Artista» il campo si svuota per le parole dell'artista, mentre quelle del titolo restano memorizzate; con entrambe vale titolo E artista (es. «Love» nel titolo e «Prince» nell'artista: i brani di Prince con Love nel titolo). Con parole nell'artista il limite per artista e album non vale.",
            .en: "Type a word or a phrase and confirm it with a comma, Return or a space followed by a short pause: it becomes a capsule (× removes it). The Wizard only uses tracks whose title contains at least one title word. Switching to «Artist» empties the field for the artist words while the title ones stay stored; with both, title AND artist must match (e.g. «Love» in the title and «Prince» in the artist: Prince tracks with Love in the title). With artist words the per-artist and album limit does not apply."
        ],
        "wizard_repeats_forced_help": [
            .it: "Nessun limite con la ricerca per artista: svuotando la ricerca, o cercando nel titolo, torna il valore scelto",
            .en: "No limit with the artist search: clear the search, or search in the title, to get the chosen value back"
        ],
        "wizard_repeats_help": [
            .it: "Quante volte lo stesso artista o lo stesso album può comparire nella playlist; «∞» = nessun limite",
            .en: "How many times the same artist or album can appear in the playlist; “∞” = no limit"
        ],
        "wizard_repeats_none": [.it: "Nessun limite", .en: "No limit"],
        "wizard_genres_all": [.it: "Tutti i generi", .en: "All genres"],
        "wizard_genres_none": [.it: "(senza genere)", .en: "(no genre)"],
        "wizard_genres_search": [.it: "Cerca un genere…", .en: "Search genres…"],
        "wizard_genres_nomatch": [.it: "Nessun genere trovato", .en: "No genre found"],
        "wizard_genres_selected": [.it: "%d selezionati", .en: "%d selected"],
        "wizard_genres_select_visible": [.it: "Seleziona i visibili", .en: "Select visible"],
        "wizard_genres_clear": [.it: "Nessuno", .en: "None"],
        "wizard_genres_close": [.it: "Chiudi", .en: "Close"],
        "wizard_field_max_tracks": [
            .it: "Massimo brani", .en: "Maximum tracks"
        ],
        "wizard_field_repeats": [
            .it: "Max per artista e album", .en: "Max per artist and album"
        ],
        "wizard_field_min_length": [
            .it: "Durata minima del brano (m:ss)", .en: "Minimum track length (m:ss)"
        ],
        "wizard_stop_duration": [
            .it: "durata raggiunta", .en: "duration reached"
        ],
        "wizard_stop_track_limit": [
            .it: "limite di brani raggiunto", .en: "track limit reached"
        ],
        "wizard_stop_exhausted": [
            .it: "brani esauriti prima della durata: allarga la fascia BPM, i generi o le ripetizioni",
            .en: "ran out of tracks before the duration: widen the BPM range, the genres or the repeats"
        ],
        "wizard_stop_analysis_limit": [
            .it: "tetto di brani analizzati raggiunto", .en: "analysed-tracks cap reached"
        ],
        "wizard_stop_analysis_limit_left": [
            .it: "tetto di brani analizzati raggiunto: restano circa %d brani da analizzare; premi «Componi di nuovo» per proseguire",
            .en: "analysed-tracks cap reached: about %d tracks are still to be analysed; press «Compose again» to continue"
        ],
        "wizard_stop_analysis_limit_left_one": [
            .it: "tetto di brani analizzati raggiunto: resta circa %d brano da analizzare; premi «Componi di nuovo» per proseguire",
            .en: "analysed-tracks cap reached: about %d track is still to be analysed; press «Compose again» to continue"
        ],
        "wizard_stop_time_limit": [
            .it: "tetto di tempo raggiunto", .en: "time cap reached"
        ],
        "wizard_stop_time_limit_left": [
            .it: "tetto di tempo raggiunto: restano circa %d brani da analizzare; premi «Componi di nuovo» per proseguire (quelli già analizzati non si rifanno)",
            .en: "time cap reached: about %d tracks are still to be analysed; press «Compose again» to continue (tracks already analysed are not redone)"
        ],
        "wizard_stop_time_limit_left_one": [
            .it: "tetto di tempo raggiunto: resta circa %d brano da analizzare; premi «Componi di nuovo» per proseguire (quelli già analizzati non si rifanno)",
            .en: "time cap reached: about %d track is still to be analysed; press «Compose again» to continue (tracks already analysed are not redone)"
        ],
        "wizard_stop_cancelled": [
            .it: "interrotto da te", .en: "cancelled by you"
        ],
        "wizard_title": [
            .it: "Custom Wizard", .en: "Custom Wizard"
        ],
        "wizard_intro": [
            .it: "Compone una Custom Playlist dai brani della libreria locale (%d), per durata e BPM.\nI brani si aggiungono alla Custom solo con «Aggiungi».",
            .en: "Builds a Custom Playlist from the local library tracks (%d), by duration and BPM.\nTracks are added to the Custom only with «Add»."
        ],
        "wizard_field_include_existing": [
            .it: "La durata comprende i brani già presenti", .en: "The duration includes the tracks already there"
        ],
        "wizard_no_tracks": [
            .it: "La libreria è vuota: non ci sono brani da cui comporre.",
            .en: "The library is empty: there are no tracks to compose from."
        ],
        "wizard_intro_library": [
            .it: "Compone una Custom Playlist dai brani della libreria «%@» (%d), per durata e BPM.\nI brani si aggiungono alla Custom solo con «Aggiungi».",
            .en: "Builds a Custom Playlist from the tracks of the library “%@” (%d), by duration and BPM.\nTracks are added to the Custom only with «Add»."
        ],
        "wizard_speed_measuring": [
            .it: "Verifica della velocità della libreria…",
            .en: "Checking the speed of the library…"
        ],
        "wizard_speed_slow": [
            .it: "Analisi BPM non disponibile per carenza di rete (%.1f s per brano): si usano solo i brani con BPM già noto.",
            .en: "BPM analysis not available because of the slow network (%.1f s per track): only tracks with a known BPM are used."
        ],
        "wizard_speed_unreachable": [
            .it: "I file della libreria non sono raggiungibili: analisi BPM non disponibile, si usano solo i brani con BPM già noto.",
            .en: "The library files cannot be reached: BPM analysis not available, only tracks with a known BPM are used."
        ],
        "wizard_avail_unknown_no_analysis": [
            .it: "%d brani senza BPM noto non sono contati e non verranno analizzati.",
            .en: "%d tracks with no known BPM are not counted and will not be analysed."
        ],
        "wizard_avail_unknown_no_analysis_one": [
            .it: "%d brano senza BPM noto non è contato e non verrà analizzato.",
            .en: "%d track with no known BPM is not counted and will not be analysed."
        ],
        "wizard_not_analysed": [
            .it: "%d brani senza BPM noto non analizzati: libreria lenta o non raggiungibile.",
            .en: "%d tracks with no known BPM were not analysed: slow or unreachable library."
        ],
        "wizard_not_analysed_one": [
            .it: "%d brano senza BPM noto non analizzato: libreria lenta o non raggiungibile.",
            .en: "%d track with no known BPM was not analysed: slow or unreachable library."
        ],
        "wizard_transfer_slow": [
            .it: "Copiare sul dispositivo brani di questa libreria richiederà più tempo: la rete è lenta.",
            .en: "Copying tracks from this library to the device will take longer: the network is slow."
        ],
        "wizard_pace_active": [
            .it: "PacePro attivo nella finestra principale%@: gara %@ + ritardo %d min. Con il margine indicato la durata sarebbe %@.",
            .en: "PacePro active in the main window%@: race %@ + delay %d min. With the margin shown the duration would be %@."
        ],
        "wizard_pace_note_short": [
            .it: "PacePro «%@»: gara %@\nmargine %@ + ritardo %d min", .en: "PacePro “%@”: race %@\nmargin %@ + delay %d min"
        ],
        "wizard_pace_active_short": [
            .it: "PacePro attivo%@: gara %@\nritardo %d min → durata %@", .en: "PacePro active%@: race %@\ndelay %d min → duration %@"
        ],
        "wizard_fit_hint_empty_short": [.it: "Scrivi un passo (m:ss)", .en: "Enter a pace (m:ss)"],
        "wizard_pace_use": [.it: "Usa", .en: "Use"],
        "wizard_fit_pace": [.it: "Passo al km", .en: "Pace per km"],
        "wizard_fit_pace_mi": [.it: "Passo al miglio", .en: "Pace per mile"],
        "wizard_fit_suggest": [
            .it: "Cadenza %d passi/min dai tuoi allenamenti (%d giri, %d attività)", .en: "Cadence %d spm from your runs (%d laps, %d activities)"
        ],
        "wizard_fit_use": [.it: "Usa come BPM", .en: "Use as BPM"],
        "wizard_fit_hint_empty": [
            .it: "Scrivi il passo (m:ss) o richiama un PacePro: suggerisce la cadenza dai tuoi allenamenti.",
            .en: "Enter a pace (m:ss) or recall a PacePro: suggests the cadence from your runs."
        ],
        "wizard_fit_hint_slow": [
            .it: "Oltre %@ non ci sono dati sufficienti.", .en: "Not enough data beyond %@."
        ],
        "wizard_fit_hint_none": [
            .it: "Dati insufficienti a questo passo.", .en: "Not enough data at this pace."
        ],
        "wizard_replace_help": [.it: "Sostituisci questo brano", .en: "Replace this track"],
        "wizard_replace_count": [
            .it: "%d brani adatti, i più vicini al BPM scelto per primi", .en: "%d suitable tracks, closest to the chosen BPM first"
        ],
        "wizard_replace_count_one": [
            .it: "1 brano adatto", .en: "1 suitable track"
        ],
        "wizard_replace_count_more": [
            .it: "I primi %d di %d brani adatti, i più vicini al BPM scelto per primi",
            .en: "The first %d of %d suitable tracks, closest to the chosen BPM first"
        ],
        "wizard_replace_none_nobpm": [
            .it: "Nessun altro brano adatto. Brani disponibili: %d; scartati dai limiti di artista e album: %d; scartati dalla durata: %d.",
            .en: "No other suitable track. Available tracks: %d; skipped for the artist and album limits: %d; skipped for the duration: %d."
        ],
        "wizard_replace_none": [
            .it: "Nessun altro brano adatto. Brani in fascia con BPM noto: %d; scartati dai limiti di artista e album: %d; scartati dalla durata: %d.",
            .en: "No other suitable track. Tracks in range with a known BPM: %d; skipped for the artist and album limits: %d; skipped for the duration: %d."
        ],
        "wizard_tempo_half_help": [
            .it: "Brano a metà tempo: il suo BPM è la metà della cadenza scelta", .en: "Half-tempo track: its BPM is half of the chosen cadence"
        ],
        "wizard_tempo_double_help": [
            .it: "Brano al doppio del tempo: il suo BPM è il doppio della cadenza scelta", .en: "Double-tempo track: its BPM is twice the chosen cadence"
        ],
        "wizard_duration_help": [.it: "Ore e minuti (1:30), oppure solo minuti (90). Uscendo dal campo viene scritta come ore:minuti.",
                                 .en: "Hours and minutes (1:30), or just minutes (90). When you leave the field it is rewritten as hours:minutes."],
        "wizard_short_duration": [.it: "Durata", .en: "Duration"],
        "wizard_short_margin": [.it: "Margine", .en: "Margin"],
        "wizard_short_margin_help": [.it: "Margine in più sul tempo del PacePro (%), usato quando si richiama o si usa un PacePro.",
                                     .en: "Extra margin on the PacePro time (%), used when a PacePro is recalled or applied."],
        "wizard_short_max_tracks": [.it: "Max brani", .en: "Max tracks"],
        "wizard_short_min_length": [.it: "Durata min.", .en: "Min length"],
        "wizard_short_genres": [.it: "Filtri", .en: "Filters"],
        "wizard_short_tempo": [.it: "Tempo", .en: "Tempo"],
        "wizard_tempo_help": [
            .it: "Quali brani valgono per il BPM scelto: solo quelli al BPM, oppure anche quelli a metà tempo (½) e a doppio tempo (×2).",
            .en: "Which tracks match the chosen BPM: only those at that BPM, or also half-tempo (½) and double-tempo (×2) tracks."
        ],
        "wizard_tempo_single_short": [.it: "Solo BPM", .en: "BPM only"],
        "wizard_tempo_double_short": [.it: "BPM · ½ · ×2", .en: "BPM · ½ · ×2"],
        "wizard_tempo_single": [.it: "Solo il BPM scelto", .en: "Only the chosen BPM"],
        "wizard_tempo_double": [.it: "BPM scelto, metà (½) e doppio (×2)", .en: "Chosen BPM, half (½) and double (×2)"],
        "wizard_av_band": [.it: "In fascia: %d (%@)", .en: "In range: %d (%@)"],
        "wizard_av_direct": [.it: "al BPM scelto: %d (%@)", .en: "at chosen BPM: %d (%@)"],
        "wizard_av_usable": [.it: "con i limiti: %d (%@)", .en: "with limits: %d (%@)"],
        "wizard_av_note_max": [.it: "limite di %d brani attivo", .en: "limit of %d tracks applies"],
        "wizard_av_note_unknown": [.it: "%d senza BPM, analizzati componendo", .en: "%d without BPM, analysed while composing"],
        "wizard_av_note_unknown_no_analysis": [.it: "%d senza BPM, non analizzati", .en: "%d without BPM, not analysed"],
        "wizard_av_note_uncertain": [.it: "%d con esito incerto, non usati", .en: "%d with an uncertain result, not used"],
        "wizard_av_custom": [
            .it: "Nella Custom: %d brani (%@), max %d per artista e %d per album",
            .en: "In the Custom: %d tracks (%@), max %d per artist and %d per album"
        ],
        "wizard_av_custom_one": [
            .it: "Nella Custom: %d brano (%@), max %d per artista e %d per album",
            .en: "In the Custom: %d track (%@), max %d per artist and %d per album"
        ],
        "wizard_av_custom_atlimit": [.it: "%d artisti al limite", .en: "%d artists at the limit"],
        "wizard_short_bpm": [.it: "BPM brani", .en: "Track BPM"],
        "wizard_short_tolerance": [.it: "Tolleranza", .en: "Tolerance"],
        "wizard_pace_recall": [.it: "Richiama PacePro", .en: "Recall PacePro"],
        "wizard_pace_recall_help": [
            .it: "Compila la durata con un profilo salvato del Running Tool: ritardo iniziale + tempo di gara con il margine indicato",
            .en: "Fills the duration from a saved Running Tool profile: start delay + race time with the margin shown"
        ],
        "wizard_pace_none": [
            .it: "Nessun profilo PacePro salvato con frazioni valide (si salvano dal pannello Running Tool)",
            .en: "No saved PacePro profile with valid splits (save them from the Running Tool panel)"
        ],
        "wizard_pace_margin": [.it: "margine", .en: "margin"],
        "wizard_pace_note": [
            .it: "PacePro «%@»: gara %@ + margine %@ + ritardo %d min, arrotondato al minuto più 1 minuto di tolleranza.",
            .en: "PacePro “%@”: race %@ + margin %@ + delay %d min, rounded up to the minute plus 1 minute of tolerance."
        ],
        "wizard_existing_duration": [
            .it: "Durata già nella Custom: %@.", .en: "Duration already in the Custom: %@."
        ],
        "wizard_existing_repeats": [
            .it: "Nella Custom il massimo di brani per artista è %d e per album è %d.",
            .en: "In the Custom the most tracks by one artist is %d and by one album is %d."
        ],
        "wizard_existing_none": [
            .it: "La Custom ha già %@: nessun brano da aggiungere.", .en: "The Custom already has %@: no tracks to add."
        ],
        "wizard_existing_none_more": [
            .it: "La Custom ha già %@ (%@ più dei %@ richiesti): nessun brano da aggiungere.",
            .en: "The Custom already has %@ (%@ more than the %@ requested): no tracks to add."
        ],
        "wizard_existing_none_hint": [
            .it: "Per aggiungerne, alza la durata o spegni la casella «La durata comprende i brani già presenti».",
            .en: "To add some, raise the duration or turn off “The duration includes the tracks already there”."
        ],
        "wizard_existing_missing": [
            .it: "Mancano %@ per arrivare a %@.", .en: "%@ missing to reach %@."
        ],
        "wizard_existing_atlimit": [
            .it: "Con il limite %d, %d artisti della Custom sono già al limite e non ricevono altri brani.",
            .en: "With the limit of %d, %d artists in the Custom are already at the limit and get no more tracks."
        ],
        "wizard_in_custom": [
            .it: "%d brani sono già nella Custom: esclusi dalla scelta.",
            .en: "%d tracks are already in the Custom: left out of the selection."
        ],
        "wizard_in_custom_one": [
            .it: "%d brano è già nella Custom: escluso dalla scelta.",
            .en: "%d track is already in the Custom: left out of the selection."
        ],
        "wizard_avail_calculating": [
            .it: "Calcolo dei brani disponibili…", .en: "Counting the available tracks…"
        ],
        "wizard_usebpm_on_help": [
            .it: "BPM attivo: i brani si scelgono nella fascia BPM. Clic per spegnerlo: il BPM non conta più (niente fascia, niente metà e doppio, niente analisi dei file) e si sceglie solo per generi, parole chiave, durata e limiti, utile per cercare un artista.",
            .en: "BPM on: tracks are chosen within the BPM range. Click to turn it off: BPM no longer matters (no range, no half and double, no file analysis) and tracks are chosen only by genre, keywords, duration and limits, useful to search for an artist."
        ],
        "wizard_usebpm_off_help": [
            .it: "BPM spento: il BPM non conta. Clic per riattivarlo.",
            .en: "BPM off: BPM does not matter. Click to turn it back on."
        ],
        "wizard_av_available": [.it: "Disponibili: %d (%@)", .en: "Available: %d (%@)"],
        "wizard_avail_available": [
            .it: "Disponibili: circa %d brani (%@), senza filtro sul BPM.",
            .en: "Available: about %d tracks (%@), with no BPM filter."
        ],
        "wizard_avail_available_one": [
            .it: "Disponibile: circa %d brano (%@), senza filtro sul BPM.",
            .en: "Available: about %d track (%@), with no BPM filter."
        ],
        "wizard_avail_none_nobpm": [
            .it: "Nessun brano disponibile con questi filtri.", .en: "No track available with these filters."
        ],
        "wizard_avail_none": [
            .it: "Nessun brano in fascia con i BPM già noti.", .en: "No track in the range with the BPM already known."
        ],
        "wizard_avail_band": [
            .it: "In fascia: circa %d brani (%@), con i BPM già noti.",
            .en: "In the range: about %d tracks (%@), with the BPM already known."
        ],
        "wizard_avail_band_one": [
            .it: "In fascia: circa %d brano (%@), con i BPM già noti.",
            .en: "In the range: about %d track (%@), with the BPM already known."
        ],
        "wizard_avail_usable": [
            .it: "Con i limiti di artista e album: circa %d brani (%@).",
            .en: "With the artist and album limits: about %d tracks (%@)."
        ],
        "wizard_avail_usable_one": [
            .it: "Con i limiti di artista e album: circa %d brano (%@).",
            .en: "With the artist and album limits: about %d track (%@)."
        ],
        "wizard_avail_unknown": [
            .it: "%d brani mai analizzati e senza BPM nel tag non sono contati: si analizzano componendo.",
            .en: "%d tracks never analysed and with no BPM in the tag are not counted: they are analysed while composing."
        ],
        "wizard_avail_unknown_one": [
            .it: "%d brano mai analizzato e senza BPM nel tag non è contato: si analizza componendo.",
            .en: "%d track never analysed and with no BPM in the tag is not counted: it is analysed while composing."
        ],
        "wizard_avail_uncertain": [
            .it: "%d brani già analizzati con esito incerto (confidenza bassa): non sono usati.",
            .en: "%d tracks already analysed with an uncertain result (low confidence): not used."
        ],
        "wizard_avail_uncertain_one": [
            .it: "%d brano già analizzato con esito incerto (confidenza bassa): non è usato.",
            .en: "%d track already analysed with an uncertain result (low confidence): not used."
        ],
        "wizard_avail_max_tracks": [
            .it: "Il massimo di brani impostato (%d) limita la composizione.",
            .en: "The maximum number of tracks set (%d) limits the composition."
        ],
        "wizard_compose": [
            .it: "Componi", .en: "Compose"
        ],
        "wizard_compose_again": [
            .it: "Componi di nuovo", .en: "Compose again"
        ],
        "wizard_stop_button": [
            .it: "Interrompi", .en: "Stop"
        ],
        "wizard_progress": [
            .it: "Valutati %d · analizzati %d · scelti %d (%@)",
            .en: "Evaluated %d · analysed %d · picked %d (%@)"
        ],
        "wizard_result": [
            .it: "%d brani, durata %@ (obiettivo %@). Fine: %@.",
            .en: "%d tracks, duration %@ (target %@). Stopped: %@."
        ],
        "wizard_result_one": [
            .it: "%d brano, durata %@ (obiettivo %@). Fine: %@.",
            .en: "%d track, duration %@ (target %@). Stopped: %@."
        ],
        "wizard_remedy_repeats": [
            .it: "Il rimedio che pesa di più: alzare il limite per artista e album. Ci sono circa %d brani in fascia esclusi dai limiti.",
            .en: "The remedy with the most effect: raise the artist and album limit. About %d tracks in the range are left out by the limits."
        ],
        "wizard_remedy_repeats_one": [
            .it: "Il rimedio che pesa di più: alzare il limite per artista e album. C'è circa %d brano in fascia escluso dai limiti.",
            .en: "The remedy with the most effect: raise the artist and album limit. About %d track in the range is left out by the limits."
        ],
        "wizard_remedy_half_double": [
            .it: "Il rimedio che pesa di più: accettare doppio e metà BPM. Aggiungerebbe circa %d brani in fascia.",
            .en: "The remedy with the most effect: accept double and half BPM. It would add about %d tracks in the range."
        ],
        "wizard_remedy_half_double_one": [
            .it: "Il rimedio che pesa di più: accettare doppio e metà BPM. Aggiungerebbe circa %d brano in fascia.",
            .en: "The remedy with the most effect: accept double and half BPM. It would add about %d track in the range."
        ],
        "wizard_remedy_tolerance": [
            .it: "Il rimedio che pesa di più: allargare la tolleranza a ±%d BPM. Aggiungerebbe circa %d brani in fascia.",
            .en: "The remedy with the most effect: widen the tolerance to ±%d BPM. It would add about %d tracks in the range."
        ],
        "wizard_remedy_tolerance_one": [
            .it: "Il rimedio che pesa di più: allargare la tolleranza a ±%d BPM. Aggiungerebbe circa %d brano in fascia.",
            .en: "The remedy with the most effect: widen the tolerance to ±%d BPM. It would add about %d track in the range."
        ],
        "wizard_stop_exhausted_nobpm": [
            .it: "brani esauriti prima della durata: allarga i generi, le parole chiave o le ripetizioni",
            .en: "ran out of tracks before the duration: widen the genres, the keywords or the repeats"
        ],
        "wizard_stop_no_fit_nobpm": [
            .it: "mancano %@ all'obiettivo: nessun brano disponibile entra nel tempo che resta",
            .en: "%@ short of the target: no available track fits the time left"
        ],
        "wizard_stop_no_fit": [
            .it: "mancano %@ all'obiettivo: nessun brano in fascia entra nel tempo che resta",
            .en: "%@ short of the target: no track in the range fits the time left"
        ],
        "wizard_d_eval": [.it: "Valutati %d", .en: "Evaluated %d"],
        "wizard_d_known": [.it: "BPM noti %d", .en: "BPM known %d"],
        "wizard_d_analysed": [.it: "analizzati %d", .en: "analysed %d"],
        "wizard_d_out": [.it: "fuori fascia %d", .en: "out of range %d"],
        "wizard_d_low": [.it: "incerti %d", .en: "uncertain %d"],
        "wizard_d_failed": [.it: "falliti %d", .en: "failed %d"],
        "wizard_d_rep": [.it: "scartati per artista o album %d", .en: "skipped for artist or album %d"],
        "wizard_d_len": [.it: "scartati per durata %d", .en: "skipped for length %d"],
        "wizard_d_swaps": [.it: "ritocchi %d", .en: "adjustments %d"],
        "wizard_d_alt": [.it: "½/×2 %d", .en: "½/×2 %d"],
        "wizard_details": [
            .it: "Valutati %d · BPM già noti %d · analizzati ora %d · fuori fascia %d · confidenza bassa %d · falliti %d · saltati per artista o album %d, per durata %d · ritocchi finali %d · a metà tempo o doppio %d · %@ s",
            .en: "Evaluated %d · BPM already known %d · analysed now %d · out of range %d · low confidence %d · failed %d · skipped for artist or album %d, for length %d · final adjustments %d · half or double tempo %d · %@ s"
        ],
        "wizard_avail_direct": [
            .it: "Di cui al BPM scelto (senza metà e doppio): circa %d brani (%@). Quelli a metà tempo o doppio servono solo a completare la durata.",
            .en: "Of which at the chosen BPM (no half or double): about %d tracks (%@). Half or double tempo tracks only complete the duration."
        ],
        "wizard_avail_direct_one": [
            .it: "Di cui al BPM scelto (senza metà e doppio): circa %d brano (%@). Quelli a metà tempo o doppio servono solo a completare la durata.",
            .en: "Of which at the chosen BPM (no half or double): about %d track (%@). Half or double tempo tracks only complete the duration."
        ],
        "wizard_empty_result": [
            .it: "Nessun brano scelto con questi parametri.", .en: "No track picked with these parameters."
        ],
        "wizard_add": [
            .it: "Aggiungi", .en: "Add"
        ],
        "wizard_row_bpm": [
            .it: "BPM %d", .en: "BPM %d"
        ],
        "wizard_help_wand": [
            .it: "Custom Wizard: compone una playlist per durata e BPM", .en: "Custom Wizard: builds a playlist by duration and BPM"
        ],
        "settings_bpm_cache_size": [
            .it: "Cache BPM rilevati: %d brani", .en: "Detected BPM cache: %d tracks"
        ],
        "button_clear_bpm_cache": [
            .it: "Svuota cache BPM", .en: "Clear BPM cache"
        ],
        "menu_find_similar": [
            .it: "Trova simili", .en: "Find Similar"
        ],
        "similar_title": [
            .it: "Simili a «%@»", .en: "Similar to “%@”"
        ],
        "similar_n_tracks": [
            .it: "%d brani", .en: "%d tracks"
        ],
        "similar_caption": [
            .it: "Punteggio da playlist in comune, genere, artista e album. Click per scegliere, doppio click per ascoltare.",
            .en: "Score from shared playlists, genre, artist and album. Click to choose, double-click to listen."
        ],
        "similar_caption_extra": [
            .it: "Punteggio da playlist in comune, genere, artista, album, anno e BPM (dove presenti). Click per scegliere, doppio click per ascoltare.",
            .en: "Score from shared playlists, genre, artist, album, year and BPM (where available). Click to choose, double-click to listen."
        ],
        "similar_never_played": [
            .it: "Mai ascoltato", .en: "Never played"
        ],
        "similar_played_n": [
            .it: "Ascoltato %d volte", .en: "Played %d times"
        ],
        "similar_footnote": [
            .it: "Come si calcola: ogni brano ottiene punti per le playlist in comune con quelli di partenza (fino a 6), lo stesso artista (4), il genere (fino a 3), lo stesso album (1) e, dove presenti, l'anno vicino (fino a 1,5) e i BPM vicini (fino a 2). La percentuale è il punteggio rispetto al massimo ottenibile; il colore della barra va dal verde (più affine dell'elenco) al rosso (meno affine). Al massimo 3 brani per artista (2 per quello di partenza). A pari punteggio vengono prima i brani meno ascoltati.",
            .en: "How it is calculated: each track earns points for playlists shared with the starting tracks (up to 6), same artist (4), genre (up to 3), same album (1) and, where available, close year (up to 1.5) and close BPM (up to 2). The percentage is the score relative to the maximum achievable; the bar colour goes from green (most similar in the list) to red (least similar). At most 3 tracks per artist (2 for the starting artist). Ties are broken in favour of the least played tracks."
        ],
        "similar_empty": [
            .it: "Nessun brano simile trovato.", .en: "No similar tracks found."
        ],
        "similar_selected_count": [
            .it: "%d scelti su %d", .en: "%d chosen of %d"
        ],
        "similar_send_custom": [
            .it: "Invia a Custom", .en: "Send to Custom"
        ],
        "similar_score_help": [
            .it: "Punteggio %@ su un massimo di %@", .en: "Score %@ out of a maximum of %@"
        ],
        "alert_append_title": [
            .it: "Aggiungere alla playlist del dispositivo?", .en: "Add to the device playlist?"
        ],
        "alert_append_message": [
            .it: "Hai selezionato la playlist «%2$@» sul dispositivo. Aggiungere %1$d brani alla playlist? «Solo invia» copia i brani senza toccare la playlist.",
            .en: "The playlist “%2$@” is selected on the device. Add %1$d tracks to it? “Only send” copies the tracks without touching the playlist."
        ],
        "alert_append_message_dup": [
            .it: "Hai selezionato la playlist «%2$@» sul dispositivo. Aggiungere %1$d brani alla playlist? (%3$d sono già presenti e non vengono ripetuti.) «Solo invia» copia i brani senza toccare la playlist.",
            .en: "The playlist “%2$@” is selected on the device. Add %1$d tracks to it? (%3$d already in it are not repeated.) “Only send” copies the tracks without touching the playlist."
        ],
        "alert_append_add": [
            .it: "Aggiungi", .en: "Add"
        ],
        "alert_append_only_send": [
            .it: "Solo invia", .en: "Only Send"
        ],
        "status_append_all_present": [
            .it: "I brani scelti sono già tutti nella playlist «%1$@» del dispositivo: nulla da inviare.",
            .en: "All the selected tracks are already in the device playlist “%1$@”: nothing to send."
        ],
        "alert_tracks_only_title": [
            .it: "Inviare solo i brani?", .en: "Send only the tracks?"
        ],
        "alert_tracks_only_message": [
            .it: "Hai scelto solo alcuni brani di una playlist: verranno inviati al dispositivo i soli brani, la playlist da cui provengono non sarà creata.",
            .en: "You selected only some tracks of a playlist: only the tracks will be sent to the device, the playlist they come from will not be created."
        ],
        "alert_tracks_only_send": [
            .it: "Invia i brani", .en: "Send Tracks"
        ],
        "alert_partial_playlist_title": [
            .it: "Playlist scelta solo in parte", .en: "Playlist only partly selected"
        ],
        "alert_partial_playlist_message": [
            .it: "Una playlist scelta solo in parte (o insieme ad altri brani) non può essere inviata al dispositivo come playlist. Puoi aggiungere i brani scelti alla Custom Playlist, rivederli e inviarli da lì.",
            .en: "A playlist that is only partly selected (or mixed with other tracks) can't be sent to the device as a playlist. You can add the selected tracks to the Custom Playlist, review them and send them from there."
        ],
        "alert_partial_playlist_custom": [
            .it: "Aggiungi alla Custom Playlist", .en: "Add to Custom Playlist"
        ],
        "alert_empty_library_title": [
            .it: "La libreria di Music è vuota", .en: "The Music library is empty"
        ],
        "alert_empty_library_message": [
            .it: "Aggiungi dei brani in Music prima di usare Music Manager.",
            .en: "Add some tracks in Music before using Music Manager."
        ],
        "empty_apple_music": [
            .it: "Nessun elemento.\nSe la libreria è vuota, controlla di aver concesso l'accesso a Musica.", .en: "No items.\nIf the library is empty, check that you've granted access to Music."
        ],
        "empty_device_music": [
            .it: "Nessun brano trovato nella cartella Music del dispositivo.", .en: "No tracks found in the device's Music folder."
        ],
        "n_playlists_selected": [
            .it: "%d playlist", .en: "%d playlists"
        ],
        "n_playlists_selected_time": [
            .it: "%1$d playlist per un totale di %2$@", .en: "%1$d playlists for a total of %2$@"
        ],
        "n_playlist_selected_one": [.it: "1 playlist", .en: "1 playlist"],
        "n_playlist_selected_time_one": [.it: "1 playlist per un totale di %@", .en: "1 playlist for a total of %@"],
        "n_songs_selected": [
            .it: "%d brani", .en: "%d songs"
        ],
        "n_songs_selected_time": [
            .it: "%1$d brani per un totale di %2$@", .en: "%1$d songs for a total of %2$@"
        ],
        "n_song_selected_one": [.it: "1 brano", .en: "1 song"],
        "n_song_selected_time_one": [.it: "1 brano per un totale di %@", .en: "1 song for a total of %@"],
        "n_artists_selected": [.it: "%d artisti", .en: "%d artists"],
        "n_artist_selected_one": [.it: "1 artista", .en: "1 artist"],
        "n_albums_selected": [.it: "%d album", .en: "%d albums"],
        "n_album_selected_one": [.it: "1 album", .en: "1 album"],
        "n_selected_time": [
            .it: "%1$d selezionati, %2$@", .en: "%1$d selected, %2$@"
        ],
        "n_without_cover": [
            .it: "%d senza copertina", .en: "%d without cover"
        ],
        "button_done": [.it: "Fine", .en: "Done"],
        "button_ok": [
            .it: "OK", .en: "OK"
        ],
        "alert_drop_audio_title": [
            .it: "File non caricabili", .en: "Files that cannot be loaded"
        ],
        "alert_drop_audio_unsupported": [
            .it: "Questi file hanno un formato non accettato dal dispositivo e non possono essere caricati:\n\n%@\n\nFormati accettati: %@.",
            .en: "These files are in a format the device does not accept and cannot be loaded:\n\n%@\n\nAccepted formats: %@."
        ],
        "alert_drop_audio_none": [
            .it: "Nessuno dei file trascinati è un file audio.", .en: "None of the dropped files is an audio file."
        ],
        "alert_drop_audio_ignored": [
            .it: "File non audio ignorati: %d.", .en: "Non-audio files ignored: %d."
        ],
        "status_drop_no_device": [
            .it: "Per importare file audio serve un dispositivo collegato.", .en: "A connected device is required to import audio files."
        ],
        "drop_field_title": [.it: "titolo", .en: "title"],
        "drop_field_artist": [.it: "artista", .en: "artist"],
        "drop_field_album": [.it: "album", .en: "album"],
        "drop_field_album_artist": [.it: "artista album", .en: "album artist"],
        "drop_field_composer": [.it: "compositore", .en: "composer"],
        "drop_field_genre": [.it: "genere", .en: "genre"],
        "genre_all": [.it: "Tutti i generi", .en: "All Genres"],
        "genre_none": [.it: "Senza genere", .en: "No Genre"],
        "tooltip_genre_filter": [.it: "Mostra solo i brani di un genere musicale (Brani, Album e Artisti; non le Playlist).", .en: "Show only the tracks of one genre (Songs, Albums and Artists; not Playlists)."],
        "drop_field_year": [.it: "anno", .en: "year"],
        "drop_field_track": [.it: "traccia", .en: "track"],
        "drop_field_disc": [.it: "numero disco", .en: "disc number"],
        "drop_of": [.it: "di", .en: "of"],
        "drop_compilation": [
            .it: "L'album è una compilation di brani di vari artisti", .en: "Album is a compilation of songs by various artists"
        ],
        "drop_apply_album": [
            .it: "Usa questa copertina per altri %d file dell'album", .en: "Use this cover for %d more files of this album"
        ],
        "drop_field_file": [.it: "file", .en: "file"],
        "drop_no_cover": [.it: "Nessuna copertina", .en: "No cover"],
        "drop_in_library": [
            .it: "Già in Music: si userà il file di Music — %@", .en: "Already in Music: the Music file will be used — %@"
        ],
        "drop_not_in_library": [
            .it: "Non risulta nella libreria Music", .en: "Not found in the Music library"
        ],
        "alert_drop_send_title": [
            .it: "Invio al dispositivo", .en: "Send to device"
        ],
        "alert_drop_send_message": [
            .it: "File da trasferire: %d. Già in Music (si usano quelli della libreria, nessuna copia nuova): %d. Da aggiungere alla libreria di Music: %d.\n\nTutti i file entreranno nella playlist «Direct Copy» sul dispositivo; i brani già presenti sul dispositivo non vengono ricopiati. Si aprirà il riepilogo dell'invio.",
            .en: "Files to transfer: %d. Already in Music (the library versions are used, no new copy): %d. To be added to the Music library: %d.\n\nAll files will be listed in the “Direct Copy” playlist on the device; songs already on the device are not copied again. The send summary will open."
        ],
        "alert_drop_send_message_ask": [
            .it: "File da trasferire: %d. Già in Music (si usano quelli della libreria, nessuna copia nuova): %d. Non presenti in Music: %d.\n\nTutti i file entreranno nella playlist «Direct Copy» sul dispositivo; i brani già presenti sul dispositivo non vengono ricopiati. Si aprirà il riepilogo dell'invio.",
            .en: "Files to transfer: %d. Already in Music (the library versions are used, no new copy): %d. Not in Music: %d.\n\nAll files will be listed in the “Direct Copy” playlist on the device; songs already on the device are not copied again. The send summary will open."
        ],
        "alert_drop_send_blocked": [
            .it: "%d file sono già in Music ma non trasferibili da lì (solo in cloud o protetti): si userà il file trascinato, senza aggiungerlo a Music.",
            .en: "%d files are already in Music but cannot be transferred from there (cloud-only or protected): the dropped file will be used, without adding it to Music."
        ],
        "drop_in_cloud": [
            .it: "Già in Music ma non trasferibile da lì (cloud/protetto): si userà questo file",
            .en: "Already in Music but not transferable from there (cloud/protected): this file will be used"
        ],
        "alert_drop_duplicates_title": [
            .it: "Brani già nella playlist «Direct Copy»", .en: "Songs already in the “Direct Copy” playlist"
        ],
        "alert_drop_duplicates_message": [
            .it: "%d dei file trascinati sono già nella playlist «Direct Copy» del dispositivo. Puoi saltarli oppure aggiungerli di nuovo (la playlist li conterrà due volte).",
            .en: "%d of the dropped files are already in the “Direct Copy” playlist on the device. You can skip them or add them again (the playlist will list them twice)."
        ],
        "button_skip_duplicates": [
            .it: "Salta i duplicati", .en: "Skip duplicates"
        ],
        "status_drop_already_listed": [
            .it: "Tutti i file trascinati sono già nella playlist «Direct Copy» del dispositivo: niente da aggiungere.",
            .en: "All dropped files are already in the “Direct Copy” playlist on the device: nothing to add."
        ],
        "drop_continue": [.it: "Invia", .en: "Send"],
        "status_drop_adding": [
            .it: "Aggiunta a Music %d di %d: %@", .en: "Adding to Music %d of %d: %@"
        ],
        "status_drop_not_added": [
            .it: "File non aggiunti a Music: %d (%@)", .en: "Files not added to Music: %d (%@)"
        ],
        "drop_progress": [.it: "File %d di %d", .en: "File %d of %d"],
        "n_selected": [
            .it: "%d selezionati", .en: "%d selected"
        ],

        // Pannello dispositivo
        "device_default_name": [
            .it: "Dispositivo Garmin", .en: "Garmin Device"
        ],
        "button_connect": [
            .it: "Connetti", .en: "Connect"
        ],
        "button_disconnect": [
            .it: "Disconnetti", .en: "Disconnect"
        ],
        "label_storage": [
            .it: "Memoria", .en: "Storage"
        ],
        "storage_free_of_total": [
            .it: "%1$@ liberi di %2$@", .en: "%1$@ free of %2$@"
        ],
        "search_in_music": [
            .it: "Cerca in Music", .en: "Search in Music"
        ],
        "search_in_device": [
            .it: "Cerca nel dispositivo", .en: "Search on the device"
        ],
        "search_switch_panel": [
            .it: "Cambia il pannello in cui cercare", .en: "Switch the panel to search in"
        ],
        "tooltip_eject_disk": [
            .it: "Espelli in sicurezza il disco del dispositivo", .en: "Safely eject the device's disk"
        ],
        "tooltip_eject_unavailable": [
            .it: "Disponibile solo con un disco rilevato e non connesso", .en: "Only available for a detected disk that is not connected"
        ],
        "tooltip_connect_device": [
            .it: "Connetti il dispositivo e leggi la sua musica", .en: "Connect the device and read its music"
        ],
        "tooltip_disconnect_device": [
            .it: "Disconnetti il dispositivo da Music Manager. Non lo scollega dal Mac: per farlo usa l'espulsione del dispositivo, poi togli il cavo.", .en: "Disconnect the device from Music Manager. It does not unplug it from the Mac: use the device's eject function, then remove the cable."
        ],
        "tooltip_storage_menu": [
            .it: "Memoria del dispositivo da gestire (interna o scheda SD)", .en: "Device storage to manage (internal or SD card)"
        ],
        "tooltip_search_clear": [
            .it: "Azzera la ricerca", .en: "Clear the search"
        ],
        "tooltip_notices_unread": [
            .it: "Notifiche (%d da leggere)", .en: "Notifications (%d unread)"
        ],
        "tooltip_refresh_all": [
            .it: "Aggiorna la libreria e il dispositivo", .en: "Refresh the library and the device"
        ],
        "tooltip_refresh_device": [
            .it: "Rilegge il dispositivo", .en: "Re-read the device"
        ],
        "button_delete": [
            .it: "Elimina", .en: "Delete"
        ],
        "button_eject": [
            .it: "Espelli", .en: "Eject"
        ],
        "volume_space": [
            .it: "%@ · %@ liberi su %@", .en: "%@ · %@ free of %@"
        ],
        "volume_info_note": [
            .it: "Rilevato come disco esterno (archiviazione di massa). Per ora solo informazioni: il trasferimento di musica su questi dispositivi non è ancora disponibile.",
            .en: "Detected as an external disk (mass storage). Information only for now: transferring music to these devices is not available yet."
        ],
        "volume_info_note_music": [
            .it: "Rilevato come disco esterno (archiviazione di massa). Sperimentale: premi Connetti per gestire la musica su questo volume (lettura e scrittura).",
            .en: "Detected as an external disk (mass storage). Experimental: press Connect to manage music on this volume (read and write)."
        ],
        "status_volume_ejecting": [
            .it: "Espulsione di %@ in corso…", .en: "Ejecting %@…"
        ],
        "status_volume_ejected": [
            .it: "%@ espulso: puoi scollegare il cavo.", .en: "%@ ejected: you can unplug the cable."
        ],
        "status_library_mounting": [
            .it: "Libreria %@: montaggio del volume di rete in corso…", .en: "Library %@: mounting the network volume…"
        ],
        "status_library_mounted": [
            .it: "Libreria %@: volume di rete montato.", .en: "Library %@: network volume mounted."
        ],
        "status_library_mount_failed": [
            .it: "Non è stato possibile connettersi a %@ dopo 3 tentativi (server spento, rete diversa o credenziali richieste).",
            .en: "Could not connect to %@ after 3 attempts (server off, different network or credentials needed)."
        ],
        "status_library_mount_offline": [
            .it: "Libreria %@: nessuna connessione di rete, volume non montato.", .en: "Library %@: no network connection, volume not mounted."
        ],
        "status_volume_eject_failed": [
            .it: "Impossibile espellere %@: %@", .en: "Could not eject %@: %@"
        ],
        "placeholder_connect_device": [
            .it: "Collega il dispositivo via USB\nSbloccalo e premi «Connetti».", .en: "Connect the device via USB\nUnlock it and press “Connect”."
        ],
        "alert_delete_title": [
            .it: "Eliminare dall'orologio gli elementi selezionati?", .en: "Delete the selected items from the watch?"
        ],
        "alert_delete_playlists_message": [
            .it: "Le playlist selezionate vengono eliminate insieme ai loro brani: verranno eliminati %1$d brani su %2$d. I restanti %3$d fanno parte di altre playlist del dispositivo e non verranno rimossi. L'operazione non si può annullare.",
            .en: "The selected playlists will be deleted together with their songs: %1$d of %2$d songs will be deleted. The remaining %3$d are part of other playlists on the watch and will not be removed. This action can't be undone."
        ],
        "alert_delete_playlists_message_all": [
            .it: "Le playlist selezionate vengono eliminate insieme ai loro %1$d brani. L'operazione non si può annullare.",
            .en: "The selected playlists will be deleted together with their %1$d songs. This action can't be undone."
        ],
        "status_deleted_tracks_kept": [
            .it: "Eliminati %1$d brani; %2$d tenuti perché presenti in altre playlist",
            .en: "Deleted %1$d tracks; %2$d kept because they are in other playlists"
        ],
        "delete_progress_playlist": [
            .it: "Eliminazione del file playlist %1$d di %2$d", .en: "Deleting playlist file %1$d of %2$d"
        ],
        "delete_sheet_tracks_title": [ .it: "Brani da eliminare (%d)", .en: "Songs to delete (%d)" ],
        "delete_sheet_playlists_title": [ .it: "Playlist interessate (%d)", .en: "Affected playlists (%d)" ],
        "delete_sheet_no_playlists": [ .it: "Nessuna playlist del dispositivo contiene questi brani.", .en: "No playlist on the device contains these songs." ],
        "delete_sheet_playlist_update": [ .it: "%1$d → %2$d brani", .en: "%1$d → %2$d songs" ],
        "delete_sheet_playlist_empty": [ .it: "resterà vuota: verrà eliminata", .en: "will be left empty: it will be deleted" ],
        "delete_sheet_what_title": [ .it: "Cosa succede se confermi", .en: "What happens if you confirm" ],
        "delete_sheet_step_tracks": [ .it: "I brani selezionati (%d) vengono eliminati dall'orologio.", .en: "The selected songs (%d) are deleted from the watch." ],
        "delete_sheet_step_folders": [ .it: "Le cartelle di artista e album rimaste vuote vengono rimosse.", .en: "Artist and album folders left empty are removed." ],
        "delete_sheet_step_playlists": [ .it: "Le playlist elencate vengono riscritte senza questi brani.", .en: "The listed playlists are rewritten without these songs." ],
        "delete_sheet_step_emptied": [ .it: "Le playlist che restano vuote (%d) vengono eliminate completamente dal dispositivo.", .en: "Playlists left empty (%d) are completely deleted from the device." ],
        "button_delete_update_playlists": [ .it: "Elimina e aggiorna le playlist", .en: "Delete and update playlists" ],
        "delete_progress_update_playlists": [
            .it: "Aggiornamento playlist %1$d di %2$d", .en: "Updating playlist %1$d of %2$d"
        ],
        "status_deleted_playlists_updated": [
            .it: "%1$d playlist aggiornate, %2$d eliminate perché vuote",
            .en: "%1$d playlists updated, %2$d deleted because empty"
        ],
        "status_deleted_playlists_failed": [
            .it: "%d playlist non aggiornate", .en: "%d playlists not updated"
        ],
        "alert_delete_message": [
            .it: "L'operazione non si può annullare.", .en: "This action can't be undone."
        ],
        "alert_device_update_title": [ .it: "Aggiornamento disponibile", .en: "Update available" ],
        "alert_device_update_footer": [
            .it: "Per installarlo usa Garmin Express: questa app non installa aggiornamenti. Se hai già aggiornato alla nuova versione, puoi ignorare questo messaggio o collegare il Garmin per allineare le informazioni.",
            .en: "Install it with Garmin Express: this app does not install updates. If you have already updated to the new version, you can ignore this message or connect the Garmin to align the information."
        ],
        "update_sheet_hint": [
            .it: "Stato del software dei dispositivi registrati. Passa sul pallino «Upgrade Available» per vedere le novità.",
            .en: "Software status of your registered devices. Hover the “Upgrade Available” badge to see what's new."
        ],
        "button_ignore_update": [ .it: "Ignora questa versione", .en: "Ignore this version" ],
        "update_data_read_on": [ .it: "(dati del dispositivo letti il %@)", .en: "(device data read on %@)" ],
        "button_cancel": [
            .it: "Annulla", .en: "Cancel"
        ],
        "menu_favorites_powersong": [
            .it: "Importa i preferiti come PowerSong…",
            .en: "Import Favorites as PowerSongs…"
        ],
        "favps_title": [
            .it: "PowerSong dai preferiti",
            .en: "PowerSongs from your favorites"
        ],
        "favps_intro": [
            .it: "In Apple Music hai dei brani contrassegnati con la stella. Scegli quali usare come PowerSong: il Wizard li inserirà nelle playlist a prescindere da ritmo, genere e artista.",
            .en: "You have starred songs in Apple Music. Choose which ones to use as PowerSongs: the Wizard will put them in playlists regardless of tempo, genre or artist."
        ],
        "favps_summary": [
            .it: "%d preferiti in Apple Music, %d nell'elenco.",
            .en: "%d favorites in Apple Music, %d in the list."
        ],
        "favps_ex_already": [
            .it: "(%d già PowerSong, già spuntati.)",
            .en: "(%d are already PowerSongs, already checked.)"
        ],
        "favps_ex_cloud": [
            .it: "%d non trasferibili (cloud, protetti o lossless)",
            .en: "%d not transferable (cloud, protected or lossless)"
        ],
        "favps_ex_missing": [
            .it: "%d non nella libreria",
            .en: "%d not in the library"
        ],
        "favps_select_all": [
            .it: "Seleziona tutti",
            .en: "Select All"
        ],
        "favps_select_none": [
            .it: "Nessuno",
            .en: "None"
        ],
        "favps_apply": [
            .it: "Applica (+%d, −%d)",
            .en: "Apply (+%d, −%d)"
        ],
        "favps_never": [
            .it: "Non chiedere più",
            .en: "Don't Ask Again"
        ],
        "favps_add": [
            .it: "Segna come PowerSong (%d)",
            .en: "Mark as PowerSong (%d)"
        ],
        "favps_none": [
            .it: "Tra i preferiti di Apple Music non ce ne sono di nuovi utilizzabili come PowerSong.",
            .en: "None of your Apple Music favorites can be newly used as PowerSongs."
        ],
        "favps_only_local": [
            .it: "I preferiti si leggono dalla libreria locale di Apple Music: scegli la libreria locale nella finestra principale.",
            .en: "Favorites are read from the local Apple Music library: choose the local library in the main window."
        ],
        "favps_error": [
            .it: "Non riesco a leggere i preferiti di Apple Music: %@",
            .en: "I can't read your Apple Music favorites: %@"
        ],
        "favps_error_hint": [
            .it: "Controlla in Impostazioni di Sistema ▸ Privacy e sicurezza ▸ Automazione che Music Manager possa controllare Musica.",
            .en: "Check in System Settings ▸ Privacy & Security ▸ Automation that Music Manager is allowed to control Music."
        ],

        // Pannello Impostazioni
        "tooltip_player_shuffle": [
            .it: "Riproduzione casuale", .en: "Shuffle"
        ],
        "tooltip_player_repeat": [
            .it: "Ripeti tutti i brani", .en: "Repeat all"
        ],
        "tooltip_player_preview": [
            .it: "Anteprima: 15 secondi da circa il 30 % di ogni brano", .en: "Preview: 15 seconds from about 30 % of each track"
        ],
        "tooltip_player_queue": [
            .it: "Mostra i brani della playlist", .en: "Show playlist tracks"
        ],
        "queue_played": [
            .it: "Già riprodotti", .en: "Played"
        ],
        "queue_now": [
            .it: "In riproduzione", .en: "Now playing"
        ],
        "queue_next": [
            .it: "Da riprodurre", .en: "Up next"
        ],
        "tooltip_player_volume": [
            .it: "Volume", .en: "Volume"
        ],
        "tooltip_player_output": [
            .it: "Uscita audio: %@", .en: "Audio output: %@"
        ],
        "tooltip_player_airplay": [
            .it: "Uscita audio / AirPlay", .en: "Audio output / AirPlay"
        ],
        "settings_reset_all": [
            .it: "Ripristina tutte le impostazioni", .en: "Reset all settings"
        ],
        "alert_reset_settings_title": [
            .it: "Ripristinare le impostazioni?", .en: "Reset settings?"
        ],
        "alert_reset_settings_message": [
            .it: "Tutte le impostazioni (generali, Aspetto, Artwork) tornano ai valori predefiniti; la lingua segue quella del sistema. Le librerie condivise e la cache delle copertine non vengono toccate.",
            .en: "All settings (general, Appearance, Artwork) go back to their defaults; the language follows the system. Shared libraries and the artwork cache are not affected."
        ],
        "button_reset_settings": [
            .it: "Ripristina", .en: "Reset"
        ],
        "menu_reload_library": [
            .it: "Ricarica libreria", .en: "Reload Library"
        ],
        "textmenu_cut": [
            .it: "Taglia", .en: "Cut"
        ],
        "textmenu_copy": [
            .it: "Copia", .en: "Copy"
        ],
        "textmenu_paste": [
            .it: "Incolla", .en: "Paste"
        ],
        "textmenu_select_all": [
            .it: "Seleziona tutto", .en: "Select All"
        ],
        "menu_save_playlist_file": [
            .it: "Salva su file…", .en: "Save to File…"
        ],
        "button_send": [
            .it: "Invia", .en: "Send"
        ],
        "disc_n_of_m": [
            .it: "Disco %d di %d", .en: "Disc %d of %d"
        ],
        "button_save_to_file": [
            .it: "Salva su File", .en: "Save to File"
        ],
        "button_delete_all": [
            .it: "Cancella Tutto", .en: "Delete All"
        ],
        "button_load_short": [
            .it: "Load", .en: "Load"
        ],
        "button_save_short": [
            .it: "Save", .en: "Save"
        ],
        "menu_load_playlist_file": [
            .it: "Carica da file…", .en: "Load from File…"
        ],
        "button_replace": [
            .it: "Sostituisci", .en: "Replace"
        ],
        "alert_file_overwrite_title": [
            .it: "File già esistente", .en: "File already exists"
        ],
        "status_playlist_completed_by_songs": [
            .it: "Con questi brani la playlist «%@» è completa: verrà inviata anche come playlist (con il suo file .m3u8).",
            .en: "With these songs the playlist “%@” is complete: it will also be sent as a playlist (with its .m3u8 file)."
        ],
        "alert_file_overwrite_message": [
            .it: "Esiste già un file playlist chiamato «%@» nella cartella Custom Lib. Vuoi sostituirlo?",
            .en: "A playlist file named “%@” already exists in the Custom Lib folder. Do you want to replace it?"
        ],
        "status_playlist_saved_file": [
            .it: "Playlist «%@» salvata su file (%d brani).", .en: "Playlist “%@” saved to file (%d tracks)."
        ],
        "status_playlist_saved_file_skipped": [
            .it: "%d brani senza file non sono stati inclusi.", .en: "%d tracks without a file were not included."
        ],
        "status_loading_playlist_file": [
            .it: "Caricamento della playlist «%@»…", .en: "Loading playlist “%@”…"
        ],
        "status_playlist_loaded_file": [
            .it: "Playlist «%@» caricata da file (%d brani).", .en: "Playlist “%@” loaded from file (%d tracks)."
        ],
        "status_playlist_loaded_file_partial": [
            .it: "Playlist «%@» caricata: %d brani su %d (gli altri non sono raggiungibili: volume non montato o file spostati).",
            .en: "Playlist “%@” loaded: %d of %d tracks (the others cannot be reached: volume not mounted or files moved)."
        ],
        "status_playlist_file_empty": [
            .it: "Nessun brano raggiungibile nel file «%@».", .en: "No reachable tracks in file “%@”."
        ],
        "alert_quit_playlist_title": [
            .it: "Salvare la Custom Playlist?", .en: "Save the Custom Playlist?"
        ],
        "alert_quit_playlist_message": [
            .it: "La Custom Playlist contiene dei brani e non è stata salvata. Puoi salvarla su file (cartella Custom Lib) per ricaricarla in seguito, oppure chiudere senza salvarla.",
            .en: "The Custom Playlist contains tracks and has not been saved. You can save it to a file (Custom Lib folder) to load it again later, or quit without saving."
        ],
        "button_quit": [ .it: "Esci", .en: "Quit" ],
        "alert_clear_playlist_title": [
            .it: "Svuotare la playlist?", .en: "Clear the playlist?"
        ],
        "alert_clear_playlist_message": [
            .it: "Tutti i brani verranno tolti dalla Custom Playlist. Puoi prima salvarla su file per ricaricarla in seguito.",
            .en: "All tracks will be removed from the Custom Playlist. You can save it to a file first and load it again later."
        ],
        "tooltip_load_playlist_file": [
            .it: "Carica una playlist salvata in precedenza (file M3U8 nella cartella Musica/MusicManager/Custom Lib).",
            .en: "Load a previously saved playlist (M3U8 file in the Music/MusicManager/Custom Lib folder)."
        ],
        "tooltip_save_playlist_file": [
            .it: "Salva la playlist su file (M3U8) nella cartella Musica/MusicManager/Custom Lib.",
            .en: "Save the playlist to a file (M3U8) in the Music/MusicManager/Custom Lib folder."
        ],
        "tooltip_save_to_music": [
            .it: "Salva la playlist in Music, nella cartella «Music Manager» (le tue altre playlist non vengono toccate).",
            .en: "Save the playlist to Music, inside the “Music Manager” folder (your other playlists are not touched)."
        ],
        "tooltip_clear_selection": [
            .it: "Deseleziona tutti i brani e le playlist", .en: "Deselect all tracks and playlists"
        ],
        "tooltip_send_to_playlist": [
            .it: "Aggiungi la selezione alla Custom Playlist", .en: "Add the selection to the Custom Playlist"
        ],
        "tooltip_send_to_device": [
            .it: "Invia la selezione al dispositivo", .en: "Send the selection to the device"
        ],
        "tooltip_delete_selected": [
            .it: "Elimina dal dispositivo i brani o le playlist selezionati", .en: "Delete the selected tracks or playlists from the device"
        ],
        "tooltip_delete_all_music": [
            .it: "Elimina tutta la musica dal dispositivo", .en: "Delete all music from the device"
        ],
        "tooltip_clear_playlist": [
            .it: "Svuota la playlist: prima chiede se confermare, salvarla su file oppure annullare.",
            .en: "Clear the playlist: first asks whether to confirm, save it to a file or cancel."
        ],
        "n_tracks_time": [
            .it: "%1$d brani, %2$@", .en: "%1$d tracks, %2$@"
        ],
        "duration_hour_one": [
            .it: "1 ora", .en: "1 hour"
        ],
        "duration_hours": [
            .it: "%d ore", .en: "%d hours"
        ],
        "duration_minute_one": [
            .it: "1 minuto", .en: "1 minute"
        ],
        "duration_minutes": [
            .it: "%d minuti", .en: "%d minutes"
        ],
        "duration_hours_minutes": [
            .it: "%1$@ e %2$@", .en: "%1$@, %2$@"
        ],
        "alert_file_load_title": [
            .it: "Caricare la playlist salvata", .en: "Load the saved playlist"
        ],
        "alert_file_load_message": [
            .it: "La Custom Playlist contiene già dei brani. Come vuoi caricare «%1$@»? In ogni caso la playlist prenderà il nome «%1$@». Se alcuni brani sono già presenti, potrai scegliere quali aggiungere comunque.\n\n• Sovrascrivi: i brani attuali vengono sostituiti da quelli salvati.\n• Brani attuali in coda: prima la playlist salvata, poi i brani che hai ora.\n• Playlist salvata in coda: prima i brani che hai ora, poi la playlist salvata.",
            .en: "The Custom Playlist already contains tracks. How do you want to load “%1$@”? Either way the playlist will be named “%1$@”. If some tracks are already there, you can choose which ones to add anyway.\n\n• Replace: the current tracks are replaced by the saved ones.\n• Current tracks last: the saved playlist first, then the tracks you have now.\n• Saved playlist last: the tracks you have now first, then the saved playlist."
        ],
        "button_load_replace": [
            .it: "Sovrascrivi", .en: "Replace"
        ],
        "button_load_current_after": [
            .it: "Brani attuali in coda", .en: "Current tracks last"
        ],
        "button_load_saved_after": [
            .it: "Playlist salvata in coda", .en: "Saved playlist last"
        ],
        "settings_appearance": [
            .it: "Aspetto", .en: "Appearance"
        ],
        "settings_appearance_light": [
            .it: "Chiaro", .en: "Light"
        ],
        "settings_appearance_dark": [
            .it: "Scuro", .en: "Dark"
        ],
        "settings_appearance_system": [
            .it: "Sistema", .en: "System"
        ],
        "settings_appearance_hint": [
            .it: "Sistema segue l'impostazione Aspetto di macOS (Impostazioni di Sistema › Aspetto).",
            .en: "System follows the macOS Appearance setting (System Settings › Appearance)."
        ],
        "settings_language": [
            .it: "Lingua", .en: "Language"
        ],
        "settings_default_category": [
            .it: "Elenco iniziale", .en: "Starting list"
        ],
        "settings_default_category_hint": [
            .it: "Scegli quale elenco visualizzare per primo all'apertura dell'app, sia per Music sia per il dispositivo Garmin.",
            .en: "Choose which list is shown first when the app opens, for both Music and the Garmin Device."
        ],
        "artwork_on_device": [
            .it: "Già inviato al dispositivo", .en: "Already sent to the device"
        ],
        "artwork_origin_gmm": [
            .it: "Copertina memorizzata nella cache di Music Manager", .en: "Cover stored in the Music Manager cache"
        ],
        "settings_window_opacity": [
            .it: "Opacità finestra", .en: "Window opacity"
        ],
        "settings_window_opacity_hint": [
            .it: "Più alta = sfondo più pieno e meno trasparente.",
            .en: "Higher = fuller, less transparent background."
        ],
        "color_blue": [ .it: "Blu", .en: "Blue" ],
        "color_purple": [ .it: "Viola", .en: "Purple" ],
        "color_pink": [ .it: "Rosa", .en: "Pink" ],
        "color_red": [ .it: "Rosso", .en: "Red" ],
        "color_orange": [ .it: "Arancione", .en: "Orange" ],
        "color_yellow": [ .it: "Giallo", .en: "Yellow" ],
        "color_green": [ .it: "Verde", .en: "Green" ],
        "settings_highlight_tone_help": [ .it: "Intensità del colore di selezione: dalla saturazione più tenue alla più viva. Doppio clic: torna al centro.", .en: "Selection colour intensity: from muted to vivid saturation. Double-click: back to the centre." ],
        "settings_highlight_primary": [ .it: "Colore di selezione principale: %@", .en: "Primary selected color: %@" ],
        "device_connected_help": [ .it: "Collegato", .en: "Connected" ],
        "color_graphite": [ .it: "Grafite", .en: "Graphite" ],
        "settings_highlight_color": [
            .it: "Colore di selezione", .en: "Selection color"
        ],
        "settings_highlight_color_hint": [
            .it: "Colore di sfondo delle righe selezionate nelle schede Playlist, Artisti, Album e Brani di Music.",
            .en: "Background color for selected rows on Music's Playlists, Artists, Albums and Songs tabs."
        ],
        "tooltip_custom_title_first": [.it: "Riga principale: titolo del brano", .en: "Main line: song title"],
        "label_product_code": [.it: "Cod. Prodotto", .en: "Product Code"],   // come sul sito Garmin («Codice Prodotto»)
        "tooltip_custom_sequence": [.it: "Utilità Running", .en: "Running Tool"],
        "custom_sequence_title": [.it: "Utilità Running", .en: "Running Tool"],
        "custom_rolling_time": [.it: "Tempo progressivo", .en: "Rolling time"],
        "custom_rolling_time_help": [.it: "Al posto della durata, il tempo a cui parte ogni brano (il primo da 0:00)", .en: "Instead of the song length, the time at which each song starts (the first at 0:00)"],
        "custom_show_mid": [.it: "Brano a metà", .en: "Show mid song"],
        "custom_mid_badge": [.it: "Metà", .en: "Mid"],
        "custom_show_mid_help": [.it: "Evidenzia il brano in cui cade la metà della durata totale della playlist; con PacePro attivo, la metà del tempo di gara (più il ritardo iniziale)", .en: "Highlights the song where the halfway point of the whole playlist falls; with PacePro on, the halfway point of the race time (plus the start delay)"],
        "custom_sequence_hint": [
            .it: "Fino a 6 valori che si ripetono: il numero dei brani riparte da 1 a ogni blocco. Esempio: 10 e 1 → 1…10, 1, 1…10, 1… Non cambia l'ordine della playlist. Campi vuoti: numerazione 1…N.",
            .en: "Up to 6 values that repeat: the song number restarts at 1 in each block. Example: 10 and 1 → 1…10, 1, 1…10, 1… The playlist order does not change. Empty fields: plain 1…N numbering."
        ],
        "custom_pace_title": [.it: "PacePro", .en: "PacePro"],
        "custom_pace_show_km": [.it: "Km per brano", .en: "Km per song"],
        "custom_pace_show_km_help": [.it: "Mostra il km a cui parte ogni brano, il chilometro che superi in ciascun brano e il brano del traguardo", .en: "Shows the km at which each song starts, the kilometre you pass during each song and the song of the finish"],
        "custom_pace_hint": [
            .it: "Frazioni del PacePro: distanza (km) e passo (m:ss al km), nell'ordine della gara. Stime: il passo reale varia.",
            .en: "PacePro splits: distance (km) and pace (m:ss per km), in race order. Estimates: your real pace will vary."
        ],
        "custom_pace_show_mi": [.it: "Miglia per brano", .en: "Miles per song"],
        "custom_pace_show_mi_help": [.it: "Mostra il miglio a cui parte ogni brano, il miglio che superi in ciascun brano e il brano del traguardo", .en: "Shows the mile at which each song starts, the mile you pass during each song and the song of the finish"],
        "custom_pace_hint_mi": [
            .it: "Frazioni del PacePro: distanza (miglia) e passo (m:ss al miglio), nell'ordine della gara. Stime: il passo reale varia.",
            .en: "PacePro splits: distance (miles) and pace (m:ss per mile), in race order. Estimates: your real pace will vary."
        ],
        "custom_pace_unit_help": [.it: "Unità di misura delle frazioni: chilometri o miglia (cambia solo le etichette: i numeri inseriti restano)", .en: "Unit of the splits: kilometres or miles (only the labels change: the numbers you typed stay)"],
        "custom_pace_summary_mi": [.it: "Gara %@ mi in %@ · playlist %@", .en: "Race %@ mi in %@ · playlist %@"],
        "custom_pace_cross_help_mi": [.it: "Al miglio %d (%@ di gara) sei in questo brano", .en: "At mile %d (%@ into the race) you are in this song"],
        "calc_title": [.it: "Calcolatore passo", .en: "Pace calculator"],
        "calc_help": [
            .it: "Calcolatrice: scrivi due valori tra distanza, tempo (h:mm) e passo (m:ss) e il terzo viene calcolato; se li hai scritti tutti e tre, si ricalcola quello modificato meno di recente.",
            .en: "Calculator: type two of distance, time (h:mm) and pace (m:ss) and the third is worked out; if all three are filled, the one edited least recently is recalculated."
        ],
        "calc_copy_help": [.it: "Copia distanza e passo nel campo 1 di PacePro", .en: "Copy distance and pace into PacePro field 1"],
        "custom_pace_delay": [.it: "Ritardo iniziale (min)", .en: "Start delay (min)"],
        "custom_pace_clear": [.it: "Azzera PacePro", .en: "Clear PacePro"],
        "custom_pace_summary": [.it: "Gara %@ km in %@ · playlist %@", .en: "Race %@ km in %@ · playlist %@"],
        "custom_pace_short": [.it: " · mancano %@", .en: " · %@ short"],
        "custom_pace_longer": [.it: " · avanzano %@", .en: " · %@ to spare"],
        "custom_pace_missing_header": [.it: "mancano %@ al traguardo", .en: "%@ short of the finish"],
        "custom_pace_cross_help": [.it: "Al km %d (%@ di gara) sei in questo brano", .en: "At km %d (%@ into the race) you are in this song"],
        "custom_live_forecast_help": [.it: "Tempo e distanza avanzano mentre il brano suona: sono una previsione secondo il PacePro, non una misura. Valgono se la Custom suona dall'inizio, in ordine e senza salti.", .en: "Time and distance advance while the song plays: they are a forecast based on PacePro, not a measurement. They hold if the Custom plays from the start, in order, with no skipping."],
        "custom_pace_gate_help": [.it: "Qui potresti passare sotto lo Start (dopo %@: è una stima, il tempo reale tra l'ingresso in griglia e il via varia da gara a gara)", .en: "You might cross the Start line here (after %@: an estimate, the real time between entering the grid and the start varies from race to race)"],
        "custom_pace_finish_help": [.it: "Qui tagli il traguardo (%@)", .en: "You cross the finish line here (%@)"],
        "preset_menu": [.it: "Salvati", .en: "Saved"],
        "preset_menu_help": [.it: "Salva e richiama i settaggi di questo pannello (sequenza, tempi, PacePro)", .en: "Save and recall this panel's settings (sequence, times, PacePro)"],
        "preset_save": [.it: "Salva le impostazioni attuali…", .en: "Save current settings…"],
        "preset_name": [.it: "Nome", .en: "Name"],
        "preset_delete": [.it: "Elimina", .en: "Delete"],
        "preset_confirm": [.it: "Salva", .en: "Save"],
        "preset_cancel": [.it: "Annulla", .en: "Cancel"],
        "custom_blocks_title": [.it: "Numerazione a blocchi", .en: "Block numbering"],
        "custom_sequence_reset": [.it: "Numerazione sequenziale", .en: "Sequential numbering"],
        "tooltip_custom_artist_first": [.it: "Riga principale: artista (per riconoscere gli artisti ripetuti)", .en: "Main line: artist (to spot repeated artists)"],
        "settings_album_order_alpha": [.it: "Alfabetico", .en: "Alphabetical"],
        "settings_album_order_date": [.it: "Data di aggiunta", .en: "Date added"],
        "settings_custom_artist_first": [.it: "Custom Playlist: artista in evidenza", .en: "Custom Playlist: artist first"],
        "settings_custom_artist_first_hint": [
            .it: "Nella Custom Playlist la riga principale mostra l'artista; titolo e album passano sulla riga piccola. Utile per riconoscere gli artisti ripetuti.",
            .en: "In the Custom Playlist the main line shows the artist; title and album move to the small line. Handy to spot repeated artists."
        ],
        "custom_dup_artist_help": [.it: "Questo artista compare %d volte nella Custom Playlist", .en: "This artist appears %d times in the Custom Playlist"],
        "custom_dup_album_help": [.it: "Questo album compare %d volte nella Custom Playlist", .en: "This album appears %d times in the Custom Playlist"],
        "custom_dup_track_help": [.it: "Questo brano è presente %d volte nella Custom Playlist", .en: "This song is in the Custom Playlist %d times"],
        "music_save_panel_title": [.it: "Aggiunta a Music in corso…", .en: "Adding to Music…"],
        "music_save_panel_message": [
            .it: "Music sta importando i brani: %1$d di %2$d elaborati. L'operazione può richiedere del tempo. L'elenco mostra i brani ancora da aggiungere; quelli già importati restano in Music anche se annulli.",
            .en: "Music is importing the songs: %1$d of %2$d done. This may take some time. The list shows the songs still to be added; those already imported stay in Music even if you cancel."
        ],
        "music_save_progress": [
            .it: "Salvataggio su Music: %1$d/%2$d brani", .en: "Saving to Music: %1$d/%2$d songs"
        ],
        "music_save_cancel": [.it: "Annulla", .en: "Cancel"],
        "music_save_cancelling": [
            .it: "Annullamento: finisco il blocco in corso…", .en: "Cancelling: finishing the current batch…"
        ],
        "notice_update_available": [
            .it: "%1$@: aggiornamento software %2$@ disponibile", .en: "%1$@: software update %2$@ available"
        ],
        "notice_update_available_installed": [
            .it: "%1$@: aggiornamento software %2$@ disponibile (installata %3$@)", .en: "%1$@: software update %2$@ available (installed %3$@)"
        ],
        "settings_interface_color": [
            .it: "L'interfaccia usa il colore di selezione", .en: "Interface uses the selection color"
        ],
        "settings_interface_color_hint": [
            .it: "Spento: selettori, pulsanti principali e icone attive seguono il colore di Sistema. Acceso: usano il colore scelto per le righe selezionate.",
            .en: "Off: switches, main buttons and active icons follow the System color. On: they use the color chosen for selected rows."
        ],
        "settings_lookup_artwork": [
            .it: "Fix Artwork (ricerca online)", .en: "Fix Artwork (Online search)"
        ],
        "settings_lookup_artwork_hint": [
            .it: "Aggiunge «Fix Artwork» al menu del click destro sui brani: cerca una copertina online, te la mostra accanto all'originale e la usa solo se la confermi. Funziona su file AAC/M4A; viene scritta in una copia al momento dell'invio all'orologio, mai nel file originale in Music.",
            .en: "Adds “Fix Artwork” to the right-click menu on tracks: looks up a cover online, shows it next to the original, and uses it only if you confirm. Works on AAC/M4A files; it's written to a copy when sending to the watch, never to the original file in Music."
        ],
        "alert_enable_artwork_lookup_title": [
            .it: "Attivare Fix Artwork?", .en: "Turn on Fix Artwork?"
        ],
        "alert_enable_artwork_lookup_message": [
            .it: "Quando scegli «Fix Artwork», l'app invierà titolo e artista dei brani selezionati a un servizio online (iTunes Search) per cercare la copertina. Nulla viene modificato senza la tua conferma, e le copertine confermate vengono scritte solo in copie temporanee create al momento dell'invio, mai nei tuoi file originali.",
            .en: "When you choose “Fix Artwork”, the app will send the title and artist of the selected tracks to an online service (iTunes Search) to look up the cover. Nothing is changed without your confirmation, and confirmed covers are only written to temporary copies made at the time of sending, never to your original files."
        ],

        // Menu contestuale (click destro) e finestra Fix Artwork
        "menu_send_to_custom": [
            .it: "Invia a Custom", .en: "Send to Custom"
        ],
        "menu_send_n_to_custom": [
            .it: "Invia %d a Custom", .en: "Send %d to Custom"
        ],
        "menu_send_n_to_device": [
            .it: "Invia %d al dispositivo", .en: "Send %d to Device"
        ],
        "menu_send_to_device": [
            .it: "Invia al dispositivo", .en: "Send to Device"
        ],
        "menu_send_one_to_custom": [
            .it: "Invia «%@» a Custom", .en: "Send “%@” to Custom"
        ],
        "menu_send_one_to_device": [
            .it: "Invia «%@» al dispositivo", .en: "Send “%@” to Device"
        ],
        "tooltip_player_mute": [
            .it: "Muto / Riattiva audio", .en: "Mute / Unmute"
        ],
        "subtitle_transferable": [
            .it: " (%d inviabili)", .en: " (%d transferable)"
        ],
        "menu_n_songs": [
            .it: "%d brani", .en: "%d songs"
        ],
        "menu_one_song": [
            .it: "1 brano", .en: "1 song"
        ],
        "menu_send_group_to_custom": [
            .it: "Invia «%1$@» [%2$@] a Custom", .en: "Send “%1$@” [%2$@] to Custom"
        ],
        "menu_send_group_to_device": [
            .it: "Invia «%1$@» [%2$@] al dispositivo", .en: "Send “%1$@” [%2$@] to Device"
        ],
        "menu_artwork_online_fix": [
            .it: "Fix Artwork online…", .en: "Artwork Online Fix…"
        ],
        "without_cover_scanning": [
            .it: "Controllo delle copertine… %d di %d", .en: "Checking covers… %d of %d"
        ],
        "without_cover_none": [
            .it: "Nessun brano senza copertina", .en: "No songs without cover"
        ],
        "without_cover_show_all": [
            .it: "Mostra tutti i brani", .en: "Show All Songs"
        ],
        "menu_only_without_cover": [
            .it: "Mostra solo brani senza copertina", .en: "Show Only Songs without cover"
        ],
        "fix_artwork_original": [
            .it: "Artwork originale", .en: "Original artwork"
        ],
        "fix_artwork_online": [
            .it: "Artwork online", .en: "Online artwork"
        ],
        "status_refreshing_device": [
            .it: "Aggiornamento dell'elenco del dispositivo…", .en: "Refreshing the device listing…"
        ],
        "status_device_not_responding": [
            .it: "Il dispositivo non risponde: scollegalo e ricollegalo, poi riconnetti.",
            .en: "The device is not responding: unplug and reconnect it, then connect again."
        ],
        "status_refresh_pending": [
            .it: "Il dispositivo è ancora occupato: premi Aggiorna tra qualche istante per vedere l'elenco.",
            .en: "The device is still busy: press Refresh in a moment to see the listing."
        ],
        "status_analyzing_tracks": [
            .it: "Analizzo %1$d brani (copertine e file, anche dalla libreria di rete)… può richiedere qualche secondo.",
            .en: "Analyzing %1$d tracks (artwork and files, including the network library)… this may take a few seconds."
        ],
        "status_send_in_progress": [
            .it: "Invio già in preparazione: attendi che finisca prima di avviarne un altro.",
            .en: "A send is already being prepared: wait for it to finish before starting another."
        ],
        "status_preparing_files": [
            .it: "Preparazione dei file in locale…", .en: "Preparing files locally…"
        ],
        "status_preparing_file_n": [
            .it: "Preparazione %1$d di %2$d: %3$@", .en: "Preparing %1$d of %2$d: %3$@"
        ],
        "status_export_ready": [
            .it: "File pronti: %1$d brani, %2$d con artwork modificata.",
            .en: "Files ready: %1$d tracks, %2$d with updated artwork."
        ],
        "status_export_cancelled": [
            .it: "Invio al dispositivo annullato.", .en: "Send to device cancelled."
        ],
        "status_export_nothing_prepared": [
            .it: "Nessun file è stato preparato.", .en: "No file could be prepared."
        ],
        "export_dialog_title": [
            .it: "Invio al dispositivo", .en: "Send to device"
        ],
        "export_dialog_summary": [
            .it: "%d brani pronti. Copertine per origine:", .en: "%d tracks ready. Artwork by source:"
        ],
        "export_playlist_label": [
            .it: "Playlist: %@", .en: "Playlist: %@"
        ],
        "export_artwork_file": [
            .it: "File Artwork", .en: "File Artwork"
        ],
        "export_artwork_apple": [
            .it: "Music Artwork", .en: "Music Artwork"
        ],
        "export_artwork_online": [
            .it: "Online Artwork", .en: "Online Artwork"
        ],
        "export_artwork_garmin_cache": [
            .it: "App Cache", .en: "App Cache"
        ],
        "export_artwork_apple_help": [
            .it: "Copertina che arriva direttamente da Apple Music.",
            .en: "Cover that comes directly from Apple Music."
        ],
        "export_artwork_online_help": [
            .it: "Copertina appena scelta con la ricerca online (Fix Artwork) per questo invio.",
            .en: "Cover just chosen with the online search (Fix Artwork) for this send."
        ],
        "export_artwork_cache_help": [
            .it: "Copertina già confermata in precedenza e memorizzata dall'app (cache dell'app).",
            .en: "Cover confirmed earlier and stored by the app (app cache)."
        ],
        "export_artwork_file_help": [
            .it: "Copertina già memorizzata nei metadati del file.",
            .en: "Cover already stored in the file's metadata."
        ],
        "export_artwork_none_help": [
            .it: "Nessuna copertina disponibile: il brano viene inviato senza.",
            .en: "No cover available: the song is sent without one."
        ],
        "export_artwork_none": [
            .it: "No Cover", .en: "No Cover"
        ],
        "settings_artwork_cache_size": [
            .it: "Spazio occupato dalla cache delle copertine: %@", .en: "Space used by the artwork cache: %@"
        ],
        "status_device_unplugged": [
            .it: "Il dispositivo è stato scollegato.", .en: "The device was unplugged."
        ],
        "fix_artwork_still_present": [
            .it: "L'artwork è già presente nella Libreria", .en: "Artwork is still present in the Library"
        ],
        "fix_artwork_none": [
            .it: "Nessuna copertina", .en: "No artwork"
        ],
        "fix_artwork_searching": [
            .it: "Ricerca in corso…", .en: "Searching…"
        ],
        "fix_artwork_not_found": [
            .it: "Nessuna copertina trovata online", .en: "Nothing found online"
        ],
        "fix_artwork_save_failed": [
            .it: "Impossibile salvare la copertina.", .en: "Couldn't save the artwork."
        ],
        "fix_artwork_progress": [
            .it: "Brano %1$d di %2$d", .en: "Song %1$d of %2$d"
        ],
        "button_previous": [
            .it: "Precedente", .en: "Previous"
        ],
        "button_next": [
            .it: "Successivo", .en: "Next"
        ],
        "button_skip_all": [
            .it: "Salta tutti", .en: "Skip All"
        ],
        "button_confirm_clear": [
            .it: "Conferma svuotamento", .en: "Confirm Clear"
        ],
        // Pannello About
        "about_window_title": [
            .it: "Informazioni", .en: "About"
        ],
        "about_menu_item": [
            .it: "Informazioni su %@", .en: "About %@"
        ],
        "about_version": [
            .it: "Versione %1$@ (%2$@)", .en: "Version %1$@ (%2$@)"
        ],
        "about_copyright": [
            .it: "© 2026 Riccardo Colaiori. Software libero con licenza GNU GPL v3 o successiva. Garmin è un marchio di Garmin Ltd.; Apple e Apple Music sono marchi di Apple Inc., registrati negli Stati Uniti e in altri paesi.",
            .en: "© 2026 Riccardo Colaiori. Free software under the GNU GPL v3 or later. Garmin is a trademark of Garmin Ltd.; Apple and Apple Music are trademarks of Apple Inc., registered in the United States and other countries."
        ],
        "help_save_device_tree": [
            .it: "Salva albero del dispositivo (diagnostica)", .en: "Save Device File Tree (Diagnostics)"
        ],
        "status_device_tree_saving": [ .it: "Lettura dell'albero del dispositivo…", .en: "Reading the device file tree…" ],
        "status_device_tree_saved": [ .it: "Albero del dispositivo salvato: %@", .en: "Device file tree saved: %@" ],
        "status_device_tree_failed": [
            .it: "Lettura dell'albero del dispositivo non riuscita o troppo lunga.", .en: "Reading the device file tree failed or took too long."
        ],
        "help_save_device_xml": [
            .it: "Salva GarminDevice.xml (diagnostica)", .en: "Save GarminDevice.xml (Diagnostics)"
        ],
        "status_device_xml_saving": [ .it: "Lettura di GarminDevice.xml…", .en: "Reading GarminDevice.xml…" ],
        "status_device_xml_saved": [ .it: "GarminDevice.xml salvato: %@", .en: "GarminDevice.xml saved: %@" ],
        "status_device_xml_failed": [
            .it: "GarminDevice.xml non trovato o non leggibile.", .en: "GarminDevice.xml not found or unreadable."
        ],
        "artwork_group_on_device": [
            .it: "Tutti i brani trasferibili sono già sul dispositivo", .en: "All transferable tracks are already on the device"
        ],
        "tooltip_device_files": [ .it: "Sfoglia i file del dispositivo (sola lettura)", .en: "Browse the device files (read-only)" ],
        "device_files_title": [ .it: "File del dispositivo", .en: "Device files" ],
        "device_files_back": [ .it: "Cartella superiore", .en: "Parent folder" ],
        "device_files_empty": [ .it: "Cartella vuota", .en: "Empty folder" ],
        "device_files_failed": [ .it: "Il dispositivo non risponde: riprova con «Aggiorna».", .en: "The device is not responding: try Refresh." ],
        "device_files_items": [ .it: "%d elementi", .en: "%d items" ],
        "device_files_readonly_note": [
            .it: "Solo lettura: il dispositivo non viene modificato. Doppio clic per aprire una cartella.",
            .en: "Read-only: the device is never modified. Double-click to open a folder."
        ],
        "device_files_col_name": [ .it: "Nome", .en: "Name" ],
        "device_files_col_kind": [ .it: "Tipo", .en: "Kind" ],
        "device_files_col_size": [ .it: "Dimensione", .en: "Size" ],
        "device_files_col_modified": [ .it: "Modificato", .en: "Modified" ],
        "device_files_kind_folder": [ .it: "Cartella", .en: "Folder" ],
        "device_files_kind_file": [ .it: "File", .en: "File" ],
        "device_files_root": [ .it: "Radice della memoria", .en: "Storage root" ],
        "device_files_copy_path": [ .it: "Copia percorso", .en: "Copy Path" ],
        "device_files_copy_to_mac": [ .it: "Copia sul Mac…", .en: "Copy to Mac…" ],
        "device_files_copy_here": [ .it: "Copia qui", .en: "Copy Here" ],
        "device_files_copy_panel_message": [
            .it: "Scegli la cartella del Mac in cui copiare %d file. Il dispositivo non viene modificato.",
            .en: "Choose the folder on your Mac where to copy %d file(s). The device is not modified."
        ],
        "device_files_copying": [ .it: "Copia in corso…", .en: "Copying…" ],
        "device_files_copied": [ .it: "Copiati %d file sul Mac", .en: "Copied %d file(s) to the Mac" ],
        "device_files_copied_failed": [
            .it: "Copiati %d file sul Mac, %d non riusciti", .en: "Copied %d file(s) to the Mac, %d failed"
        ],
        "help_copy_diagnostics": [
            .it: "Copia informazioni di diagnostica", .en: "Copy Diagnostic Information"
        ],
        "help_send_feedback": [
            .it: "Invia feedback…", .en: "Send Feedback…"
        ],
        "help_show_log": [
            .it: "Mostra il registro nel Finder", .en: "Show Log in Finder"
        ],
        "help_licenses": [
            .it: "Licenze di terze parti…", .en: "Third-Party Licenses…"
        ],
        "status_diagnostics_copied": [
            .it: "Informazioni di diagnostica copiate negli appunti: incollale nel messaggio di feedback (non contengono titoli né nomi della tua libreria).",
            .en: "Diagnostic information copied to the clipboard: paste it into your feedback (it contains no titles or names from your library)."
        ],
        "status_feedback_not_configured": [
            .it: "Diagnostica copiata negli appunti. L'indirizzo dei feedback non è ancora impostato in questa versione: apri una Issue su GitHub (github.com/RickyDive/musicmanager) e incolla il testo.",
            .en: "Diagnostics copied to the clipboard. The feedback address is not set in this build: open an Issue on GitHub (github.com/RickyDive/musicmanager) and paste the text."
        ],
        "welcome_dont_show": [
            .it: "Non mostrare al prossimo avvio", .en: "Don't show at next launch"
        ],
        "welcome_hello": [
            .it: "Benvenuto in", .en: "Welcome to"
        ],
        "welcome_release": [
            .it: "Release %@", .en: "Release %@"
        ],
        "welcome_intro": [
            .it: "Grazie per aver scelto Music Manager, ora con il supporto ad Apple Podcasts.",
            .en: "Thank you for choosing Music Manager, now with Apple Podcasts support."
        ],
        "welcome_point_music": [
            .it: "**Permessi.** Per leggere la libreria e creare playlist l'app chiederà il permesso di accedere a Music e di controllarla.",
            .en: "**Permissions.** To read your library and create playlists the app will ask for permission to access and control Music."
        ],
        "welcome_point_safe": [
            .it: "**Nessuna cancellazione.** Music Manager non elimina brani dalla libreria di Music.",
            .en: "**Nothing is deleted.** Music Manager does not delete tracks from your Music library."
        ],
        "welcome_point_garmin": [
            .it: "**Privacy.** Le funzioni che inviano dati a Garmin (aggiornamenti software e mappe) sono spente: si attivano in Impostazioni ▸ Avanzate.",
            .en: "**Privacy.** Features that send data to Garmin (software updates and maps) are off: you can turn them on in Settings ▸ Advanced."
        ],
        "welcome_point_podcast": [
            .it: "**Podcast.** Nella scheda Podcast del dispositivo puoi inviare gli episodi già scaricati in Apple Podcasts; serve il permesso «Accesso completo al disco», che la scheda spiega.",
            .en: "**Podcasts.** In the Podcasts tab of the device panel you can send the episodes already downloaded in Apple Podcasts; this needs the «Full Disk Access» permission, which the tab explains."
        ],
        "welcome_point_help": [
            .it: "**Se qualcosa non va:** menu Aiuto ▸ Copia informazioni di diagnostica, poi Aiuto ▸ Invia feedback.",
            .en: "**If something goes wrong:** Help menu ▸ Copy Diagnostic Information, then Help ▸ Send Feedback."
        ],
        "whatsnew_hello": [
            .it: "Novità di", .en: "What's new in"
        ],
        "whatsnew_changelog": [
            .it: "Cronologia completa (in inglese)", .en: "Full changelog (in English)"
        ],
        "whatsnew_changelog_help": [
            .it: "Apre il CHANGELOG su GitHub nel browser.", .en: "Opens the CHANGELOG on GitHub in your browser."
        ],
        "help_whats_new": [
            .it: "Novità di questa versione", .en: "What's New in This Version"
        ],
        "whatsnew_2_6_wizard": [
            .it: "**Custom Wizard.** La bacchetta magica nella Custom crea una playlist da una durata (anche da un PacePro), con cadenza, generi, parole chiave nel titolo e nell'artista e limiti per artista e album.",
            .en: "**Custom Wizard.** The magic wand in the Custom builds a playlist from a length of time (even from a PacePro), with cadence, genres, keywords in the title and the artist, and limits per artist and album."
        ],
        "whatsnew_2_6_bpm": [
            .it: "**BPM e cadenza.** Music Manager calcola il BPM dai file senza scrivere nulla nei tag, e dalle tue corse registrate sull'orologio propone la cadenza giusta. Il BPM si può anche spegnere.",
            .en: "**BPM and cadence.** Music Manager works out the BPM from the files without writing anything to the tags, and suggests your cadence from the runs recorded on your watch. BPM can also be switched off."
        ],
        "whatsnew_2_6_powersong": [
            .it: "**PowerSong.** Segna i brani che ti danno la carica, anche dai preferiti di Apple Music: il Wizard li distribuisce lungo la playlist e li trovi evidenziati e filtrabili nell'elenco Brani.",
            .en: "**PowerSong.** Mark the tracks that give you a boost, also from your Apple Music favorites: the Wizard spreads them along the playlist, and you can spot and filter them in the Songs list."
        ],
        "whatsnew_2_6_libraries": [
            .it: "**Qualsiasi libreria e sostituzioni.** Il Wizard può attingere anche a una libreria in rete, e puoi sostituire un singolo brano del risultato con un altro simile.",
            .en: "**Any library, and replacements.** The Wizard can also draw from a network library, and you can swap a single track of the result for a similar one."
        ],
        "menu_open_activity": [
            .it: "Apri attività…", .en: "Open Activity…"
        ],
        "menu_open_activity_device": [
            .it: "Apri attività dal dispositivo…", .en: "Open Activity from Device…"
        ],
        "runmap_window_title": [
            .it: "Run Map", .en: "Run Map"
        ],
        "runmap_title": [
            .it: "Run Map", .en: "Run Map"
        ],
        "runmap_open_title": [
            .it: "Apri attività", .en: "Open Activity"
        ],
        "runmap_open_message": [
            .it: "Scegli il file .fit di un'attività (in Garmin Connect: «Esporta originale»; il file .fit sta dentro lo ZIP scaricato) oppure un percorso .gpx per una previsione di gara.",
            .en: "Choose the .fit file of an activity (in Garmin Connect: «Export Original»; the .fit file is inside the downloaded ZIP) or a .gpx route for a race forecast."
        ],
        "runmap_open_prompt": [
            .it: "Apri", .en: "Open"
        ],
        "runmap_loading": [
            .it: "Lettura dell'attività…", .en: "Reading the activity…"
        ],
        "runmap_empty": [
            .it: "Apri un'attività (file .fit) per vederne la traccia, oppure un percorso di gara (file .gpx) per una previsione con un profilo PacePro. Puoi anche trascinare il file qui.",
            .en: "Open an activity (.fit file) to see its track, or a race route (.gpx file) for a forecast with a PacePro profile. You can also drag the file here."
        ],
        "runmap_error_invalid": [
            .it: "Il file non è un'attività FIT né un percorso GPX leggibile. Se hai scaricato uno ZIP, apri il file .fit che contiene.",
            .en: "The file is not a readable FIT activity or GPX route. If you downloaded a ZIP, open the .fit file inside it."
        ],
        "runmap_error_nogps": [
            .it: "Il file GPX non contiene un percorso utilizzabile (nessun punto, o percorso troppo breve).",
            .en: "The GPX file has no usable route (no points, or the route is too short)."
        ],
        "runmap_error_nogps_activity": [
            .it: "Stai aprendo il file di un'attività (%@) che non contiene una traccia GPS: non c'è un percorso da mostrare sulla mappa.\nServe un'attività registrata con il GPS, per esempio all'aperto.",
            .en: "You are opening the file of an activity (%@) that has no GPS track: there is no route to show on the map.\nIt needs an activity recorded with GPS, for example outdoors."
        ],
        "runmap_sport_road": [.it: "Strada", .en: "Road"],
        "runmap_to_go": [.it: "Mancano", .en: "To go"],
        "runmap_time_left": [.it: "All'arrivo", .en: "To finish"],
        "runmap_sport_choice": [.it: "Attività", .en: "Activity"],
        "runmap_sport_auto": [.it: "Automatica", .en: "Automatic"],
        "runmap_sport_choice_help": [
            .it: "Il file non indica che attività è: Run Map la deduce da velocità, dislivello e cadenza. Se non è giusta, sceglila qui: cambia il quadrante.",
            .en: "The file does not say what kind of activity it is: Run Map guesses it from speed, climb and cadence. If it is wrong, pick it here: it changes the dial."
        ],
        "runmap_error_gpxfit": [
            .it: "Il file ha estensione .fit ma contiene un GPX, non un FIT.\nRinominalo con l'estensione .gpx per aprirlo come percorso di gara.",
            .en: "The file has a .fit extension but contains a GPX, not a FIT.\nRename it with the .gpx extension to open it as a race route."
        ],
        "runmap_error_notactivity": [
            .it: "Il file FIT non contiene un'attività: potrebbe essere un file di riepilogo, di configurazione del dispositivo, un allenamento o altro.\nApri il file .fit di un'attività registrata con il GPS.",
            .en: "The FIT file does not contain an activity: it may be a summary file, a device settings file, a workout or something else.\nOpen the .fit file of an activity recorded with GPS."
        ],
        "runmap_error_nopace": [
            .it: "Per la previsione del percorso serve un PacePro: scrivi le frazioni o scegli un profilo già salvato nel pannello del Running Tool (il pulsante con il runner). La previsione parte subito.",
            .en: "The route forecast needs a PacePro: type the splits or pick a profile you already saved in the Running Tool panel (the runner button). The forecast starts right away."
        ],
        "runmap_pacepro_open": [.it: "Compila il PacePro…", .en: "Fill in the PacePro…"],
        "runmap_pacepro_needed": [
            .it: "Serve un PacePro per proseguire: compila le frazioni nel Running Tool (pulsante in alto).",
            .en: "A PacePro is needed to go on: fill in the splits in the Running Tool (button at the top)."
        ],
        "runmap_pacepro_button_help": [
            .it: "Running Tool: PacePro per la previsione e il confronto (calcolatore, frazioni, profili salvati)",
            .en: "Running Tool: PacePro for the forecast and the comparison (calculator, splits, saved profiles)"
        ],
        "runmap_pacepro_summary": [.it: "Gara %@ %@ in %@", .en: "Race %@ %@ in %@"],
        "runmap_pacepro_over": [.it: "Oltre il percorso di %@ %@ (percorso %@ %@)", .en: "%@ %@ beyond the route (route %@ %@)"],
        "runmap_pacepro_fit": [.it: "Adegua", .en: "Fit"],
        "runmap_pacepro_fit_help": [
            .it: "La prima frazione che supera il percorso prende la distanza che resta fino all'arrivo; le frazioni successive si azzerano.",
            .en: "The first fraction that goes beyond the route takes the distance left to the finish; the following fractions are cleared."
        ],
        "runmap_preset_menu_help": [
            .it: "Salva e richiama i PacePro: sono gli stessi profili del Running Tool della finestra principale",
            .en: "Save and recall PacePros: they are the same profiles as the Running Tool of the main window"
        ],
        "runmap_plan_label": [
            .it: "Previsione", .en: "Forecast"
        ],
        "runmap_pacepro": [
            .it: "Profilo PacePro", .en: "PacePro profile"
        ],
        "runmap_vs_ahead": [
            .it: "Rispetto al PacePro: avanti di %@", .en: "Versus PacePro: ahead by %@"
        ],
        "runmap_vs_behind": [
            .it: "Rispetto al PacePro: indietro di %@", .en: "Versus PacePro: behind by %@"
        ],
        "runmap_song_list_help": [
            .it: "Mostra la playlist e salta a un brano", .en: "Show the playlist and jump to a track"
        ],
        "runmap_km_ahead": [
            .it: "avanti %@", .en: "ahead %@"
        ],
        "runmap_km_behind": [
            .it: "indietro %@", .en: "behind %@"
        ],
        "runmap_pacepro_custom": [
            .it: "PacePro del Running Tool", .en: "PacePro of the Running Tool"
        ],
        "runmap_open_from_custom_help": [
            .it: "Doppio clic: apri la previsione in Run Map, dal punto in cui sei.",
            .en: "Double-click: open the forecast in Run Map, from where you are."
        ],
        "runmap_pacepro_help": [
            .it: "Il passo lungo il percorso viene dal PacePro del pannello Running Tool (pulsante in alto); il suo ritardo iniziale diventa lo scostamento della musica.",
            .en: "The pace along the route comes from the PacePro of the Running Tool panel (button at the top); its initial delay becomes the music offset."
        ],
        "runmap_plan_shorter": [
            .it: "PacePro %@, percorso %@: il tempo si ferma all'arrivo.",
            .en: "PacePro %@, route %@: the time stops at the finish."
        ],
        "runmap_plan_longer": [
            .it: "PacePro %@, percorso %@: oltre si tiene l'ultimo passo.",
            .en: "PacePro %@, route %@: the last pace is kept beyond it."
        ],
        "runmap_plan_note": [
            .it: "Previsione: i tempi vengono dal profilo PacePro scelto, non dal file GPX. Quota e pendenza sono quelle del percorso.",
            .en: "Forecast: times come from the chosen PacePro profile, not from the GPX file. Elevation and grade are those of the route."
        ],
        "runmap_elevation": [
            .it: "Quota (m)", .en: "Elevation (m)"
        ],
        "runmap_grade": [
            .it: "Pendenza", .en: "Grade"
        ],
        "runmap_offline_note": [
            .it: "Traccia su sfondo semplificato: nessuna rete, il file resta sul tuo Mac.",
            .en: "Track on a simplified background: no network, the file stays on your Mac."
        ],
        "runmap_play": [
            .it: "Avvia lo scorrimento", .en: "Start playback"
        ],
        "runmap_pause": [
            .it: "Pausa", .en: "Pause"
        ],
        "runmap_speed": [
            .it: "Velocità dello scorrimento", .en: "Playback speed"
        ],
        "runmap_timer": [
            .it: "Timer", .en: "Timer"
        ],
        "runmap_time": [
            .it: "Tempo", .en: "Time"
        ],
        "runmap_distance": [
            .it: "Distanza", .en: "Distance"
        ],
        "runmap_pace": [
            .it: "Passo", .en: "Pace"
        ],
        "runmap_bike_speed": [
            .it: "Velocità", .en: "Speed"
        ],
        "runmap_map_button_help": [
            .it: "Mappa di Apple e opzioni (vista e «Segui la traccia»)", .en: "Apple map and options (view and «Follow the track»)"
        ],
        "runmap_hr": [
            .it: "FC (bpm)", .en: "HR (bpm)"
        ],
        "runmap_cadence": [
            .it: "Cadenza (passi/min)", .en: "Cadence (steps/min)"
        ],
        "runmap_playlist": [
            .it: "Playlist", .en: "Playlist"
        ],
        "runmap_no_playlist": [
            .it: "Nessuna", .en: "None"
        ],
        "runmap_src_custom": [
            .it: "Custom aperta", .en: "Open Custom"
        ],
        "runmap_src_music": [
            .it: "Playlist di Music", .en: "Music playlists"
        ],
        "runmap_src_device": [
            .it: "Dispositivo", .en: "Device"
        ],
        "runmap_offset": [
            .it: "Scostamento", .en: "Offset"
        ],
        "runmap_offset_help_min": [
            .it: "Quando è partita la musica rispetto al via, in minuti (il ritardo del PacePro, in negativo): positivo = dopo, negativo = prima.",
            .en: "When the music started relative to the start, in minutes (the PacePro delay, as a negative): positive = later, negative = earlier."
        ],
        "runmap_delay": [
            .it: "Ritardo iniziale", .en: "Start delay"
        ],
        "runmap_delay_help": [
            .it: "Minuti tra l'inizio della musica e il via della gara: lo stesso «Ritardo iniziale» del pannello PacePro. Con un valore negativo la musica parte dopo il via.",
            .en: "Minutes between the start of the music and the race start: the same «Start delay» as in the PacePro panel. A negative value means the music starts after the race start."
        ],
        "runmap_pick_playlist": [
            .it: "Scegli una playlist per stimare il brano in ascolto lungo la traccia.",
            .en: "Choose a playlist to estimate the track playing along the route."
        ],
        "runmap_no_durations": [
            .it: "Questa playlist non ha brani con durata nota.", .en: "This playlist has no tracks with a known length."
        ],
        "runmap_before": [
            .it: "La musica non è ancora iniziata.", .en: "The music hasn't started yet."
        ],
        "runmap_after": [
            .it: "La playlist è finita.", .en: "The playlist has ended."
        ],
        "runmap_song_n": [
            .it: "Brano %d di %d", .en: "Track %d of %d"
        ],
        "runmap_segment": [
            .it: "Durante il brano", .en: "During this track"
        ],
        "runmap_estimate_note": [
            .it: "Stima: i brani sono abbinati nell'ordine della playlist, supponendo che sia stata ascoltata dall'inizio, in ordine e senza salti. Il tempo è quello dell'orologio da muro: se il timer va in pausa, la musica prosegue.",
            .en: "Estimate: tracks are matched in the playlist order, assuming it was played from the start, in order and without skips. Time is wall-clock: if the timer pauses, the music keeps playing."
        ],
        "runmap_use_map": [
            .it: "Mappa di Apple", .en: "Apple Maps"
        ],
        "runmap_use_map_help": [
            .it: "Mostra la traccia sulla mappa di Apple. Richiede la rete: le tessere della zona vengono richieste ad Apple. Spenta, la traccia è su uno sfondo semplificato, senza rete.",
            .en: "Shows the track on Apple Maps. Needs the network: the map tiles of the area are requested from Apple. Off, the track is drawn on a simplified background, with no network."
        ],
        "runmap_apple_note": [
            .it: "Mappa di Apple: le tessere della zona vengono richieste ad Apple (serve la rete); il file e il percorso non vengono inviati.",
            .en: "Apple Maps: the map tiles of the area are requested from Apple (network needed); the file and the route are not sent."
        ],
        "whatsnew_2_6_runmap": [
            .it: "**Run Map.** File ▸ Apri attività… mostra su una mappa la traccia di una corsa esportata da Garmin Connect (o letta dall'orologio con «Apri attività dal dispositivo…»), con un cursore che stima il brano in ascolto in ogni punto. La mappa di Apple è facoltativa; il file resta sul tuo Mac.",
            .en: "**Run Map.** File ▸ Open Activity… shows on a map the track of a run exported from Garmin Connect (or read from the watch with “Open Activity from Device…”), with a slider that estimates the track playing at each point. Apple Maps is optional; the file stays on your Mac."
        ],
        "runmap_show_km": [
            .it: "Mostra punti km/mi", .en: "Show km/mi markers"
        ],
        "runmap_show_km_help": [
            .it: "Le capsule dei chilometri (o miglia) lungo la traccia, con l'anticipo o il ritardo sul PacePro. Valgono per la vista semplice e per la mappa di Apple.",
            .en: "The kilometre (or mile) capsules along the track, with the lead or lag against the PacePro. They apply to the simple view and to Apple Maps."
        ],
        "runmap_show_songs": [
            .it: "Mostra brani musicali", .en: "Show songs"
        ],
        "runmap_show_songs_help": [
            .it: "I segni dei brani lungo la traccia (disponibile con una playlist scelta). Valgono per la vista semplice e per la mappa di Apple.",
            .en: "The song markers along the track (available with a playlist chosen). They apply to the simple view and to Apple Maps."
        ],
        "runmap_pacepro_recorded_help": [
            .it: "Il file è un'attività registrata da un dispositivo (passo, cadenza, frequenza cardiaca): è già stata fatta, il PacePro non serve.",
            .en: "The file is an activity recorded by a device (pace, cadence, heart rate): it has already been done, so the PacePro is not needed."
        ],
        "runmap_device_button": [
            .it: "Dal dispositivo…", .en: "From Device…"
        ],
        "runmap_device_button_help": [
            .it: "Apre un'attività registrata sull'orologio collegato (cartella Garmin/Activity). Disattivato se il dispositivo non è collegato o mentre l'app sta lavorando con lui.",
            .en: "Opens an activity recorded on the connected watch (Garmin/Activity folder). Disabled when no device is connected or while the app is working with it."
        ],
        "runmap_device_title": [
            .it: "Attività sul dispositivo", .en: "Activities on the device"
        ],
        "runmap_device_empty": [
            .it: "Nessuna attività completa sul dispositivo. Le attività più vecchie restano nella Cronologia solo come riepilogo, senza traccia.",
            .en: "No complete activity on the device. Older activities stay in the history as a summary only, without a track."
        ],
        "runmap_device_note": [
            .it: "Solo le attività complete presenti sull'orologio, con la traccia GPS.",
            .en: "Only the complete activities on the watch, with the GPS track."
        ],
        "runmap_device_close": [
            .it: "Chiudi", .en: "Close"
        ],
        "runmap_device_listing": [
            .it: "Lettura dell'elenco delle attività…", .en: "Reading the activity list…"
        ],
        "runmap_device_reading": [
            .it: "Lettura dell'attività dal dispositivo…", .en: "Reading the activity from the device…"
        ],
        "runmap_device_scanning": [
            .it: "Lettura delle attività %d di %d…", .en: "Reading activity %d of %d…"
        ],
        "runmap_device_disconnected": [
            .it: "Orologio scollegato. Ricollegalo per continuare.", .en: "Watch disconnected. Reconnect it to continue."
        ],
        "runmap_device_incomplete": [
            .it: "Lettura incompleta: %d attività senza dettagli.", .en: "Incomplete reading: %d activities without details."
        ],
        "runmap_device_interrupted": [
            .it: "Lettura interrotta: l'elenco non è stato letto.", .en: "Reading interrupted: the list could not be read."
        ],
        "runmap_device_reread": [
            .it: "Rileggi", .en: "Read again"
        ],
        "runmap_device_rereading": [
            .it: "Lettura delle attività in corso…", .en: "Reading the activities…"
        ],
        "runmap_device_found": [
            .it: "%d attività sul dispositivo", .en: "%d activities on the device"
        ],
        "runmap_device_read_done": [
            .it: "Attività letta dal dispositivo", .en: "Activity read from the device"
        ],
        "runmap_device_failed": [
            .it: "Impossibile leggere l'attività dal dispositivo.", .en: "Could not read the activity from the device."
        ],
        "runmap_devsport_run": [
            .it: "Corsa", .en: "Run"
        ],
        "runmap_devsport_treadmill": [
            .it: "Tapis roulant", .en: "Treadmill"
        ],
        "runmap_devsport_trail": [
            .it: "Trail", .en: "Trail run"
        ],
        "runmap_devsport_bike": [
            .it: "Bici", .en: "Cycling"
        ],
        "runmap_devsport_indoor_bike": [
            .it: "Bici indoor", .en: "Indoor cycling"
        ],
        "runmap_devsport_walk": [
            .it: "Camminata", .en: "Walk"
        ],
        "runmap_devsport_hike": [
            .it: "Escursione", .en: "Hike"
        ],
        "runmap_devsport_swim": [
            .it: "Nuoto", .en: "Swimming"
        ],
        "runmap_devsport_strength": [
            .it: "Allenamento", .en: "Training"
        ],
        "runmap_devsport_fitness": [
            .it: "Attrezzi fitness", .en: "Fitness equipment"
        ],
        "runmap_devsport_mind": [
            .it: "Respirazione / mente", .en: "Breathing / mind"
        ],
        "runmap_devsport_ski": [
            .it: "Sci", .en: "Skiing"
        ],
        "runmap_devsport_row": [
            .it: "Canottaggio", .en: "Rowing"
        ],
        "runmap_devsport_track_me": [
            .it: "Track Me", .en: "Track Me"
        ],
        "runmap_devsport_health_snapshot": [
            .it: "Health Snapshot", .en: "Health Snapshot"
        ],
        "runmap_devsport_generic": [
            .it: "Attività", .en: "Activity"
        ],
        "runmap_show_line": [
            .it: "Mostra la linea della traccia", .en: "Show the track line"
        ],
        "runmap_show_line_help": [
            .it: "Nasconde o mostra la linea colorata sulla mappa. Disponibile solo con «Segui la traccia» e la vista Satellitare o Ibrida (3D); negli altri casi la linea resta sempre visibile.",
            .en: "Hides or shows the coloured line on the map. Available only with «Follow the track» and the Satellite or Hybrid view (3D); otherwise the line is always shown."
        ],
        "runmap_follow": [
            .it: "Segui la traccia", .en: "Follow the track"
        ],
        "runmap_follow_help": [
            .it: "La mappa segue il marcatore: ruota secondo la direzione di corsa, con visuale inclinata e rilievo in 3D dove Apple lo ha. Se sposti o ruoti la mappa, si spegne.",
            .en: "The map follows the marker: it turns with the direction of travel, with a tilted view and 3D relief where Apple has it. If you move or rotate the map, it switches off."
        ],
        "runmap_speed_help": [
            .it: "Velocità dello scorrimento. A ×1, con una playlist scelta, suona anche la musica dal punto in cui ti trovi.",
            .en: "Playback speed. At ×1, with a playlist chosen, the music also plays from the point you are at."
        ],
        "runmap_music_on": [
            .it: "La musica della playlist suona dal punto corrente (solo a ×1).",
            .en: "The playlist music plays from the current point (×1 only)."
        ],
        "runmap_music_unavailable": [
            .it: "Questo brano non si può suonare qui (solo in streaming, protetto o sul dispositivo): la musica riprende al prossimo brano riproducibile.",
            .en: "This track cannot be played here (streaming-only, protected or on the device): the music resumes at the next playable track."
        ],
        "runmap_sport_treadmill": [
            .it: "Tapis roulant", .en: "Treadmill"
        ],
        "runmap_sport_trail": [
            .it: "Trail", .en: "Trail"
        ],
        "runmap_sport_track": [
            .it: "Pista", .en: "Track"
        ],
        "runmap_sport_running": [
            .it: "Corsa", .en: "Running"
        ],
        "runmap_sport_cycling": [
            .it: "Bici", .en: "Cycling"
        ],
        "runmap_sport_swimming": [
            .it: "Nuoto", .en: "Swimming"
        ],
        "runmap_sport_training": [
            .it: "Allenamento", .en: "Training"
        ],
        "runmap_sport_walking": [
            .it: "Camminata", .en: "Walking"
        ],
        "runmap_sport_hiking": [
            .it: "Escursione", .en: "Hiking"
        ],
        "runmap_sport_other": [
            .it: "Attività", .en: "Activity"
        ],
        "runmap_dev_device": [.it: "Dispositivo", .en: "Device"],
        "runmap_dev_maker": [.it: "costruttore %@", .en: "maker %@"],
        "runmap_dev_hr": [.it: "Fascia cardio", .en: "Heart rate strap"],
        "runmap_dev_footpod": [.it: "Footpod", .en: "Foot pod"],
        "runmap_dev_power": [.it: "Sensore di potenza", .en: "Power sensor"],
        "runmap_dev_speedcad": [.it: "Sensore velocità e cadenza", .en: "Speed and cadence sensor"],
        "runmap_dev_cadence": [.it: "Sensore di cadenza", .en: "Cadence sensor"],
        "runmap_dev_speed": [.it: "Sensore di velocità", .en: "Speed sensor"],
        "runmap_dev_muscle": [.it: "Sensore ossigeno muscolare", .en: "Muscle oxygen sensor"],
        "runmap_dev_rdpod": [
            .it: "Running Dynamics Pod", .en: "Running Dynamics Pod"
        ],
        "runmap_dev_sensor": [.it: "Accessorio", .en: "Accessory"],
        "runmap_race_5k": [
            .it: "5K", .en: "5K"
        ],
        "runmap_race_10k": [
            .it: "10K", .en: "10K"
        ],
        "runmap_race_half": [
            .it: "Mezza Maratona", .en: "Half Marathon"
        ],
        "runmap_race_marathon": [
            .it: "Maratona", .en: "Marathon"
        ],
        "runmap_place_note": [
            .it: "Per il titolo, il punto di partenza e quello di arrivo (arrotondati a circa 1 km) vengono inviati ad Apple per ricavare le località.",
            .en: "For the title, the start and finish points (rounded to about 1 km) are sent to Apple to find the place names."
        ],
        "runmap_view": [
            .it: "Vista", .en: "View"
        ],
        "runmap_view_standard": [
            .it: "Standard", .en: "Standard"
        ],
        "runmap_view_satellite": [
            .it: "Satellitare", .en: "Satellite"
        ],
        "runmap_view_hybrid": [
            .it: "Ibrida", .en: "Hybrid"
        ],
        "runmap_view_help": [
            .it: "Aspetto della mappa di Apple: standard, satellitare (immagini aeree) o ibrida (satellitare con nomi di strade e luoghi). Le immagini satellitari richiedono più dati e più risorse.",
            .en: "Look of Apple Maps: standard, satellite (aerial imagery) or hybrid (satellite with street and place names). Satellite imagery needs more data and more resources."
        ],
        "runmap_sat_note": [
            .it: "Il satellite pesa di più e può rallentare la mappa.",
            .en: "Satellite imagery is heavier and may slow the map down."
        ],
        "runmap_zoom_in": [
            .it: "Avvicina", .en: "Zoom in"
        ],
        "runmap_zoom_out": [
            .it: "Allontana", .en: "Zoom out"
        ],
        "runmap_tilt_help": [
            .it: "Inclinazione della visuale: in alto dall'alto (2D), in basso verso l'orizzonte.", .en: "Tilt of the view: top = from above (2D), bottom = toward the horizon."
        ],
        "about_legal_button": [
            .it: "Note legali…", .en: "Legal Notices…"
        ],
        "about_legal_title": [
            .it: "Note legali", .en: "Legal Notices"
        ],
        "about_legal_text": [
            .it: "Music Manager non è affiliato, sponsorizzato né approvato da Garmin Ltd. o da Apple Inc. Garmin, Apple, Apple Music e iTunes sono marchi dei rispettivi proprietari.\n\nMusic Manager è software libero: puoi ridistribuirlo e/o modificarlo secondo i termini della GNU General Public License, versione 3 o (a tua scelta) qualsiasi versione successiva. È distribuito senza alcuna garanzia. © 2026 Riccardo Colaiori, cr.developer. Il codice sorgente è su github.com/RickyDive/musicmanager: le versioni finali nella branch main, le beta nella branch beta, con il tag corrispondente alla versione dell'app.\n\nIl trasferimento verso l'orologio usa le librerie libmtp e libusb (LGPL), incluse nell'app come librerie separate (Aiuto ▸ Licenze di terze parti). La libreria musicale viene letta tramite il framework iTunesLibrary di Apple; le librerie condivise in rete vengono lette solo da un file XML esportato da Musica o dal file JSON di MusicManager Server e da una cartella montata. I podcast sono letti dai file che Apple Podcasts ha già scaricato sul Mac (Music Manager non scarica nulla).",
            .en: "Music Manager is not affiliated with, sponsored or endorsed by Garmin Ltd. or Apple Inc. Garmin, Apple, Apple Music and iTunes are trademarks of their respective owners.\n\nMusic Manager is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License, version 3 or (at your option) any later version. It comes with no warranty. © 2026 Riccardo Colaiori, cr.developer. The source code is at github.com/RickyDive/musicmanager: final releases on the main branch, betas on the beta branch, each with a tag matching the app version.\n\nTransfers to the watch use the libmtp and libusb libraries (LGPL), included in the app as separate libraries (Help ▸ Third-Party Licenses). The music library is read through Apple's iTunesLibrary framework; network-shared libraries are read only from an XML file exported by Music or from the JSON file of MusicManager Server, and a mounted folder. Podcasts are read from the files Apple Podcasts has already downloaded on the Mac (Music Manager downloads nothing)."
        ],
        "alert_random_to_manual_title": [
            .it: "Tornare all'ordine Manuale?", .en: "Go back to Manual order?"
        ],
        "alert_random_to_manual_message": [
            .it: "Vuoi tenere l'ordine casuale attuale come nuovo ordine Manuale, oppure ripristinare l'ordine Manuale precedente?",
            .en: "Do you want to keep the current random order as the new Manual order, or restore the previous Manual order?"
        ],
        "button_keep_random_as_manual": [
            .it: "Mantieni ordine casuale", .en: "Keep Random Order"
        ],
        "button_restore_previous_manual": [
            .it: "Ripristina Manuale precedente", .en: "Restore Previous Manual"
        ],
        "status_opening_music": [
            .it: "Apertura di Musica in corso…", .en: "Opening Music…"
        ],
        "status_music_not_started": [
            .it: "Musica non si è avviata.", .en: "Music did not start."
        ],
        "status_music_opened": [
            .it: "Musica aperta in secondo piano.", .en: "Music opened in the background."
        ],
        "button_confirm": [
            .it: "Conferma", .en: "Confirm"
        ],
        "status_fix_artwork_none_eligible": [
            .it: "Fix Artwork funziona solo su brani AAC/M4A trasferibili: nessuno tra quelli selezionati.",
            .en: "Fix Artwork only works on transferable AAC/M4A tracks: none among the selected ones."
        ],
        "status_fix_artwork_skipped_unsupported": [
            .it: "%d brani selezionati ignorati (Fix Artwork funziona solo su AAC/M4A).",
            .en: "%d selected tracks ignored (Fix Artwork only works on AAC/M4A)."
        ],
        "status_fix_artwork_done": [
            .it: "Copertine confermate: %d. Verranno inserite nei brani al prossimo invio all'orologio.",
            .en: "Artwork confirmed for %d track(s). It will be added when you next send them to the watch."
        ],
        "artwork_not_applied": [
            .it: "Copertina confermata ma non applicata: %@", .en: "Confirmed artwork not applied: %@"
        ],
        "artwork_reason_no_session": [
            .it: "esportazione non disponibile per questo file", .en: "export not available for this file"
        ],
        "artwork_reason_not_in_output": [
            .it: "la copertina non risulta nel file prodotto", .en: "the artwork isn't present in the exported file"
        ],
        "artwork_not_applied_restored": [
            .it: "Copertina non applicata (%@): brano inviato senza la nuova copertina",
            .en: "Artwork not applied (%@): track sent without the new artwork"
        ],
        "error_upload_not_verified": [
            .it: "il file non risulta sul dispositivo dopo l'invio", .en: "the file isn't on the device after sending"
        ],
        "button_skip_tracks": [
            .it: "Salta i brani", .en: "Skip Tracks"
        ],
        "transfer_note_artwork_applied": [
            .it: "Artwork aggiornato", .en: "Artwork updated"
        ],
        "status_fix_artwork_none_confirmed": [
            .it: "Fix Artwork: nessuna copertina confermata.", .en: "Fix Artwork: no artwork confirmed."
        ],
        "button_enable": [
            .it: "Attiva", .en: "Enable"
        ],
        "button_clear_artwork_cache": [
            .it: "Svuota cache copertine", .en: "Clear artwork cache"
        ],
        "status_artwork_cache_cleared": [
            .it: "Cache svuotata.", .en: "Cache cleared."
        ],

        // Mini player (Apple Music)
        "player_no_track": [
            .it: "Nessun brano in riproduzione\nFai doppio click su un brano per ascoltarlo",
            .en: "No track playing\nDouble-click a track to listen to it"
        ],
        "tooltip_player_previous": [
            .it: "Brano precedente", .en: "Previous track"
        ],
        "tooltip_player_play": [
            .it: "Riproduci", .en: "Play"
        ],
        "tooltip_player_pause": [
            .it: "Pausa", .en: "Pause"
        ],
        "tooltip_player_next": [
            .it: "Brano successivo", .en: "Next track"
        ],

        // Podcast (2.4 Internal)
        "podcast_tab": [
            .it: "Podcast", .en: "Podcasts"
        ],
        "podcast_info": [
            .it: "Music Manager non scarica i podcast: mostra solo gli episodi già scaricati in Apple Podcasts.",
            .en: "Music Manager does not download podcasts: it only shows the episodes already downloaded in Apple Podcasts."
        ],
        "podcast_reload_tooltip": [
            .it: "Rileggi gli episodi scaricati in Apple Podcasts", .en: "Reload the episodes downloaded in Apple Podcasts"
        ],
        "podcast_no_library": [
            .it: "Apple Podcasts non ha una libreria su questo Mac. Apri l'app Podcast, scarica un episodio e riprova.",
            .en: "Apple Podcasts has no library on this Mac. Open the Podcasts app, download an episode and try again."
        ],
        "podcast_empty": [
            .it: "Nessun episodio scaricato in Apple Podcasts. Scarica un episodio nell'app Podcast per inviarlo al dispositivo.",
            .en: "No episode is downloaded in Apple Podcasts. Download an episode in the Podcasts app to send it to the device."
        ],
        "podcast_permission_title": [
            .it: "Serve l'Accesso completo al disco", .en: "Full Disk Access is needed"
        ],
        "podcast_permission_body": [
            .it: "Per leggere gli episodi scaricati, macOS richiede il permesso «Accesso completo al disco» per Music Manager. L'app legge soltanto una copia dell'elenco e dei file di Apple Podcasts: non li modifica e non scarica nulla. Apri le Impostazioni di Sistema, attiva Music Manager (con «+» se non è in elenco), poi chiudi e riapri l'app. Su macOS 27.3 il sistema può proporre di scegliere solo alcune cartelle: per leggere i podcast scegli «Ignora le protezioni di sistema» e conferma. Se Music Manager è già in elenco con l'interruttore acceso ma i podcast non si leggono (succede dopo ogni aggiornamento o nuova build dell'app, che macOS considera un programma diverso), spegnere e riaccendere non basta: selezionalo, premi «−» per toglierlo, aggiungilo di nuovo con «+» e riapri l'app.",
            .en: "To read the downloaded episodes, macOS requires the “Full Disk Access” permission for Music Manager. The app only reads a copy of the Apple Podcasts list and files: it does not modify them and downloads nothing. Open System Settings, turn on Music Manager (use “+” if it is not listed), then quit and reopen the app. On macOS 27.3 the system may offer to choose only some folders: to read the podcasts choose “Ignore System Protections” and confirm. If Music Manager is already listed and switched on but the podcasts still cannot be read (this happens after every update or new build of the app, which macOS treats as a different program), switching it off and on is not enough: select it, press “−” to remove it, add it again with “+”, and reopen the app."
        ],
        "podcast_open_settings": [
            .it: "Apri Impostazioni di Sistema", .en: "Open System Settings"
        ],
        "podcast_retry": [
            .it: "Riprova", .en: "Try again"
        ],
        "podcast_on_device_tooltip": [
            .it: "Già sul dispositivo", .en: "Already on the device"
        ],
        "podcast_not_sendable": [
            .it: "Non inviabile (serve un MP3 completo)", .en: "Cannot be sent (a complete MP3 is needed)"
        ],
        "podcast_episode_n": [
            .it: "Puntata %d", .en: "Episode %d"
        ],
        "podcast_selected": [
            .it: "%d selezionati · %@", .en: "%d selected · %@"
        ],
        "podcast_delete_title": [
            .it: "Rimuovere dal dispositivo?", .en: "Remove from the device?"
        ],
        "podcast_delete_message": [
            .it: "%d file verranno eliminati dal dispositivo. Non vengono toccati né Apple Podcasts né i file sul Mac.",
            .en: "%d files will be deleted from the device. Apple Podcasts and the files on the Mac are not touched."
        ],
        "podcast_send": [
            .it: "Invia", .en: "Send"
        ],
        "podcast_send_tooltip": [
            .it: "Invia gli episodi selezionati al dispositivo (cartella Podcasts)", .en: "Send the selected episodes to the device (Podcasts folder)"
        ],

        "podcast_orphans_header": [
            .it: "Solo sul dispositivo", .en: "Only on the device"
        ],
        "podcast_orphan_tooltip": [
            .it: "Presente solo sul dispositivo: l'episodio non è più scaricato in Apple Podcasts", .en: "Only on the device: the episode is no longer downloaded in Apple Podcasts"
        ],
        "podcast_remove_menu": [
            .it: "Rimuovi dal dispositivo", .en: "Remove from device"
        ],
        "podcast_device_stale": [
            .it: "Dispositivo scollegato: le spunte riflettono l'ultimo collegamento.", .en: "Device disconnected: the checkmarks reflect the last connection."
        ],
        "podcast_status_none_sendable": [
            .it: "Podcast: nessun episodio inviabile (servono file MP3 completi).", .en: "Podcasts: no episode can be sent (complete MP3 files are needed)."
        ],
        "podcast_status_no_device": [
            .it: "Podcast: nessun dispositivo collegato.", .en: "Podcasts: no device connected."
        ],
        "podcast_status_no_space": [
            .it: "Podcast: spazio insufficiente sul dispositivo (servono %llu MB, liberi %llu MB).",
            .en: "Podcasts: not enough space on the device (%llu MB needed, %llu MB free)."
        ],
        "podcast_status_sending": [
            .it: "Podcast: invio %d di %d — %@", .en: "Podcasts: sending %d of %d — %@"
        ],
        "podcast_status_sent": [
            .it: "Podcast: %d inviati", .en: "Podcasts: %d sent"
        ],
        "podcast_status_already": [
            .it: ", %d già sul dispositivo", .en: ", %d already on the device"
        ],
        "podcast_status_failed": [
            .it: ", %d non riusciti", .en: ", %d failed"
        ],
        "podcast_status_stopped": [
            .it: " (interrotto)", .en: " (stopped)"
        ],
        "podcast_status_removing": [
            .it: "Podcast: rimozione %d di %d", .en: "Podcasts: removing %d of %d"
        ],
        "podcast_status_removed": [
            .it: "Podcast: %d rimossi dal dispositivo", .en: "Podcasts: %d removed from the device"
        ],

        // Categorie del CatalogBrowser
        "category_songs": [
            .it: "Brani", .en: "Songs"
        ],
        "category_albums": [
            .it: "Album", .en: "Albums"
        ],
        "category_artists": [
            .it: "Artisti", .en: "Artists"
        ],
        "category_playlists": [
            .it: "Playlist", .en: "Playlists"
        ],
        "category_custom_playlist": [
            .it: "Custom", .en: "Custom"
        ],

        // Custom Playlist
        "sort_by_label": [
            .it: "Ordina per", .en: "Sort by"
        ],
        "sort_by_manual": [
            .it: "Manuale", .en: "Manual"
        ],
        "sort_by_track_name": [
            .it: "Titolo brano", .en: "Track Name"
        ],
        "sort_by_artist": [
            .it: "Artista", .en: "Artist"
        ],
        "sort_by_album": [
            .it: "Album", .en: "Album"
        ],
        "sort_by_random": [
            .it: "Casuale", .en: "Random"
        ],
        "custom_playlist_name_placeholder": [
            .it: "Nome della playlist", .en: "Playlist name"
        ],
        "custom_playlist_empty_hint": [
            .it: "Seleziona dei brani nelle schede Playlist, Artisti, Album o Brani e usa «Invia alla Playlist» per aggiungerli qui.",
            .en: "Select tracks on the Playlists, Artists, Albums or Songs tabs and use “Send to Playlist” to add them here."
        ],
        "button_clear_custom_playlist": [
            .it: "Svuota", .en: "Clear"
        ],
        "button_save_to_apple_music": [
            .it: "Salva in Musica", .en: "Save to Music"
        ],
        "tooltip_remove_from_custom_playlist": [
            .it: "Rimuovi dalla playlist", .en: "Remove from playlist"
        ],
        "alert_duplicate_tracks_title": [
            .it: "Brani già presenti nella playlist", .en: "Tracks already in the playlist"
        ],
        "alert_duplicate_tracks_message": [
            .it: "Questi brani risultano già presenti in questa playlist. Vuoi aggiungerli comunque?\n\n%@",
            .en: "These tracks are already in this playlist. Add them anyway?\n\n%@"
        ],
        "n_more_tracks": [
            .it: "…e altri %d", .en: "…and %d more"
        ],
        "button_add_anyway": [
            .it: "Aggiungi comunque", .en: "Add anyway"
        ],
        "duplicates_panel_message": [
            .it: "Questi brani sono già nella playlist. Spunta quelli da aggiungere comunque: gli altri vengono saltati.",
            .en: "These tracks are already in the playlist. Tick the ones to add anyway: the others are skipped."
        ],
        "duplicates_select_all": [
            .it: "Seleziona tutti", .en: "Select all"
        ],
        "duplicates_select_none": [
            .it: "Deseleziona tutti", .en: "Select none"
        ],
        "duplicates_add_count": [
            .it: "Aggiungi comunque (%d)", .en: "Add anyway (%d)"
        ],
        "status_custom_playlist_name_required": [
            .it: "Assegna un nome alla playlist prima di continuare.", .en: "Give the playlist a name before continuing."
        ],
        "status_saving_to_apple_music": [
            .it: "Salvataggio di «%@» in Music…", .en: "Saving “%@” to Music…"
        ],
        "status_saved_to_apple_music": [
            .it: "Playlist «%@» salvata in Music.", .en: "Playlist “%@” saved to Music."
        ],
        "status_saved_to_apple_music_partial": [
            .it: "Playlist «%@» salvata in Music, ma solo %d brani su %d sono stati aggiunti.",
            .en: "Playlist “%@” saved to Music, but only %d of %d tracks were added."
        ],
        "alert_apple_music_exists_title": [
            .it: "Playlist già esistente in Music", .en: "Playlist already exists in Music"
        ],
        "alert_apple_music_exists_message": [
            .it: "Nella cartella «Music Manager» di Music esiste già una playlist chiamata «%@». Vuoi sostituirla del tutto con quella attuale, oppure aggiungere questi brani a quella già esistente?",
            .en: "A playlist named “%@” already exists in the “Music Manager” folder in Music. Do you want to replace it entirely with this one, or add these tracks to the existing one?"
        ],
        "button_replace_playlist": [
            .it: "Sostituisci", .en: "Replace"
        ],
        "button_add_to_playlist": [
            .it: "Aggiungi", .en: "Add"
        ],
        "alert_apple_music_duplicates_title": [
            .it: "Brani già presenti nella playlist", .en: "Tracks already in the playlist"
        ],
        "alert_apple_music_duplicates_message": [
            .it: "Questi brani risultano già presenti in questa playlist di Music. Vuoi aggiungerli comunque o saltarli?\n\n%@",
            .en: "These tracks are already in this Music playlist. Add them anyway or skip them?\n\n%@"
        ],
        "nickname_prompt_title": [
            .it: "Nuovo dispositivo", .en: "New device"
        ],
        "nickname_prompt_message": [
            .it: "Hai collegato per la prima volta «%@». Vuoi dargli un nickname per riconoscerlo la prossima volta?",
            .en: "You have connected “%@” for the first time. Would you like to give it a nickname so you can recognize it next time?"
        ],
        "first_connection_storage": [
            .it: "%@ · liberi %@", .en: "%@ · %@ free"
        ],
        "first_connection_maps_update": [
            .it: "Una o più mappe installate presentano degli aggiornamenti disponibili.",
            .en: "One or more installed maps have updates available."
        ],
        "first_connection_no_install": [
            .it: "Music Manager non installa aggiornamenti: per software e mappe usa Garmin Express.",
            .en: "Music Manager does not install updates: use Garmin Express for software and maps."
        ],
        "first_connection_consent": [
            .it: "Se attivo, l'app chiede a Garmin se esistono aggiornamenti di software e mappe (come Garmin Express) e all'apertura controlla i dispositivi registrati. Viene inviato a Garmin il contenuto di GarminDevice.xml (modello, numero di unità e codici di sblocco). Puoi cambiare scelta in qualsiasi momento in Impostazioni. Se resta spento, nessun dato viene inviato.",
            .en: "When on, the app asks Garmin whether software and maps updates exist (like Garmin Express) and checks your registered devices at launch. The contents of GarminDevice.xml (model, unit number and unlock codes) are sent to Garmin. You can change this at any time in Settings. If left off, nothing is sent."
        ],
        "nickname_skipped_title": [
            .it: "Dispositivo registrato", .en: "Device registered"
        ],
        "nickname_skipped_message": [
            .it: "Non hai assegnato un nickname, ma «%@» è comunque registrato. Potrai dargliene uno in qualsiasi momento in Impostazioni → Avanzate → Devices.",
            .en: "You did not assign a nickname, but “%@” is registered anyway. You can give it one at any time in Settings → Advanced → Devices."
        ],
        "nickname_prompt_placeholder": [
            .it: "Nickname", .en: "Nickname"
        ],
        "settings_devices": [
            .it: "Dispositivi", .en: "Devices"
        ],
        "device_col_nickname": [
            .it: "Nickname", .en: "Nickname"
        ],
        "device_col_model": [
            .it: "Model", .en: "Model"
        ],
        "device_col_serial": [
            .it: "Serial Number",
            .en: "Serial Number"
        ],
        "device_col_maps": [
            .it: "Maps",
            .en: "Maps"
        ],
        "device_col_software": [
            .it: "Software Version", .en: "Software Version"
        ],
        "alert_forget_device_title": [
            .it: "Rimuovere il dispositivo?", .en: "Remove the device?"
        ],
        "alert_forget_device_message": [
            .it: "Nickname e dati di «%@» vengono cancellati dall'elenco. Al prossimo collegamento verrà riproposto il nickname. Gli altri dispositivi non vengono toccati.",
            .en: "The nickname and data of “%@” will be deleted from the list. The nickname will be asked again the next time you connect it. Other devices are not touched."
        ],
        "device_remove_help": [
            .it: "Rimuovi il dispositivo selezionato", .en: "Remove the selected device"
        ],
        "button_forget_devices": [
            .it: "Forget Devices", .en: "Forget Devices"
        ],
        "alert_forget_devices_title": [
            .it: "Dimenticare tutti i dispositivi?", .en: "Forget all devices?"
        ],
        "alert_forget_devices_message": [
            .it: "Nickname e dati dei dispositivi memorizzati vengono cancellati. Al prossimo collegamento verrà riproposto il nickname.",
            .en: "Nicknames and data of the stored devices will be deleted. The nickname will be asked again the next time you connect."
        ],
        "devices_hint": [
            .it: "I dispositivi si memorizzano al primo collegamento; la versione software si aggiorna a ogni collegamento. Solo il Nickname è modificabile.",
            .en: "Devices are stored at the first connection; the software version is updated at every connection. Only the Nickname can be edited."
        ],
        "button_skip": [
            .it: "Salta", .en: "Skip"
        ],
        "button_ignore": [.it: "Ignora", .en: "Ignore"],
        "fix_artwork_ignore_help": [
            .it: "Non sceglie una copertina per questo brano (se ce ne sono altri dello stesso album, chiede se ignorarli tutti)",
            .en: "Don't choose a cover for this song (if the album has more songs, asks whether to ignore them all)"
        ],
        "fix_artwork_drop_hint": [
            .it: "Trascina qui un'immagine (da Safari o dal Finder) oppure incollala con ⌘V",
            .en: "Drop an image here (from Safari or the Finder) or paste it with ⌘V"
        ],
        "fix_artwork_drop_failed": [
            .it: "Immagine non riconosciuta", .en: "Image not recognised"
        ],
        "fix_artwork_revert_help": [
            .it: "Revert: toglie la copertina scelta e torna a quella di Music (o a nessuna copertina se Music non ne ha una)",
            .en: "Revert: remove the chosen cover and go back to Music's cover (or to no cover if Music has none)"
        ],
        "alert_fix_revert_title": [
            .it: "Tornare alla copertina di Music?", .en: "Go back to Music's cover?"
        ],
        "alert_fix_revert_message_one": [
            .it: "La copertina scelta per questo brano verrà rimossa: tornerà a usare quella di Music, o resterà senza copertina se Music non ne ha una.",
            .en: "The cover chosen for this song will be removed: it will go back to Music's cover, or have no cover if Music has none."
        ],
        "alert_fix_revert_message": [
            .it: "La copertina scelta verrà rimossa da tutti i %1$d brani dell'album «%2$@»: torneranno a usare quella di Music, o resteranno senza copertina se Music non ne ha una.",
            .en: "The chosen cover will be removed from all %1$d songs of the album “%2$@”: they will go back to Music's cover, or have no cover if Music has none."
        ],
        "alert_fix_ignore_title": [
            .it: "Ignorare tutto l'album?", .en: "Ignore the whole album?"
        ],
        "alert_fix_ignore_message": [
            .it: "Nell'album «%2$@» ci sono altri %1$d brani da controllare. Vuoi ignorare anche loro?",
            .en: "The album “%2$@” has %1$d more songs to check. Do you want to ignore them too?"
        ],
        "alert_fix_ignore_message_one": [
            .it: "Nell'album «%@» c'è un altro brano da controllare. Vuoi ignorare anche lui?",
            .en: "The album “%@” has 1 more song to check. Do you want to ignore it too?"
        ],
        "button_back": [.it: "Indietro", .en: "Back"],
        "alert_fix_ok_title": [
            .it: "Non tutte le copertine sono state scelte",
            .en: "Not all the covers have been chosen"
        ],
        "alert_fix_ok_not_chosen": [
            .it: "Brani con una copertina online trovata ma non scelta: %d.",
            .en: "Songs with an online cover found but not chosen: %d."
        ],
        "alert_fix_ok_unchecked": [
            .it: "Brani non controllati: %d.",
            .en: "Songs not checked: %d."
        ],
        "alert_load_full_playlist_title": [
            .it: "Caricare tutta la playlist?", .en: "Load the whole playlist?"
        ],
        "alert_load_full_playlist_message": [
            .it: "Vuoi che la Custom Playlist contenga anche tutti gli altri brani già presenti in «%@» su Music, per comodità di modifica?",
            .en: "Do you want the Custom Playlist to also contain all the other tracks already in “%@” on Music, for easier editing?"
        ],
        "alert_fix_album_title": [
            .it: "Altri brani dello stesso album", .en: "Other songs from the same album"
        ],
        "alert_fix_album_message": [
            .it: "Nell'album «%2$@» ci sono altri %1$d brani. Vuoi usare la stessa copertina anche per loro?",
            .en: "The album “%2$@” has %1$d more songs. Do you want to use the same cover for them too?"
        ],
        "alert_fix_album_message_one": [
            .it: "Nell'album «%@» c'è un altro brano. Vuoi usare la stessa copertina anche per lui?",
            .en: "The album “%@” has 1 more song. Do you want to use the same cover for it too?"
        ],
        "button_continue": [.it: "Continua", .en: "Continue"],
        "alert_stop_send_title": [.it: "Interrompere l'invio?", .en: "Stop sending?"],
        "alert_stop_send_message": [
            .it: "L'invio prosegue fino alla fine del file in corso, poi si ferma. I file non ancora trasferiti e le playlist non completate non saranno inviati.",
            .en: "The transfer will finish the file in progress and then stop. Files not yet transferred and playlists that are not complete will not be sent."
        ],
        "transfer_stopping": [.it: "Interruzione dopo il file in corso…", .en: "Stopping after the current file…"],
        "transfer_stopped_note": [
            .it: "Invio interrotto prima del completamento: non tutti i file sono stati trasferiti e le playlist non completate non sono state inviate.",
            .en: "Send stopped before completion: not all files were transferred, and playlists that were not complete were not sent."
        ],
        "status_send_stopped": [.it: "Invio interrotto prima del completamento.", .en: "Send stopped before completion."],
        "button_yes": [
            .it: "Sì", .en: "Yes"
        ],
        "button_no": [
            .it: "No", .en: "No"
        ],
        "export_device_only": [
            .it: "Solo device", .en: "Device only"
        ],
        "button_edit_in_custom": [
            .it: "Edit in Custom", .en: "Edit in Custom"
        ],
        "menu_edit_in_custom": [
            .it: "Edit in Custom", .en: "Edit in Custom"
        ],
        "tooltip_edit_in_custom": [
            .it: "Importa questa playlist nella Custom Playlist per modificarla e rinviarla al dispositivo",
            .en: "Import this playlist into the Custom Playlist to edit it and send it back to the device"
        ],
        "tooltip_device_only_track": [
            .it: "Brano presente solo sul dispositivo (non nella libreria Music): non si copia, resta il file già sul device",
            .en: "Track only on the device (not in the Music library): it is not copied, the file already on the device is used"
        ],
        "device_only_missing_note": [
            .it: "Non più presente sul dispositivo: escluso dalla playlist", .en: "No longer on the device: left out of the playlist"
        ],
        "alert_device_load_title": [
            .it: "Importare la playlist del dispositivo", .en: "Import the device playlist"
        ],
        "alert_device_load_message": [
            .it: "La Custom Playlist contiene già dei brani. Come vuoi importare «%1$@»? In ogni caso la playlist prenderà il nome «%1$@». Se alcuni brani sono già presenti, potrai scegliere quali aggiungere comunque.\n\n• Playlist del device per prima: prima la playlist del device, poi i brani che hai ora.\n• Brani attuali per primi: prima i brani che hai ora, poi la playlist del device.\n• Sovrascrivi: i brani attuali vengono sostituiti da quelli della playlist del device.",
            .en: "The Custom Playlist already contains tracks. How do you want to import “%1$@”? Either way the playlist will be named “%1$@”. If some tracks are already there, you can choose which ones to add anyway.\n\n• Playlist First: the device playlist first, then the tracks you have now.\n• Current Tracks First: the current tracks first, then the device playlist.\n• Replace: the current tracks are replaced by those of the device playlist."
        ],
        "button_load_current_after_device": [
            .it: "Playlist del device per prima", .en: "Playlist First"
        ],
        "button_load_saved_after_device": [
            .it: "Brani attuali per primi", .en: "Current Tracks First"
        ],
        "status_device_playlist_empty": [
            .it: "La playlist «%@» del dispositivo non contiene brani.", .en: "The device playlist “%@” has no tracks."
        ],
        "status_device_playlist_imported": [
            .it: "Playlist «%@» importata dal dispositivo: %d brani (%d in libreria, %d solo sul device).",
            .en: "Playlist “%@” imported from the device: %d tracks (%d in the library, %d device only)."
        ],
        "custom_playlist_copy_suffix": [
            .it: "_copy", .en: "_copy"
        ],
        "alert_clear_custom_playlist_title": [
            .it: "Svuotare la Custom Playlist?", .en: "Empty the Custom Playlist?"
        ],
        "alert_clear_custom_playlist_message": [
            .it: "La Custom Playlist contiene già dei brani. Vuoi svuotarla prima di inviarle l'intera playlist «%@», oppure aggiungerla a quelli già presenti?",
            .en: "The Custom Playlist already contains tracks. Do you want to empty it before sending the whole “%@” playlist, or add it to what's already there?"
        ],
        "button_empty_and_send": [
            .it: "Svuota e invia", .en: "Empty and send"
        ],
        "button_append_without_clearing": [
            .it: "Aggiungi senza svuotare", .en: "Add without emptying"
        ],

        // Messaggi di stato (AppViewModel)
        "status_no_device": [
            .it: "Nessun dispositivo collegato", .en: "No device connected"
        ],
        "artwork_origin_cache": [
            .it: "Copertina solo dalla cache di Musica: verrà scritta nel file inviato all'orologio (serve Musica aperta)",
            .en: "Cover only from the Music cache: it will be written into the file sent to the watch (Music must be open)"
        ],
        "settings_tab_general": [
            .it: "Generale", .en: "General"
        ],
        "settings_tab_appearance": [
            .it: "Aspetto", .en: "Appearance"
        ],
        "settings_tab_artwork": [
            .it: "Artwork", .en: "Artwork"
        ],
        "settings_tab_advanced": [
            .it: "Avanzate", .en: "Advanced"
        ],
        "settings_running_unit": [.it: "Unità Running", .en: "Running unit"],
        "settings_running_unit_hint": [
            .it: "Unità di misura con cui parte il pannello Utilità Running (frazioni PacePro, marker e km nel player). Automatica segue la zona di macOS (USA e Regno Unito: miglia); si può sempre cambiare dal pannello.",
            .en: "Unit the Running Tool panel starts with (PacePro splits, markers and distance in the player). Automatic follows the macOS region (US and UK: miles); it can always be changed from the panel."
        ],
        "settings_running_unit_auto": [.it: "Automatica (zona di macOS)", .en: "Automatic (macOS region)"],
        "settings_running_unit_km": [.it: "Chilometri", .en: "Kilometres"],
        "settings_running_unit_mi": [.it: "Miglia", .en: "Miles"],
        "settings_playlist_types": [
            .it: "Playlist di Music", .en: "Music playlists"
        ],
        "settings_playlist_types_all": [
            .it: "Mostra tutte", .en: "Show all"
        ],
        "settings_playlist_types_regular": [
            .it: "Solo normali (senza smart e Genius)", .en: "Regular only (no smart or Genius)"
        ],
        "settings_playlist_types_smart_genius": [
            .it: "Solo smart o Genius", .en: "Smart or Genius only"
        ],
        "settings_playlist_types_hint": [
            .it: "Filtra l'elenco Playlist per tipo. Le playlist create da te e quelle di Music aggiunte alla libreria sono entrambe «normali». Nelle librerie di altre reti salvate prima di questa versione il tipo non è noto (valgono come normali) finché la libreria non viene riletta dal suo file XML.",
            .en: "Filters the Playlist list by type. Playlists you made and Music playlists added to the library are both “regular”. In libraries from other networks saved before this version the type is unknown (they count as regular) until the library is re-read from its XML file."
        ],
        "settings_auto_apple_artwork": [
            .it: "Carica automaticamente le Artwork da Music", .en: "Load artwork from Music automatically"
        ],
        "settings_auto_apple_artwork_hint": [
            .it: "Se attivo, le copertine mancanti si caricano da sole espandendo una playlist, un artista o un album e selezionando i brani. Se spento, non si caricano da sole: puoi sistemarle con «Fix Artwork online…» dal click destro.",
            .en: "When on, missing artwork loads by itself when you expand a playlist, artist or album and when you select songs. When off, it does not load by itself: use “Artwork Online Fix…” from the right-click menu."
        ],
        "music_prompt_title": [
            .it: "Aprire Music?", .en: "Open Music?"
        ],
        "music_prompt_open": [
            .it: "Apri Music", .en: "Open Music"
        ],
        "music_prompt_no": [
            .it: "No", .en: "No"
        ],
        "music_prompt_manual_message": [
            .it: "Music è chiusa: per recuperare le Artwork va aperta. Verrà avviata in secondo piano, senza coprire Music Manager.",
            .en: "Music is not running: it must be open to retrieve the artwork. It will start in the background, without covering Music Manager."
        ],
        "music_prompt_startup_message": [
            .it: "Il recupero automatico delle Artwork è attivo, ma Music è chiusa. Vuoi aprirla (in secondo piano, senza coprire Music Manager)?\n\nSe rispondi No, il recupero automatico verrà disattivato in Impostazioni ▸ Artwork: potrai comunque sistemare le copertine con «Fix Artwork online…» dal click destro.",
            .en: "Automatic artwork retrieval is on, but Music is not running. Do you want to open it (in the background, without covering Music Manager)?\n\nIf you answer No, automatic retrieval will be turned off in Settings ▸ Artwork: you can still fix covers with “Artwork Online Fix…” from the right-click menu."
        ],
        "purchased_track_help": [
            .it: "Brano acquistato su iTunes Store: la riproduzione sul Garmin non è garantita (possibile DRM).",
            .en: "Track purchased on the iTunes Store: playback on the Garmin is not guaranteed (possible DRM)."
        ],
        "purchased_group_help": [
            .it: "Contiene %d brani acquistati su iTunes Store: la riproduzione sul Garmin non è garantita (possibile DRM).",
            .en: "Contains %d tracks purchased on the iTunes Store: playback on the Garmin is not guaranteed (possible DRM)."
        ],
        "settings_propose_shared_artwork": [
            .it: "Proponi sempre la ricerca degli Artwork per i brani sprovvisti",
            .en: "Always offer to search artwork for tracks without it"
        ],
        "settings_propose_shared_artwork_hint": [
            .it: "Inviando all'orologio o alla Custom Playlist brani senza copertina (libreria locale, condivisa o su unità esterna), chiede se cercarla online e apre il pannello Artwork. Richiede «Cerca copertine mancanti online» attivo.",
            .en: "When sending tracks without artwork (local, shared or external-drive library) to the watch or the Custom Playlist, asks whether to search it online and opens the Artwork panel. Requires the online artwork search to be on."
        ],
        "settings_artwork_store": [
            .it: "Paese dello store",
            .en: "Store country"
        ],
        "settings_artwork_store_auto": [
            .it: "Automatico (%@)",
            .en: "Automatic (%@)"
        ],
        "settings_artwork_store_hint": [
            .it: "Copertine e miniature degli artisti si cercano prima nello store di questo paese (ora: %@) e, se non si trova nulla, negli Stati Uniti. Vale per tutti gli utenti, perché le copertine in cache sono comuni.",
            .en: "Artwork and artist thumbnails are searched first in this country's store (now: %@) and, if nothing is found, in the United States. It applies to all users, because cached artwork is shared."
        ],
        "settings_artwork_store_auto_note": [
            .it: "Automatico usa la regione del Mac (ora: %@)",
            .en: "Automatic uses the Mac's region (now: %@)"
        ],
        "settings_artwork_store_hint_us": [
            .it: "Copertine e miniature degli artisti si cercano nello store degli Stati Uniti. Vale per tutti gli utenti, perché le copertine in cache sono comuni.",
            .en: "Artwork and artist thumbnails are searched in the United States store. It applies to all users, because cached artwork is shared."
        ],
        "artwork_proposal_title": [
            .it: "Copertine mancanti", .en: "Missing artwork"
        ],
        "artwork_proposal_message": [
            .it: "%d brani non hanno la copertina. Vuoi cercarla online? Si aprirà il pannello Artwork; al termine l'invio riprende.",
            .en: "%d tracks have no artwork. Do you want to search for it online? The Artwork panel will open; when you are done the send continues."
        ],
        "artwork_proposal_search": [
            .it: "Cerca online", .en: "Search online"
        ],
        "artwork_proposal_continue": [
            .it: "Continua senza", .en: "Continue without"
        ],
        "period_this_week": [
            .it: "Questa settimana", .en: "This week"
        ],
        "period_this_month": [
            .it: "Questo mese", .en: "This month"
        ],
        "period_last_three_months": [
            .it: "Ultimi tre mesi", .en: "Last three months"
        ],
        "period_unknown": [
            .it: "Senza data", .en: "No date"
        ],
        "menu_go_to_album": [
            .it: "Vai all'Album", .en: "Go to Album"
        ],
        "menu_go_to_artist": [
            .it: "Vai all'Artista", .en: "Go to Artist"
        ],
        "menu_show_in_playlist": [
            .it: "Mostra in playlist", .en: "Show in playlist"
        ],
        "menu_show_in_playlist_more": [
            .it: "…e altre %d playlist", .en: "…and %d more playlists"
        ],
        "tooltip_in_playlist": [
            .it: "Brano inserito in almeno una playlist", .en: "Track included in at least one playlist"
        ],
        "artwork_loading_notice": [
            .it: "Caricamento delle copertine da Music…", .en: "Loading artwork from Music…"
        ],
        "artwork_loading_notice_drive": [
            .it: "Lettura delle copertine dall'unità esterna…", .en: "Reading artwork from the external drive…"
        ],
        "artwork_loading_notice_shared": [
            .it: "Lettura delle copertine dalla libreria condivisa…", .en: "Reading artwork from the shared library…"
        ],
        "library_unavailable": [
            .it: "non disponibile", .en: "unavailable"
        ],
        "settings_drive_libraries": [
            .it: "Librerie su Dispositivi Esterni", .en: "External Drive Libraries"
        ],
        "drive_add": [
            .it: "Aggiungi cartella…", .en: "Add Folder…"
        ],
        "drive_hint": [
            .it: "Una cartella con file audio su un disco o una chiavetta: l'app crea un indice con i soli brani che il tuo Garmin può ricevere. I tuoi file non vengono mai modificati. Se non hai ancora collegato un Garmin, il catalogo usa i formati comuni (MP3, M4A, AAC) e si rifà da solo quando ne colleghi uno.", .en: "A folder of audio files on a drive or USB stick: the app builds an index with only the tracks your Garmin can receive. Your files are never modified. If you have not connected a Garmin yet, the catalog uses the common formats (MP3, M4A, AAC) and is rebuilt when you connect one."
        ],
        "drive_pick_title": [
            .it: "Cartella con i file audio", .en: "Folder with the audio files"
        ],
        "drive_pick_message": [
            .it: "Scegli la cartella dell'unità esterna che contiene la musica (anche in sottocartelle).", .en: "Choose the folder on the external drive that contains the music (subfolders included)."
        ],
        "drive_generic_device": [
            .it: "Garmin generico", .en: "Generic Garmin"
        ],
        "drive_no_device_title": [
            .it: "Nessun dispositivo registrato", .en: "No registered device"
        ],
        "drive_no_device_message": [
            .it: "Music Manager serve a inviare musica a un Garmin: per creare il catalogo di un'unità esterna collega almeno una volta un dispositivo che accetta musica, poi riprova.", .en: "Music Manager sends music to a Garmin: to build the catalog of an external drive, connect a device that accepts music at least once, then try again."
        ],
        "drive_setup_title": [
            .it: "Nuova libreria su unità esterna", .en: "New external drive library"
        ],
        "drive_setup_connected": [
            .it: "È collegato «%@»: verrà creato un catalogo con i brani compatibili con questo dispositivo (formati: %@).", .en: "“%@” is connected: a catalog will be created with the tracks compatible with this device (formats: %@)."
        ],
        "drive_setup_single": [
            .it: "Verrà creato un catalogo con i brani compatibili con «%@» (formati: %@).", .en: "A catalog will be created with the tracks compatible with “%@” (formats: %@)."
        ],
        "drive_setup_pick": [
            .it: "Nessun dispositivo collegato. Scegli il dispositivo per cui creare il catalogo dei brani compatibili:", .en: "No device connected. Choose the device to build the catalog of compatible tracks for:"
        ],
        "drive_col_device": [
            .it: "Dispositivo", .en: "Device"
        ],
        "drive_col_formats": [
            .it: "Formati audio supportati", .en: "Supported audio formats"
        ],
        "drive_setup_note": [
            .it: "La musica non viene copiata né modificata: si crea solo un indice. Le copertine mancanti si possono cercare online come per le altre librerie.", .en: "Music is neither copied nor modified: only an index is created. Missing artwork can be searched online as for the other libraries."
        ],
        "drive_create": [
            .it: "Crea catalogo", .en: "Create Catalog"
        ],
        "drive_row_info": [
            .it: "%@ · %d brani", .en: "%@ · %d tracks"
        ],
        "drive_rescan_help": [
            .it: "Rilegge la cartella (solo i file nuovi o cambiati)", .en: "Rescan the folder (new or changed files only)"
        ],
        "drive_remove_title": [
            .it: "Rimuovere la libreria?", .en: "Remove the library?"
        ],
        "drive_remove_message": [
            .it: "La libreria «%@» verrà tolta dall'elenco e il suo indice cancellato. I file sull'unità non vengono toccati.", .en: "The library “%@” will be removed from the list and its index deleted. Files on the drive are not touched."
        ],
        "drive_phase_scanning": [
            .it: "Ricerca dei file audio…", .en: "Looking for audio files…"
        ],
        "drive_phase_reading": [
            .it: "Lettura dei brani: %d di %d", .en: "Reading tracks: %d of %d"
        ],
        "drive_status_reading": [
            .it: "Apertura della libreria su unità esterna…", .en: "Opening the external drive library…"
        ],
        "drive_err_unavailable": [
            .it: "La libreria «%@» non è disponibile: collega l'unità.", .en: "Library “%@” is not available: connect the drive."
        ],
        "drive_rescan_title": [
            .it: "Rifare il catalogo?", .en: "Rebuild the catalog?"
        ],
        "drive_rescan_message": [
            .it: "Il catalogo «%@» è stato creato per «%@», ma ora è collegato «%@», con formati diversi. Vuoi ricrearlo per questo dispositivo?", .en: "The catalog “%@” was built for “%@”, but “%@” is connected now, with different formats. Rebuild it for this device?"
        ],
        "drive_rescan_for": [
            .it: "Ricrea per %@", .en: "Rebuild for %@"
        ],
        "drive_keep": [
            .it: "Mantieni", .en: "Keep"
        ],
        "drive_eject_help": [
            .it: "Espelli l'unità (si torna alla libreria locale)", .en: "Eject the drive (back to the local library)"
        ],
        "drive_ejected": [
            .it: "Unità della libreria «%@» espulsa: puoi scollegarla.", .en: "Drive of library “%@” ejected: you can unplug it."
        ],
        "drive_eject_failed": [
            .it: "Impossibile espellere l'unità della libreria «%@»: %@", .en: "Cannot eject the drive of library “%@”: %@"
        ],
        "drive_disconnected_status": [
            .it: "L'unità della libreria «%@» è stata scollegata: si torna alla libreria locale.", .en: "The drive of library “%@” was disconnected: back to the local library."
        ],
        "menu_settings_help": [
            .it: "Impostazioni", .en: "Settings"
        ],
        "notices_title": [
            .it: "Notifiche", .en: "Notifications"
        ],
        "notices_empty": [
            .it: "Nessuna notifica", .en: "No notifications"
        ],
        "notices_clear": [
            .it: "Svuota", .en: "Clear"
        ],
        "tooltip_save_to_music_drive": [
            .it: "Non disponibile con una libreria su unità esterna: i suoi brani non hanno legami con Music", .en: "Not available with an external drive library: its songs have no link to Music"
        ],
        "drive_eject_used_by": [
            .it: "Programmi che usano l'unità: %@.", .en: "Programs using the drive: %@."
        ],
        "drive_ejecting": [
            .it: "Espulsione dell'unità della libreria «%@»…", .en: "Ejecting the drive of library “%@”…"
        ],
        "library_unreachable": [
            .it: "non raggiungibile", .en: "unreachable"
        ],
        "library_unreachable_status": [
            .it: "La libreria «%@» non è raggiungibile: controlla la connessione al server.",
            .en: "Library “%@” cannot be reached: check the connection to the server."
        ],
        "remote_library_changed_status": [
            .it: "La libreria «%@» è cambiata sul server: premi Aggiorna per rileggerla.",
            .en: "Library “%@” has changed on the server: press Refresh to read it again."
        ],
        "alert_remove_library_title": [
            .it: "Rimuovere la libreria?", .en: "Remove the library?"
        ],
        "alert_remove_library_message": [
            .it: "La libreria condivisa «%@» verrà tolta dall'elenco. I file sul server non vengono toccati.",
            .en: "The shared library “%@” will be removed from the list. Files on the server are not touched."
        ],
        "button_remove": [
            .it: "Rimuovi", .en: "Remove"
        ],
        "library_local": [
            .it: "Locale", .en: "Local"
        ],
        "library_menu_help": [
            .it: "Libreria da consultare: locale o remota (file XML o JSON)", .en: "Library to browse: local or remote (XML or JSON file)"
        ],
        "library_none_found": [
            .it: "Nessuna libreria remota: aggiungila in Impostazioni", .en: "No remote library: add one in Settings"
        ],
        "settings_external_sources": [
            .it: "Sorgenti Esterne", .en: "External Sources"
        ],
        "external_type_remote": [
            .it: "Libreria in rete (XML di Musica o JSON di MusicManager Server)", .en: "Network library (Music XML or MusicManager Server JSON)"
        ],
        "external_type_drive": [
            .it: "Cartella audio su unità esterna", .en: "Audio folder on an external drive"
        ],
        "external_add_xml": [
            .it: "Libreria in rete (XML o JSON del Server)…", .en: "Network Library (XML or Server JSON)…"
        ],
        "external_add_folder": [
            .it: "Cartella su unità esterna…", .en: "Folder on External Drive…"
        ],
        "external_add_help": [
            .it: "Aggiungi una sorgente esterna", .en: "Add an external source"
        ],
        "external_max_hint": [
            .it: "Massimo %d sorgenti", .en: "Up to %d sources"
        ],
        "profile_menu_tooltip": [
            .it: "Utente: %@", .en: "User: %@"
        ],
        "profile_menu_add": [
            .it: "Aggiungi utente…", .en: "Add User…"
        ],
        "profile_menu_edit": [
            .it: "Modifica utente…", .en: "Edit User…"
        ],
        "profile_menu_delete": [
            .it: "Elimina utente…", .en: "Delete User…"
        ],
        "profile_sheet_add_title": [
            .it: "Nuovo utente", .en: "New User"
        ],
        "profile_sheet_edit_title": [
            .it: "Modifica utente", .en: "Edit User"
        ],
        "profile_first_hint": [
            .it: "Le impostazioni attuali, con i dispositivi e le librerie esterne, verranno salvate nel profilo utente «%@». Da qui in poi ogni utente ha le proprie.",
            .en: "The current settings, with devices and external libraries, will be saved in the user profile “%@”. From now on each user has their own."
        ],
        "profile_nickname": [
            .it: "Soprannome", .en: "Nickname"
        ],
        "profile_avatar": [
            .it: "Immagine", .en: "Picture"
        ],
        "profile_avatar_symbol": [
            .it: "Simbolo", .en: "Symbol"
        ],
        "profile_avatar_letter": [
            .it: "Lettera", .en: "Letter"
        ],
        "profile_avatar_photo": [
            .it: "Foto", .en: "Photo"
        ],
        "profile_letter_field": [
            .it: "Lettera", .en: "Letter"
        ],
        "profile_choose_photo": [
            .it: "Scegli foto…", .en: "Choose Photo…"
        ],
        "profile_photo_hint": [
            .it: "Puoi anche trascinare qui un'immagine.", .en: "You can also drag an image here."
        ],
        "profile_start_from": [
            .it: "Impostazioni di partenza", .en: "Starting settings"
        ],
        "profile_start_current": [
            .it: "Quelle dell'utente attuale", .en: "Those of the current user"
        ],
        "profile_start_defaults": [
            .it: "Predefinite", .en: "Defaults"
        ],
        "profile_start_hint": [
            .it: "Partendo dall'utente attuale si copiano le impostazioni e le librerie esterne; i dispositivi memorizzati no.", .en: "Starting from the current user copies the settings and the external sources; remembered devices are not copied."
        ],
        "profile_create": [
            .it: "Crea", .en: "Create"
        ],
        "profile_save": [
            .it: "Salva", .en: "Save"
        ],
        "profile_busy_title": [
            .it: "Operazione in corso", .en: "Operation in progress"
        ],
        "profile_busy_message": [
            .it: "Cambia utente quando l'operazione in corso sarà finita.", .en: "Switch user when the current operation has finished."
        ],
        "profile_delete_title": [
            .it: "Eliminare l'utente «%@»?", .en: "Delete the user “%@”?"
        ],
        "profile_delete_message": [
            .it: "Le sue impostazioni, i suoi dispositivi memorizzati e le sue librerie esterne vengono cancellati. La libreria di Musica e le copertine non si toccano.", .en: "Their settings, remembered devices and external sources are deleted. The Music library and the artwork are not touched."
        ],
        "settings_profiles": [
            .it: "Profili utente (sperimentale)", .en: "User profiles (experimental)"
        ],
        "settings_profiles_hint": [
            .it: "Più persone con lo stesso account macOS: ognuna ha impostazioni, dispositivi e librerie esterne proprie, lingua compresa. La libreria di Musica, le copertine e la cache restano comuni. Con l'interruttore acceso compare un pulsante tondo nella barra del titolo e a destra delle schede di queste Impostazioni. Spegnendolo si torna al primo utente.", .en: "Several people sharing one macOS account: each has their own settings, devices and external sources, language included. The Music library, the artwork and the cache stay common. With the switch on, a round button appears in the title bar and to the right of the tabs of these Settings. Turning it off goes back to the first user."
        ],
        "device_owner_title": [
            .it: "Dispositivo di un altro utente", .en: "Device of another user"
        ],
        "device_owner_message": [
            .it: "«%@» è tra i dispositivi di %@. Vuoi passare a quell'utente? Se resti con l'utente attuale il dispositivo resta in sola lettura: nessun invio né cancellazione.", .en: "“%@” is among the devices of %@. Switch to that user? If you stay with the current user the device stays read-only: no sending and no deleting."
        ],
        "device_owner_switch": [
            .it: "Passa a %@", .en: "Switch to %@"
        ],
        "device_owner_stay": [
            .it: "Resta con %@ (sola lettura)", .en: "Stay with %@ (read-only)"
        ],
        "device_other_user_capsule": [
            .it: "Sola lettura", .en: "Read-only"
        ],
        "tooltip_device_other_user": [
            .it: "Questo dispositivo è di %@: operazioni disattivate. Passa a quell'utente o ricollega il dispositivo.", .en: "This device belongs to %@: operations are disabled. Switch to that user or reconnect the device."
        ],
        "status_device_other_user": [
            .it: "Il dispositivo è di %@: operazioni disattivate (sola lettura).", .en: "The device belongs to %@: operations are disabled (read-only)."
        ],
        "settings_remote_libraries": [
            .it: "Librerie Remote", .en: "Remote Libraries"
        ],
        "remote_col_nickname": [
            .it: "Nickname", .en: "Nickname"
        ],
        "settings_mount_at_launch": [
            .it: "Montaggio automatico", .en: "Mount automatically"
        ],
        "settings_mount_at_launch_help": [
            .it: "Acceso: all'apertura Music Manager prova a montare i volumi di rete delle librerie remote (può richiedere tempo con reti lente). Spento: all'apertura si controlla solo se le librerie sono raggiungibili; il volume si monta quando scegli la libreria.",
            .en: "On: when it opens, Music Manager tries to mount the network volumes of the remote libraries (it can take time on slow networks). Off: at launch it only checks whether the libraries are reachable; the volume is mounted when you choose the library."
        ],
        "status_remote_libraries_searching": [
            .it: "Music Manager sta cercando le tue Librerie Remote: se non sei sulla rete di casa o la connessione è lenta, può richiedere tempo…",
            .en: "Music Manager is looking for your Remote Libraries: if you are not on your home network or the connection is slow, it may take a while…"
        ],
        "library_reachable_not_mounted": [
            .it: "«%@» è raggiungibile ma non montata: si monta quando la scegli dal selettore delle librerie.",
            .en: "“%@” is reachable but not mounted: it is mounted when you choose it in the library picker."
        ],
        "alert_mount_library_title": [
            .it: "Connessione a una risorsa di rete", .en: "Connecting to a network resource"
        ],
        "alert_mount_library_message": [
            .it: "Ti stai connettendo a una risorsa di rete: la libreria «%@» non è ancora montata. Music Manager la monterà e la aprirà; se la rete è lenta o instabile può richiedere tempo.\n\nVuoi continuare?",
            .en: "You are connecting to a network resource: library “%@” is not mounted yet. Music Manager will mount and open it; on a slow or unstable network it may take a while.\n\nDo you want to continue?"
        ],
        "button_connect_library": [
            .it: "Connetti", .en: "Connect"
        ],
        "library_name_placeholder": [
            .it: "Dai un nome alla libreria", .en: "Give the library a name"
        ],
        "library_name_required": [
            .it: "Il nome è obbligatorio: scrivilo e premi Invio. Con «−» puoi annullare l'aggiunta.",
            .en: "A name is required: type it and press Return. Use “−” to cancel the addition."
        ],
        "remote_col_path": [
            .it: "Percorso", .en: "Path"
        ],
        "remote_choose_button": [
            .it: "Scegli il file…", .en: "Choose file…"
        ],
        "remote_add": [
            .it: "Aggiungi libreria", .en: "Add library"
        ],
        "remote_max_hint": [
            .it: "Massimo %d librerie", .en: "Up to %d libraries"
        ],
        "remote_choose_xml_help": [
            .it: "Sfoglia e scegli il file della libreria (XML o JSON)", .en: "Browse and choose the library file (XML or JSON)"
        ],
        "remote_remove_help": [
            .it: "Rimuovi la libreria", .en: "Remove the library"
        ],
        "remote_hint": [
            .it: "Libreria in rete: il Mac con la musica può condividerla in due modi. Con MusicManager Server (app gratuita da installare su quel Mac) un file library.json si aggiorna da solo: scegli quel file. Oppure con Musica: sull'altro Mac esporta il file XML (File ▸ Libreria ▸ Esporta libreria…) e scegli quel file; va riesportato quando la libreria cambia. In entrambi i casi i file audio devono essere raggiungibili da questo Mac (cartella condivisa montata). Il nome compare nel selettore delle librerie della finestra principale.",
            .en: "Network library: the Mac that holds the music can share it in two ways. With MusicManager Server (a free app to install on that Mac) a library.json file keeps itself up to date: choose that file. Or with Music: on the other Mac export the XML file (File ▸ Library ▸ Export Library…) and choose that file; it must be exported again when the library changes. Either way, the audio files must be reachable from this Mac (mounted shared folder). The nickname appears in the library picker of the main window."
        ],
        "remote_default_nickname": [
            .it: "Libreria %d", .en: "Library %d"
        ],
        "remote_phase_reading": [
            .it: "Lettura del file della libreria (la prima volta può richiedere tempo)…", .en: "Reading the library file (the first time can take a while)…"
        ],
        "remote_playback_loading": [
            .it: "Caricamento dal server remoto…", .en: "Loading from the remote server…"
        ],
        "remote_playback_timeout_status": [
            .it: "Il brano non è partito entro %d secondi: connessione verso la libreria remota troppo lenta.",
            .en: "The track did not start within %d seconds: the connection to the remote library is too slow."
        ],
        "remote_playback_restored_status": [
            .it: "Riproduzione ripristinata sulle librerie remote.", .en: "Playback restored on remote libraries."
        ],
        "remote_playback_started_status": [
            .it: "In riproduzione dalla libreria remota: «%@».", .en: "Playing from the remote library: “%@”."
        ],
        "remote_playback_disabled_status": [
            .it: "Riproduzione dalle librerie remote disattivata fino alla chiusura dell'app.",
            .en: "Playback from remote libraries is turned off until the app is closed."
        ],
        "alert_remote_playback_title": [
            .it: "Ascolto dalla rete non riuscito", .en: "Network playback failed"
        ],
        "alert_remote_playback_message": [
            .it: "Gli ultimi %d brani non sono partiti entro %d secondi. Non è un errore dell'app: i file si trovano su un'altra rete e la connessione è troppo lenta per ascoltarli in anteprima. Puoi sfogliare la libreria e inviare i brani al dispositivo, ma l'invio sarà lento.\n\nVuoi disattivare la riproduzione dalle librerie remote fino alla chiusura dell'app? Il resto dell'app non cambia.",
            .en: "The last %d tracks did not start within %d seconds. This is not an app error: the files are on another network and the connection is too slow to preview them. You can still browse the library and send tracks to the device, but sending will be slow.\n\nTurn off playback from remote libraries until the app is closed? Everything else keeps working."
        ],
        "alert_remote_playback_off_title": [
            .it: "Riproduzione dalla rete disattivata", .en: "Network playback is off"
        ],
        "alert_remote_playback_off_message": [
            .it: "Hai disattivato l'ascolto dalle librerie remote perché la connessione era troppo lenta. Vuoi riattivarlo e riprovare?",
            .en: "You turned off playback from remote libraries because the connection was too slow. Turn it back on and try again?"
        ],
        "button_disable_remote_playback": [
            .it: "Disattiva riproduzione", .en: "Turn off playback"
        ],
        "button_keep_remote_playback": [
            .it: "Mantieni attiva", .en: "Keep on"
        ],
        "button_enable_remote_playback": [
            .it: "Riattiva e riprova", .en: "Turn on and retry"
        ],
        "quit_disconnecting_network_title": [
            .it: "Disconnessione dalle risorse di rete…", .en: "Disconnecting from network resources…"
        ],
        "quit_disconnecting_network_message": [
            .it: "Music Manager sta chiudendo le librerie remote. L'app si chiuderà da sola tra pochi secondi.",
            .en: "Music Manager is closing the remote libraries. The app will quit by itself in a few seconds."
        ],
        "remote_phase_copying": [
            .it: "Copia del file: %@ di %@ MB (%@)", .en: "Copying the file: %@ of %@ MB (%@)"
        ],
        "remote_phase_copy_waiting": [
            .it: "Copia del file: %@ di %@ MB — in attesa dei dati dalla rete (%d s)…",
            .en: "Copying the file: %@ of %@ MB — waiting for data from the network (%d s)…"
        ],
        "remote_phase_copy_done": [
            .it: "Copia completata: %@ MB in %d s", .en: "Copy complete: %@ MB in %d s"
        ],
        "remote_err_connection_lost": [
            .it: "Connessione alla libreria persa durante la copia. Controlla la rete o la VPN, verifica che il volume sia ancora collegato e riprova.",
            .en: "Connection to the library was lost while copying. Check the network or VPN, make sure the volume is still connected, and try again."
        ],
        "remote_err_stalled": [
            .it: "Trasferimento del file interrotto: nessun dato ricevuto da %d secondi. Controlla la connessione (VPN, rete) e riprova.",
            .en: "File transfer stopped: no data received for %d seconds. Check the connection (VPN, network) and try again."
        ],
        "remote_phase_processing": [
            .it: "Elaborazione dei brani…", .en: "Processing tracks…"
        ],
        "remote_phase_processing_took": [
            .it: "File letto in %d s. Elaborazione dei brani…", .en: "File read in %d s. Processing tracks…"
        ],
        "remote_err_missing_file": [
            .it: "File della libreria non trovato: %@", .en: "Library file not found: %@"
        ],
        "external_pick_xml_title": [
            .it: "Libreria di Musica (XML o JSON del server)", .en: "Music library (XML or server JSON)"
        ],
        "external_pick_xml_message": [
            .it: "Scegli la libreria remota (XML / JSON)", .en: "Choose the remote library (XML / JSON)"
        ],
        "external_pick_media_title": [
            .it: "Cartella dei brani", .en: "Music files folder"
        ],
        "external_pick_media_message": [
            .it: "Scegli la cartella montata che contiene i file audio (di solito «Media»).",
            .en: "Choose the mounted folder that contains the audio files (usually “Media”)."
        ],
        "external_status_reading": [
            .it: "Lettura del file della libreria…", .en: "Reading the library file…"
        ],
        "external_cancelled": [
            .it: "Apertura della libreria annullata: cartella dei brani non scelta.",
            .en: "Opening the library cancelled: no music folder chosen."
        ],
        "external_err_unreadable": [
            .it: "File della libreria non leggibile (né XML di Musica né JSON del server).", .en: "The library file could not be read (neither a Music XML nor a server JSON)."
        ],
        "external_err_server_schema": [
            .it: "Il file del server usa il formato %d, più recente di quelli che questa versione conosce. Aggiorna Music Manager.",
            .en: "The server file uses format %d, newer than this version understands. Update Music Manager."
        ],
        "status_loading_library": [
            .it: "Lettura libreria Musica…", .en: "Reading Music library…"
        ],
        "status_library_loaded": [
            .it: "Libreria: %1$d brani (%2$d trasferibili), %3$d playlist", .en: "Library: %1$d tracks (%2$d transferable), %3$d playlists"
        ],
        "status_select_track": [
            .it: "Seleziona almeno un brano trasferibile", .en: "Select at least one transferable track"
        ],
        "status_preparing": [
            .it: "Preparazione…", .en: "Preparing…"
        ],
        "status_sending": [
            .it: "Invio %1$d/%2$d: %3$@", .en: "Sending %1$d/%2$d: %3$@"
        ],
        "status_sent_tracks": [
            .it: "Inviati e verificati %1$d brani su %2$@ (Music\\Artista\\Album)", .en: "Sent and verified %1$d tracks to %2$@ (Music\\Artist\\Album)"
        ],
        "status_sent_tracks_with_failures": [
            .it: "Inviati e verificati %1$d brani su %3$@ (Music\\Artista\\Album) (%2$d non riusciti: riprova per quei brani)", .en: "Sent and verified %1$d tracks to %3$@ (Music\\Artist\\Album) (%2$d failed: retry for those tracks)"
        ],
        "status_connecting": [
            .it: "Connessione al dispositivo…", .en: "Connecting to device…"
        ],
        "status_reading_device_music": [
            .it: "Lettura musica dal dispositivo…", .en: "Reading music from device…"
        ],
        "delete_progress_title": [
            .it: "Eliminazione dal dispositivo", .en: "Deleting from the device"
        ],
        "delete_progress_empty_title": [
            .it: "Svuotamento della cartella Music del dispositivo", .en: "Emptying the Music folder on the device"
        ],
        "delete_progress_item": [
            .it: "Eliminazione %1$d di %2$d: %3$@", .en: "Deleting %1$d of %2$d: %3$@"
        ],
        "delete_progress_counting": [
            .it: "Lettura del contenuto…", .en: "Reading the contents…"
        ],
        "delete_progress_cleanup": [
            .it: "Pulizia delle cartelle vuote…", .en: "Removing empty folders…"
        ],
        "delete_progress_refresh": [
            .it: "Aggiornamento dell'elenco…", .en: "Refreshing the list…"
        ],
        "status_device_connected": [
            .it: "Dispositivo connesso", .en: "Device connected"
        ],
        "device_playlists_one": [
            .it: "1 Playlist", .en: "1 Playlist"
        ],
        "device_playlists_many": [
            .it: "%d Playlist", .en: "%d Playlists"
        ],
        "device_counts_rest": [
            .it: "%1$d Artisti · %2$d Album · %3$d Brani · Durata totale: %4$@",
            .en: "%1$d Artists · %2$d Albums · %3$d Songs · Total Running Time: %4$@"
        ],
        "device_time_estimated": [
            .it: "(stimato)", .en: "(estimated)"
        ],
        "device_no_music": [
            .it: "Nessuna musica nel dispositivo", .en: "No music on your device"
        ],
        "device_no_music_capsule": [
            .it: "Musica non supportata", .en: "Music not supported"
        ],
        "tooltip_device_not_music_capable": [
            .it: "GarminDevice.xml non dichiara formati musicali: questo dispositivo non supporta la musica. Invio e cancellazione sono disattivati.",
            .en: "GarminDevice.xml declares no music formats: this device does not support music. Sending and deleting are disabled."
        ],
        "status_device_not_music_capable": [
            .it: "Questo dispositivo non supporta la musica: operazione non disponibile.",
            .en: "This device does not support music: operation not available."
        ],
        "error_read_only_device": [
            .it: "Dispositivo in sola lettura (non supporta la musica).", .en: "Read-only device (it does not support music)."
        ],
        "disconnected_title": [
            .it: "Dispositivo non più attivo", .en: "Device no longer active"
        ],
        "disconnected_message": [
            .it: "Il dispositivo non è più attivo in Music Manager, ma resta collegato al Mac (il suo display può mostrare ancora la connessione USB). Per scollegarlo in sicurezza, usa prima la funzione di espulsione del dispositivo (su alcuni modelli è un pulsante sul suo display), poi togli il cavo.",
            .en: "The device is no longer active in Music Manager, but it is still connected to the Mac (its display may still show the USB connection). To disconnect it safely, first use the device's eject function (on some models a button on its display), then unplug the cable."
        ],
        "status_disconnected": [
            .it: "Dispositivo non più attivo in Music Manager", .en: "Device no longer active in Music Manager"
        ],
        "status_reading": [
            .it: "Lettura…", .en: "Reading…"
        ],
        "status_refreshing": [
            .it: "Aggiornamento…", .en: "Refreshing…"
        ],
        "status_deleting": [
            .it: "Eliminazione…", .en: "Deleting…"
        ],
        "status_deleted_tracks": [
            .it: "Eliminati %d brani", .en: "Deleted %d tracks"
        ],
        "status_playlist_empty": [
            .it: "La playlist «%@» non contiene brani trasferibili", .en: "The playlist “%@” has no transferable tracks"
        ],
        "status_preparing_playlist": [
            .it: "Preparazione playlist «%@»…", .en: "Preparing playlist “%@”…"
        ],
        "status_playlist_not_found": [
            .it: "Playlist «%@» non trovata in Musica (rinominata o eliminata?)", .en: "Playlist “%@” not found in Music (renamed or deleted?)"
        ],
        "status_playlist_verification_failed": [
            .it: "Playlist «%1$@»: trasferiti e verificati %2$d di %3$d brani. File .m3u8 non creato: riprova per i brani mancanti.", .en: "Playlist “%1$@”: transferred and verified %2$d of %3$d tracks. .m3u8 file not created: retry for the missing tracks."
        ],
        "status_playlist_file_not_verified": [
            .it: "Playlist «%@»: i brani sono stati trasferiti, ma il file .m3u8 non risulta scritto correttamente sul dispositivo dopo 3 tentativi. Riprova l'invio della playlist.",
            .en: "Playlist “%@”: the tracks were transferred, but the .m3u8 file could not be verified on the device after 3 attempts. Send the playlist again."
        ],
        "status_playlist_not_listed": [
            .it: "Il file della playlist «%@» c'è sul dispositivo ma non compare ancora nell'elenco: premi Aggiorna tra qualche istante.",
            .en: "The “%@” playlist file is on the device but does not show in the list yet: press Refresh in a moment."
        ],
        "status_playlist_count_mismatch": [
            .it: "Nell'elenco risultano %1$d brani su %2$d: premi Aggiorna tra qualche istante.",
            .en: "The list shows %1$d of %2$d tracks: press Refresh in a moment."
        ],
        "status_creating_playlist_file": [
            .it: "Creazione file playlist…", .en: "Creating playlist file…"
        ],
        "status_playlist_sent": [
            .it: "Playlist %1$@ inviata a %3$@: %2$d brani + file .m3u8", .en: "Playlist %1$@ sent to %3$@: %2$d tracks + .m3u8 file"
        ],
        "unknown": [
            .it: "Sconosciuto", .en: "Unknown"
        ],
        "default_playlist_name": [
            .it: "Playlist", .en: "Playlist"
        ],

        // Errori MTP (MTPService)
        "error_no_device": [
            .it: "Nessun dispositivo MTP trovato. Controlla il cavo, sblocca l'orologio e verifica che la modalità USB sia MTP.", .en: "No MTP device found. Check the cable, unlock the watch and make sure USB mode is set to MTP."
        ],
        "error_cannot_open": [
            .it: "Impossibile aprire il dispositivo. Chiudi Garmin Connect, Garmin Express, Acquisizione Immagine, OpenMTP, Android File Transfer o altre app che lo stanno usando e riprova.", .en: "Couldn't open the device. Quit Garmin Connect, Garmin Express, Image Capture, OpenMTP, Android File Transfer or any other app using it, then try again."
        ],
        "error_not_connected": [
            .it: "Dispositivo non connesso.", .en: "Device not connected."
        ],
        "error_download_failed": [
            .it: "Download fallito: %@", .en: "Download failed: %@"
        ],
        "error_out_of_memory": [
            .it: "Memoria insufficiente", .en: "Out of memory"
        ],
        "error_upload_failed": [
            .it: "Upload di %1$@ fallito: %2$@", .en: "Upload of %1$@ failed: %2$@"
        ],
        "error_folder_create_failed": [
            .it: "Creazione cartella fallita: %@", .en: "Couldn't create folder: %@"
        ],
        "error_delete_failed": [
            .it: "Eliminazione fallita: %@", .en: "Deletion failed: %@"
        ],
        "error_unknown": [
            .it: "errore sconosciuto", .en: "unknown error"
        ],
        "unknown_artist": [
            .it: "Artista sconosciuto", .en: "Unknown artist"
        ],
        "unknown_album": [
            .it: "Album sconosciuto", .en: "Unknown album"
        ],
        "various_artists": [
            .it: "Artisti vari", .en: "Various artists"
        ],
        "n_albums_songs": [
            .it: "%1$d album / %2$d brani", .en: "%1$d albums / %2$d songs"
        ],
        "compilations": [
            .it: "Compilation", .en: "Compilations"
        ],
        "n_tracks": [
            .it: "%d brani", .en: "%d tracks"
        ],

        // Motivi di non trasferibilità (MusicLibraryService)
        "reason_drm": [
            .it: "Protetto da DRM", .en: "DRM protected"
        ],
        "reason_cloud_only": [
            .it: "Solo in cloud", .en: "Cloud only"
        ],
        "alert_remote_library_title": [
            .it: "Libreria su un'altra rete", .en: "Library on another network"
        ],
        "alert_remote_library_message": [
            .it: "La libreria «%@» si trova su un'altra rete: ti stai collegando da remoto.\n\nL'apertura dell'elenco usa la copia già salvata, ma ascoltare i brani o copiarli sul dispositivo potrebbe essere molto lento (o non riuscire, se il server non è raggiungibile).\n\nVuoi accedere alla libreria?",
            .en: "Library “%@” is on a different network: you are connecting remotely.\n\nThe list opens from the copy already saved, but playing songs or copying them to the device may be very slow (or fail if the server cannot be reached).\n\nDo you want to open the library?"
        ],
        "remote_network_title": [
            .it: "Rete della libreria (MAC del router)", .en: "Library network (router MAC)"
        ],
        "remote_network_hint": [
            .it: "MAC del router della rete in cui questa libreria è «locale». In un'altra rete la libreria risulta «remota». Vuoto = nessuna rete nota.", .en: "MAC address of the router of the network where this library is “local”. On any other network the library is “remote”. Empty = no known network."
        ],
        "remote_network_use_current": [
            .it: "Usa la rete attuale", .en: "Use current network"
        ],
        "remote_network_clear": [
            .it: "Rimuovi", .en: "Remove"
        ],
        "remote_network_save": [
            .it: "Salva", .en: "Save"
        ],
        "remote_network_invalid": [
            .it: "MAC non valido: servono 12 cifre esadecimali (es. aa:bb:cc:dd:ee:ff).", .en: "Invalid MAC: 12 hex digits needed (e.g. aa:bb:cc:dd:ee:ff)."
        ],
        "remote_network_none_found": [
            .it: "Nessun router riconosciuto nella rete attuale.", .en: "No router found on the current network."
        ],
        "remote_network_help_set": [
            .it: "Rete della libreria: %@ (clic per modificare)", .en: "Library network: %@ (click to edit)"
        ],
        "remote_network_offline_help": [
            .it: "Non disponibile senza connessione di rete", .en: "Not available while offline"
        ],
        "remote_network_help_unset": [
            .it: "Nessuna rete nota: clic per impostare il MAC del router", .en: "No known network: click to set the router MAC"
        ],
        "remote_network_current": [
            .it: "Rete attuale (router rilevato): %@", .en: "Current network (router detected): %@"
        ],
        "remote_network_current_none": [
            .it: "Rete attuale: router non rilevato dall'app.", .en: "Current network: router not detected by the app."
        ],
        "library_other_network": [
            .it: "altra rete", .en: "other network"
        ],
        "reason_hires": [
            .it: "Hi-Res", .en: "Hi-Res"
        ],
        "reason_file_unavailable": [
            .it: "File non disponibile", .en: "File unavailable"
        ],
        "reason_unsupported_format": [
            .it: "Formato .%@ non supportato", .en: "Format .%@ not supported"
        ],

        // Finestra di riepilogo del trasferimento
        "button_close": [
            .it: "Chiudi", .en: "Close"
        ],
        "transfer_dialog_title_tracks": [
            .it: "Trasferimento brani", .en: "Track transfer"
        ],
        "transfer_dialog_title_playlist": [
            .it: "Trasferimento playlist «%@»", .en: "Transferring playlist “%@”"
        ],
        "transfer_summary_total_header": [
            .it: "Totale di tutte le playlist", .en: "Total, all playlists"
        ],
        "transfer_playlist_transferring": [
            .it: "Trasferimento…", .en: "Transferring"
        ],
        "transfer_playlist_partial": [
            .it: "Parziale", .en: "Partially"
        ],
        "transfer_playlist_check": [
            .it: "Da controllare", .en: "Check"
        ],
        "transfer_playlist_detail": [
            .it: "%d copiati · %d già presenti · %d errori", .en: "%d copied · %d already present · %d errors"
        ],
        "transfer_status_pending": [
            .it: "In attesa", .en: "Pending"
        ],
        "transfer_status_transferred": [
            .it: "Trasferito", .en: "Transferred"
        ],
        "transfer_status_skipped": [
            .it: "Già presente", .en: "Already present"
        ],
        "transfer_status_error": [
            .it: "Errore", .en: "Error"
        ],
        "transfer_summary_selected": [
            .it: "Brani selezionati", .en: "Selected tracks"
        ],
        "alert_playlist_removal_title": [.it: "Playlist selezionata", .en: "Selected playlist"],
        // Messaggio composto: «Attenzione: stai togliendo <soggetto> presente in <playlist>. Se procedi, …».
        "alert_playlist_removal_lead": [
            .it: "Attenzione: stai togliendo %1$@ presente in %2$@.", .en: "Warning: you are removing %1$@, which is in %2$@."
        ],
        "alert_playlist_removal_lead_plural": [
            .it: "Attenzione: stai togliendo %1$@ presenti in %2$@.", .en: "Warning: you are removing %1$@, which are in %2$@."
        ],
        "alert_playlist_removal_in_one": [
            .it: "una playlist selezionata (%@)", .en: "a selected playlist (%@)"
        ],
        "alert_playlist_removal_in_many": [
            .it: "playlist selezionate (%@)", .en: "selected playlists (%@)"
        ],
        "alert_playlist_removal_tail_one": [
            .it: "Se procedi, la playlist non sarà inviata.", .en: "If you continue, the playlist will not be sent."
        ],
        "alert_playlist_removal_tail_many": [
            .it: "Se procedi, le playlist non saranno inviate.", .en: "If you continue, the playlists will not be sent."
        ],
        "alert_playlist_removal_artist_one": [.it: "l'artista «%@»", .en: "the artist “%@”"],
        "alert_playlist_removal_artists_many": [.it: "%d artisti", .en: "%d artists"],
        "alert_playlist_removal_album_one": [.it: "l'album «%@»", .en: "the album “%@”"],
        "alert_playlist_removal_albums_many": [.it: "%d album", .en: "%d albums"],
        "alert_playlist_removal_song_one": [.it: "il brano «%@»", .en: "the song “%@”"],
        "alert_playlist_removal_songs_many": [.it: "%d brani", .en: "%d songs"],
        "transfer_summary_total_header_mixed": [.it: "Totale", .en: "Total"],
        "transfer_other_songs": [.it: "Brani singoli", .en: "Single songs"],
        "transfer_summary_selected_playlists": [
            .it: "Brani nelle playlist scelte", .en: "Tracks in the selected playlists"
        ],
        "transfer_summary_transferred": [
            .it: "Brani copiati", .en: "Copied tracks"
        ],
        "transfer_summary_skipped": [
            .it: "Già presenti (non copiati)", .en: "Already present (not copied)"
        ],
        "transfer_summary_error": [
            .it: "Brani in errore", .en: "Tracks with errors"
        ],
        "transfer_status_processing": [
            .it: "In corso…", .en: "In progress…"
        ],

        // Pulsante Seleziona/Deseleziona
        "button_deselect": [
            .it: "Deseleziona", .en: "Deselect"
        ],

        // Barra della memoria
        "storage_tip": [ .it: "%@ %@", .en: "%@ %@" ],
        "storage_legend_free": [ .it: "Spazio libero", .en: "Free Space" ],
        "storage_legend_free_short": [ .it: "Libero", .en: "Free" ],
        "storage_legend_system": [
            .it: "Sistema", .en: "System"
        ],
        "storage_legend_data": [
            .it: "Dati", .en: "Data"
        ],
        "storage_legend_services": [
            .it: "Servizi", .en: "Services"
        ],
        "storage_system_help": [
            .it: "Stima: sistema e firmware del dispositivo e spazio occupato non classificabile",
            .en: "Estimate: the device's system and firmware, plus used space that can't be classified"
        ],
        "storage_data_help": [
            .it: "Attività, file di sistema dell'utente e altri dati nella cartella Garmin (mappe escluse)",
            .en: "Activities, user system files and other data in the Garmin folder (maps excluded)"
        ],
        "storage_services_help": [
            .it: "Brani scaricati dai servizi di streaming (Amazon Music, Deezer, Spotify…), come dichiarato dal dispositivo",
            .en: "Tracks downloaded by streaming services (Amazon Music, Deezer, Spotify…), as reported by the device"
        ],
        "storage_legend_used": [
            .it: "Spazio occupato", .en: "Space used"
        ],
        "storage_legend_maps": [
            .it: "Mappe", .en: "Maps"
        ],
        "storage_pending_exceeds": [
            .it: "I brani selezionati superano lo spazio libero del dispositivo",
            .en: "The selected tracks exceed the free space on the device"
        ],
        "storage_legend_music": [
            .it: "Music", .en: "Music"
        ],
        "storage_legend_podcasts": [
            .it: "Podcast", .en: "Podcasts"
        ],

        // Conferma di chiusura con dispositivo connesso
        "alert_quit_device_connected_title": [
            .it: "%@ è ancora connesso. Chiudere comunque il programma?",
            .en: "%@ is still connected. Close the app anyway?"
        ],
        "alert_quit_device_connected_message": [
            .it: "È consigliabile disconnettere il dispositivo prima di scollegarlo fisicamente dal Mac.",
            .en: "It's best to disconnect the device before physically unplugging it from the Mac."
        ],
        "alert_quit_disconnect_title": [
            .it: "Disconnettere anche il dispositivo?",
            .en: "Also disconnect the device?"
        ],
        "alert_quit_disconnect_message": [
            .it: "Si può scollegare l'orologio dal Mac in sicurezza solo dopo averlo disconnesso.",
            .en: "It's safe to unplug the watch from the Mac only after it has been disconnected."
        ],
        "button_disconnect_and_quit": [
            .it: "Disconnetti e chiudi", .en: "Disconnect and quit"
        ],
        "button_quit_without_disconnecting": [
            .it: "Chiudi comunque", .en: "Close Anyway"
        ],

        // Svuota cartella Music
        "button_empty_music_folder": [
            .it: "Svuota cartella Music del dispositivo", .en: "Empty the device's Music folder"
        ],
        "alert_empty_music_title": [
            .it: "Eliminare tutto il contenuto musicale?", .en: "Delete all music content?"
        ],
        "alert_empty_music_message": [
            .it: "Si sta per eliminare tutto il contenuto musicale su %@. Questa operazione non si può annullare.",
            .en: "You are about to delete all the music content on %@. This action can't be undone."
        ],
        "status_emptying_music": [
            .it: "Svuotamento della cartella Music del dispositivo %@…", .en: "Emptying the Music folder on the device %@…"
        ],
        "status_music_emptied": [
            .it: "Cartella Music del dispositivo %@ svuotata (la libreria di Music non è stata toccata)", .en: "Music folder on the device %@ emptied (your Music library was not touched)"
        ],

        // Invio playlist parzialmente riuscito (non blocca più la generazione del file)
        "status_playlist_sent_partial": [
            .it: "Playlist «%1$@» inviata: %2$d di %3$d brani referenziati (controlla gli errori nella finestra di trasferimento)", .en: "Playlist “%1$@” sent: %2$d of %3$d tracks referenced (check the errors in the transfer window)"
        ],
    ]
}

/// Messaggio dell'avviso «tolto un brano di una playlist scelta per intero» (`AppViewModel.checkPlaylistRemoval`, per le altre
/// schede, e `CatalogBrowser`, per la scheda Playlist): «Attenzione: stai togliendo <soggetto> presente in <playlist>. Se procedi, …».
func playlistRemovalMessage(subject: String, plural: Bool, playlists: [String]) -> String {
    let one = playlists.count == 1
    let names = playlists.joined(separator: ", ")
    let lead = t(plural ? "alert_playlist_removal_lead_plural" : "alert_playlist_removal_lead",
                 subject, t(one ? "alert_playlist_removal_in_one" : "alert_playlist_removal_in_many", names))
    return lead + " " + t(one ? "alert_playlist_removal_tail_one" : "alert_playlist_removal_tail_many")
}
