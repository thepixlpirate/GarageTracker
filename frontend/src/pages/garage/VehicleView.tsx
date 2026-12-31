/**
 * One vehicle, like the app's vehicle page: the picture with its name and
 * odometer, buttons to log a service or a fill-up, what's due, and its
 * recent history. Details are changed in the app.
 */
import { useEffect, useMemo, useState, type ReactElement } from 'react'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { ArrowLeft, Bell, Car, Fuel, Loader2, Lock, Trash2, Users, Wrench, Zap } from 'lucide-react'
import { toast } from 'sonner'
import { useConfirm } from '../../components/ui'
import { vehicleService } from '../../services/vehicleService'
import ServiceVisitForm from '../../components/ServiceVisitForm'
import FuelRecordForm from '../../components/FuelRecordForm'
import VehicleSharingModal from '../../components/modals/VehicleSharingModal'
import { useServiceVisits } from '../../hooks/queries/useServiceVisits'
import { useFuelRecords } from '../../hooks/queries/useFuelRecords'
import { useUnitFormatFor } from '../../hooks/useUnitFormat'
import { reminderService } from '../../services/reminderService'
import { withBase } from '../../utils/basePath'
import type { Reminder } from '../../types/reminder'
import { GARAGE_QUERY_KEY, useGarage } from './Garage'
import BrandLogo from './BrandLogo'

type Open = 'service' | 'fuel' | 'share' | null

function shortDate(text: string): string {
  const d = new Date(text.length <= 10 ? `${text}T12:00:00` : text)
  return d.toLocaleDateString([], { month: 'short', day: 'numeric', year: d.getFullYear() === new Date().getFullYear() ? undefined : 'numeric' })
}

function money(value: string | number | null | undefined): string | null {
  if (value == null || value === '') return null
  const n = typeof value === 'number' ? value : parseFloat(value)
  return Number.isFinite(n) && n > 0 ? n.toLocaleString([], { style: 'currency', currency: 'USD' }) : null
}

const ORDER: Record<string, number> = { overdue: 0, due_soon: 1, on_track: 2, snoozed: 3 }

export default function VehicleView(): ReactElement {
  const { vin = '' } = useParams()
  const [params, setParams] = useSearchParams()
  const [open, setOpen] = useState<Open>(null)
  const queryClient = useQueryClient()
  const navigate = useNavigate()
  const confirm = useConfirm()
  const [deleting, setDeleting] = useState(false)
  const garage = useGarage()
  const stats = garage.data?.vehicles.find((v) => v.vin === vin)
  const u = useUnitFormatFor()(stats?.distance_unit)
  const services = useServiceVisits(vin)
  const fuel = useFuelRecords(vin, true, { limit: 20 })
  const reminders = useQuery({ queryKey: ['reminders', vin, 'pending'], queryFn: () => reminderService.list(vin, 'pending'), enabled: !!vin })

  // Opened from a garage card's Log service / Fill up button.
  useEffect(() => {
    const tab = params.get('tab')
    if (tab === 'service' || tab === 'fuel') {
      setOpen(tab)
      setParams({}, { replace: true })
    }
  }, [params, setParams])

  const history = useMemo(() => {
    const rows: { key: string; date: string; kind: 'service' | 'fuel' | 'charge'; title: string; detail: string }[] = []
    for (const s of services.data?.visits ?? []) {
      const names = (s.line_items ?? []).map((l) => l.description).filter(Boolean)
      const cost = money(s.total_cost ?? s.calculated_total_cost)
      rows.push({
        key: `s-${s.id}`,
        date: s.date,
        kind: 'service',
        title: names.length ? names.slice(0, 2).join(', ') + (names.length > 2 ? ` +${names.length - 2}` : '') : (s.service_category ?? 'Service'),
        detail: [s.odometer_km ? u.distance.formatPrimary(parseFloat(String(s.odometer_km))) : null, cost, s.vendor?.name].filter(Boolean).join(' · '),
      })
    }
    for (const f of fuel.data?.records ?? []) {
      const charge = !!f.kwh && !f.liters
      rows.push({
        key: `f-${f.id}`,
        date: f.date,
        kind: charge ? 'charge' : 'fuel',
        title: charge ? 'Charge' : 'Fill-up',
        detail: [
          charge ? `${parseFloat(String(f.kwh)).toFixed(1)} kWh` : f.liters ? u.volume.formatPrimary(parseFloat(String(f.liters))) : null,
          money(f.cost),
          f.station_name ?? f.station_name_freetext,
        ].filter(Boolean).join(' · '),
      })
    }
    return rows.sort((a, b) => b.date.localeCompare(a.date)).slice(0, 20)
  }, [services.data, fuel.data, u])

  const due = useMemo(
    () => [...(reminders.data ?? [])].sort((a, b) => (ORDER[a.due_status ?? 'on_track'] ?? 2) - (ORDER[b.due_status ?? 'on_track'] ?? 2)).slice(0, 5),
    [reminders.data],
  )

  const remove = async (name: string): Promise<void> => {
    const ok = await confirm({
      message: `Delete ${name}?`,
      detail: 'It and all its records are deleted from your server and website. It stays on any phone that has it.',
      confirmLabel: 'Delete vehicle',
    })
    if (!ok) return
    setDeleting(true)
    try {
      await vehicleService.delete(vin)
      await queryClient.invalidateQueries({ queryKey: GARAGE_QUERY_KEY })
      toast.success(`${name} deleted`)
      navigate('/garage')
    } catch {
      toast.error("Couldn't delete it. Try again.")
      setDeleting(false)
    }
  }

  const refresh = (): void => {
    void queryClient.invalidateQueries({ queryKey: GARAGE_QUERY_KEY })
    void queryClient.invalidateQueries({ queryKey: ['serviceVisits', vin] })
    void queryClient.invalidateQueries({ queryKey: ['fuelRecords', vin] })
    void queryClient.invalidateQueries({ queryKey: ['reminders', vin] })
  }

  // Live: what's logged in the app shows up here within seconds.
  useEffect(() => {
    const timer = window.setInterval(() => {
      void queryClient.invalidateQueries({ queryKey: ['serviceVisits', vin] })
      void queryClient.invalidateQueries({ queryKey: ['fuelRecords', vin] })
      void queryClient.invalidateQueries({ queryKey: ['reminders', vin] })
    }, 10_000)
    return () => window.clearInterval(timer)
  }, [queryClient, vin])

  if (garage.isLoading) {
    return (
      <div className="flex justify-center py-20" role="status" aria-label="Loading">
        <Loader2 className="h-8 w-8 animate-spin text-(--accent-fg)" />
      </div>
    )
  }
  if (!stats) {
    return (
      <div className="mx-auto max-w-[900px] px-4 py-10">
        <Link to="/garage" className="inline-flex items-center gap-2 font-semibold text-(--accent-fg)"><ArrowLeft size={18} /> Garage</Link>
        <p className="mt-6 rounded-card border border-border bg-surface p-5 text-text-mute">This vehicle isn't in your garage.</p>
      </div>
    )
  }

  const title = stats.nickname || [stats.make, stats.model].filter(Boolean).join(' ') || 'Vehicle'
  const subtitle = [stats.year, stats.make, stats.model].filter(Boolean).join(' ')
  const odometerKm = stats.latest_odometer_km ? parseFloat(stats.latest_odometer_km) : null
  const readOnly = stats.is_shared_with_me && stats.share_permission === 'read'

  return (
    <div className="mx-auto max-w-[900px] px-[clamp(16px,3vw,36px)] py-6">
      <Link to="/garage" className="mb-4 inline-flex items-center gap-2 font-semibold text-(--accent-fg)"><ArrowLeft size={18} aria-hidden /> Garage</Link>

      <div className="relative h-[240px] overflow-hidden rounded-[26px] bg-surface">
        {stats.main_photo_url ? (
          <img src={withBase(stats.main_photo_url)} alt="" className="absolute inset-0 h-full w-full object-cover" />
        ) : (
          <div className="absolute inset-0 flex items-center justify-center bg-linear-to-br from-[#3f7be0] to-[#1f4fb3]">
            <Car aria-hidden className="h-28 w-28 text-white/85" strokeWidth={1.4} />
          </div>
        )}
        <div className="absolute inset-0 bg-linear-to-b from-transparent via-transparent to-black/70" />
        <div className="absolute top-3 left-3"><BrandLogo make={stats.make} size={40} /></div>
        <div className="absolute right-5 bottom-4 left-5 flex items-end gap-4 text-white">
          <div className="min-w-0 flex-1">
            <div className="truncate font-display text-[30px] leading-tight font-bold">{title}</div>
            <div className="truncate text-sm font-semibold text-white/85">{subtitle}{stats.license_plate ? ` · ${stats.license_plate.toUpperCase()}` : ''}</div>
          </div>
          {odometerKm != null ? (
            <div className="text-right">
              <div className="text-xs font-bold tracking-[0.08em] text-white/75 uppercase">Odometer</div>
              <div className="text-2xl font-extrabold tabular-nums">{u.distance.formatPrimary(odometerKm)}</div>
            </div>
          ) : null}
        </div>
      </div>

      {!readOnly ? (
        <div className="mt-4 flex gap-3">
          <button type="button" onClick={() => setOpen('service')} className="ui-focus-ring flex flex-1 items-center justify-center gap-2 rounded-full bg-surface-2 px-4 py-3 font-bold hover:bg-surface-3">
            <Wrench size={18} aria-hidden /> Log service
          </button>
          <button type="button" onClick={() => setOpen('fuel')} className="ui-focus-ring flex flex-1 items-center justify-center gap-2 rounded-full bg-(--accent-solid) px-4 py-3 font-bold text-(--accent-on-solid) hover:brightness-110">
            <Fuel size={18} aria-hidden /> Add fill-up
          </button>
        </div>
      ) : null}

      {stats.is_shared_with_me ? (
        <div className="mt-4 flex items-center gap-3 rounded-card border border-border bg-surface p-4">
          <span className="flex h-10 w-10 flex-none items-center justify-center rounded-full bg-(--accent-solid) text-(--accent-on-solid)"><Users size={18} aria-hidden /></span>
          <div>
            <p className="font-bold">Shared by {(stats.shared_by_name ?? stats.shared_by_username ?? 'someone').split(' ')[0]}</p>
            <p className="text-sm text-text-mute">{readOnly ? "You can see its records and what's due." : 'You can log services and fill-ups for it.'}</p>
          </div>
        </div>
      ) : (
        <button type="button" onClick={() => setOpen('share')} className="ui-focus-ring mt-4 flex w-full items-center gap-3 rounded-card border border-border bg-surface p-4 text-left hover:bg-surface-2">
          <span className="flex h-10 w-10 flex-none items-center justify-center rounded-full bg-(--accent-soft) text-(--accent-fg)"><Lock size={18} aria-hidden /></span>
          <div className="flex-1">
            <p className="font-bold">Who can see this</p>
            <p className="text-sm text-text-mute">Pick who sees it in their garage and can help keep it maintained.</p>
          </div>
        </button>
      )}

      <section className="mt-7">
        <h2 className="mb-3 text-xl font-bold">What's due</h2>
        {due.length === 0 ? (
          <p className="rounded-card border border-border bg-surface p-4 text-text-mute">All caught up. Nothing is waiting.</p>
        ) : (
          <ul className="divide-y divide-hair overflow-hidden rounded-card border border-border bg-surface">
            {due.map((r: Reminder) => {
              const late = r.due_status === 'overdue'
              const when = r.due_date ? shortDate(r.due_date) : r.due_mileage_km ? `at ${u.distance.formatPrimary(parseFloat(String(r.due_mileage_km)))}` : ''
              return (
                <li key={r.id} className="flex items-center gap-3 p-4">
                  <Bell size={18} aria-hidden className={late ? 'text-danger' : 'text-(--accent-fg)'} />
                  <span className="flex-1 font-semibold">{r.title}</span>
                  <span className={`text-sm font-bold ${late ? 'text-danger' : 'text-text-mute'}`}>{late ? 'Overdue' : r.due_status === 'due_soon' ? 'Due soon' : ''}{when ? `${late || r.due_status === 'due_soon' ? ' · ' : ''}${when}` : ''}</span>
                </li>
              )
            })}
          </ul>
        )}
      </section>

      <section className="mt-7">
        <h2 className="mb-3 text-xl font-bold">History</h2>
        {services.isLoading || fuel.isLoading ? (
          <div className="flex justify-center py-6"><Loader2 className="h-6 w-6 animate-spin text-(--accent-fg)" /></div>
        ) : history.length === 0 ? (
          <p className="rounded-card border border-border bg-surface p-4 text-text-mute">No services or fill-ups logged yet.</p>
        ) : (
          <ul className="divide-y divide-hair overflow-hidden rounded-card border border-border bg-surface">
            {history.map((row) => {
              const Icon = row.kind === 'service' ? Wrench : row.kind === 'charge' ? Zap : Fuel
              return (
                <li key={row.key} className="flex items-center gap-3 p-4">
                  <span className="flex h-9 w-9 flex-none items-center justify-center rounded-icon bg-(--accent-soft) text-(--accent-fg)"><Icon size={17} aria-hidden /></span>
                  <div className="min-w-0 flex-1">
                    <p className="truncate font-semibold">{row.title}</p>
                    {row.detail ? <p className="truncate text-sm text-text-mute">{row.detail}</p> : null}
                  </div>
                  <span className="flex-none text-sm text-text-mute">{shortDate(row.date)}</span>
                </li>
              )
            })}
          </ul>
        )}
      </section>

      {!stats.is_shared_with_me ? (
        <button
          type="button"
          disabled={deleting}
          onClick={() => void remove(title)}
          className="ui-focus-ring mt-8 flex w-full items-center justify-center gap-2 rounded-card border border-border bg-surface p-4 font-bold text-danger hover:bg-surface-2"
        >
          {deleting ? <Loader2 size={18} className="animate-spin" aria-hidden /> : <Trash2 size={18} aria-hidden />} Delete vehicle
        </button>
      ) : null}

      {open === 'service' ? (
        <ServiceVisitForm vin={vin} vehicleType={stats.vehicle_type} onClose={() => setOpen(null)} onSuccess={() => { setOpen(null); refresh() }} />
      ) : null}
      {open === 'fuel' ? (
        <FuelRecordForm vin={vin} onClose={() => setOpen(null)} onSuccess={() => { setOpen(null); refresh() }} />
      ) : null}
      <VehicleSharingModal isOpen={open === 'share'} onClose={() => setOpen(null)} vin={vin} vehicleNickname={title} onSharesUpdated={refresh} />
    </div>
  )
}
