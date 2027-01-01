/**
 * Settings, kept short: your family and their phones, which alerts go out,
 * the server's own few choices (how long to keep the location trail,
 * backups, Home Assistant), and you. Everything else is in the app.
 */
import { useEffect, useState, type ReactElement } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { toast } from 'sonner'
import { ChevronRight, History, KeyRound, LogOut, Moon, Sun, User, Users } from 'lucide-react'
import api from '../services/api'
import { useAuth } from '../contexts/AuthContext'
import { useThemePreference } from '../hooks/useThemePreference'
import { trailService } from '../services/trailService'
import PhoneAppCard from '../components/profile/PhoneAppCard'
import FamilyManagementModal from '../components/modals/FamilyManagementModal'
import SettingsBackupTab from '../components/tabs/SettingsBackupTab'
import UnitPreferencesCard from '../components/settings/UnitPreferencesCard'
import HomeAssistantCard from './hub/HomeAssistantCard'
import { NotificationCards } from './hub/Safety'
import { SettingsProvider } from '../contexts/SettingsContext'

const TRAIL_CHOICES = [30, 60, 90, 180, 365, 730, 3650]

function trailLabel(days: number): string {
  if (days >= 3650) return 'Keep it (10 years)'
  if (days >= 365) return days === 365 ? '1 year' : `${days / 365} years`
  return `${days} days`
}

function Section({ title, children }: { title: string; children: React.ReactNode }): ReactElement {
  return (
    <section className="space-y-3">
      <h2 className="px-1 text-sm font-extrabold tracking-[0.08em] text-text-mute uppercase">{title}</h2>
      {children}
    </section>
  )
}

function TrailCard(): ReactElement {
  const [days, setDays] = useState<number | null>(null)
  const [saving, setSaving] = useState(false)
  useEffect(() => {
    trailService.get().then((s) => setDays(s.telemetry_retention_days)).catch(() => setDays(null))
  }, [])
  const save = async (next: number): Promise<void> => {
    setSaving(true)
    try {
      const updated = await trailService.setDays(next)
      setDays(updated.telemetry_retention_days)
      toast.success('Saved')
    } catch {
      toast.error("Couldn't save that. Try again.")
    } finally {
      setSaving(false)
    }
  }
  return (
    <div className="flex items-center gap-3 rounded-card border border-border bg-surface p-4">
      <span className="flex h-10 w-10 flex-none items-center justify-center rounded-icon bg-(--accent-soft) text-(--accent-fg)"><History size={18} aria-hidden /></span>
      <div className="min-w-0 flex-1">
        <label htmlFor="trail-days" className="block font-bold">Keep the location trail</label>
        <p className="text-sm text-text-mute">Where everyone went, point by point. Drives, garage records and SOS logs are always kept.</p>
      </div>
      <select
        id="trail-days"
        value={days ?? ''}
        disabled={days == null || saving}
        onChange={(e) => void save(parseInt(e.target.value, 10))}
        className="rounded-control border border-border bg-surface-2 px-3 py-2 text-sm font-semibold"
      >
        {days != null && !TRAIL_CHOICES.includes(days) ? <option value={days}>{days} days</option> : null}
        {TRAIL_CHOICES.map((d) => <option key={d} value={d}>{trailLabel(d)}</option>)}
      </select>
    </div>
  )
}

function SignInCard({ mode }: { mode: string }): ReactElement {
  const [saving, setSaving] = useState(false)
  const on = mode !== 'none'
  const flip = async (): Promise<void> => {
    setSaving(true)
    try {
      await api.put('/settings/auth_mode', { value: 'local' })
      window.location.reload()
    } catch {
      toast.error("Couldn't change that. Try again.")
      setSaving(false)
    }
  }
  return (
    <div className="flex items-center gap-3 rounded-card border border-border bg-surface p-4">
      <span className="flex h-10 w-10 flex-none items-center justify-center rounded-icon bg-(--accent-soft) text-(--accent-fg)"><KeyRound size={18} aria-hidden /></span>
      <div className="min-w-0 flex-1">
        <p className="font-bold">Sign-in</p>
        <p className="text-sm text-text-mute">
          {on
            ? 'Everyone signs in with a username and password. The GarageTracker app needs this.'
            : <span className="text-danger">Off: anyone who can reach this website sees everything, and the app can't connect. Turn it on.</span>}
        </p>
      </div>
      {on ? null : (
        <button type="button" disabled={saving} onClick={() => void flip()} className="rounded-control bg-(--accent-solid) px-3 py-2 text-sm font-semibold text-(--accent-on-solid)">
          Turn on
        </button>
      )}
    </div>
  )
}

export default function Settings(): ReactElement {
  const { isAdmin, logout, authMode } = useAuth()
  const { theme, toggleTheme } = useThemePreference()
  const navigate = useNavigate()
  const [people, setPeople] = useState(false)

  const signOut = async (): Promise<void> => {
    if (await logout()) navigate('/login')
    else toast.error("Couldn't sign out. Try again.")
  }

  return (
    <SettingsProvider>
      <div className="mx-auto max-w-[900px] space-y-9 px-[clamp(16px,3vw,36px)] py-7">
        <h1 className="font-display text-[clamp(30px,3.6vw,42px)] font-bold">Settings</h1>

        <Section title="Family">
          {isAdmin ? (
            <button type="button" onClick={() => setPeople(true)} className="ui-focus-ring flex w-full items-center gap-3 rounded-card border border-border bg-surface p-4 text-left hover:bg-surface-2">
              <span className="flex h-10 w-10 flex-none items-center justify-center rounded-icon bg-(--accent-soft) text-(--accent-fg)"><Users size={18} aria-hidden /></span>
              <div className="flex-1">
                <p className="font-bold">People on this server</p>
                <p className="text-sm text-text-mute">Add family members, reset a password or remove someone</p>
              </div>
              <ChevronRight size={18} aria-hidden className="text-text-mute" />
            </button>
          ) : null}
          <PhoneAppCard />
        </Section>

        <Section title="Alerts">
          <NotificationCards />
        </Section>

        {isAdmin ? (
          <Section title="Server">
            <SignInCard mode={authMode} />
            <TrailCard />
            <HomeAssistantCard />
            <div className="rounded-card border border-border bg-surface p-4">
              <SettingsBackupTab />
            </div>
          </Section>
        ) : null}

        <Section title="You">
          <Link to="/profile" className="ui-focus-ring flex items-center gap-3 rounded-card border border-border bg-surface p-4 hover:bg-surface-2">
            <span className="flex h-10 w-10 flex-none items-center justify-center rounded-icon bg-(--accent-soft) text-(--accent-fg)"><User size={18} aria-hidden /></span>
            <div className="flex-1">
              <p className="font-bold">Your profile</p>
              <p className="text-sm text-text-mute">Name, photo, how you look on the map, and sharing your location</p>
            </div>
            <ChevronRight size={18} aria-hidden className="text-text-mute" />
          </Link>
          <UnitPreferencesCard />
          <button type="button" onClick={toggleTheme} className="ui-focus-ring flex w-full items-center gap-3 rounded-card border border-border bg-surface p-4 text-left hover:bg-surface-2">
            <span className="flex h-10 w-10 flex-none items-center justify-center rounded-icon bg-(--accent-soft) text-(--accent-fg)">{theme === 'dark' ? <Moon size={18} aria-hidden /> : <Sun size={18} aria-hidden />}</span>
            <p className="flex-1 font-bold">{theme === 'dark' ? 'Dark look' : 'Light look'}</p>
            <span className="text-sm font-semibold text-(--accent-fg)">Switch</span>
          </button>
          {authMode !== 'none' ? (
            <button type="button" onClick={() => void signOut()} className="ui-focus-ring flex w-full items-center gap-3 rounded-card border border-border bg-surface p-4 text-left font-bold text-danger hover:bg-surface-2">
              <LogOut size={18} aria-hidden /> Sign out
            </button>
          ) : null}
        </Section>

        <FamilyManagementModal isOpen={people} onClose={() => setPeople(false)} />
      </div>
    </SettingsProvider>
  )
}
