import { Activity, Car, Map, Settings } from 'lucide-react'
import type { IconType } from '../ui/types'

export interface NavItem {
  to: string
  /** Consumed ONLY by MobileTabBar. The inline/stacked desktop links render
   *  text-only (prototype §C2). Kept required so one NavItem type serves both
   *  lists rather than splitting into two shapes. */
  icon: IconType
  /** Namespace-qualified so validate-i18n-usage resolves it from this
   *  binding-less module (G5). Read back as t(item.labelKey). */
  labelKey: string
}

/** The four tabs, the same as the app (plus Settings), everywhere. */
const MAIN: NavItem[] = [
  { to: '/', icon: Map, labelKey: 'nav:map' },
  { to: '/garage', icon: Car, labelKey: 'nav:garage' },
  { to: '/activity', icon: Activity, labelKey: 'nav:activity' },
  { to: '/settings', icon: Settings, labelKey: 'nav:settings' },
]

export const DESKTOP_NAV_ITEMS: NavItem[] = MAIN
export const MOBILE_NAV_ITEMS: NavItem[] = MAIN
/** Nothing behind a More menu any more. */
export const MOBILE_MORE_ITEMS: NavItem[] = []

/** The sidebar on a computer. */
export interface NavGroup {
  /** nav: key for the group's heading. */
  labelKey: string
  items: NavItem[]
}

export const SIDE_NAV_GROUPS: NavGroup[] = [{ labelKey: 'nav:groupApp', items: MAIN }]
