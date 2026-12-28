import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

/// Settings › Notifications › Sounds: a sound for each kind of alert, and
/// whether SOS and crash alerts can break through silent mode and Focus.
struct NotificationSoundsView: View {
    @AppStorage(AlertSounds.bypassKey) private var bypass = false
    @State private var version = 0

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "music.note")
                        .font(.rounded(22, .semibold))
                        .foregroundStyle(Color.brand)
                        .frame(width: 50, height: 50)
                        .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Text("Notification sounds").font(.rounded(22, .bold))
                    Text("Pick a sound for each kind of alert. Tap play to hear one first.")
                        .font(.rounded(14)).foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }

            Section {
                Toggle(isOn: $bypass) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Bypass Focus and silent mode")
                            Text("Only SOS and crash alerts").font(.rounded(12)).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "bell.slash.fill")
                    }
                }
                .onChange(of: bypass) { _, on in
                    if on {
                        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge, .criticalAlert]) { _, _ in }
                    }
                }
            } header: {
                Text("Emergencies")
            } footer: {
                Text("When it's on, an SOS or crash alert from your group plays its sound even if your phone is on silent or in a Focus. Everything else waits, like any other notification.")
            }

            Section {
                ForEach(AlertSounds.Kind.allCases) { kind in
                    NavigationLink {
                        SoundPickerView(kind: kind) { version += 1 }
                    } label: {
                        HStack {
                            Label(kind.title, systemImage: kind.symbol)
                            Spacer()
                            Text(AlertSounds.name(of: AlertSounds.chosen(kind)))
                                .font(.rounded(14)).foregroundStyle(.secondary)
                        }
                        .id(version)
                    }
                }
            } header: {
                Text("Alert sounds")
            } footer: {
                Text("Your choices are just for this phone. If your phone is on silent, only SOS and crash alerts can still make a sound (with the switch above on).")
            }
        }
        .settingsLook()
        .navigationTitle("Sounds")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { SoundPreview.shared.stop() }
    }
}

/// The list of sounds for one kind of alert, each with a play button, plus
/// your own sounds.
struct SoundPickerView: View {
    let kind: AlertSounds.Kind
    var changed: () -> Void = {}
    @State private var chosen = ""
    @State private var playing: String?
    @State private var custom: [AlertSounds.Sound] = AlertSounds.custom
    @State private var importing = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                ForEach(kind.choices) { sound in row(sound) }
            } header: {
                Text(kind.isCritical ? "Urgent sounds" : "Sounds")
            }
            Section {
                ForEach(custom) { sound in
                    row(sound)
                        .swipeActions {
                            Button(role: .destructive) {
                                AlertSounds.deleteCustom(sound.id)
                                custom = AlertSounds.custom
                                chosen = AlertSounds.chosen(kind)
                                changed()
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                }
                Button { importing = true } label: {
                    Label("Use my own sound", systemImage: "plus.circle.fill")
                }
                if let error { Text(error).font(.rounded(13)).foregroundStyle(.red) }
            } header: {
                Text("Your sounds")
            } footer: {
                Text("Pick an audio file from Files (like an MP3 or M4A). The first 30 seconds are used.")
            }
        }
        .settingsLook()
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { chosen = AlertSounds.chosen(kind) }
        .onDisappear { SoundPreview.shared.stop() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            switch result {
            case let .success(url):
                do {
                    let sound = try AlertSounds.importSound(from: url)
                    custom = AlertSounds.custom
                    pick(sound.id)
                    error = nil
                } catch {
                    self.error = "That file couldn't be used as a sound. Try a different one."
                }
            case .failure:
                break
            }
        }
    }

    private func row(_ sound: AlertSounds.Sound) -> some View {
        HStack(spacing: 12) {
            Button { pick(sound.id) } label: {
                HStack {
                    Image(systemName: chosen == sound.id ? "checkmark.circle.fill" : "circle")
                        .font(.rounded(19))
                        .foregroundStyle(chosen == sound.id ? Color.brand : Color.secondary.opacity(0.5))
                    Text(sound.name).foregroundStyle(.primary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                if playing == sound.id {
                    SoundPreview.shared.stop()
                    playing = nil
                } else {
                    SoundPreview.shared.play(sound.id)
                    playing = sound.id
                }
            } label: {
                Image(systemName: playing == sound.id ? "stop.circle.fill" : "play.circle.fill")
                    .font(.rounded(26))
                    .foregroundStyle(Color.brand)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing == sound.id ? "Stop" : "Play \(sound.name)")
        }
    }

    private func pick(_ id: String) {
        chosen = id
        AlertSounds.choose(id, for: kind)
        SoundPreview.shared.play(id)
        playing = id
        changed()
    }
}
