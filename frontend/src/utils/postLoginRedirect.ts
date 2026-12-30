/**
 * Where to go after signing in: always the family map.
 * (The old mobile Quick Entry page is gone; the app does that now.)
 */
export function resolvePostLoginRoute(_user?: { mobile_quick_entry_enabled?: boolean }): string {
  return '/'
}
