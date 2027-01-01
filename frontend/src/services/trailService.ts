/**
 * How long the server keeps everyone's location trail (Settings › Keep the
 * location trail). Stored with the server's tracking settings.
 */
import api from './api'

export interface TrailSettings {
  telemetry_retention_days: number
}

export const trailService = {
  async get(): Promise<TrailSettings> {
    return (await api.get<TrailSettings>('/livelink/settings')).data
  },
  async setDays(days: number): Promise<TrailSettings> {
    return (await api.put<TrailSettings>('/livelink/settings', { telemetry_retention_days: days })).data
  },
}
