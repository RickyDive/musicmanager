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

/// Finestra di benvenuto del primo avvio (dalla 2.4 Internal: prima era un avviso di sistema). Icona dell'app, nome, versione,
/// una riga di ringraziamento e cinque punti con una icona ciascuno. Mostrata nel pannello di vetro (`GlassModalPresenter`) come le altre finestre; chiusa con «OK» o con Esc. La spunta «Non mostrare al prossimo avvio» (attiva di partenza) decide se ricompare.
struct WelcomeView: View {
    /// Chiamata alla chiusura con il valore della spunta «Non mostrare al prossimo avvio».
    let onClose: (_ dontShowAgain: Bool) -> Void
    @State private var dontShowAgain = true

    private var release: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("welcome_hello")).font(.system(size: 15))
                    Text(AboutView.appName).font(.system(size: 30, weight: .bold))
                    Text(t("welcome_release", release)).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }

            Divider().padding(.vertical, 20)

            Text(t("welcome_intro"))
                .font(.system(size: 14))
                .padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 14) {
                point("music.note.list", "welcome_point_music")
                point("checkmark.shield", "welcome_point_safe")
                point("lock.shield", "welcome_point_garmin")
                point("mic", "welcome_point_podcast")
                point("lifepreserver", "welcome_point_help")
            }

            // Spunta a sinistra (allineata al margine del testo) e OK a destra, sulla stessa linea centrale.
            HStack(alignment: .center) {
                Toggle(t("welcome_dont_show"), isOn: $dontShowAgain)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 13))
                Spacer()
                Button(t("button_ok")) { onClose(dontShowAgain) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.flatProminentRoomy)
                    .controlSize(.large)
            }
            .padding(.top, 26)
        }
        .padding(30)
        .frame(width: 580)
        .fixedSize(horizontal: false, vertical: true)
        // Esc chiude come OK (pulsante invisibile: nel pannello di vetro non c'è altro modo di annullare).
        .background(Button("") { onClose(dontShowAgain) }.keyboardShortcut(.cancelAction).opacity(0).frame(width: 0, height: 0))
    }

    /// Un punto: icona nel colore dell'interfaccia e testo (con **grassetto** per la parola chiave).
    private func point(_ symbol: String, _ key: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(.tint)
                .frame(width: 26)
            Text(.init(t(key)))
                .font(.system(size: 13.5))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}


/// Pannello «Novità» (2.6): si apre una sola volta, al primo avvio di una nuova versione principale (major.minor) **stabile**, e solo se per
/// quella versione ci sono testi. Le versioni di correzione (2.6.1…), le beta e le build interne non lo mostrano; le loro note restano nel
/// CHANGELOG su GitHub. Il primo avvio assoluto mostra solo il benvenuto. Si riapre da Aiuto ▸ Novità, anche nelle build interne.
enum WhatsNew {
    /// **Mettere a `true` solo nella build della versione stabile** (da `v2.6 - pulizia di fine release`). Con `false` (build interne e beta)
    /// il pannello non compare da solo e non registra nulla: resta disponibile dal menu Aiuto per provarlo.
    static let isStableRelease = true

    /// Ultima versione principale per cui il pannello è stato mostrato (impostazione globale dell'app, non per utente).
    private static let lastSeenKey = "whatsnew_last_seen"

    /// Cronologia completa: apre il CHANGELOG del ramo `main` nel browser, solo al clic dell'utente (il file è in inglese).
    static let changelogURL = URL(string: "https://github.com/RickyDive/musicmanager/blob/main/CHANGELOG.md")!

    /// Punti per versione principale: icona SF e chiave dei testi (`whatsnew_<versione>_<nome>`), al massimo cinque. Una versione che
    /// non compare qui non mostra il pannello da sola.
    static let releases: [String: [(symbol: String, key: String)]] = [
        "2.6": [
            ("wand.and.stars", "whatsnew_2_6_wizard"),
            ("metronome", "whatsnew_2_6_bpm"),
            ("dumbbell", "whatsnew_2_6_powersong"),
            ("books.vertical", "whatsnew_2_6_libraries"),
            ("map", "whatsnew_2_6_runmap"),
        ],
    ]

    /// Versione principale in uso («2.6» anche per 2.6.1).
    static var currentKey: String {
        let v = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
        return v.split(separator: ".").prefix(2).joined(separator: ".")
    }

    static var currentPoints: [(symbol: String, key: String)] { releases[currentKey] ?? [] }

    /// All'avvio: build stabile, testi presenti e versione principale diversa dall'ultima vista (mai vista = aggiornamento da una
    /// versione senza pannello, quindi si mostra).
    static var shouldShowAtLaunch: Bool {
        isStableRelease && !currentPoints.isEmpty && UserDefaults.standard.string(forKey: lastSeenKey) != currentKey
    }

    /// Primo avvio assoluto o pannello mostrato: la versione corrente conta come vista (solo nelle build stabili).
    static func markSeen() {
        guard isStableRelease else { return }
        UserDefaults.standard.set(currentKey, forKey: lastSeenKey)
    }

    /// Mostra il pannello nel vetro, in primo piano (come il benvenuto). Da chiamare con `onNextRunLoop`.
    @MainActor static func present() {
        GlassModalPresenter.run { close in WhatsNewView(onClose: close) }
    }
}

struct WhatsNewView: View {
    let onClose: () -> Void

    private var release: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("whatsnew_hello")).font(.system(size: 15))
                    Text(AboutView.appName).font(.system(size: 30, weight: .bold))
                    Text(t("welcome_release", release)).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }

            Divider().padding(.vertical, 20)

            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(WhatsNew.currentPoints.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 17))
                            .foregroundStyle(.tint)
                            .frame(width: 26)
                        Text(.init(t(item.key)))
                            .font(.system(size: 13.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            // Cronologia completa a sinistra (si apre nel browser solo al clic) e OK a destra, sulla stessa linea centrale.
            HStack(alignment: .center) {
                Button { NSWorkspace.shared.open(WhatsNew.changelogURL) } label: {
                    Text(t("whatsnew_changelog")).font(.system(size: 13))
                }
                .buttonStyle(.link)
                .help(t("whatsnew_changelog_help"))
                Spacer()
                Button(t("button_ok")) { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.flatProminentRoomy)
                    .controlSize(.large)
            }
            .padding(.top, 26)
        }
        .padding(30)
        .frame(width: 580)
        .fixedSize(horizontal: false, vertical: true)
        // Esc chiude come OK (nel pannello di vetro non c'è altro modo di annullare).
        .background(Button("") { onClose() }.keyboardShortcut(.cancelAction).opacity(0).frame(width: 0, height: 0))
    }
}
