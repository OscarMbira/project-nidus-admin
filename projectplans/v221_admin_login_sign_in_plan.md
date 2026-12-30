# v221 — Admin sign-in page (plan)

**Monorepo PRD / plan:** `E:\project-nidus\projectprd\v1364_landing_page_conversion_fixes_PRD.md` · `E:\project-nidus\projectplan\v1364_landing_page_conversion_fixes_plan.md`  
**Status:** Implemented · **Date:** 2026-12-30  
Admin remains sign-in only (D8).

Admin has no public marketing landing. `/` redirects to `/dashboard`, then to `/login` when unsigned. This plan only fixes the sign-in page.

SQL numbers are not reserved here. If a field-help seed is needed, list `E:\project-nidus-admin\SQL\` and take max+1 (rule 18.0).

---

## 1. Goal

Make `/login` look like an official invite-only operator page: product identity, light and dark mode, a 2FA hint, and a support path. Do not add pricing, testimonials, or a trial button. Keep Admin unlisted on the brand site.

---

## 2. Current file

`shell/src/pages/auth/AdminLogin.jsx`

Live problems (2026-12-29):

- No product name or logo
- Dark-only `bg-gray-950`
- Continue button is `bg-gray-700`
- First screen does not say that an authentication code follows
- No locked-out support path
- Field help already exists for email, password and authentication code

---

## 3. Changes

- [x] Add **Nidus Admin**, logo or wordmark, and “Authorised operators only”.
- [x] Theme-aware page shell: `bg-gray-50 dark:bg-gray-900` (or the Admin equivalent of rule 28.1). No lone `bg-gray-950`.
- [x] Primary button uses a solid CTA (`bg-blue-600 text-white` or Admin accent), not gray-700.
- [x] First screen copy: a second authentication step follows.
- [x] Support path for a locked-out operator (existing Admin support contact or docs). No public signup.
- [x] Keep 2FA submit flow as it is.
- [x] If any new field or help text is added, seed `admin.field_help` in the next Admin SQL file. Do not read `public.field_help`.
- [x] Tests: product name visible, 2FA hint visible, theme classes present, no “Start free trial”.
- [x] Browser-check `/login` in light and dark mode.

---

## 4. Out of scope

- Admin marketing homepage
- Changing invite, activation, or 2FA setup flows
- Listing Admin on the brand site

---

## 5. Review

`AdminLogin.jsx` now shows Nidus Admin, Authorised operators only, the 2FA hint, a Theme toggle, and a locked-out line. Continue uses `bg-blue-600`. Existing email/password/code field help is unchanged. Browser check: light and dark layouts both readable.
