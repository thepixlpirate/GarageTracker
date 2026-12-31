import MapKit
import SwiftUI

// Vehicles that live on a connected family server (read-only here until
// two-way sync arrives).

struct VehicleCard: View {
    @Environment(AppModel.self) private var app
    let vehicle: GarageVehicle

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 139)
                    .overlay {
                ServerImage(path: vehicle.mainPhotoUrl) {
                    LinearGradient(
                        colors: [Color.brand.opacity(0.85), Color.brand.opacity(0.45)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .overlay(
                        VehicleGlyph(type: vehicle.vehicleType)
                            .frame(width: 90, height: 70)
                            .foregroundStyle(.white.opacity(0.85))
                    )
                }
                    }
                    .clipped()

                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                    .frame(height: 139)

                VStack(alignment: .leading, spacing: 2) {
                    Text(vehicle.title).font(.title3.bold()).foregroundStyle(.white)
                    if let subtitle = vehicle.subtitle {
                        Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(11)
            }
            .overlay(alignment: .bottomTrailing) {
                if let driver = app.driver(for: vehicle.vin) {
                    PersonAvatar(driver: driver, size: 52, ring: ringColor(driver))
                        .offset(x: -14, y: 26)
                }
            }

            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    StatPill(symbol: "wrench.adjustable", value: "\(vehicle.totalServiceRecords)", label: "Service")
                    StatPill(symbol: "fuelpump", value: "\(vehicle.totalFuelRecords)", label: "Fuel")
                    StatPill(
                        symbol: vehicle.overdueMaintenanceCount > 0 ? "exclamationmark.triangle.fill" : "bell",
                        value: "\(vehicle.upcomingMaintenanceCount + vehicle.overdueMaintenanceCount)",
                        label: "Reminders",
                        tint: vehicle.overdueMaintenanceCount > 0 ? Color.brandDeep : .secondary
                    )
                }
                HStack {
                    if let km = vehicle.latestOdometerKm?.value {
                        Label(Format.distance(km: km), systemImage: "gauge.with.dots.needle.33percent")
                    }
                    Spacer()
                    if let economy = vehicle.averageLPer100km?.value {
                        Label(Format.economy(lPer100km: economy), systemImage: "leaf")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 11)
            .padding(.top, 34)
            .padding(.bottom, 14)
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.quaternary))
    }

    /// Green while that person is driving it right now.
    private func ringColor(_ driver: Driver) -> Color {
        if let seen = driver.seenAt, Date().timeIntervalSince(seen) < 5 * 60 { return Color.brand }
        return .white
    }
}
