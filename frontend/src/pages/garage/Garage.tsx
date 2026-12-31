/**
 * Garage, like the app's tab: your vehicles and the ones shared with you, each
 * with what's due next and quick buttons to log a service or a fill-up.
 */
import type { ReactElement } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Car, Loader2 } from 'lucide-react'
import api from '../../services/api'
import type { DashboardResponse } from '../../types/dashboard'
import GarageCard from './GarageCard'

export const GARAGE_QUERY_KEY = ['garage', 'mine'] as const

export function useGarage() {
  return useQuery({
    queryKey: GARAGE_QUERY_KEY,
    queryFn: async () => (await api.get<DashboardResponse>('/dashboard', { params: { mine: true } })).data,
    refetchInterval: 60_000,
  })
}

export default function Garage(): ReactElement {
  const garage = useGarage()
  const vehicles = garage.data?.vehicles ?? []
  const nextByVin = new Map((garage.data?.fleet_health?.next_due_by_vehicle ?? []).map((n) => [n.vin, n]))
  const overdue = vehicles.filter((v) => v.overdue_maintenance_count > 0).length
  const mine = vehicles.filter((v) => !v.is_shared_with_me)
  const shared = vehicles.filter((v) => v.is_shared_with_me)

  return (
    <div className="mx-auto max-w-[1180px] px-[clamp(16px,3vw,36px)] py-7">
      <div className="mb-6 flex items-end gap-3">
        <h1 className="font-display text-[clamp(30px,3.6vw,42px)] font-bold">Garage</h1>
        {overdue > 0 ? <span className="mb-2 ml-auto text-sm font-bold text-danger">{overdue} overdue</span> : null}
      </div>

      {garage.isLoading ? (
        <div className="flex justify-center py-16" role="status" aria-label="Loading">
          <Loader2 className="h-8 w-8 animate-spin text-(--accent-fg)" />
        </div>
      ) : garage.isError ? (
        <p className="rounded-card border border-border bg-surface p-5 text-danger">Couldn't load your garage. Try again in a moment.</p>
      ) : vehicles.length === 0 ? (
        <div className="flex flex-col items-center gap-3 rounded-card border border-border bg-surface p-10 text-center">
          <span className="flex h-14 w-14 items-center justify-center rounded-icon bg-(--accent-soft) text-(--accent-fg)">
            <Car size={28} aria-hidden />
          </span>
          <p className="text-lg font-bold">No vehicles yet</p>
          <p className="max-w-sm text-text-mute">
            Add your vehicles in the GarageTracker app. They show up here with their records and what's due.
          </p>
        </div>
      ) : (
        <div className="space-y-8">
          {mine.length > 0 ? (
            <div className="grid gap-5 sm:grid-cols-2 xl:grid-cols-3">
              {mine.map((v) => <GarageCard key={v.vin} stats={v} next={nextByVin.get(v.vin) ?? null} />)}
            </div>
          ) : null}
          {shared.length > 0 ? (
            <section>
              <h2 className="mb-3 text-xl font-bold">Shared with you</h2>
              <div className="grid gap-5 sm:grid-cols-2 xl:grid-cols-3">
                {shared.map((v) => <GarageCard key={v.vin} stats={v} next={nextByVin.get(v.vin) ?? null} />)}
              </div>
            </section>
          ) : null}
        </div>
      )}
    </div>
  )
}
