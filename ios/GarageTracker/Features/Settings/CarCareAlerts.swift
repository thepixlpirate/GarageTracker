import SwiftData
import SwiftUI

/// Settings › Notifications › Car care: turn each kind of vehicle alert
/// (and its sound) on or off for this phone.
struct CarCareAlertsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(TireChecks.monthlyKey) private var tireMonthly = true
    @AppStorage(TireChecks.coldKey) private var tireCold = true
    @State private var tick = 0

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "car.fill")
                        .font(.rounded(21, .semibold))
                        .foregroundStyle(Color.brand)
                        .frame(width: 48, height: 48)
                        .background(Color.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text("Car care").font(.rounded(20, .bold))
                    Text("Alerts about your vehicles. Turning one off stops its notification and its sound on this phone.")
                        .font(.rounded(13)).foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }
            Section {
                ForEach(CarAlerts.Kind.allCases) { kind in
                    Toggle(isOn: Binding(
                        get: { _ = tick; return CarAlerts.isOn(kind) },
                        set: { on in
                            CarAlerts.set(kind, on, context: context)
                            tick += 1
                        }
                    )) {
                        row(kind.symbol, kind.title, kind.detail)
                    }
                    .tint(Color.brand)
                }
            }
            Section {
                Toggle(isOn: $tireMonthly) {
                    row("tirepressure", "Monthly tire check", "A reminder on the 1st of each month")
                }
                .tint(Color.brand)
                .onChange(of: tireMonthly) { _, _ in TireChecks.schedule() }
                Toggle(isOn: $tireCold) {
                    row("thermometer.snowflake", "Cold night ahead", "When it's going to be at least 15°F colder, since tires lose pressure")
                }
                .tint(Color.brand)
            } header: {
                Text("Tire pressure")
            }
        }
        .settingsLook()
        .navigationTitle("Car care")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.rounded(15, .semibold))
                .foregroundStyle(Color.brand)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(14, .bold))
                Text(detail).font(.rounded(11)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
