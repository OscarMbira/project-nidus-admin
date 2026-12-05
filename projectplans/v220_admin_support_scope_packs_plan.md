# Plan v220 — Admin support scope packs

**PRD:** `projectprd/v220_admin_support_scope_packs_PRD.md`  
**Status:** Implementation complete (awaiting owner SQL apply)  
**Date:** 2026-11-28  
**SQL:** `v273`–`v276` (next free after v272 at implement time)

---

## 1. Goal

Add reusable geography **support scope packs** so Admin support staff only see/act on organisations (and related users, data requests, tickets) in their assigned territories — without duplicating roles or the Admin app — enforced server-side.

---

## 2. Locked decisions

| ID | Choice |
|----|--------|
| D1 | Reusable scope packs |
| D2 | Automatic org match via country → continent/country in pack |
| D3 | Continent and/or country |
| D4 | Super Admin **or** `support.scopes.manage` |
| D5 | Users, Organisations, Organisation Data Requests, Support tickets (+ assign picker) |
| D6 | Multi-pack union |
| D7 | Zero packs → empty (fail closed) |
| D8 | No-country orgs visible to any scoped admin |
| D9 | Scoped tickets + scoped assignee picker |
| D10 | Approve this plan, then implement |

---

## 3. Data model (admin schema)

| Table | Purpose |
|-------|---------|
| `admin.support_scope_packs` | id, display_id, name, description, is_active, audit columns |
| `admin.support_scope_pack_countries` | pack_id, country_code |
| `admin.support_scope_pack_continents` | pack_id, continent |
| `admin.support_scope_pack_admins` | pack_id, admin_user_id, assigned_at, assigned_by |

Helpers: `admin_is_unrestricted`, `admin_effective_country_codes`, `admin_account_in_scope`, `admin_has_any_scope_pack`, ticket/assignee helpers.

Permission: `support.scopes.manage`. ID Generation: `SSP` / `SSPK` for `admin.support_scope_packs`.

---

## 4. RPC / list enforcement (v1 surfaces)

Scoped RPCs wrap Organisations, Platform users, Organisation Data Requests, Support tickets + assignees. Out-of-scope detail → not found. Client falls through to legacy selects **only** when the scoped RPC is missing (pre-migration).

---

## 5. UI (Admin module)

Pack CRUD lives in the **support** federation module (`ScopePackListPage` / `ScopePackDetailPage`). Admin user edit shows assigned packs (read-only). Nav + field help + docs via SQL `v275`.

---

## 6. Todo slices

### Slice 0 — Spike
- [x] Confirm which RPCs/services back Users, Orgs, Org Data Requests, Support tickets  
- [x] Confirm `admin_users.role = 'super_admin'` unrestricted check  
- [x] Re-check next SQL version number → **v273+**

### Slice 1 — Schema + helpers
- [x] SQL: tables, RLS, permissions, ID gen, helpers (`v273`)  
- [x] Unit/SQL tests for `admin_account_in_scope` (`v276`)

### Slice 2 — Enforce on Organisations + Users lists/details
- [x] Filter + deny out-of-scope deep links (`v274` + `dataServices.js`)

### Slice 3 — Organisation Data Requests
- [x] Same scope filter on list/overview/mutations (`v274`)

### Slice 4 — Support tickets
- [x] Scoped list; scoped assignee picker; assign mutation rejects out-of-scope (`v274` + ticket detail)

### Slice 5 — Pack management UI
- [x] List/create/edit/view; assign admins; nav; field help; docs; unsaved guard; Create/Update buttons

### Slice 6 — Playwright + guide
- [x] e2e smoke: `e2e/tests/admin/support/scope-packs.spec.js`  
- [x] Module documentation + `documentation_guides` seed  
- [x] Unit tests: `supportScopeServices.test.js` (6 passed)  
- [x] Builds: `@nidus-admin/support` + `@nidus-admin/admin-mgmt` OK

---

## 7. Best-practice checklist

- [x] No per-region permission-set clones  
- [x] Server-side enforcement on all v1 surfaces  
- [x] Fail closed (D7)  
- [x] Audit pack + membership changes  
- [x] Super Admin break-glass  
- [x] Auto geography match only (no org override table in v1)  
- [x] Theme / Audit tab / DB nav / field help / ID generation

---

## 8. Risks

| Risk | Mitigation |
|------|------------|
| `countries.continent` naming inconsistent | Case-insensitive match; continents from distinct active countries |
| Orgs missing `country_code` flood all scoped admins (D8) | Count shown on pack list/detail |
| Missed RPC bypass | Scoped services; fail-closed when RPC present |
| Cross-schema RPC churn | Additive Admin→public organisation data wrappers |

---

## 9. Out of scope

Per PRD §f (sub-national, org overrides, billing/AI/impersonation scoping, Platform regional roles).

---

## 10. Approval

- [x] Owner approved via implement request (2026-11-30).  
- [x] Implementation completed through Slice 6.

---

## 11. Review / results

### SQL (run in order — owner)
1. `SQL/v273_support_scope_packs_schema.sql`
2. `SQL/v274_support_scope_enforcement_rpcs.sql`
3. `SQL/v275_support_scope_pack_crud_nav.sql`
4. `SQL/v276_support_scope_packs_tests.sql` (assertions)

### App / packages
- `packages/shared/src/supportScopeServices.js` — pack + scoped list RPCs  
- `packages/shared/src/dataServices.js` — Users/Orgs/Tickets prefer scoped RPCs; fail-closed when RPC exists  
- `packages/shared/src/defaultAdminNav.js` — Scope Packs nav fallback  
- `modules/support/src/pages/ScopePackListPage.jsx` / `ScopePackDetailPage.jsx`  
- `modules/support/src/index.jsx` — routes  
- `modules/admin-mgmt/.../AdminUserEditPage.jsx` — pack membership display  
- `modules/support/docs/Support_Scope_Packs_v220_Guide.md`  
- e2e catalog + `e2e/tests/admin/support/scope-packs.spec.js`

### Validation performed
- Vitest: `supportScopeServices.test.js` — 6/6 passed  
- Turbo build: `@nidus-admin/support`, `@nidus-admin/admin-mgmt` — success  
- UX: Create (new) / Update (edit, dirty-gated), Back, Audit tab, field help scope, export on list, parallel reference-data load on detail  
- Assignee picker uses `fetchTicketAssigneesScoped`

### Remaining (owner)
- Apply SQL v273–v276 in Supabase  
- Smoke Playwright against a live Admin session after SQL  
- Confirm ID generation rule / display_id trigger fire on first pack create
