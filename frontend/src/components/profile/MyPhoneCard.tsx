/**
 * "My phone" on the driver profile (GarageTracker): location sharing and the
 * personal phone trackers that put you, not a vehicle, on the live map.
 */
import { useCallback, useEffect, useState, type ReactElement } from 'react'
import { toast } from 'sonner'
import { Loader2, Smartphone, Trash2 } from 'lucide-react'
import { Card, useConfirm } from '../ui'
import { profileService, type MyTracker } from '../../services/profileService'
import { useTimeFormat } from '../../hooks/useTimeFormat'
import { formatDateTime } from '../../utils/parseAPITimestamp'

interface Props {
  sharing: boolean
  onSharingChange: (share: boolean) => void
}

export default function MyPhoneCard({ sharing, onSharingChange }: Props): ReactElement {
  const confirm = useConfirm()
  const { timeFormat } = useTimeFormat()
  const [trackers, setTrackers] = useState<MyTracker[]>([])
  const [loading, setLoading] = useState(true)
  const [savingShare, setSavingShare] = useState(false)

  const load = useCallback(async (): Promise<void> => {
    try {
      setTrackers(await profileService.myTrackers())
    } catch {
      toast.error('Could not load your phones')
    } finally {
      setLoading(false)
    }
  }, [])

  useEffect(() => {
    void load()
  }, [load])

  const toggleSharing = async (): Promise<void> => {
    setSavingShare(true)
    try {
      const updated = await profileService.setSharing(!sharing)
      onSharingChange(updated.share_location)
    } catch {
      toast.error('Could not change location sharing')
    } finally {
      setSavingShare(false)
    }
  }

  const remove = async (tracker: MyTracker): Promise<void> => {
    const ok = await confirm({
      message: `Remove "${tracker.label || 'this phone'}"? It will stop putting you on the map.`,
      confirmLabel: 'Remove',
    })
    if (!ok) return
    try {
      await profileService.deleteMyTracker(tracker.device_id)
      setTrackers((prev) => prev.filter((t) => t.device_id !== tracker.device_id))
    } catch {
      toast.error('Could not remove that phone')
    }
  }

  return (
    <Card>
      <div className="space-y-5 p-6">
        <div>
          <h2 className="text-lg font-semibold text-garage-text">My phone</h2>
          <p className="text-sm text-garage-text-muted">
            Puts you on the live map wherever you are, like Life360, and tells everyone when you arrive at
            or leave a place.
          </p>
        </div>

        <label className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg border border-garage-border p-3">
          <input
            type="checkbox"
            checked={sharing}
            disabled={savingShare}
            onChange={() => void toggleSharing()}
            className="h-5 w-5 accent-(--accent-solid)"
          />
          <span className="flex-1">
            <span className="block text-sm font-medium text-garage-text">Share my location</span>
            <span className="block text-xs text-garage-text-muted">
              {sharing
                ? 'Others on this server can see where you are and your timeline.'
                : 'Hidden. Only you can see your location. Vehicles you drive still show.'}
            </span>
          </span>
        </label>

        {loading ? (
          <div className="flex justify-center py-4">
            <Loader2 className="h-5 w-5 animate-spin text-(--accent-fg)" />
          </div>
        ) : (
          trackers.length > 0 && (
            <ul className="space-y-2">
              {trackers.map((t) => (
                <li key={t.device_id} className="flex items-center gap-3 rounded-lg border border-garage-border bg-garage-bg p-3">
                  <Smartphone aria-hidden="true" className="h-5 w-5 text-garage-text-muted" />
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-sm font-medium text-garage-text">
                      {t.label || 'Phone'}
                      {t.vehicle_name ? ` · also moves ${t.vehicle_name}` : ''}
                    </p>
                    <p className="text-xs text-garage-text-muted">
                      {t.last_seen ? `Last update: ${formatDateTime(t.last_seen, timeFormat)}` : 'Waiting for its first update'}
                    </p>
                  </div>
                  {!t.vin && (
                    <button
                      type="button"
                      onClick={() => void remove(t)}
                      aria-label={`Remove ${t.label || 'phone'}`}
                      className="rounded p-2 text-danger hover:bg-danger/20"
                    >
                      <Trash2 className="h-4 w-4" />
                    </button>
                  )}
                </li>
              ))}
            </ul>
          )
        )}

        <div className="flex items-start gap-3 rounded-lg border border-garage-border bg-garage-bg p-4 text-sm text-garage-text-muted">
          <Smartphone aria-hidden="true" className="mt-0.5 h-5 w-5 shrink-0 text-(--accent-fg)" />
          <p>
            Your location comes from the GarageTracker app on your iPhone. In the app, open Settings and connect
            this server; it shares your spot and drives here on its own.
          </p>
        </div>
      </div>
    </Card>
  )
}
