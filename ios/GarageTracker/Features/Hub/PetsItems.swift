import MapKit
import PhotosUI
import UserNotifications
import SwiftUI

// Adding and looking after pets (details, daily routines with reminders,
// missing / found) and items (keys, bags, bikes) with a GPS tracker, a
// Bluetooth key finder, or a spot marked by hand.

// MARK: - Add a pet

struct AddPetFlow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var pet = Pet(id: 0, name: "", kind: "")
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: Data?
    @State private var weight = ""
    @State private var hasBirthday = false
    @State private var birthday = Date()
    @State private var routines: [Suggested] = []
    @State private var working = false
    @State private var error: String?

    struct Suggested: Identifiable, Hashable {
        let id = UUID()
        var title: String
        var minute: Int
        var on: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Add a pet") { dismiss() }
            ProgressView(value: Double(step + 1), total: 5)
                .tint(Color.brand)
                .padding(.horizontal, 16)
                .padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch step {
                    case 0: kindStep
                    case 1: nameStep
                    case 2: photoStep
                    case 3: detailsStep
                    default: routinesStep
                    }
                    if let error { Text(error).foregroundStyle(.red).font(.footnote) }
                }
                .padding(16)
            }
            if step > 0 {
                HStack(spacing: 12) {
                    Button("Back") { withAnimation { step -= 1 } }
                        .buttonStyle(.pill(.soft))
                        .frame(width: 110)
                    Button(action: next) {
                        if working { ProgressView().tint(Color.onStrong) } else { Text(step == 4 ? "Save" : "Next") }
                    }
                    .buttonStyle(.pill(.strong))
                    .disabled((step == 1 && pet.name.trimmingCharacters(in: .whitespaces).isEmpty) || working)
                }
                .padding(16)
            }
        }
        .background(Color.hubBackground)
        .onChange(of: photoItem) { _, item in
            Task { photo = try? await item?.loadTransferable(type: Data.self) }
        }
    }

    private var kindStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What kind of pet?").font(.hubTitle)
            ForEach([("dog", "Dog", "🐶"), ("cat", "Cat", "🐱"), ("other", "Something else", "🐾")], id: \.0) { kind, title, emoji in
                Button {
                    pet.kind = kind
                    routines = Self.suggestions(for: kind)
                    withAnimation { step = 1 }
                } label: {
                    HStack(spacing: 10) {
                        Text(emoji).font(.rounded(28))
                            .frame(width: 46, height: 46)
                            .background(Color.chip, in: Circle())
                        Text(title).font(.rounded(16, .bold))
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .card(padding: 12, radius: 22)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What's their name?").font(.hubTitle)
            TextField("Name", text: $pet.name)
                .font(.rounded(18, .semibold))
                .padding(13)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .submitLabel(.next)
                .onSubmit(next)
        }
    }

    private var photoStep: some View {
        VStack(spacing: 14) {
            Text("Add a photo of \(pet.name)").font(.hubTitle).frame(maxWidth: .infinity, alignment: .leading)
            Text("It helps if they ever go missing.").font(.rounded(13)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            PhotosPicker(selection: $photoItem, matching: .images) {
                Group {
                    if let photo, let image = UIImage(data: photo) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        ZStack {
                            Circle().fill(Color.chip)
                            VStack(spacing: 8) {
                                Image(systemName: "camera.fill").font(.rounded(28))
                                Text("Choose a photo").font(.rounded(12, .semibold))
                            }
                            .foregroundStyle(Color.brand)
                        }
                    }
                }
                .frame(width: 164, height: 164)
                .clipShape(Circle())
            }
            if !(app.isConnected || app.isDemo) {
                Text("Photos stay on this phone.")
                    .font(.rounded(11)).foregroundStyle(.secondary)
            }
        }
    }

    private var detailsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: pet.kind == "cat" ? "cat.fill" : pet.kind == "dog" ? "dog.fill" : "pawprint.fill")
                    .font(.rounded(30, .semibold))
                    .foregroundStyle(Color.brand)
                    .frame(width: 66, height: 66)
                    .background(Color.brand.opacity(0.13), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("A few details").font(.rounded(22, .bold))
                    Text("All optional. Helps identify \(pet.name.isEmpty ? "your pet" : pet.name) if they ever go missing.")
                        .font(.rounded(13)).foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            VStack(alignment: .leading, spacing: 0) {
                detailField("pawprint.fill", "Breed", text: $pet.breed, prompt: pet.kind == "cat" ? "Like Tabby" : "Like Golden Retriever")
                Divider().padding(.vertical, 12)
                detailField("paintpalette.fill", "Color and markings", text: $pet.color, prompt: "Like brown with a white chest")
                Divider().padding(.vertical, 12)
                detailField("tag.fill", "Collar or tag", text: $pet.description, prompt: "Like red collar, bone-shaped tag")
                Divider().padding(.vertical, 12)
                detailField("scalemass.fill", Format.usesMiles ? "Weight (lb)" : "Weight (kg)", text: $weight, prompt: "Enter weight",
                            unit: Format.usesMiles ? "lb" : "kg", keyboard: .decimalPad)
            }
            .padding(16)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                Text("Boy or girl").font(.rounded(14, .semibold))
                Picker("Boy or girl", selection: $pet.sex) {
                    Text("Not set").tag("")
                    Text("Boy").tag("male")
                    Text("Girl").tag("female")
                }
                .pickerStyle(.segmented)
            }

            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "gift.fill")
                        .font(.rounded(15, .semibold))
                        .foregroundStyle(Color.brand)
                        .frame(width: 34, height: 34)
                        .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Birthday").font(.rounded(15, .semibold))
                        Text(hasBirthday ? birthday.formatted(date: .long, time: .omitted) : "Set date of birth")
                            .font(.rounded(12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Birthday", isOn: $hasBirthday.animation()).labelsHidden().tint(Color.brand)
                }
                if hasBirthday {
                    DatePicker("Birthday", selection: $birthday, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.compact)
                        .font(.rounded(14))
                }
            }
            .padding(14)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func detailField(_ symbol: String, _ label: String, text: Binding<String>, prompt: String,
                             unit: String? = nil, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(label, systemImage: symbol)
                .font(.rounded(14, .semibold))
                .labelStyle(DetailLabelStyle())
            HStack {
                TextField(prompt, text: text)
                    .font(.rounded(15))
                    .keyboardType(keyboard)
                if let unit { Text(unit).font(.rounded(14)).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.15), lineWidth: 1))
        }
    }

    private struct DetailLabelStyle: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 8) {
                configuration.icon.foregroundStyle(Color.brand).font(.rounded(13, .semibold))
                configuration.title
            }
        }
    }

    private var routinesStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Daily routines").font(.hubTitle)
            Text("Get a reminder for walks and meals. Turn off any you don't want, and change times later.")
                .font(.rounded(13)).foregroundStyle(.secondary)
            ForEach($routines) { $routine in
                HStack(spacing: 12) {
                    Toggle(isOn: $routine.on) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(routine.title).font(.rounded(14, .bold))
                            DatePicker("Time", selection: Binding(
                                get: { Weekdays.date(routine.minute) },
                                set: { routine.minute = Weekdays.minute($0) }
                            ), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        }
                    }
                }
                .card(padding: 14, radius: 22)
            }
        }
    }

    private func field(_ label: String, text: Binding<String>, prompt: String, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.rounded(11, .semibold)).foregroundStyle(.secondary)
            TextField(prompt, text: text)
                .font(.rounded(14))
                .keyboardType(keyboard)
                .padding(11)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    static func suggestions(for kind: String) -> [Suggested] {
        switch kind {
        case "dog":
            return [
                Suggested(title: "Morning walk", minute: 7 * 60, on: true),
                Suggested(title: "Breakfast", minute: 8 * 60, on: true),
                Suggested(title: "Evening walk", minute: 18 * 60, on: true),
                Suggested(title: "Dinner", minute: 18 * 60 + 30, on: true),
            ]
        case "cat":
            return [
                Suggested(title: "Breakfast", minute: 7 * 60 + 30, on: true),
                Suggested(title: "Dinner", minute: 18 * 60, on: true),
                Suggested(title: "Clean the litter box", minute: 20 * 60, on: false),
            ]
        default:
            return [
                Suggested(title: "Feeding", minute: 8 * 60, on: true),
                Suggested(title: "Fresh water", minute: 18 * 60, on: false),
            ]
        }
    }

    private func next() {
        error = nil
        if step < 4 {
            if step == 1 && pet.name.trimmingCharacters(in: .whitespaces).isEmpty { return }
            withAnimation { step += 1 }
            return
        }
        working = true
        Task {
            defer { working = false }
            do {
                var draft = pet
                draft.name = draft.name.trimmingCharacters(in: .whitespaces)
                if let number = Double(weight.replacingOccurrences(of: ",", with: ".")) {
                    draft.weightKg = Format.usesMiles ? number * 0.453592 : number
                }
                if hasBirthday {
                    let f = DateFormatter()
                    f.dateFormat = "yyyy-MM-dd"
                    draft.birthday = f.string(from: birthday)
                }
                let saved = try await app.savePet(draft, isNew: true, photo: photo)
                for routine in routines where routine.on {
                    try await app.saveRoutine(
                        PetRoutine(id: 0, petId: saved.id, title: routine.title, minute: routine.minute, days: "1111111", notes: "", enabled: true),
                        isNew: true
                    )
                }
                PetReminders.schedule(app: app)
                dismiss()
            } catch {
                self.error = errorText(error)
            }
        }
    }
}

/// Without a server, routine reminders are local notifications on this phone.
enum PetReminders {
    @MainActor
    static func schedule(app: AppModel) {
        guard !app.isConnected, !app.isDemo else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("pet-") }
            center.removePendingNotificationRequests(withIdentifiers: old)
            for pet in app.pets {
                for routine in await app.routines(for: pet) where routine.enabled {
                    for (i, on) in routine.days.enumerated() where on == "1" {
                        var when = DateComponents()
                        when.hour = routine.minute / 60
                        when.minute = routine.minute % 60
                        when.weekday = (i + 1) % 7 + 1 // Monday first → Calendar weekday
                        let content = UNMutableNotificationContent()
                        content.title = "\(pet.name): \(routine.title)"
                        content.body = routine.notes.isEmpty ? "Time for \(pet.name)'s \(routine.title.lowercased())." : routine.notes
                        content.sound = .default
                        let request = UNNotificationRequest(
                            identifier: "pet-\(routine.id)-\(i)",
                            content: content,
                            trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
                        )
                        try? await center.add(request)
                    }
                }
            }
        }
    }
}

// MARK: - A pet

struct PetDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var pet: Pet
    @State private var routines: [PetRoutine] = []
    @State private var editing: PetRoutine?
    @State private var newRoutine = false
    @State private var confirmDelete = false
    @State private var confirmLost = false
    @State private var editingPet = false
    @State private var lostAddress: String?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 8) {
                        // Our own top bar, so nothing can slide under a navigation bar.
                        HStack {
                            Spacer()
                            Button("Done") { dismiss() }
                                .font(.rounded(16, .semibold))
                                .padding(.horizontal, 16).frame(height: 36)
                                .background(Color.card, in: Capsule())
                                .buttonStyle(.plain)
                        }
                        PetAvatar(pet: pet, size: 120)
                            .shadow(color: Color.brand.opacity(0.3), radius: 14, y: 6)
                        Text(pet.name).font(.rounded(28, .bold))
                        Text(subtitle).font(.rounded(13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(.top, 6)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section {
                    if let since = pet.lostSince {
                        lostBanner(since)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                        Button {
                            setLost(false)
                        } label: {
                            Label("\(pet.name) is home safe", systemImage: "checkmark.circle.fill")
                                .font(.rounded(15, .semibold))
                                .foregroundStyle(Color.brand)
                        }
                    } else {
                        Button {
                            confirmLost = true
                        } label: {
                            Label("Report \(pet.name) missing", systemImage: "exclamationmark.triangle.fill")
                                .font(.rounded(16, .semibold))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 18).padding(.vertical, 15)
                                .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.red.opacity(0.35), lineWidth: 1.5))
                                .shadow(color: .red.opacity(0.15), radius: 10, y: 3)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }

                Section {
                    detail("pawprint.fill", "Kind", pet.kind.capitalized)
                    if !pet.breed.isEmpty { detail("tag.fill", "Breed", pet.breed) }
                    if !pet.color.isEmpty { detail("paintpalette.fill", "Color", pet.color) }
                    if !pet.description.isEmpty { detail("tag.fill", "Collar or tag", pet.description, tint: .red) }
                    if let kg = pet.weightKg {
                        detail("scalemass.fill", "Weight", Format.usesMiles ? "\(Int((kg / 0.453592).rounded())) lb" : String(format: "%.1f kg", kg))
                    }
                    if !pet.sex.isEmpty { detail("heart.fill", "Boy or girl", pet.sex == "male" ? "Boy" : "Girl") }
                    if let birthday = pet.birthday { detail("gift.fill", "Birthday", birthday) }
                } header: {
                    Text("Pet details").font(.rounded(19, .bold)).foregroundStyle(.primary).textCase(nil)
                }

                Section {
                    if routines.isEmpty {
                        Text("No routines yet. Add walks or meals to get a reminder.")
                            .font(.rounded(13)).foregroundStyle(.secondary)
                    }
                    ForEach(routines) { routine in
                        routineRow(routine)
                            .contentShape(Rectangle())
                            .onTapGesture { editing = routine }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    delete(routine)
                                } label: { Label("Delete", systemImage: "trash.fill") }
                                Button {
                                    editing = routine
                                } label: { Label("Edit", systemImage: "pencil") }
                                .tint(Color.brand)
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    toggle(routine)
                                } label: {
                                    Label(routine.enabled ? "Mute" : "Remind", systemImage: routine.enabled ? "bell.slash.fill" : "bell.fill")
                                }
                                .tint(.gray)
                            }
                    }
                } header: {
                    HStack {
                        Text("Routines").font(.rounded(19, .bold)).foregroundStyle(.primary)
                        Spacer()
                        Button {
                            newRoutine = true
                        } label: {
                            Label("Add", systemImage: "plus").font(.rounded(13, .semibold)).textCase(nil)
                        }
                    }
                } footer: {
                    if !routines.isEmpty { Text("Swipe a routine to edit or delete it. Tap the bell to turn its reminder on or off.") }
                }

                if let error {
                    Section { Text(error).foregroundStyle(.red).font(.footnote) }
                }

                Section {
                    VStack(spacing: 12) {
                        Button { editingPet = true } label: {
                            Label("Edit \(pet.name)", systemImage: "pencil")
                                .font(.rounded(16, .semibold))
                                .foregroundStyle(Color.brandDeep)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(Color.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.brand.opacity(0.3), lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                        Button { confirmDelete = true } label: {
                            Label("Remove \(pet.name) from family", systemImage: "trash")
                                .font(.rounded(16, .semibold))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.red.opacity(0.3), lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 12, for: .scrollContent)
            .background(Color.hubBackground)
            .fontDesign(.rounded)
            .toolbar(.hidden, for: .navigationBar)
            .task {
                routines = await app.routines(for: pet)
                if let lat = pet.lostLatitude, let lon = pet.lostLongitude {
                    lostAddress = await SafetyCenter.addressLine(for: CLLocation(latitude: lat, longitude: lon))
                }
            }
            .sheet(item: $editing, onDismiss: reload) { routine in
                RoutineEditView(routine: routine, isNew: false)
            }
            .sheet(isPresented: $editingPet) {
                PetEditView(pet: pet) { saved in pet = saved }
            }
            .sheet(isPresented: $newRoutine, onDismiss: reload) {
                RoutineEditView(routine: PetRoutine(id: 0, petId: pet.id, title: "", minute: 12 * 60, days: "1111111", notes: "", enabled: true), isNew: true)
            }
            .confirmationDialog("Is \(pet.name) missing?", isPresented: $confirmLost, titleVisibility: .visible) {
                Button("Yes, tell my family", role: .destructive) { setLost(true) }
            } message: {
                Text("Everyone in your family gets an alert with where you are now, so they can help look.")
            }
            .confirmationDialog("Remove \(pet.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    Task {
                        do {
                            try await app.deletePet(pet)
                            dismiss()
                        } catch { self.error = errorText(error) }
                    }
                }
            }
        }
    }

    private var subtitle: String {
        var parts = [pet.kind.capitalized]
        if !pet.breed.isEmpty { parts.append(pet.breed) }
        parts.append("Family pet")
        if !pet.description.isEmpty { parts.append("Tag on collar") }
        return parts.joined(separator: " · ")
    }

    private func lostBanner(_ since: Date) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").font(.rounded(22, .bold))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(pet.name) is reported missing").font(.rounded(16, .bold))
                Text([lostAddress.map { "Last seen near \($0)" }, since.formatted(.relative(presentation: .named))]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.rounded(12))
                    .opacity(0.9)
            }
            Spacer(minLength: 4)
            ShareLink(item: "\(pet.name) (\(pet.kind)\(pet.breed.isEmpty ? "" : ", \(pet.breed)")) is missing\(lostAddress.map { ", last seen near \($0)" } ?? ""). Please let us know if you see them!") {
                Label("Share", systemImage: "square.and.arrow.up")
                    .font(.rounded(12, .bold))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(.white.opacity(0.22), in: Capsule())
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(LinearGradient(colors: [Color(red: 0.94, green: 0.3, blue: 0.3), Color(red: 0.86, green: 0.2, blue: 0.22)], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func routineRow(_ routine: PetRoutine) -> some View {
        HStack(spacing: 12) {
            Image(systemName: Self.symbol(for: routine.title))
                .font(.rounded(15, .semibold))
                .foregroundStyle(Color.brand)
                .frame(width: 34, height: 34)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(routine.title).font(.rounded(15, .semibold))
                Text("\(Weekdays.clock(routine.minute)) · \(Weekdays.describe(routine.days))")
                    .font(.rounded(12)).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                toggle(routine)
            } label: {
                Image(systemName: routine.enabled ? "bell.fill" : "bell.slash")
                    .font(.rounded(16, .semibold))
                    .foregroundStyle(routine.enabled ? Color.brand : .secondary)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(routine.enabled ? "Turn off reminder" : "Turn on reminder")
        }
    }

    static func symbol(for title: String) -> String {
        let t = title.lowercased()
        if t.contains("walk") { return "figure.walk" }
        if t.contains("breakfast") || t.contains("dinner") || t.contains("lunch") || t.contains("meal") || t.contains("feed") || t.contains("food") { return "fork.knife" }
        if t.contains("water") { return "drop.fill" }
        if t.contains("med") || t.contains("pill") { return "pills.fill" }
        if t.contains("groom") || t.contains("bath") { return "bathtub.fill" }
        if t.contains("vet") { return "cross.case.fill" }
        if t.contains("play") { return "tennisball.fill" }
        return "bell.fill"
    }

    private func delete(_ routine: PetRoutine) {
        withAnimation { routines.removeAll { $0.id == routine.id } }
        Task {
            do {
                try await app.deleteRoutine(routine)
                PetReminders.schedule(app: app)
            } catch {
                self.error = errorText(error)
                routines = await app.routines(for: pet)
            }
        }
    }

    private func toggle(_ routine: PetRoutine) {
        var changed = routine
        changed.enabled.toggle()
        if let i = routines.firstIndex(where: { $0.id == routine.id }) { routines[i] = changed }
        Task {
            do {
                try await app.saveRoutine(changed, isNew: false)
                PetReminders.schedule(app: app)
            } catch { self.error = errorText(error) }
        }
    }

    private func detail(_ symbol: String, _ label: String, _ value: String, tint: Color = .brand) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.rounded(14, .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.12), in: Circle())
            Text(label).font(.rounded(15))
            Spacer()
            Text(value).font(.rounded(15)).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 2)
    }

    private func reload() {
        Task {
            routines = await app.routines(for: pet)
            PetReminders.schedule(app: app)
        }
    }

    private func setLost(_ lost: Bool) {
        Task {
            do {
                try await app.setPetLost(pet, lost: lost)
                if let fresh = app.pets.first(where: { $0.id == pet.id }) { pet = fresh }
            } catch { self.error = errorText(error) }
        }
    }
}

/// Change a pet's photo, name and details.
struct PetEditView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var pet: Pet
    var saved: (Pet) -> Void = { _ in }
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: Data?
    @State private var weight = ""
    @State private var hasBirthday = false
    @State private var birthday = Date()
    @State private var working = false
    @State private var error: String?

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        VStack(spacing: 8) {
                            Group {
                                if let photo, let image = UIImage(data: photo) {
                                    Image(uiImage: image).resizable().scaledToFill()
                                        .frame(width: 110, height: 110).clipShape(Circle())
                                } else {
                                    PetAvatar(pet: pet, size: 110)
                                }
                            }
                            Text("Change photo").font(.rounded(14, .semibold)).foregroundStyle(Color.brand)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                }
                Section("Name") {
                    TextField("Name", text: $pet.name)
                    Picker("Kind", selection: $pet.kind) {
                        Text("Dog").tag("dog")
                        Text("Cat").tag("cat")
                        Text("Something else").tag("other")
                    }
                }
                Section("Details") {
                    TextField("Breed", text: $pet.breed)
                    TextField("Color and markings", text: $pet.color)
                    TextField("Collar or tag", text: $pet.description)
                    HStack {
                        TextField(Format.usesMiles ? "Weight" : "Weight", text: $weight).keyboardType(.decimalPad)
                        Text(Format.usesMiles ? "lb" : "kg").foregroundStyle(.secondary)
                    }
                    Picker("Boy or girl", selection: $pet.sex) {
                        Text("Not set").tag("")
                        Text("Boy").tag("male")
                        Text("Girl").tag("female")
                    }
                    Toggle("Birthday", isOn: $hasBirthday.animation())
                    if hasBirthday {
                        DatePicker("Born", selection: $birthday, in: ...Date(), displayedComponents: .date)
                    }
                }
                if let error { Section { Text(error).foregroundStyle(.red).font(.footnote) } }
            }
            .settingsLook()
            .navigationTitle("Edit \(pet.name.isEmpty ? "pet" : pet.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(working || pet.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let kg = pet.weightKg {
                    weight = Format.usesMiles ? String(Int((kg / 0.453592).rounded())) : String(format: "%.1f", kg)
                }
                if let day = pet.birthday, let date = Self.dayFormat.date(from: day) {
                    hasBirthday = true
                    birthday = date
                }
            }
            .onChange(of: photoItem) { _, item in
                Task { photo = try? await item?.loadTransferable(type: Data.self) }
            }
        }
    }

    private func save() {
        working = true
        Task {
            defer { working = false }
            var draft = pet
            draft.name = draft.name.trimmingCharacters(in: .whitespaces)
            if let number = Double(weight.replacingOccurrences(of: ",", with: ".")) {
                draft.weightKg = Format.usesMiles ? number * 0.453592 : number
            } else if weight.isEmpty {
                draft.weightKg = nil
            }
            draft.birthday = hasBirthday ? Self.dayFormat.string(from: birthday) : nil
            do {
                let result = try await app.savePet(draft, isNew: false, photo: photo)
                saved(result)
                dismiss()
            } catch {
                self.error = errorText(error)
            }
        }
    }
}

struct RoutineEditView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var routine: PetRoutine
    let isNew: Bool
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledField("What", prompt: "Like Evening walk", text: $routine.title)
                    DatePicker("Time", selection: Binding(
                        get: { Weekdays.date(routine.minute) },
                        set: { routine.minute = Weekdays.minute($0) }
                    ), displayedComponents: .hourAndMinute)
                    DaysPicker(days: $routine.days)
                    LabeledField("Notes", prompt: "Optional, like 1 cup of food", text: $routine.notes)
                    Toggle("Remind me", isOn: $routine.enabled)
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
                if !isNew {
                    Section {
                        Button("Delete this routine", role: .destructive) {
                            Task {
                                do {
                                    try await app.deleteRoutine(routine)
                                    dismiss()
                                } catch { self.error = errorText(error) }
                            }
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "New routine" : routine.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            do {
                                try await app.saveRoutine(routine, isNew: isNew)
                                dismiss()
                            } catch { self.error = errorText(error) }
                        }
                    }
                    .disabled(routine.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - Add an item

struct AddItemFlow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = "keys"
    @State private var working = false
    @State private var error: String?
    @State private var saved: TrackedItem?

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Add an item") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let saved {
                        TrackItemChooser(item: saved) { dismiss() }
                    } else {
                        Text("What is it?").font(.hubTitle)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            ForEach(TrackedItem.icons, id: \.self) { option in
                                Button {
                                    icon = option
                                    if name.isEmpty || TrackedItem.icons.map(TrackedItem.label(for:)).contains(name) {
                                        name = option == "other" ? "" : TrackedItem.label(for: option)
                                    }
                                } label: {
                                    VStack(spacing: 6) {
                                        Image(systemName: TrackedItem.symbol(for: option))
                                            .font(.rounded(20, .semibold))
                                            .frame(width: 48, height: 48)
                                            .foregroundStyle(icon == option ? .white : Color.brandDeep)
                                            .background(icon == option ? Color.brandDeep : Color.brandDeep.opacity(0.14), in: Circle())
                                        Text(TrackedItem.label(for: option)).font(.rounded(11, .semibold))
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Name").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                            TextField("Like Truck keys", text: $name)
                                .font(.rounded(16, .semibold))
                                .padding(13)
                                .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        if let error { Text(error).foregroundStyle(.red).font(.footnote) }
                        Button(action: save) {
                            if working { ProgressView().tint(Color.onStrong) } else { Text("Next") }
                        }
                        .buttonStyle(.pill(.strong))
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || working)
                        AirTagNote()
                    }
                }
                .padding(16)
            }
        }
        .background(Color.hubBackground)
    }

    private func save() {
        working = true
        Task {
            defer { working = false }
            do {
                saved = try await app.saveItem(TrackedItem(id: 0, name: name.trimmingCharacters(in: .whitespaces), icon: icon), isNew: true)
            } catch { self.error = errorText(error) }
        }
    }
}

/// Why AirTag and Tile aren't in the list.
struct AirTagNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("What about AirTag or Tile?", systemImage: "questionmark.circle.fill").font(.rounded(13, .bold))
            Text("Apple and Tile keep those to their own apps, so no other app can see them. GarageTracker works with GPS trackers (any that speak the Traccar/OsmAnd format) and with cheap Bluetooth key finders, often sold as \"iTag\".")
                .font(.rounded(11))
                .foregroundStyle(.secondary)
        }
        .card()
    }
}

/// How to keep track of an item: GPS tracker, Bluetooth tag, or mark it by hand.
struct TrackItemChooser: View {
    @Environment(AppModel.self) private var app
    let item: TrackedItem
    var done: () -> Void
    @State private var mode: Mode?
    @State private var setup: ItemTrackerSetup?
    @State private var error: String?
    @State private var marked = false
    @AppStorage(FeatureFlag.bluetoothTags.key) private var tagsOn = true

    enum Mode { case gps, tag }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch mode {
            case .gps?: gps
            case .tag?: TagPairing(item: item) { done() }
            case nil: choices
            }
            if let error { Text(error).foregroundStyle(.red).font(.footnote) }
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How will you keep track of it?").font(.hubTitle)
            if app.isConnected || app.isDemo {
                option("GPS tracker", "A small tracker with its own SIM. Its spot updates by itself, anywhere.", "antenna.radiowaves.left.and.right") {
                    mode = .gps
                    Task {
                        do { setup = try await app.itemTracker(item) } catch { self.error = errorText(error) }
                    }
                }
            }
            if tagsOn {
                option("Bluetooth key finder", "Ring it to find it nearby, and get a \"left behind\" alert when you walk away.", "dot.radiowaves.left.and.right") {
                    mode = .tag
                }
            }
            option(marked ? "Marked here" : "Just mark where it is", "Save this spot now. Handy for where you parked the bike.", marked ? "checkmark.circle.fill" : "mappin.and.ellipse") {
                Task {
                    guard let spot = await app.safety.currentLocation() else {
                        error = "Couldn't get your location."
                        return
                    }
                    do {
                        try await app.markItem(item, at: spot.coordinate)
                        marked = true
                    } catch { self.error = errorText(error) }
                }
            }
            Button("Done", action: done).buttonStyle(.pill(.strong)).padding(.top, 6)
        }
    }

    private var gps: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Set up the tracker").font(.hubTitle)
            if let setup {
                Text("In the tracker's app or setup text messages, set it to send to this server, with this ID:")
                    .font(.rounded(13)).foregroundStyle(.secondary)
                copyRow("Server", setup.serverUrl)
                copyRow("Device ID", setup.identifier)
                Text("Most trackers call this \"OsmAnd\" or \"Traccar\" mode. Once it reports, \(item.name) shows on the map.")
                    .font(.rounded(11)).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
            Button("Done", action: done).buttonStyle(.pill(.strong))
        }
    }

    private func copyRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.rounded(11, .semibold)).foregroundStyle(.secondary)
            HStack {
                Text(value).font(.system(.body, design: .monospaced)).textSelection(.enabled).lineLimit(2)
                Spacer()
                Button {
                    UIPasteboard.general.string = value
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .accessibilityLabel("Copy \(label)")
            }
        }
        .card(padding: 14, radius: 18)
    }

    private func option(_ title: String, _ detail: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.rounded(16, .semibold))
                    .foregroundStyle(Color.brand)
                    .frame(width: 41, height: 41)
                    .background(Color.brand.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.rounded(14, .bold))
                    Text(detail).font(.rounded(11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .card(padding: 14, radius: 22)
        }
        .buttonStyle(.plain)
    }
}

/// Find a nearby Bluetooth key finder and link it to an item.
struct TagPairing: View {
    let item: TrackedItem
    var done: () -> Void
    private var tags: TagManager { TagManager.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Find your key finder").font(.hubTitle)
            Text("Press the button on the tag so it wakes up, and hold it near your phone. The closest ones are at the top.")
                .font(.rounded(13)).foregroundStyle(.secondary)
            switch tags.state {
            case .off: Label("Bluetooth is off. Turn it on in Control Center.", systemImage: "exclamationmark.triangle").foregroundStyle(Color.brandDeep)
            case .unauthorized: Label("Bluetooth isn't allowed for GarageTracker. Turn it on in iPhone Settings.", systemImage: "exclamationmark.triangle").foregroundStyle(Color.brandDeep)
            default: EmptyView()
            }
            if tags.found.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Looking…").font(.rounded(12)).foregroundStyle(.secondary)
                }
            }
            ForEach(tags.found) { tag in
                HStack(spacing: 12) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .foregroundStyle(Color.brand)
                        .frame(width: 33, height: 33)
                        .background(Color.brand.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tag.name).font(.rounded(13, .bold))
                        Text(tag.rssi > -60 ? "Very close" : tag.rssi > -75 ? "Close" : "Further away")
                            .font(.rounded(11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Beep") { tags.ring(tag.id) }
                        .buttonStyle(.bordered)
                    Button("Use") {
                        tags.link(itemId: item.id, tag: tag.id)
                        tags.ring(tag.id, on: false)
                        tags.stopScan()
                        done()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .card(padding: 12, radius: 18)
            }
        }
        .onAppear { tags.startScan() }
        .onDisappear { tags.stopScan() }
    }
}

// MARK: - An item

struct ItemDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let item: TrackedItem
    @State private var ringing = false
    @State private var confirmDelete = false
    @State private var showTracking = false
    @State private var askedHelp = false
    @State private var error: String?
    @State private var marked = false
    private var tags: TagManager { TagManager.shared }

    private var current: TrackedItem { app.items.first { $0.id == item.id } ?? item }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    if let spot = current.coordinate {
                        Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 500, longitudinalMeters: 500))) {
                            Annotation(current.name, coordinate: spot) {
                                Image(systemName: current.symbol)
                                    .foregroundStyle(.white)
                                    .frame(width: 33, height: 33)
                                    .background(Color.brandDeep, in: Circle())
                                    .overlay(Circle().stroke(.white, lineWidth: 3))
                            }
                        }
                        .frame(height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .id("\(spot.latitude),\(spot.longitude)")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(current.name).font(.hubTitle)
                        Text(current.seenAt.map { "Last seen \(Format.ago($0))" } ?? "No location yet")
                            .font(.rounded(13)).foregroundStyle(.secondary)
                        if let battery = current.batteryPct {
                            Label("Tracker battery \(Int(battery))%", systemImage: "battery.50percent")
                                .font(.rounded(12)).foregroundStyle(.secondary)
                        }
                        if current.hasTracker {
                            Label("GPS tracker", systemImage: "antenna.radiowaves.left.and.right")
                                .font(.rounded(12)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let tag = tags.tag(for: item.id) {
                        HStack(spacing: 10) {
                            Button {
                                ringing.toggle()
                                tags.ring(tag, on: ringing)
                            } label: {
                                Label(ringing ? "Stop" : "Ring", systemImage: ringing ? "speaker.slash.fill" : "speaker.wave.3.fill")
                            }
                            .buttonStyle(.pill(.brand))
                            Text(tags.inRange.contains(tag) ? "In range" : "Out of range")
                                .font(.rounded(11, .semibold))
                                .foregroundStyle(tags.inRange.contains(tag) ? Color.brand : .secondary)
                                .frame(width: 110)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            Task {
                                guard let spot = await app.safety.currentLocation() else {
                                    error = "Couldn't find where you are. Check that Location is on for GarageTracker."
                                    return
                                }
                                do {
                                    try await app.markItem(item, at: spot.coordinate)
                                    withAnimation { marked = true }
                                    try? await Task.sleep(for: .seconds(3))
                                    withAnimation { marked = false }
                                } catch { self.error = errorText(error) }
                            }
                        } label: {
                            Label(marked ? "Saved" : "It's with me", systemImage: marked ? "checkmark" : "mappin.and.ellipse")
                        }
                        .buttonStyle(.pill(.soft))
                        .accessibilityHint("Saves your current spot as where \(current.name) is")
                        if let spot = current.coordinate {
                            Button {
                                let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: spot))
                                mapItem.name = current.name
                                mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                            } label: {
                                Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            }
                            .buttonStyle(.pill(.soft))
                        }
                    }

                    if app.usesCloud {
                        Button {
                            Task {
                                do {
                                    try await app.askHelpFinding(current)
                                    askedHelp = true
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                } catch { self.error = errorText(error) }
                            }
                        } label: {
                            Label(askedHelp ? "Your family was asked to help" : "I lost it: ask my family to help",
                                  systemImage: askedHelp ? "checkmark.circle.fill" : "person.3.fill")
                        }
                        .buttonStyle(.pill(.danger))
                        .disabled(askedHelp)
                        Text("\(current.name) is only on your phone. Your family hears about it only if you ask for help.")
                            .font(.rounded(11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    Button("Change how it's tracked") { showTracking = true }
                        .font(.rounded(13, .semibold))
                    if tags.tag(for: item.id) != nil {
                        Button("Unlink the Bluetooth tag") { tags.unlink(itemId: item.id) }
                            .font(.rounded(12))
                    }
                    if let error { Text(error).foregroundStyle(.red).font(.footnote) }
                    Button("Remove \(current.name)", role: .destructive) { confirmDelete = true }
                        .font(.rounded(13, .semibold))
                        .padding(.top, 8)
                }
                .padding(16)
            }
            .background(Color.hubBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showTracking) {
                ScrollView {
                    TrackItemChooser(item: current) { showTracking = false }.padding(16)
                }
                .background(Color.hubBackground)
            }
            .confirmationDialog("Remove \(current.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    Task {
                        do {
                            tags.unlink(itemId: item.id)
                            try await app.deleteItem(item)
                            dismiss()
                        } catch { self.error = errorText(error) }
                    }
                }
            }
        }
    }
}
