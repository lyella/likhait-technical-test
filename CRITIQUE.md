# Codebase Critique & Recommendations

While completing the assigned tickets I reviewed the wider codebase. Below are the issues I found, ranked by severity, each with evidence and a recommendation. Several were **confirmed by actually running the project** (a clean `docker compose up` does not work out of the box). Items marked **✅ Fixed** are addressed in the PRs noted; items marked **Recommended** are left as proposals to keep each PR focused.

Legend: 🔴 high · 🟠 medium · 🟡 low

---

## Build & run blockers (the project does not run out of the box)

### 🔴 The backend image fails to build — missing `libyaml-dev` ✅ Fixed (PR: dockerfile-libyaml-build)
`backend/Dockerfile` installs `build-essential … git` but not `libyaml-dev`. `bundle install` then fails compiling the `psych` native extension (`checking for yaml.h… no`), so the backend image never builds and `docker compose up` dies immediately. `psych` is pulled in transitively via `debug → irb → rdoc → psych`.
**Fix:** add `libyaml-dev` to the apt-get list.

### 🔴 Two competing schema sources — `db/init.sql` vs Rails migrations ✅ Fixed (this PR)
`db/init.sql` is mounted into the MySQL container's init directory and **creates its own `categories`/`expenses` tables and seed rows** — but with a different shape than Rails: it gives `expenses` a `payer_name` column and **no `date` column**, uses `ON DELETE RESTRICT`, and seeds a different 5-category set. On boot, MySQL runs `init.sql` first, then the backend runs `rails db:migrate && rails db:seed`. Because the migration uses `create_table … if_not_exists: true`, Rails **skips** creating the (correctly shaped) tables, and `rails db:seed` then crashes (`unknown attribute 'date'`, and `payer_name` is `NOT NULL` with no default). I reproduced this end to end. The init.sql foreign key (`expenses_ibfk_1`) also blocks `rails db:schema:load` from rebuilding the schema.
**Fix:** reduce `db/init.sql` to only creating the databases (and granting the app user the test DB), and let Rails own schema + seeds — a single source of truth. (Reconcile delete semantics too: `init.sql` used `ON DELETE RESTRICT`, the Rails association uses `dependent: :destroy`.)

### 🟡 Windows checkouts rewrite scripts to CRLF and break the containers ✅ Hardened (this PR — `.gitattributes`)
Not a repo defect (the scripts are stored as LF), but with Git's `core.autocrlf=true` on Windows, `backend/bin/*` get checked out with CRLF, which breaks their `#!/usr/bin/env ruby` / `#!/bin/bash` shebangs inside the Linux container (`/usr/bin/env: 'ruby\r': No such file or directory`). Reviewers on macOS/Linux won't hit this.
**Fix:** add a `.gitattributes` forcing `eol=lf` so the scripts stay LF on every platform.

---

## Correctness

### 🔴 Month/year filter queries `created_at` instead of the expense `date` ✅ Fixed (PR: bug-001)
`Api::ExpensesController#index` filtered the calendar month by `created_at` (row insertion time) rather than the user's `date`. This is a data-correctness bug distinct from the list-ordering issue: an expense that *occurred* in May but was *entered* in June showed under June. Masked by `db/seeds.rb`, which sets `created_at == date`. Fixed alongside the ordering bug.

### 🟠 No model-level validations — invalid data is silently accepted ✅ Partially fixed (PRs: feature-001, bonus-001) · Recommended (remainder)
`Expense` and `Category` shipped with no validations; the controllers' `422 { errors: [...] }` branch was effectively dead code. The request spec even asserts that a **negative amount** and an **empty description** return `201 Created`. Category creation needed validations to return a clean 422 instead of a raw `RecordNotUnique` (500).
**Fixed:** `Category` name (presence + case-insensitive uniqueness + length) in feature-001; `Expense` `date` (presence + not-in-future) in bonus-001.
**Recommended:** add `validates :description, presence: true` and `validates :amount, numericality: { greater_than: 0 }` to `Expense`, and flip the two misleading "with invalid parameters" specs to expect `422` / `change.by(0)`. (Left out of bonus-001 deliberately so it stayed date-only and didn't rewrite unrelated tests.)

### 🟠 Timezone: "today" was computed in UTC ✅ Fixed (PR: bonus-001)
The future-date validation compares against `Date.current`. With the default UTC timezone, a user a day ahead of UTC (e.g. AEST) had their legitimate "today" rejected as future — reproduced in the browser. Set `config.time_zone = "Australia/Sydney"`.

### 🟠 No `RecordNotFound` handling on update/destroy — Recommended
`ExpensesController#update`/`#destroy` call `Expense.find(params[:id])` with no rescue, and `ApplicationController` is empty. A missing id raises `ActiveRecord::RecordNotFound` and surfaces as Rails' default error page rather than the JSON `{ errors: [...] }` contract the rest of the API uses.
**Fix:** `rescue_from ActiveRecord::RecordNotFound, with: :not_found` in `ApplicationController` returning `render json: { errors: ['Not found'] }, status: :not_found`.

---

## Architecture

### 🔴 Category dropdown was hardcoded and decoupled from the API ✅ Fixed (PR: feature-001)
The expense form's category list came from a frontend constant (`EXPENSE_CATEGORIES`), not `GET /api/categories`. There were effectively **three** category lists (this constant, `db/seeds.rb`, and `db/init.sql`) that only agreed by convention, and `createExpense` resolved the chosen name → id via `categories.find(...)`, silently dropping `category_id` if the name wasn't found server-side. feature-001 makes the API the single source for the dropdown.

### 🟠 `createExpense` does an extra round-trip and a fragile name→id lookup — Recommended
`services/api.ts#createExpense` fetches **all** categories on every create to translate the selected name into a `category_id`. Now that the dropdown is API-fed, the form could carry the `category_id` directly and post it, removing the extra request and the name-matching fragility.

---

## Testing & CI

### 🔴 CI never runs the RSpec suite ✅ Fixed (this PR)
`.github/workflows/ci.yml`'s test job runs `bin/rails db:test:prepare test test:system` — Rails' **Minitest** runner and system tests — not `bundle exec rspec`. The entire RSpec suite (the project's actual tests) was never gating PRs.
**Fix:** run `bundle exec rspec` (and drop `test:system`, as there are no system tests).

### 🟠 Existing specs encoded the bugs ✅ Fixed (PRs: bug-001, bonus-001)
The ordering spec was titled "descending order by created_at" with same-day fixtures, so it could never catch the date-ordering bug; the "invalid parameters" specs asserted invalid data succeeds. Addressed where in scope.

---

## Performance

### 🟠 No index on `expenses.date` — Recommended
Once ordering/filtering key off `date` (bug-001), both the `ORDER BY` and the month `WHERE` hit an unindexed column; `db/schema.rb` indexes only `category_id`. (`db/init.sql` even indexed the wrong column — `created_at`.) On the seeded dataset (~2 years × 3–8/day) every listing is a full scan + filesort.
**Fix:** a migration adding `add_index :expenses, [:date, :id]` (composite to support the date-desc + id tiebreaker).

### 🟠 Pagination is client-side only — Recommended
`GET /api/expenses` returns the entire filtered set unbounded; `CalendarExpenseTable` slices 10 in memory. The `Pagination` component never reduces transfer or query cost.
**Fix:** accept `page`/`per_page`, apply `.limit/.offset`, and return a total count (envelope or `X-Total-Count`).

---

## Security

### 🟠 CORS is wide open with no environment gating — Recommended
`config/initializers/cors.rb` allows `origins "*"` with all mutating methods, in every environment, on an API-only app with no CSRF layer. Fine for a localhost demo, risky if deployed.
**Fix:** drive origins from an env var allowlist (e.g. `ENV.fetch("FRONTEND_ORIGIN", "http://localhost:5173")`) and avoid `*` outside development.

---

## Frontend polish (Recommended)

- 🟡 **No error UI for load failures** — `HistoryPage.fetchExpenses` and delete only `console.error`/`alert`; a failed load shows a stale/empty table with no message. Surface a user-visible error state. (The new category modal does surface server errors inline — that pattern could be reused.)
- 🟡 **`categoryEmojis.ts` drift** — `CATEGORY_EMOJIS` has no entry for `Personal` (and none for user-created categories), so they fall back to 📦 identical to `Other`. Drive emoji from the same source as categories, or make the fallback intentional.
- 🟡 **Modal accessibility** — the shared `vibes/Modal` has no focus trap, `role="dialog"`/`aria-modal`, or focus restoration. A single-file change benefits every modal in the app.

---

### Summary
The assigned tickets are complete, tested, and verified live. Beyond them, the most impactful findings are the ones that stop the project running out of the box (`libyaml-dev`, `init.sql` vs Rails schema, and — for Windows contributors — line endings) and the CI not running the real test suite. Those are fixed here and in the dockerfile PR; the remaining items are scoped as recommendations to keep each PR reviewable.
