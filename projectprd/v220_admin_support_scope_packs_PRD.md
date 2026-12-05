# PRD v220 — Admin support scope packs (org / geography)

**Status:** Interview complete — awaiting plan approval  
**Date:** 2026-11-28  
**Primary repo:** `E:\project-nidus-admin`  
**Related:** Admin Users / Organisations / Organisation Data Requests / Support tickets; `public.accounts.country_code`; `public.countries.continent`

---

## a) Problem statement

Admin today is largely **global** for active staff (especially Super Admin). As Nidus supports many organisations across countries and continents, the same console must let different support admins help **different customer groups** without:

- Duplicating the Admin app or cloning roles per region (“Africa Support Admin” as a full permission copy of “Support Admin”).
- Relying on UI-only filters (easy to bypass).
- Manually listing every organisation on every staff change.

Support tickets already have **per-ticket assignees**; what is missing is a reusable **scope** layer: *which organisations (and thus users/tickets) an admin may see and act on*.

---

## b) Solution

Separate **capability** from **scope**:

1. **Permissions** (existing `admin.role_permissions`) — *what* an admin can do.  
2. **Support scope packs** (new) — reusable geography packs (continent and/or country).  
3. **Admin ↔ pack membership** — an admin may have many packs; effective scope is the **union**.  
4. **Automatic org matching** — an organisation is in scope when `accounts.country_code` maps (via `countries`) to a country or continent in any of the admin’s packs.  
5. **Enforce in SECURITY DEFINER RPCs / queries** for Users, Organisations, Organisation Data Requests, and Support tickets (list + assign picker).  
6. Super Admin remains **unrestricted**. Non–Super Admin with **zero packs** sees **empty** scoped lists (fail closed).  
7. Orgs with **no/unknown country** are visible to **any scoped admin** (and Super Admin) — owner D8.

Management UI: create/edit packs and assign admins; gated by Super Admin **or** permission `support.scopes.manage`.

---

## c) User stories

1. As Super Admin, I create a pack “EMEA” with continents/countries and assign two support admins.  
2. As a scoped admin, Users / Organisations lists only show orgs (and their users) in my pack union.  
3. As a scoped admin, Organisation Data Requests only show in-scope orgs.  
4. As a scoped admin, Support ticket list only shows tickets tied to in-scope orgs (or equivalent org link).  
5. As a scoped admin, Assign-to only lists admins who share scope with that ticket’s org.  
6. As Super Admin, I see all orgs/users/tickets regardless of packs.  
7. As an admin with `support.scopes.manage`, I can maintain packs and memberships without being Super Admin.  
8. As operations, when an org’s `country_code` changes, pack coverage updates automatically — no re-linking the org.  
9. As a new support hire with permissions but no packs, I see empty scoped lists until assigned.  
10. As compliance, scope pack create/update/assign is audited with who/when.  
11. As Super Admin, I grant `support.scopes.manage` via existing role-permission tooling.  
12. As a scoped admin, I cannot open an out-of-scope org/user/ticket by guessing a URL/id (RPC denies).

---

## d) Implementation decisions (locked)

| ID | Topic | Choice |
|----|--------|--------|
| D1 | Scope model | **A** — Reusable scope packs (geography), not org-only lists |
| D2 | Org membership | **A** — Automatic via org country → country/continent in pack |
| D3 | Geography grain | **A** — Continent and/or country (`countries.continent` / country code) |
| D4 | Who manages packs | **B** — Super Admin **or** `support.scopes.manage` |
| D5 | Surfaces in v1 | **A** — Users, Organisations, Organisation Data Requests, Support tickets (list + assign) |
| D6 | Multi-pack | **A** — Multiple packs per admin; **union** |
| D7 | Zero packs | **A** — Fail closed (empty scoped surfaces) |
| D8 | Org with no country | **B** — Visible to any scoped admin (+ Super Admin) |
| D9 | Ticket assign | **A** — Scoped list + assignee picker filtered by shared scope |
| D10 | Process | **A** — PRD + plan → approve → implement |

### Best practices (mandatory in design)

- Least privilege; fail closed for unscoped non–super admins.  
- Do not duplicate permission sets per region.  
- Enforce scope server-side (Admin SQL / RPCs), not UI-only.  
- Super Admin break-glass unrestricted.  
- Audit scope definition and membership changes.  
- Prefer pack reuse over per-org assignment tables in v1.  
- Theme-aware Admin UI; Audit tab on pack CRUD; nav from DB; field help; success modal patterns per Admin `CLAUDE.md`.

---

## e) Testing decisions

| Seam | Done means |
|------|------------|
| Pack CRUD | Create pack with countries/continents; assign admin; audit visible |
| Auto match | Org in GB appears for pack containing Europe or GB; change country → visibility updates |
| Fail closed | Admin with perms, no packs → empty Users/Orgs/tickets |
| Super Admin | Unrestricted lists |
| RPC deny | Direct fetch of out-of-scope id returns error/empty, not data |
| Tickets | List + assignee picker respect scope |
| Playwright | Admin e2e smoke for pack assign + scoped list (where practical) |

---

## f) Out of scope (v1)

- Sub-national region/state packs.  
- Explicit org include/exclude overrides on packs.  
- Scoping billing, impersonation, AI org settings, Testing Centre, Email Centre (later slices).  
- Platform/Simulator end-user “regional admin” product roles (this is **Admin console** support scope).  
- Auto-creating packs from sales territories outside Admin.

---

## g) Further notes

- Org country source of truth: `public.accounts.country_code` → `public.countries` (`code`, `continent`, `is_active`).  
- New tables live in `admin.*` (e.g. `admin.support_scope_packs`, members, pack_countries / pack_continents).  
- Cross-schema list RPCs that today return all orgs/users must gain scope filters (Admin SQL; may extend existing `public.admin_*` helpers — document in plan; keep narrow exception discipline).  
- ID Generation rules for new pack tables (Admin rule 14).  
- Nav: Support or Admin Mgmt → Scope Packs (DB `admin.nav_nodes`).

---

## Approval

- [x] Owner locked D1–D10 (2026-11-28).  
- [ ] Owner approves `projectplans/v220_admin_support_scope_packs_plan.md`.  
- [ ] Implementation starts only after that approval.
