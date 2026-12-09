import SwiftUI

/// Réglages Musique et télé : Mac récepteur, playlists favorites et leur ordre, mode cinéma, Totem sur la télé.
struct MusicSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var receiverName = ""

    var body: some View {
        let music = services.music
        let airplay = services.airplay
        let settings = services.settings.value.music
        let favorites = FavoritePlaylists.ordered(music.playlists, favoriteIds: settings.favoritePlaylistIds)
        let others = music.playlists.filter { !settings.favoritePlaylistIds.contains($0.id) }

        Form {
            if music.authorization != .authorized {
                Section("Accès à Musique") {
                    if music.authorization == .notDetermined {
                        Button("Autoriser l'accès à Musique") {
                            Task { await music.requestAuthorization() }
                        }
                    } else {
                        Text("Accès refusé : à rétablir dans les Réglages de l'iPad, Confidentialité, Médias et Apple Music.")
                            .foregroundStyle(theme.colors.textMuted)
                    }
                }
            }

            Section {
                HStack {
                    TextField("Nom du Mac", text: $receiverName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onChange(of: receiverName) { _, name in saveReceiver(name) }
                    GenevaStatusPill(visible: airplay.receiverVisible, configured: settings.airplayReceiverName.nonEmptyTrimmed != nil)
                }
                // Sans ce guide, le filet s'aligne sur le texte de la pastille, au milieu de la ligne.
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                ForEach(airplay.visibleReceivers, id: \.self) { name in
                    Button {
                        receiverName = name
                    } label: {
                        HStack {
                            Label(name, systemImage: "airplayaudio")
                                .foregroundStyle(theme.colors.text)
                            Spacer()
                            if AirPlayNames.key(name) == AirPlayNames.key(settings.airplayReceiverName) {
                                Image(systemName: "checkmark").foregroundStyle(theme.colors.accent)
                            }
                        }
                    }
                    .accessibilityAddTraits(AirPlayNames.key(name) == AirPlayNames.key(settings.airplayReceiverName) ? .isSelected : [])
                }
            } header: {
                Text("Mac relié à Geneva")
            } footer: {
                Text(airplay.visibleReceivers.isEmpty
                     ? (airplay.health.message ?? "Aucun récepteur AirPlay vu sur le réseau pour l'instant.")
                     : "Touche le Mac relié à Geneva pour le choisir.")
            }

            Section {
                if favorites.isEmpty {
                    Text("Aucune favorite : la page Musique affiche toutes les playlists.")
                        .foregroundStyle(theme.colors.textMuted)
                }
                ForEach(favorites) { playlist in
                    playlistRow(playlist, isFavorite: true)
                }
                .onMove { source, destination in
                    services.settings.value.music.favoritePlaylistIds = FavoritePlaylists.moved(
                        settings.favoritePlaylistIds, visibleIds: favorites.map(\.id), from: source, to: destination)
                }
            } header: {
                Text("Playlists favorites")
            } footer: {
                Text("Dans l'ordre des affiches ; « Modifier » change l'ordre.")
            }

            if !others.isEmpty {
                Section("Autres playlists") {
                    ForEach(others) { playlist in
                        playlistRow(playlist, isFavorite: false)
                    }
                }
            }

            Section {
                Picker("Scène", selection: cinemaSceneBinding) {
                    Text("Scène nommée « Cinéma »").tag(String?.none)
                    ForEach(services.hue.scenes) { scene in
                        Text(scene.roomName.map { "\(scene.name), \($0)" } ?? scene.name).tag(Optional(scene.id))
                    }
                }
            } header: {
                Text("Mode cinéma")
            } footer: {
                Text("Les lampes de la pièce de la scène retrouvent leur état à « Fin du film ».")
            }

            TVSettingsSection()
        }
        .toolbar {
            if !favorites.isEmpty { EditButton() }
        }
        .onAppear { receiverName = settings.airplayReceiverName }
    }

    private var cinemaSceneBinding: Binding<String?> {
        Binding(
            get: { services.settings.value.music.cinemaSceneId },
            set: { services.settings.value.music.cinemaSceneId = $0 }
        )
    }

    private func playlistRow(_ playlist: Playlist, isFavorite: Bool) -> some View {
        Button {
            services.settings.value.music.favoritePlaylistIds = FavoritePlaylists.toggled(
                services.settings.value.music.favoritePlaylistIds, id: playlist.id)
        } label: {
            HStack {
                Text(playlist.name).foregroundStyle(theme.colors.text)
                Spacer()
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .foregroundStyle(isFavorite ? theme.colors.warning : theme.colors.textMuted)
            }
        }
        .accessibilityLabel(isFavorite ? "Retirer \(playlist.name) des favorites" : "Ajouter \(playlist.name) aux favorites")
    }

    private func saveReceiver(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        services.settings.value.music.airplayReceiverName = trimmed
        services.airplay.start(receiverName: trimmed)
    }
}
