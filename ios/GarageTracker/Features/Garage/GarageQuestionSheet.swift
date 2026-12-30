import SwiftUI

/// Your phone and your server both have a garage: which one to keep?
struct GarageQuestionSheet: View {
    @Environment(AppModel.self) private var app
    let question: GarageQuestion
    @State private var picked: Side?
    @State private var working = false
    @State private var note: String?

    enum Side: Identifiable {
        case phone, server
        var id: Self { self }
    }

    private func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "car.2.fill")
                        .font(.rounded(30, .semibold)).foregroundStyle(Color.brand)
                        .frame(width: 64, height: 64)
                        .background(Color.brand.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Text("Which garage should we keep?").font(.rounded(26, .bold))
                    Text("This phone and your server both have vehicles. Pick one to keep, and it replaces the other, so you don't end up with the same vehicle twice. This is only asked once.")
                        .font(.rounded(15)).foregroundStyle(.secondary)

                    option(.phone, symbol: "iphone", title: "Keep this phone's garage",
                           detail: "\(plural(question.phoneCars, "vehicle")) and \(plural(question.phoneRecords, "record")) from this phone go to your server. Your \(plural(question.serverVehicles.count, "vehicle")) on the server (\(plural(question.serverRecords, "record"))) are deleted there. Other family members' vehicles aren't touched.")
                    option(.server, symbol: "server.rack", title: "Keep the server's garage",
                           detail: "Your \(plural(question.serverVehicles.count, "vehicle")) and \(plural(question.serverRecords, "record")) come from your server. The \(plural(question.phoneCars, "vehicle")) on this phone are replaced. A copy is kept for 30 days: bring it back from Settings › Garage if you change your mind.")

                    if let note {
                        Label(note, systemImage: "info.circle.fill").font(.rounded(13)).foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
            .background(Color.hubBackground)
            .confirmationDialog(confirmTitle, isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }),
                                titleVisibility: .visible) {
                Button(picked == .phone ? "Replace the server's" : "Replace this phone's", role: .destructive) {
                    guard let side = picked else { return }
                    Task {
                        working = true
                        note = side == .phone
                            ? await GarageChoice.usePhone(app: app, question: question)
                            : await GarageChoice.useServer(app: app, question: question)
                        working = false
                    }
                }
            } message: {
                Text(picked == .phone
                     ? "Deletes \(plural(question.serverVehicles.count, "vehicle")) and \(plural(question.serverRecords, "record")) on your server and replaces them with this phone's. This can't be undone."
                     : "Replaces the \(plural(question.phoneCars, "vehicle")) and \(plural(question.phoneRecords, "record")) on this phone with your server's. A copy of this phone's is kept for 30 days.")
            }
            .overlay { if working { ProgressView().controlSize(.large) } }
        }
        .fontDesign(.rounded)
    }

    private var confirmTitle: String {
        picked == .phone ? "Keep this phone's garage?" : "Keep the server's garage?"
    }

    private func option(_ side: Side, symbol: String, title: String, detail: String) -> some View {
        Button { picked = side } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol).font(.rounded(20, .semibold)).foregroundStyle(Color.brand)
                    .frame(width: 44, height: 44)
                    .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.rounded(17, .bold)).foregroundStyle(.primary)
                    Text(detail).font(.rounded(13)).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.rounded(13, .bold)).foregroundStyle(.tertiary).padding(.top, 14)
            }
            .padding(14)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(working)
    }
}

/// Settings › Garage: bring back the phone's garage after keeping the server's.
struct GarageBackupRow: View {
    @Environment(AppModel.self) private var app
    @State private var confirm = false
    @State private var restored: Int?

    var body: some View {
        if let snap = GarageBackup.available, restored == nil {
            Button { confirm = true } label: {
                Label("Bring back this phone's old garage (\(snap.cars.count) vehicle\(snap.cars.count == 1 ? "" : "s"), saved \(snap.savedAt.formatted(date: .abbreviated, time: .omitted)))",
                      systemImage: "clock.arrow.circlepath")
            }
            .confirmationDialog("Bring back the old garage?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Bring it back") { restored = GarageBackup.restore(into: app.localStore.mainContext) }
            } message: {
                Text("The vehicles saved before your server's garage replaced them are added back, next to what's there now. They stay on this phone until you join them to the server.")
            }
        } else if let restored {
            Label("\(restored) vehicle\(restored == 1 ? "" : "s") brought back", systemImage: "checkmark.circle.fill")
        }
    }
}
