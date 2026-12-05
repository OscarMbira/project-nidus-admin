/**
 * Admin v220 — Scope Packs smoke (list + create shell)
 * Requires SQL v273–v275 applied and a super_admin / system_admin session.
 */
import { test, expect } from '../../../fixtures/test-data.js'
import { expectPageLoaded } from '../../../helpers/page-assertions.js'

test.describe('Support Scope Packs', () => {
  test('Scope Packs list loads for super_admin', async ({ page }) => {
    const projectRole = test.info().project.name.replace('admin-', '')
    test.skip(projectRole !== 'super_admin', 'Requires super_admin')
    await page.goto('/support/scope-packs')
    await expectPageLoaded(page)
    await expect(page.getByRole('heading', { name: /Scope Packs/i })).toBeVisible()
  })

  test('Create pack page shows Create button and Audit tab', async ({ page }) => {
    const projectRole = test.info().project.name.replace('admin-', '')
    test.skip(projectRole !== 'super_admin', 'Requires super_admin')
    await page.goto('/support/scope-pack-detail?new=1')
    await expectPageLoaded(page)
    await expect(page.getByRole('heading', { name: /Create scope pack/i })).toBeVisible()
    await expect(page.getByRole('button', { name: /^Create$/i })).toBeVisible()
    await expect(page.getByText(/Audit/i).first()).toBeVisible()
  })
})
