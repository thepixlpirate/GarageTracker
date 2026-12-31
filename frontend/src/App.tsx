import { lazy, Suspense } from 'react'
import { BrowserRouter, Routes, Route, Navigate } from 'react-router-dom'
import { QueryClientProvider } from '@tanstack/react-query'
import { ReactQueryDevtools } from '@tanstack/react-query-devtools'
import { ErrorBoundary } from './components/ErrorBoundary'
import { AuthProvider } from './contexts/AuthContext'
import { ThemeProvider } from './contexts/ThemeContext'
import { AccentProvider } from './contexts/AccentContext'
import ProtectedRoute from './components/ProtectedRoute'
import Layout from './components/Layout'
import InstallPrompt from './components/InstallPrompt'
import AppToaster from './components/AppToaster'
import { ConfirmProvider } from './components/ui'
import { useLanguageSync } from './hooks/useLanguageSync'
import { useAccentSync } from './hooks/useAccentSync'
import { useThemeSync } from './hooks/useThemeSync'
import { useDateFormatSync } from './hooks/useDateFormatSync'
import { basePath } from './utils/basePath'
import { queryClient } from './lib/queryClient'

// Eager load login/register for instant access
import Login from './pages/Login'
import Register from './pages/Register'
import OIDCSuccess from './pages/OIDCSuccess'
import LinkAccount from './pages/LinkAccount'

// Lazy load all other pages for performance
const SharedLocation = lazy(() => import('./pages/SharedLocation'))
const WallDisplay = lazy(() => import('./pages/wall/WallDisplay'))
const FamilyMap = lazy(() => import('./pages/hub/FamilyMap'))
const Garage = lazy(() => import('./pages/garage/Garage'))
const VehicleView = lazy(() => import('./pages/garage/VehicleView'))
const ActivityFeed = lazy(() => import('./pages/hub/ActivityFeed'))
const DrivingWeek = lazy(() => import('./pages/hub/Activity'))
const DrivingReport = lazy(() => import('./pages/hub/DrivingReport'))
const Settings = lazy(() => import('./pages/Settings'))
const DriverProfile = lazy(() => import('./pages/DriverProfile'))

// Dev-only primitive gallery. `import.meta.env.DEV` is statically replaced at
// build time, so Rollup drops this chunk entirely from production bundles —
// while validate-reachability.ts, which reads import specifiers as text, still
// walks into it. That combination is what lets ALLOWLIST stay empty.
const UIGallery = import.meta.env.DEV
  ? lazy(() => import('./components/ui/gallery/Gallery'))
  : null
// Loading component
const LoadingFallback = () => (
  <div className="flex items-center justify-center min-h-screen bg-garage-bg">
    <div className="text-garage-text-muted">Loading...</div>
  </div>
)

/** Syncs language + UI accent + theme + date format with the authenticated user's DB preferences. */
function PreferenceSyncProvider({ children }: { children: React.ReactNode }) {
  useLanguageSync()
  useAccentSync()
  useThemeSync()
  useDateFormatSync()
  return <>{children}</>
}

function App() {
  return (
    <ErrorBoundary>
      <ThemeProvider>
        <AccentProvider>
        {/* Above AuthProvider: it reads public settings through this cache. */}
        <QueryClientProvider client={queryClient}>
        <AuthProvider>
          <PreferenceSyncProvider>
          <BrowserRouter basename={basePath() || undefined}>
            <ConfirmProvider>
            <Suspense fallback={<LoadingFallback />}>
              <Routes>
                {/* Public routes */}
                <Route path="/login" element={<Login />} />
                <Route path="/register" element={<Register />} />
                <Route path="/auth/oidc/success" element={<OIDCSuccess />} />
                <Route path="/auth/link-account" element={<LinkAccount />} />
                {/* GarageTracker guest links: no sign-in, the link is the key. */}
                <Route path="/share/:token" element={<SharedLocation />} />
                <Route path="/wall" element={<WallDisplay />} />
                {UIGallery ? <Route path="/__ui" element={<UIGallery />} /> : null}

                {/* Protected routes */}
                <Route element={<ProtectedRoute />}>
                  {/* The old Quick Entry page: the app does this now. */}
                  <Route path="/quick-entry" element={<Navigate to="/" replace />} />

                  <Route path="/" element={<Layout />}>
                    {/* The same four tabs as the app. */}
                    <Route index element={<FamilyMap />} />
                    <Route path="garage" element={<Garage />} />
                    <Route path="vehicles/:vin" element={<VehicleView />} />
                    <Route path="activity" element={<ActivityFeed />} />
                    <Route path="activity/driving" element={<DrivingWeek />} />
                    <Route path="driving/:userId" element={<DrivingReport />} />
                    <Route path="settings" element={<Settings />} />
                    <Route path="profile" element={<DriverProfile />} />
                    {/* Old pages from before the rebuild: send bookmarks somewhere useful. */}
                    <Route path="safety" element={<Navigate to="/activity" replace />} />
                    <Route path="map" element={<Navigate to="/" replace />} />
                    <Route path="family" element={<Navigate to="/settings" replace />} />
                    <Route path="*" element={<Navigate to="/" replace />} />
                  </Route>
                </Route>
              </Routes>
            </Suspense>
            <InstallPrompt />
            <AppToaster />
            </ConfirmProvider>
          </BrowserRouter>
          </PreferenceSyncProvider>
        </AuthProvider>
        <ReactQueryDevtools initialIsOpen={false} />
        </QueryClientProvider>
        </AccentProvider>
      </ThemeProvider>
    </ErrorBoundary>
  )
}

export default App
