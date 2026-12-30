import SwiftUI

/// "Who can see this": pick the people who can see one vehicle and help keep
/// it maintained. Everyone else never sees it.
struct VehicleSharingSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let car: Car

    @State private var people: [AppModel.VehicleViewer] = []
    @State private var loading = true
    @State private var busy: String?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        CarThumb(car: car)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(car.title).font(.rounded(17, .bold))
                            Text(car.sharedWith.isEmpty ? "Only you can see it" : "Shared with \(car.sharedWith.count) \(car.sharedWith.count == 1 ? "person" : "people")")
                                .font(.rounded(13)).foregroundStyle(.secondary)
                        }
                    }
                    .listRowBackground(Color.clear)
                }

                Section {
                    if loading {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if people.isEmpty {
                        Text(problem == nil ? "No one else is in your family yet. Invite someone first, then share it with them here." : "")
                            .font(.rounded(14)).foregroundStyle(.secondary)
                    } else {
                        ForEach(people) { person in
                            row(person)
                        }
                    }
                } header: {
                    Text("Who can see this")
                } footer: {
                    Text("The people you turn on see this vehicle in their garage and can log services, fill-ups and charges for it, so you can keep it maintained together. Only you can change its details or delete it. Receipts and document photos stay on your phone.")
                }

                if let problem {
                    Section {
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .font(.rounded(13, .semibold))
                            .foregroundStyle(Color.red)
                    }
                }
            }
            .navigationTitle("Who can see this")
            .navigationBarTitleDisplayMode(.inline)
            .fontDesign(.rounded)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task { await load() }
        }
    }

    private func row(_ person: AppModel.VehicleViewer) -> some View {
        HStack(spacing: 12) {
            PersonAvatar(driver: driver(for: person), size: 40, ring: .clear)
            Text(person.name).font(.rounded(16, .semibold))
            Spacer()
            if busy == person.id {
                ProgressView()
            } else {
                Toggle("", isOn: Binding(get: { person.on }, set: { on in Task { await set(person, on: on) } }))
                    .labelsHidden()
                    .tint(Color.brand)
                    .disabled(busy != nil)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(person.on ? "Can see it" : "Can't see it")
    }

    /// Their face or map look, when they're on the family map.
    private func driver(for person: AppModel.VehicleViewer) -> Driver {
        let number = Int(person.id) ?? CloudFamily.number(person.id)
        if let live = app.live.people.first(where: { $0.driver.userId == number }) { return live.driver }
        return Driver(userId: number, name: person.name, avatarUrl: nil, markerColor: nil, seenAt: nil)
    }

    private func load() async {
        loading = true
        do {
            people = try await app.vehicleViewers(car)
            problem = nil
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Couldn't load your family. Try again in a moment."
        }
        loading = false
    }

    private func set(_ person: AppModel.VehicleViewer, on: Bool) async {
        busy = person.id
        defer { busy = nil }
        do {
            try await app.setVehicleViewer(car, person, on: on)
            if let i = people.firstIndex(where: { $0.id == person.id }) { people[i].on = on }
            problem = nil
            Haptics.tap()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Couldn't change that right now. Try again in a moment."
        }
    }

    /// First names of the people it's shared with, when known.
    static func names(for car: Car, app: AppModel) -> [String] {
        guard app.usesCloud else { return [] }
        let all = Dictionary(app.cloud.otherMembers().map { ($0.user, $0.name) }, uniquingKeysWith: { a, _ in a })
        return car.sharedWith.compactMap { all[$0] }.map { $0.split(separator: " ").first.map(String.init) ?? $0 }
    }
}

/// The same switches, inside the edit vehicle screen next to "Whose is it?".
/// Changes take effect right away (Save isn't needed).
struct VehicleViewersList: View {
    @Environment(AppModel.self) private var app
    let car: Car

    @State private var people: [AppModel.VehicleViewer] = []
    @State private var loading = true
    @State private var busy: String?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Who can see this").font(.rounded(17, .semibold))
                Text("They see it in their garage and can log services, fill-ups and charges. Only you can change or delete it.")
                    .font(.rounded(13)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if loading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if people.isEmpty {
                Label(problem == nil ? "Only you. Invite someone to your family to share it with them." : "Only you for now.",
                      systemImage: "lock.fill")
                    .font(.rounded(14)).foregroundStyle(.secondary)
            } else {
                ForEach(people) { person in
                    HStack(spacing: 12) {
                        PersonAvatar(driver: driver(for: person), size: 38, ring: .clear)
                        Text(person.name).font(.rounded(16, .semibold))
                        Spacer()
                        if busy == person.id {
                            ProgressView()
                        } else {
                            Toggle("", isOn: Binding(get: { person.on }, set: { on in Task { await set(person, on: on) } }))
                                .labelsHidden()
                                .tint(Color.brand)
                                .disabled(busy != nil)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(person.on ? "Can see it" : "Can't see it")
                }
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.rounded(13, .semibold))
                    .foregroundStyle(Color.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task {
            do {
                people = try await app.vehicleViewers(car)
            } catch {
                problem = (error as? LocalizedError)?.errorDescription ?? "Couldn't load your family. Try again in a moment."
            }
            loading = false
        }
    }

    private func driver(for person: AppModel.VehicleViewer) -> Driver {
        let number = Int(person.id) ?? CloudFamily.number(person.id)
        if let live = app.live.people.first(where: { $0.driver.userId == number }) { return live.driver }
        return Driver(userId: number, name: person.name, avatarUrl: nil, markerColor: nil, seenAt: nil)
    }

    private func set(_ person: AppModel.VehicleViewer, on: Bool) async {
        busy = person.id
        defer { busy = nil }
        do {
            try await app.setVehicleViewer(car, person, on: on)
            if let i = people.firstIndex(where: { $0.id == person.id }) { people[i].on = on }
            problem = nil
            Haptics.tap()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Couldn't change that right now. Try again in a moment."
        }
    }
}
