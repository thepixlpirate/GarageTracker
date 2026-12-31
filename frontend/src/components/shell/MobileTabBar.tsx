import { NavLink } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { useNavItems } from './useNavItems'

const SLOT = 'flex min-w-0 flex-1 cursor-pointer flex-col items-center justify-center rounded-row px-0.5 py-2 transition-colors'
const ACTIVE = 'text-(--accent-fg) bg-(--accent-soft)'
const IDLE = 'text-text-mute hover:text-text'
const LABEL = 'mt-1 w-full truncate text-center text-xs'

/**
 * The phone bottom bar (`md:hidden`): Map, Garage, Activity and Settings,
 * like the app. Pads for the home indicator.
 */
export default function MobileTabBar() {
  const { mobile } = useNavItems()
  const { t } = useTranslation('nav')
  return (
    <nav data-tab-bar className="fixed bottom-0 left-0 right-0 z-nav border-t border-hair bg-(--color-nav) pb-safe-bottom backdrop-blur-[12px] md:hidden">
      <div className="flex h-16 items-center gap-0.5 px-1">
        {mobile.map((item) => {
          const Icon = item.icon
          return (
            <NavLink
              key={item.to}
              to={item.to}
              end={item.to === '/'}
              className={({ isActive }) => `${SLOT} ${isActive ? ACTIVE : IDLE}`}
            >
              <Icon aria-hidden="true" className="h-5 w-5 shrink-0" />
              <span className={LABEL}>{t(item.labelKey)}</span>
            </NavLink>
          )
        })}
      </div>
    </nav>
  )
}
