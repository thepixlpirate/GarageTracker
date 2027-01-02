/**
 * Activity, like the app's tab: anyone who needs help right now at the top,
 * then what the family's been up to over the last two days (arrivals, drives,
 * low batteries...), and a link to the week's driving report.
 */
import type { ReactElement } from 'react'
import { Link } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { BatteryLow, Car, ChevronRight, CloudLightning, Gauge, House, Loader2, Moon, Plane, ShieldCheck, TriangleAlert, X } from 'lucide-react'
import api from '../../services/api'
import safetyService from '../../services/safetyService'
import { useAuth } from '../../contexts/AuthContext'
import { AlertCard } from './Safety'
import { ago } from './hubFormat'

interface ActivityItem {
  id: string
  category: string
  user_id: number
  name: string
  title: string
  body: string
  at: string
}

function iconFor(item: ActivityItem) {
  if (item.category === 'places') return House
  if (item.category === 'drives') return Car
  if (item.category === 'low_battery') return BatteryLow
  if (item.category === 'flights') return Plane
  if (item.category === 'quiet') return Moon
  if (item.category === 'weather') return CloudLightning
  if (item.category === 'safety') return item.title.endsWith('is safe') ? ShieldCheck : TriangleAlert
  return Car
}

export default function ActivityFeed(): ReactElement {
  const { user } = useAuth()
  const alerts = useQuery({ queryKey: ['hub', 'alerts'], queryFn: () => safetyService.events(24), refetchInterval: 15_000, retry: false })
  const open = (alerts.data ?? []).filter((e) => (e.kind === 'sos' || e.kind === 'crash') && !e.resolved_at)
  const since = new Date(Date.now() - 2 * 86_400_000).toISOString()
  const feed = useQuery({
    queryKey: ['hub', 'activity'],
    queryFn: async () => (await api.get<ActivityItem[]>('/activity', { params: { since } })).data,
    refetchInterval: 30_000,
    retry: false,
  })
  const items = [...(feed.data ?? [])].sort((a, b) => b.at.localeCompare(a.at))
  const queryClient = useQueryClient()
  // Removing only takes it off your own list; the drive or alert stays.
  const hide = useMutation({
    mutationFn: async (ids: string[]) => { await api.post('/activity/hide', { ids }) },
    onMutate: (ids) => {
      queryClient.setQueryData<ActivityItem[]>(['hub', 'activity'], (old) => old?.filter((i) => !ids.includes(i.id)))
    },
    onSettled: () => { void queryClient.invalidateQueries({ queryKey: ['hub', 'activity'] }) },
  })

  return (
    <div className="mx-auto max-w-[900px] px-[clamp(16px,3vw,36px)] py-7">
      <h1 className="mb-6 font-display text-[clamp(30px,3.6vw,42px)] font-bold">Activity</h1>

      {open.length > 0 ? (
        <section className="mb-8 space-y-3">
          {open.map((e) => <AlertCard key={e.id} event={e} mine={e.user_id === user?.id} />)}
        </section>
      ) : null}

      <Link to="/activity/driving" className="ui-focus-ring mb-6 flex items-center gap-3 rounded-card border border-border bg-surface p-4 hover:bg-surface-2">
        <span className="flex h-10 w-10 flex-none items-center justify-center rounded-icon bg-(--accent-soft) text-(--accent-fg)"><Gauge size={20} aria-hidden /></span>
        <div className="flex-1">
          <p className="font-bold">Driving report</p>
          <p className="text-sm text-text-mute">This week's scores, speeding, phone use and hard braking</p>
        </div>
        <ChevronRight size={18} aria-hidden className="text-text-mute" />
      </Link>

      <div className="mb-3 flex items-center justify-between gap-3">
        <h2 className="text-xl font-bold">Last two days</h2>
        {items.length > 1 ? (
          <button
            type="button"
            onClick={() => { if (window.confirm('Clear everything from your activity list? It only clears your list.')) hide.mutate(items.map((i) => i.id)) }}
            className="ui-focus-ring rounded-pill px-3 py-1.5 text-sm font-semibold text-(--accent-fg) hover:bg-surface-2"
          >
            Clear all
          </button>
        ) : null}
      </div>
      {feed.isLoading ? (
        <div className="flex justify-center py-8"><Loader2 className="h-6 w-6 animate-spin text-(--accent-fg)" /></div>
      ) : items.length === 0 ? (
        <p className="rounded-card border border-border bg-surface p-4 text-text-mute">Nothing yet. Arrivals, drives and alerts show up here.</p>
      ) : (
        <ul className="divide-y divide-hair overflow-hidden rounded-card border border-border bg-surface">
          {items.map((item) => {
            const Icon = iconFor(item)
            const danger = item.category === 'safety' && !item.title.endsWith('is safe')
            return (
              <li key={item.id} className="flex items-center gap-3 p-4">
                <span className={`flex h-9 w-9 flex-none items-center justify-center rounded-icon ${danger ? 'bg-danger/15 text-danger' : 'bg-(--accent-soft) text-(--accent-fg)'}`}>
                  <Icon size={17} aria-hidden />
                </span>
                <div className="min-w-0 flex-1">
                  <p className={`truncate font-semibold ${danger ? 'text-danger' : ''}`}>{item.title}</p>
                  {item.body ? <p className="truncate text-sm text-text-mute">{item.body}</p> : null}
                </div>
                <span className="flex-none text-sm text-text-mute">{ago(item.at)}</span>
                <button
                  type="button"
                  onClick={() => hide.mutate([item.id])}
                  aria-label={`Remove "${item.title}"`}
                  title="Remove from your list"
                  className="ui-focus-ring flex h-8 w-8 flex-none items-center justify-center rounded-full text-text-mute hover:bg-surface-2 hover:text-text"
                >
                  <X size={16} aria-hidden />
                </button>
              </li>
            )
          })}
        </ul>
      )}
    </div>
  )
}
