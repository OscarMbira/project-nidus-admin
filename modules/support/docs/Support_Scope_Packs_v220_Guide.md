# Support Scope Packs (Admin v220)

Reusable **geography packs** limit which organisations, platform users, organisation data requests, and support tickets a support admin can see. Super Admins stay unrestricted.

## Who manages packs

- Permission: `support.scopes.manage` (Super Admin and System Admin by default).
- Nav: **Support → Scope Packs** (`/support/scope-packs`).

## How scope works

1. Create a pack with a name, optional description, and one or more **continents** and/or **countries**.
2. Assign one or more Admin users to the pack.
3. An admin’s effective country set is the **union** of all active packs they belong to (continents expand via active rows in `countries`).
4. Organisations match by `accounts.country_code`. Organisations with **no country** remain visible to every admin who has at least one pack (data-quality path).
5. Admins with **zero** packs see empty lists (fail closed). Super Admins are never filtered.

## Surfaces filtered in v1

- Organisations list and detail
- Platform users list and detail
- Organisation Data Requests / overview / legal hold (scoped)
- Support tickets list; ticket assign and assignee picker (assignee must share scope with the ticket’s organisation)

## Admin user detail

On **Admin Users → View/Edit**, the **Support scope packs** panel lists packs assigned to that admin (read-only). Assignments are edited on the pack itself.

## Run order (SQL)

1. `SQL/v273_support_scope_packs_schema.sql`
2. `SQL/v274_support_scope_enforcement_rpcs.sql`
3. `SQL/v275_support_scope_pack_crud_nav.sql`
4. `SQL/v276_support_scope_packs_tests.sql` (assertions; optional in production)

## Out of scope

Sub-national regions, per-organisation override tables, billing/AI/impersonation scoping, and Platform regional roles.
