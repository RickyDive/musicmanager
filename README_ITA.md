# Music Manager

[🇬🇧 English](README.md) · 🇮🇹 Italiano

App per macOS che trasferisce musica, album e playlist dalla libreria dell'app **Musica** a un orologio **Garmin** (Fenix, Forerunner, Edge…) via USB (MTP), e ne gestisce il contenuto.

> **Versione 2.6.** Il feedback è benvenuto: apri una [Issue](https://github.com/RickyDive/musicmanager/issues/new/choose).
> Progetto indipendente, non affiliato né approvato da Garmin o Apple.

> **Ambito:** la musica va in un solo senso, dalla libreria del Mac al dispositivo. L'app non copia mai audio da un dispositivo e non accede alle librerie di altri dispositivi. Vedi [docs/SCOPE.md](docs/SCOPE.md).

## Requisiti
- Mac con **Apple Silicon**, **macOS 26** o successivo
- Orologio Garmin con supporto musica, cavo USB
- Brani senza DRM in formato mp3 / m4a / aac

## Installazione
Scarica il DMG dalla pagina [Releases](https://github.com/RickyDive/musicmanager/releases) e segui **[docs/INSTALL.md](docs/INSTALL.md)** (in inglese).
L'app non è notarizzata (non ho un account Apple Developer): al primo avvio macOS la blocca. Il modo più affidabile per aprirla è un comando da Terminale, `xattr -cr "/Applications/Music Manager.app"` (la strada *Impostazioni di Sistema ▸ Privacy e sicurezza ▸ Apri comunque* può bloccarsi su macOS 27). Le librerie libmtp e libusb sono incluse: **non serve Homebrew**.

## Funzioni principali
- Sfoglia la libreria di Musica (Playlist / Artisti / Album / Brani) e segnala i brani trasferibili.
- Legge il contenuto della cartella `Music` dell'orologio con la stessa organizzazione (Brani, Album, Artisti, Playlist).
- Invia brani, album, artisti o playlist intere con struttura `Artista/Album/brano`, verifica l'arrivo di ogni file e non ricopia quelli già presenti.
- Playlist `.m3u8` ricreata da zero e verificata sul dispositivo dopo l'invio.
- **Custom Playlist**: componi una playlist da qualsiasi scheda, salvala su file o in Musica, inviala all'orologio.
- **Custom Wizard**: un pulsante con la bacchetta magica nella Custom Playlist crea una playlist per te da una durata (anche da un PacePro), BPM o cadenza di corsa, generi, parole chiave e limiti per artista e album, da qualsiasi libreria.
- **PowerSong**: segna i brani che vuoi comunque, qualunque sia il ritmo (anche dai preferiti di Apple Music); il Wizard li distribuisce lungo la playlist.
- **Run Map**: apri un'attività esportata da Garmin Connect (file FIT, TCX o GPX) o direttamente dall'orologio collegato, e vedi su una mappa la traccia della corsa, con un cursore che stima quale brano di una playlist stavi ascoltando in ogni punto (vedi sotto).
- Barra grafica dello spazio (System, Data, Maps, Services, Music, selezione in arrivo) con suggerimenti; lo spazio dei servizi di streaming viene riconosciuto, mai modificato.
- Copertine, mini player con AirPlay, librerie remote (SMB), eliminazione e pulizia della cartella Music.
- **Menu del tasto destro** per ogni contesto: brani (menu completo: Send to Custom / Device, Artwork Online Fix, Vai ad Album / Artista, Trova simili, Mostra in Playlist), intestazioni di playlist / album / artista (due righe Send con nome e numero di brani) e tutta l'area del mini player. I sottotitoli indicano quanti brani sono realmente inviabili, es. «2 album / 37 brani (6 trasferibili)».
- Mini player: pulsante muto che ricorda il volume precedente.
- Tutte le finestre (Fix Artwork, report di trasferimento, Trova simili, eliminazione, riepilogo invio…) sono pannelli di vetro centrati.
- Campanella notifiche: il pallino mostra il messaggio non letto più grave (rosso = errore, arancione = avviso).
- Librerie di rete (SMB): montate all'avvio (3 tentativi, solo se il server risponde), con il vero nome host del server salvato, così funzionano anche quando il nome della condivisione non si risolve; un server irraggiungibile mostra un avviso arancione (offline) o rosso (server assente) invece di una finestra di sistema.
- Interfaccia in italiano e inglese.

## Segnalare un problema
Menu **Aiuto ▸ Copia informazioni diagnostiche**, poi apri una [Issue](https://github.com/RickyDive/musicmanager/issues/new/choose) incollando il testo. Altri strumenti: *Aiuto ▸ Mostra il log nel Finder*. Scenari da provare: [docs/TESTING.md](docs/TESTING.md) (in inglese).

## Se l'orologio non viene rilevato
1. Chiudi Garmin Express, Garmin Connect, OpenMTP, Android File Transfer, Acquisizione Immagine.
2. Sblocca l'orologio e imposta la modalità USB su MTP/«Archiviazione».
3. Scollega e ricollega il cavo.

## Podcast e Accesso completo al disco
Per leggere Apple Podcasts macOS richiede il permesso «Accesso completo al disco» (Impostazioni di Sistema › Privacy e sicurezza). Poiché l'app non è notarizzata, macOS lega il permesso alla build esatta: dopo un aggiornamento, o una nuova build, Music Manager può restare nell'elenco con l'interruttore acceso ed essere comunque rifiutato. In tal caso spegnere e riaccendere non basta: chiudi l'app, selezionala nell'elenco, premi «−», aggiungila di nuovo con «+» (interruttore acceso), poi riapri l'app e vai alla scheda Podcast. Su macOS 27.3 il sistema può proporre di scegliere solo alcune cartelle: per leggere i podcast scegli «Ignora le protezioni di sistema» e conferma.

## Compilare dai sorgenti
```bash
brew install libmtp libusb xcodegen
xcodegen generate
open MusicManager.xcodeproj
```
Per creare il DMG: `Scripts/build-release.sh` (vedi [docs/RELEASING.md](docs/RELEASING.md)).

## Run Map
**File ▸ Apri attività…** apre una finestra separata che mostra la traccia di una corsa (o di un'altra attività) e la abbina a una playlist: per ogni istante stima quale brano suonava.

**Come ottenere il file.** In Garmin Connect (versione web) apri l'attività, usa l'ingranaggio ▸ **Esporta originale**: scarica un file ZIP che contiene il file `.fit`. Estrailo e aprilo con File ▸ Apri attività… oppure trascinalo nella finestra. Il file resta dov'è: non viene copiato né salvato.

**Dall'orologio.** **File ▸ Apri attività dal dispositivo…** elenca i file di attività completi in `Garmin/Activity` dell'orologio collegato (icona dello sport, nome, distanza, tempo, dalla più recente); quello scelto viene copiato in una cartella temporanea, aperto e cancellato appena letto. Sull'orologio non viene scritto nulla. Se il cavo viene scollegato durante la lettura, l'elenco lo dice e rilegge da solo quando l'orologio torna (oppure con **Rileggi**).

**Formati.** Oltre al FIT si accettano file TCX e GPX. Un GPX è trattato come attività registrata quando l'ora è presente in almeno il 90 % dei punti e la frequenza cardiaca o la cadenza in almeno il 10 %; altrimenti è un percorso di gara (vedi la previsione qui sotto).

**Cosa mostra.**
- Il titolo è il tipo di attività letto dal file (Corsa, Trail, Tapis roulant…), con la località di partenza se la mappa di Apple è accesa. La finestra riporta il nome del file.
- Un cursore del tempo con play e velocità (×1, ×10, ×30, ×60, ×120), e per ogni punto distanza, passo, frequenza cardiaca, cadenza e brano in ascolto con le statistiche del suo tratto. Il passo è sempre in km.
- La playlist si sceglie dal menu: Custom aperta, playlist di Musica o del dispositivo. La **stima** usa l'ordine e la durata dei brani, supponendo che siano stati ascoltati dall'inizio, in ordine e senza salti, a partire dall'inizio dell'attività: un'attività FIT è già stata fatta, quindi non c'è scostamento. Lo **scostamento** (in minuti, dal ritardo del PacePro) esiste solo nella previsione GPX. Il tempo è quello dell'orologio da muro: se il timer va in pausa, la musica prosegue. L'orologio non registra i brani ascoltati, quindi è una stima, non un dato.
- **Musica a ×1**: a velocità ×1, con una playlist scelta, la musica suona davvero dal punto in cui ti trovi; spostando il cursore si risincronizza subito. Si sentono i brani di Custom e di Musica con un file leggibile sul Mac; sono saltati quelli solo in streaming, protetti o delle playlist del dispositivo.

**Previsione di gara (GPX).** La Run Map apre anche un percorso `.gpx`, come quelli messi a disposizione dagli organizzatori (File ▸ Apri attività…, o trascinandolo): o un'attività FIT o un percorso GPX, mai insieme. Il percorso prende i tempi da un **profilo PacePro** salvato nel pannello Runners della Custom Playlist (si sceglie da un menu nella finestra; imposta e salva prima il PacePro). Il ritardo iniziale del profilo diventa lo scostamento della musica, così puoi simulare la playlist lungo il percorso: brano per brano, con quota e pendenza al posto di frequenza cardiaca e cadenza, dislivello positivo e negativo nell'intestazione, e i punti di interesse del percorso disegnati con il nome. Oltre la distanza del PacePro si mantiene l'ultimo passo. Tempi, frequenza cardiaca e cadenza presenti nel GPX sono ignorati.

**Dalla Custom Playlist.** Mentre la Custom suona con il PacePro attivo, un doppio clic sulla barra con l'omino nel player mette in pausa la musica e apre la Run Map da quel punto esatto, in play a ×1, con il PacePro e la playlist della Custom (la prima volta chiede il file GPX o FIT, poi riusa l'ultimo). Con un'attività FIT si vede la corsa vera e una nota dice di quanto era avanti o indietro rispetto al PacePro alla distanza raggiunta. Chiudendo la finestra la Custom riprende da dove è arrivata la Run Map; le modifiche fatte intanto nella Custom si vedono alla volta successiva.

**Chilometri sulla mappa.** Una capsula turchese «Km 1», «Km 2»… (la stessa dell'elenco della Custom) segna dove la traccia completa ogni chilometro, sulla mappa di Apple e sullo sfondo semplificato; più si allontana la mappa, meno ne compaiono. Con un file FIT aperto dalla Custom con PacePro attivo, ogni capsula mostra anche di quanto eri avanti o indietro rispetto al PacePro (es. «Km 3 · avanti 0:12»); se coincidono non c'è scritta. Le unità seguono il PacePro (km o mi), oppure Impostazioni ▸ Generale ▸ Unità di corsa.

**Mappa.** Di base la traccia è su uno sfondo semplificato, senza rete. Con **Mappa di Apple** acceso vedi la mappa di Apple e il menu **Vista** (Standard, Satellitare, Ibrida). **Segui la traccia** inclina la mappa in 3D e la ruota nella direzione di marcia: durante il play la mappa non risponde ai gesti del trackpad, si usano i controlli + / − e il cursore dell'inclinazione (zoom da 60 a 1500 m); in pausa la mappa è libera. Senza inseguimento, se ingrandisci la mappa durante il play, la mappa tiene il pallino al centro e scorre sotto di lui (senza rotazione). Con il satellitare ×60 e ×120 non sono disponibili mentre si segue la traccia (senza inseguimento tutte le velocità sono ammesse), e in 3D la traccia può sparire vicino alla camera o sembrare più spessa in lontananza. Il 3D fotorealistico del satellitare è disegnato da MapKit: con la rete lenta o instabile può, in rari casi, causare un errore interno di MapKit e la chiusura dell'app (visto in prova durante la pausa e una volta, in una build di sviluppo, ridimensionando la finestra con «Segui la traccia» sulla vista Satellitare; non ripetuto nella build di rilascio).

**Privacy.** I punti GPS restano in memoria: non vanno in log, in file o ad altri server. Con la mappa di Apple accesa, Apple riceve le richieste delle tessere della zona (con il satellitare molti più dati) e, per il titolo, **solo i punti di partenza e di arrivo arrotondati a circa 1 km**; mai il percorso. Con la mappa spenta non esce nulla del file; per mostrare il nome dell'orologio dal suo codice di prodotto, Run Map può scaricare l'elenco pubblico dei dispositivi Garmin (lo stesso delle immagini dei dispositivi; nulla del tuo file viene inviato).

## Note sulla privacy
L'app non invia dati a server propri. Funzione opzionale (spenta di default): il controllo degli aggiornamenti software e mappe dell'orologio chiede ai server Garmin se esiste una nuova versione, inviando il contenuto di `GarminDevice.xml` tramite un servizio non documentato. L'app chiede il consenso la prima volta che si collega un orologio, e lo si cambia in Impostazioni.

## Novità della 2.6
- **Custom Wizard**: crea una Custom Playlist da una durata (anche da un PacePro), BPM con tolleranza o la tua cadenza ricavata dalle corse, generi, parole chiave nel titolo e nell'artista, limiti per artista e album; funziona su qualsiasi libreria; sostituisci un singolo brano del risultato.
- **PowerSong**: brani che vuoi comunque, qualunque sia il ritmo, riconosciuti tra le librerie, filtro nell'elenco Brani, importazione dai preferiti di Apple Music (File ▸ Importa i preferiti come PowerSong…).
- **Run Map**: le tue attività (FIT, TCX, GPX) su una mappa con la musica lungo il percorso, quadrante in stile Garmin, marcatori dei chilometri, «Segui la traccia» in 3D, previsione di gara da un percorso GPX, apertura dalla Custom Playlist o direttamente dall'orologio.
- **Pannello Novità** al primo avvio di una nuova versione maggiore (Aiuto ▸ Novità di questa versione).
- **Podcast**: nota più chiara sull'Accesso completo al disco, anche per macOS 27.3.
- **Correzione**: «L'interfaccia usa il colore di selezione» ora vale per tutta la barra in alto delle Impostazioni e per gli strumenti della Custom nella finestra principale.

Testo della release: [docs/RELEASE-NOTES-2.6.md](docs/RELEASE-NOTES-2.6.md).

## Novità della 2.5.1
- **Correzioni**: crash trascinando la barra di avanzamento del player; messaggio chiaro quando la rete cade durante la copia di una libreria remota.
- **Custom Playlist per chi corre**: previsione PacePro in tempo reale nel player (tempo di corsa, distanza, frazione e passo, figura del runner, cartelli «km N»), pannello **Utilità Running** con impostazioni salvate, PacePro in miglia (Impostazioni ▸ Generali ▸ Running unit), calcolatore del passo, inserimento PacePro più comodo, brano «Metà» che segue la metà della gara.
- **Dispositivo Garmin**: note degli aggiornamenti recuperate dopo un aggiornamento fatto fuori dall'app e completate una volta al giorno, mappe controllate insieme al software, finestra di nuovo dispositivo con riepilogo e consenso, rimozione di un singolo dispositivo memorizzato, pannello dopo «Disconnetti», «Cod. Prodotto».
- **Podcast**: descrizione dell'episodio nell'elenco.

Testo del rilascio: [docs/RELEASE-NOTES-2.5.1.md](docs/RELEASE-NOTES-2.5.1.md).

## Novità della 2.5
- **MusicManager Server**: legge la libreria di Musica di un altro Mac tramite un `library.json` compatto, senza esportare a mano un XML (macOS 12 o successivo sul lato server).
- **Podcast**: invia sull'orologio gli episodi già scaricati in Apple Podcasts (solo MP3; non scarica nulla).
- **Fix Artwork**: la ricerca online percorre l'intera discografia dell'artista, propone ogni edizione di un album e ignora le differenze «The» / «Best Of»; il filtro «brani senza copertina» è più veloce e non lascia mai l'elenco vuoto.
- **Custom Playlist**: PacePro (km per brano) con fino a 12 frazioni.
- **Interfaccia**: modalità anteprima nel mini player, cambio rapido degli Album (alfabetico / data di aggiunta), un'unica tabella «Sorgenti Esterne», barra del dispositivo a pillola, finestra di benvenuto ridisegnata, profili utente sperimentali.
- **Direct Copy**: avviso prima di duplicare file già presenti nella playlist.

Testo del rilascio: [docs/RELEASE-NOTES-2.5.md](docs/RELEASE-NOTES-2.5.md).

## Novità della 2.3
- **Velocità con librerie molto grandi**: misurato su una libreria di rete da 55.000 brani, i blocchi di 1–15 s sui clic sono diventati per lo più sotto il secondo, la memoria resta intorno a 400–700 MB invece di arrivare a 1,6 GB, e la digitazione per posizionarsi in un elenco è passata da 7–15 s a 0,01–0,2 s. Un'opzione *Registro dettagliato* nelle Impostazioni registra i tempi per la diagnostica.
- **Playlist**: le stesse cartelle di Apple Music (libreria locale), una miniatura per ogni playlist, e *Invia* propone di aggiungere i brani alla playlist selezionata sull'orologio.
- **Album, Artisti, Brani**: album per data di aggiunta, scheda Artisti con miniature rotonde (Artista ▸ Album ▸ Brani), digitazione negli elenchi che ignora gli articoli iniziali («rolling» trova «The Rolling Stones») e dimensione del testo che scala anche la seconda riga.
- **Custom Playlist**: opzione *Artista in evidenza*, indicatori ×N per artisti, album o brani ripetuti, selezione più chiara.
- **Fix Artwork**: fino a 10 candidate online, **Revert** alla copertina di Musica, aggiunta di una copertina a mano (trascinamento o ⌘V) e domanda «Ignorare tutto l'album?».
- **Orologio e riproduzione**: un'icona indica i brani che sono in una playlist sull'orologio; avvisi di aggiornamento di software e mappe; il **telecomando dell'Apple TV** comanda la riproduzione; il salvataggio in Musica procede a blocchi con una capsula di avanzamento e il pulsante Annulla.
- **Licenza**: note GNU GPL v3 o successiva in ogni file sorgente, nella finestra Informazioni e nell'immagine disco (`LICENSE.txt`).

**Da sapere:** con le librerie remote la prima lettura è lenta e le aperture successive sono immediate; lì la digitazione negli elenchi posiziona solo sulla prima lettera, quindi usa la ricerca con la lente. Con due condivisioni dallo stesso nome il Finder può lasciare una voce «fantasma» vuota dopo lo smontaggio (`killall Finder` o un riavvio la elimina). Il controllo degli aggiornamenti software segue la distribuzione a gruppi di Garmin, come Garmin Express.

**Limiti noti:** non provata su macOS 26 (sviluppata e provata su macOS 27.3 e 27.3.1); non notarizzata (vedi [docs/INSTALL.md](docs/INSTALL.md) se il primo avvio è bloccato); i formati lossless non vengono convertiti né inviati; le playlist trovate nella cartella di un'unità non si importano; ricevitori AirPlay molto vecchi possono essere rifiutati da macOS stesso; i file playlist `.m3u` per un dispositivo che dichiara solo M3U non si sono potuti provare.

Cronologia completa (in inglese): [CHANGELOG.md](CHANGELOG.md). Testo della release: [docs/RELEASE-NOTES-2.3.md](docs/RELEASE-NOTES-2.3.md).

## Licenza e versione ufficiale
Music Manager è software libero: puoi ridistribuirlo e/o modificarlo secondo i termini della **GNU General Public License, versione 3 o (a tua scelta) qualsiasi versione successiva** (file [LICENSE](LICENSE)). È distribuito senza alcuna garanzia. Copyright (C) 2026 Riccardo Colaiori (cr.developer).
- Puoi usare, studiare e modificare il codice; se distribuisci una versione modificata, devi dare a chi la riceve il codice sorgente con la stessa licenza.
- **Versione ufficiale:** l'unico canale ufficiale è la pagina [Releases](https://github.com/RickyDive/musicmanager/releases) di questo repository. Confronta sempre l'hash del DMG con il file `.sha256` allegato (`shasum -a 256 <file>.dmg`).
- **Sorgenti:** il codice sorgente di ogni release è in questo repository: le versioni finali nella branch `main` (tag `vX.Y`), le beta nella branch `beta` (tag `vX.Y-BetaN`). Gli archivi «Source code» di ogni pagina [Releases](https://github.com/RickyDive/musicmanager/releases) contengono esattamente i sorgenti di quella build.
- Le versioni modificate e ridistribuite devono usare un nome diverso e non presentarsi come ufficiali né come approvate dall'autore.
- Le modifiche si propongono con una Pull Request; le accetta l'autore. I contributi sono accolti con la stessa licenza (GPL v3 o successiva).
- **Grazie a [mcoliver](https://github.com/mcoliver):** i workflow di build e rilascio in `.github/` (controllo della build sulle pull request, bozza di rilascio sui tag; GPL v3 o successiva) sono un suo contributo, e l'idea di inviare sull'orologio gli episodi di Apple Podcasts nasce dal suo script [fixPodcastMetadata](https://github.com/mcoliver/fixPodcastMetadata) (licenza MIT; nessun codice dello script è usato).

Incorpora **libmtp** e **libusb** (LGPL 2.1+), collegate dinamicamente: vedi [licenses/](licenses/README.md). I loro sorgenti: https://github.com/libmtp/libmtp e https://github.com/libusb/libusb; le versioni incluse sono indicate nelle note di ogni release. Note tecniche (in inglese): [docs/PROJECT-NOTES.md](docs/PROJECT-NOTES.md).
