/**
 * Homebridge: the homebridge-http-webhooks plugin's address, and the sensors
 * to paste into its settings (one per person per saved place, plus SOS).
 */
import { useEffect, useState, type ReactElement } from 'react'
import { Check, Copy, Lightbulb } from 'lucide-react'
import api from '../../services/api'

interface Sensor {
  id: string
  name: string
  type: string
}

export default function HomebridgeSection({
  value,
  onChange,
  onSave,
}: {
  value: string
  onChange: (next: string) => void
  onSave: () => Promise<void>
}): ReactElement {
  const [sensors, setSensors] = useState<Sensor[]>([])
  const [saved, setSaved] = useState(false)
  const [copied, setCopied] = useState(false)
  const [problem, setProblem] = useState<string | null>(null)

  useEffect(() => {
    api.get<Sensor[]>('/home/homebridge-sensors').then((r) => setSensors(r.data)).catch(() => setSensors([]))
  }, [])

  const config = JSON.stringify(
    {
      sensors: sensors.map((s) => ({ id: s.id, name: s.name, type: s.type })),
    },
    null,
    2,
  )

  const save = async (): Promise<void> => {
    setProblem(null)
    try {
      await onSave()
      setSaved(true)
      window.setTimeout(() => setSaved(false), 1800)
    } catch {
      setProblem('That didn’t save. The address needs to start with http:// or https://')
    }
  }

  return (
    <div className="space-y-3 border-t border-border pt-4">
      <div className="flex items-center gap-2 text-sm font-semibold"><Lightbulb size={16} aria-hidden /> Homebridge (optional)</div>
      <p className="text-sm text-text-mute">
        Shows who’s at each saved place, and any SOS, as sensors in the Apple Home app, so you can make automations like
        “turn on the porch light when someone gets home.”
      </p>
      <ol className="list-decimal space-y-1 pl-5 text-sm text-text-mute">
        <li>In Homebridge, install the free plugin <b className="text-text">homebridge-http-webhooks</b>.</li>
        <li>Open the plugin’s settings in JSON and paste in the sensors below.</li>
        <li>Put the plugin’s address here (your Homebridge computer and the plugin’s port, 51828 unless you changed it) and save.</li>
      </ol>
      <div className="flex gap-2">
        <label htmlFor="hb-url" className="sr-only">Homebridge plugin address</label>
        <input
          id="hb-url"
          value={value}
          onChange={(e) => onChange(e.target.value)}
          placeholder="http://192.168.1.20:51828"
          className="min-w-0 flex-1 rounded-control border border-border bg-surface-2 px-3 py-2 text-sm"
        />
        <button type="button" onClick={() => void save()} className="rounded-control bg-(--accent-solid) px-4 py-2 text-sm font-semibold text-(--accent-on-solid)">
          {saved ? 'Saved' : 'Save'}
        </button>
      </div>
      <div>
        <div className="mb-1 flex items-center justify-between">
          <span className="text-xs font-semibold uppercase tracking-wide text-text-mute">Sensors for the plugin ({sensors.length})</span>
          <button
            type="button"
            onClick={() => { void navigator.clipboard?.writeText(config); setCopied(true); window.setTimeout(() => setCopied(false), 1500) }}
            className="flex items-center gap-1 rounded-chip px-2 py-1 text-sm font-semibold text-(--accent-fg) hover:bg-surface-3"
          >
            {copied ? <Check size={15} aria-hidden /> : <Copy size={15} aria-hidden />} {copied ? 'Copied' : 'Copy'}
          </button>
        </div>
        <pre className="max-h-48 overflow-auto rounded-row bg-surface-2 p-3 text-xs">{config}</pre>
        <p className="mt-1 text-xs text-text-mute">Added a person or a place? Copy this again and replace the sensors in the plugin.</p>
      </div>
      {problem ? <p className="text-sm font-semibold text-danger">{problem}</p> : null}
    </div>
  )
}
