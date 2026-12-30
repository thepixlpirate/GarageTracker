/** The GarageTracker phone app, from the website's side (GarageTracker). */
import api from './api'

export interface PairCode {
  code: string
  expires_in: number
}

export interface AppDevice {
  id: number
  name: string
  created_at: string
  last_used_at: string | null
  /** False while it waits for approval (signed in with a password on a new phone). */
  approved?: boolean
  /** Whose phone it is, in an admin's list of phones waiting. */
  user_id?: number | null
  owner?: string | null
}

export const appDevicesService = {
  /** A one-time code (10 minutes) to show as a QR code. */
  async makeCode(): Promise<PairCode> {
    return (await api.post<PairCode>('/app/codes')).data
  },
  async list(): Promise<AppDevice[]> {
    return (await api.get<AppDevice[]>('/app/devices')).data
  },
  /** Phones waiting for approval: your own, or everyone's for an admin. */
  async waiting(): Promise<AppDevice[]> {
    return (await api.get<AppDevice[]>('/app/devices/waiting')).data
  },
  async approve(id: number): Promise<void> {
    await api.post(`/app/devices/${id}/approve`)
  },
  async signOut(id: number): Promise<void> {
    await api.delete(`/app/devices/${id}`)
  },
}

/** What the QR code holds: the app opens this link and signs itself in. */
export function pairLink(serverUrl: string, code: string): string {
  return `garagetracker://pair?server=${encodeURIComponent(serverUrl)}&code=${encodeURIComponent(code)}`
}

export default appDevicesService
