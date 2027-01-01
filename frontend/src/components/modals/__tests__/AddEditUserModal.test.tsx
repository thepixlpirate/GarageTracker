/**
 * Editing a user as an admin, SSO users included.
 *
 * Active is MyGarage's own kill switch: it's checked on every request, so
 * unticking it ends a live session at once, and the IdP never touches it. The
 * dialog used to lock it for SSO users and leave it out of the save, so an
 * admin couldn't disable one at all. The name belongs to the IdP, which sets it
 * on every sign-in. The email doesn't: nothing syncs it, so it's editable, and
 * sent only when changed.
 */
import { describe, it, expect, vi, beforeEach } from 'vitest'
import type { ReactNode } from 'react'
import { render, screen, fireEvent, waitFor } from '../../../__tests__/test-utils'
import { makeUser, type User } from '@/__tests__/factories'

const { put, post, t, i18n } = vi.hoisted(() => ({
  put: vi.fn(),
  post: vi.fn(),
  // Echoes the provider, so a test can see who the SSO description names.
  t: (key: string, opts?: { provider?: string }): string =>
    opts?.provider ? `${key} ${opts.provider}` : key,
  i18n: { language: 'en', changeLanguage: (): Promise<void> => Promise.resolve() },
}))
vi.mock('@/services/api', () => ({ default: { put, post } }))
vi.mock('sonner', () => ({ toast: { error: vi.fn(), success: vi.fn() } }))
vi.mock('react-i18next', () => ({
  useTranslation: () => ({ t, i18n }),
  Trans: ({ children }: { children: ReactNode }) => children,
  initReactI18next: { type: '3rdParty', init: () => {} },
}))

import AddEditUserModal from '../AddEditUserModal'

const account = (overrides: Partial<User> = {}): User => makeUser({
  id: 7,
  username: 'dana',
  email: 'dana@example.com',
  full_name: 'Dana',
  is_active: true,
  is_admin: false,
  auth_method: 'oidc',
  oidc_provider: 'Rauthy',
  oidc_relink_until: null,
  created_at: '2026-01-01T00:00:00',
  updated_at: '2026-01-01T00:00:00',
  last_login: null,
  relationship: null,
  relationship_custom: null,
  show_on_family_dashboard: true,
  family_dashboard_order: 0,
  ...overrides,
})

// activeAdminCount defaults to 1 so every test runs with a last admin in the
// house, and only the edited user's own flags decide whether it's them.
const renderEdit = (user: User, { currentUserId = 1, activeAdminCount = 1 } = {}): void => {
  render(
    <AddEditUserModal
      isOpen
      onClose={vi.fn()}
      onSave={vi.fn()}
      user={user}
      currentUserId={currentUserId}
      activeAdminCount={activeAdminCount}
    />,
  )
}

/** Saves the dialog and returns the body of the one PUT it made. */
const save = async (): Promise<Record<string, unknown>> => {
  fireEvent.click(screen.getByRole('button', { name: 'common:update' }))
  await waitFor(() => expect(put).toHaveBeenCalledTimes(1))
  const [url, body] = put.mock.calls[0] as [string, Record<string, unknown>]
  expect(url).toBe('/auth/users/7')
  return body
}

beforeEach(() => {
  vi.clearAllMocks()
  put.mockResolvedValue({ data: {} })
})

describe('AddEditUserModal', () => {
  it('asks for no email, and a save sends none', async () => {
    renderEdit(account({ auth_method: 'local' }))
    expect(screen.queryByDisplayValue('dana@example.com')).toBeNull()
    expect(screen.queryByRole('checkbox', { name: 'modal.activeUser' })).toBeNull()
    const body = await save()
    expect(body).not.toHaveProperty('email')
    expect(body).toHaveProperty('full_name', 'Dana')
  })

  it('names the provider and says active status can be edited', () => {
    renderEdit(account())
    expect(screen.getByText('modal.oidcUserDescriptionEditable Rauthy', { exact: false })).toBeInTheDocument()
  })

  it("keeps an SSO user's name locked, with the only managed-by hint", () => {
    renderEdit(account())

    expect(screen.getByDisplayValue('Dana')).toBeDisabled()
    expect(screen.getAllByText('modal.managedByOidc')).toHaveLength(1)
  })
})

describe('AddEditUserModal drawer', () => {
  it('is a nested drawer titled for the edit, with Save in the footer', () => {
    renderEdit(account())
    expect(screen.getByRole('dialog', { name: 'modal.editUser' })).toHaveClass('z-drawer-nested')
    const update = screen.getByRole('button', { name: 'common:update' })
    expect(update.closest('footer')).not.toBeNull()
    expect(update).toHaveAttribute('form', 'add-edit-user-form')
    expect(update.closest('form')).toBeNull()
  })

  // Family nulls the user in the same render that closes this, so without the
  // latch the slide-out flashes a blank Add user form.
  it('keeps showing the edited user while it slides out', () => {
    const props = { onClose: vi.fn(), onSave: vi.fn(), currentUserId: 1, activeAdminCount: 1 }
    const { rerender } = render(<AddEditUserModal isOpen user={account()} {...props} />)
    rerender(<AddEditUserModal isOpen={false} user={null} {...props} />)

    expect(screen.getByRole('dialog', { name: 'modal.editUser' })).toBeInTheDocument()
    expect(screen.getByDisplayValue('Dana')).toBeInTheDocument()
  })

  // The latch holds whoever was open, not the last real user, so an Add after
  // an Edit still slides out as Add.
  it('an Add opened after an Edit keeps the Add title while it slides out', () => {
    const props = { onClose: vi.fn(), onSave: vi.fn(), currentUserId: 1, activeAdminCount: 1 }
    const { rerender } = render(<AddEditUserModal isOpen user={account()} {...props} />)
    rerender(<AddEditUserModal isOpen={false} user={null} {...props} />)
    fireEvent.transitionEnd(screen.getByTestId('drawer'))
    expect(screen.queryByTestId('drawer')).not.toBeInTheDocument()

    rerender(<AddEditUserModal isOpen user={null} {...props} />)
    expect(screen.getByRole('dialog', { name: 'modal.addUser' })).toBeInTheDocument()
    rerender(<AddEditUserModal isOpen={false} user={null} {...props} />)

    expect(screen.getByRole('dialog', { name: 'modal.addUser' })).toBeInTheDocument()
    expect(screen.queryByRole('dialog', { name: 'modal.editUser' })).not.toBeInTheDocument()
  })
})
