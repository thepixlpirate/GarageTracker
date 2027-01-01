import SwiftUI

/// First screen: start your family, or try the demo.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @State private var showConnect = false
    @State private var showStart = false
    @State private var showCode = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ZStack(alignment: .bottom) {
                        Image("welcome-art")
                            .resizable()
                            .scaledToFit()
                            .accessibilityHidden(true)
                        Image("AppIconImage")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .shadow(color: .black.opacity(0.25), radius: 14, y: 8)
                            .offset(y: 30)
                            .accessibilityHidden(true)
                    }
                    .padding(.bottom, 26)
                    VStack(spacing: 6) {
                        Text("GarageTracker")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.navy)
                        Text("Your vehicles, drives, and family. On one map.")
                            .font(.rounded(20, .bold))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal)
                    HStack(spacing: 8) {
                        badge("bolt.fill", "Free", .orange)
                        badge("lock.fill", "Private", Color.brand)
                        badge("nosign", "No ads", .red)
                    }
                    VStack(spacing: 10) {
                        Feature(symbol: "wrench.and.screwdriver.fill", tint: Color.brand, title: "Service and fuel", text: "Maintenance logs, fuel, and service reminders.")
                        Feature(symbol: "engine.combustion.fill", tint: .purple, title: "Live engine data", text: "Check-engine codes and live readings with an OBD2 dongle.")
                        Feature(symbol: "point.topleft.down.to.point.bottomright.curvepath.fill", tint: .teal, title: "Every drive logged", text: "Each trip recorded, with its route and speed.")
                        Feature(symbol: "person.3.fill", tint: .green, title: "Family map and safety", text: "See each other on the map, arrival alerts, and SOS.")
                    }
                    .padding(.horizontal, 16)
                    VStack(spacing: 12) {
                        Button {
                            showStart = true
                        } label: {
                            HStack(spacing: 8) {
                                Text("Get started")
                                Image(systemName: "arrow.right")
                            }
                            .font(.rounded(18, .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color.brand.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(PressableStyle())
                        Button {
                            showCode = true
                        } label: {
                            Label("Have an invite code?", systemImage: "person.badge.plus")
                                .font(.rounded(16, .semibold))
                                .foregroundStyle(Color.navy)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                        }
                        .buttonStyle(PressableStyle())
                        Button("Try the demo") { app.startDemo() }
                            .font(.rounded(17, .semibold))
                            .foregroundStyle(Color.brand)
                            .padding(.top, 2)
                        Text("Got an invite link? Just tap it.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Use my own server") { showConnect = true }
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 20)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(
                LinearGradient(colors: [Color(red: 0.99, green: 0.97, blue: 0.95), Color(red: 0.93, green: 0.96, blue: 1.0)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            )
            .environment(\.colorScheme, .light)
            .navigationDestination(isPresented: $showConnect) { ConnectView() }
            .sheet(isPresented: $showStart) { StartFamilyView().presentationDetents([.medium, .large]) }
            .sheet(isPresented: $showCode) { JoinCodeView().presentationDetents([.medium, .large]) }
        }
    }

    private func badge(_ symbol: String, _ text: String, _ tint: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.rounded(13, .semibold))
            .labelStyle(BadgeLabel(tint: tint))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.white, in: Capsule())
            .overlay(Capsule().stroke(Color.black.opacity(0.1), lineWidth: 1))
    }

    private struct BadgeLabel: LabelStyle {
        let tint: Color
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 5) { configuration.icon.foregroundStyle(tint); configuration.title }
        }
    }
}

private struct Feature: View {
    let symbol: String
    let tint: Color
    let title: String
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.rounded(18, .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(16, .semibold))
                Text(text).font(.rounded(13)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
    }
}

/// "Get started": your name and your family's group.
struct StartFamilyView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var group = "Family"
    @State private var working = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your name", text: $name)
                        .textContentType(.name)
                        .focused($focused)
                } header: {
                    Text("What's your name?")
                } footer: {
                    Text("This is what your family sees next to you on the map.")
                }
                Section {
                    TextField("Group name", text: $group)
                } header: {
                    Text("Name your group")
                } footer: {
                    Text("You can invite people next, or later from the map. Make more groups any time, like Work or Friends.")
                }
            }
            .navigationTitle("Get started")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Next") {
                        working = true
                        app.cloud.myName = name.trimmingCharacters(in: .whitespaces)
                        app.startOnPhone()
                        let groupName = group
                        let yourName = name
                        Task { try? await app.startFamily(named: groupName, yourName: yourName) }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || working)
                }
            }
            .onAppear { focused = true }
        }
    }
}

/// Join with the 8-character code someone sent (no server needed).
struct JoinCodeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var working = false
    @State private var error: String?
    @FocusState private var focused: Bool
    /// Joining from the map: say that nothing of yours goes away.
    var keepsEverything = false
    /// Their family runs its own server: its address goes with the code.
    @State private var usesServer = !CloudFamily.isEntitled
    @State private var server = ""

    var body: some View {
        VStack(spacing: 16) {
            Text(keepsEverything ? "Join a group" : "Enter your invite code").font(.title2.bold()).padding(.top, 24)
            Text(keepsEverything
                 ? "Enter the 8 letters and numbers from the invite, like ABCD-2345. Or just tap the invite link they sent. Your garage and drives stay."
                 : "It's the 8 letters and numbers in the invite you were sent, like ABCD-2345.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            TextField("ABCD-2345", text: $code)
                .font(.system(size: 28, weight: .bold, design: .monospaced))
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($focused)
                .padding(14)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .onChange(of: code) { _, new in
                    let clean = String(new.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(8))
                    let shown = clean.count > 4 ? clean.prefix(4) + "-" + clean.dropFirst(4) : Substring(clean)
                    if String(shown) != new { code = String(shown) }
                }
            if usesServer {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Their server").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    TextField("garage.example.com", text: $server)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Text("The web address of their GarageTracker server. Ask whoever sent the invite.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Button("Their family uses its own server") { withAnimation { usesServer = true } }
                    .font(.footnote.weight(.semibold))
            }
            if let error {
                Text(error).font(.footnote.weight(.semibold)).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            Button {
                join()
            } label: {
                Group {
                    if working { ProgressView().tint(.white) } else { Text("Join").font(.headline) }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(code.filter { $0 != "-" }.count != 8 || working || (usesServer && server.trimmingCharacters(in: .whitespaces).isEmpty))
            Spacer()
        }
        .padding(.horizontal, 22)
        .onAppear {
            focused = true
            if server.isEmpty, let host = app.serverURL?.host() { server = host }
        }
    }

    private func join() {
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                if usesServer {
                    try await app.joinServer(code: code, server: server)
                } else {
                    try await app.joinWithCode(code)
                }
                dismiss()
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
