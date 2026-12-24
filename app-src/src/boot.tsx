import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { createBrowserRouter, RouterProvider } from 'react-router-dom'
import { AuthProvider } from './lib/auth'
import { I18nProvider } from './lib/i18n'
import RouteErrorBoundary from './shell/ErrorBoundary'
import App from './App'
import './styles.css'

// basename '/app' matches Vite's base — routes are written without the /app prefix.
// The boundary sits above AuthProvider so even a crash while deriving the auth
// context shows the bilingual error card (it only needs i18n + router context).
// One route holds the whole app, whose own <Routes> do the rest: a data router, because
// only that kind can hold a navigation back (lib/leave-guard.ts).
const router = createBrowserRouter(
  [
    {
      path: '*',
      element: (
        <RouteErrorBoundary>
          <AuthProvider>
            <App />
          </AuthProvider>
        </RouteErrorBoundary>
      ),
    },
  ],
  { basename: '/app' },
)

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <I18nProvider>
      <RouterProvider router={router} />
    </I18nProvider>
  </StrictMode>,
)
