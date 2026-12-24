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

/// PowerSong dai **preferiti** di Apple Music (2.6): i brani con la stella in Musica si leggono con AppleScript
/// (`AppleMusicScripting.favoriteTrackIDs`, `ITLibrary` non espone il dato) e si propongono, in un foglio con caselle, come PowerSong.
/// Il foglio compare da solo una volta per profilo utente (alla prima apertura della 2.6) e poi dal menu File.

/// Esito dell'esame dei preferiti di Musica rispetto alla libreria locale.
struct FavoriteScan {
    var total = 0
    /// Elenco mostrato: preferiti nella libreria e trasferibili. Quelli già PowerSong (`alreadyIDs`) compaiono già spuntati.
    var candidates: [LocalTrack] = []
    var alreadyIDs = Set<String>()
    var notInLibrary = 0
    var notTransferable = 0
    var alreadyPowerSong = 0

    /// Preferiti non ancora PowerSong (se 0 non c'è nulla di nuovo da proporre).
    var newCount: Int { candidates.count - alreadyIDs.count }

    var summaryLine: String {
        var line = t("favps_summary", total, candidates.count)
        if !alreadyIDs.isEmpty { line += " " + t("favps_ex_already", alreadyIDs.count) }
        return line
    }

    /// Perché alcuni preferiti non sono proposti (vuota se tutti lo sono).
    var excludedLine: String {
        var parts: [String] = []
        if notTransferable > 0 { parts.append(t("favps_ex_cloud", notTransferable)) }
        if notInLibrary > 0 { parts.append(t("favps_ex_missing", notInLibrary)) }
        return parts.joined(separator: " · ")
    }
}

enum FavoriteChoice {
    /// Segna `add` e toglie il segno a `remove` (brani già PowerSong che l'utente ha deselezionato).
    case apply(add: [LocalTrack], remove: [LocalTrack])
    case later
    case never
}

struct FavoritePowerSongsView: View {
    let scan: FavoriteScan
    /// Aperto da solo alla prima apertura (con «Non chiedere più») o dal menu.
    let automatic: Bool
    let onFinish: (FavoriteChoice) -> Void

    @State private var selected: Set<String>

    init(scan: FavoriteScan, automatic: Bool, onFinish: @escaping (FavoriteChoice) -> Void) {
        self.scan = scan
        self.automatic = automatic
        self.onFinish = onFinish
        _selected = State(initialValue: scan.alreadyIDs)   // le PowerSong già segnate partono spuntate
    }

    private var toAdd: [LocalTrack] { scan.candidates.filter { selected.contains($0.id) && !scan.alreadyIDs.contains($0.id) } }
    private var toRemove: [LocalTrack] { scan.candidates.filter { !selected.contains($0.id) && scan.alreadyIDs.contains($0.id) } }

    /// Altezza dell'elenco: il 60 % dell'altezza utile dello schermo della finestra principale, tra 240 e 700 pt, e comunque non oltre
    /// quanto lascia entrare il foglio intero (intestazione, pulsanti e margini occupano circa 280 pt) nello schermo più piccolo.
    private var listHeight: CGFloat {
        let screen = MainWindowMetrics.shared.window?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame.height ?? 666
        return min(700, max(240, min((visible * 0.60).rounded(), visible - 280)))
    }

    private func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func binding(_ id: String) -> Binding<Bool> {
        Binding(get: { selected.contains(id) },
                set: { if $0 { selected.insert(id) } else { selected.remove(id) } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.tint)
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("favps_title")).font(.system(size: 20, weight: .bold))
                    Text(t("favps_intro"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider().padding(.vertical, 14)

            Text(scan.summaryLine).font(.system(size: 12.5, weight: .medium))
            if !scan.excludedLine.isEmpty {
                Text(scan.excludedLine)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(scan.candidates, id: \.id) { track in
                        Toggle(isOn: binding(track.id)) {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(track.title).font(.system(size: 13)).lineLimit(1)
                                    Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — "))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Text(duration(track.duration))
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .toggleStyle(.checkbox)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                    }
                }
            }
            .frame(height: listHeight)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(.top, 10)

            HStack(spacing: 10) {
                Button(t("favps_select_all")) { selected = Set(scan.candidates.map(\.id)) }
                    .buttonStyle(.link)
                Button(t("favps_select_none")) { selected = [] }
                    .buttonStyle(.link)
                Spacer()
                if automatic {
                    Button(t("favps_never")) { onFinish(.never) }
                    Button(t("button_later")) { onFinish(.later) }
                } else {
                    Button(t("button_cancel")) { onFinish(.later) }
                }
                Button(toRemove.isEmpty ? t("favps_add", toAdd.count) : t("favps_apply", toAdd.count, toRemove.count)) {
                    onFinish(.apply(add: toAdd, remove: toRemove))
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.flatProminentRoomy)
                .controlSize(.large)
                .disabled(toAdd.isEmpty && toRemove.isEmpty)
            }
            .padding(.top, 16)
        }
        .padding(26)
        .frame(width: 620)
        .fixedSize(horizontal: false, vertical: true)
        // Esc = «Più tardi» (nel pannello di vetro non c'è altro modo di annullare).
        .background(Button("") { onFinish(.later) }.keyboardShortcut(.cancelAction).opacity(0).frame(width: 0, height: 0))
    }
}
