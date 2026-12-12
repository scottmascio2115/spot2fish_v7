---
name: admin
description: Conventions for admin surfaces (dashboard, analytics, reports queue, metrics/charts). Use when adding or changing anything under app/controllers/admin/ or admin charts.
---

# Admin surfaces

Everything admin lives under the `Admin::` namespace and inherits `Admin::BaseController`: admin auth gate (`authorize_admin!` → redirect non-admins), `ensure_eula!`, `layout "admin"`, and the sidebar pending-reports badge (`set_sidebar_counts`). **New admin controllers inherit from it — never gate ad hoc.** Admin access = `User#admin`.

Controllers: `dashboard` (KPIs/charts + user/message utilities), `analytics` (AI usage, engagement, funnel/retention, growth/moderation), `reports` (moderation queue, pairs with `Reportable` + `reports_helper.rb`), `email_prospects`.

## Metrics: one home

**All aggregation queries belong in `AdminMetrics`** (`app/services/admin_metrics.rb`) so controllers/views stay thin. Return shapes are Chartkick-ready:

- scalars bare; single series as `{ Date => count }`; multi-series as `[{ name:, data: }, …]`.
- Trend windows default to 30 days (`days:` kwarg).

Don't put `.group(...).count` calls in controllers or views — add a method to `AdminMetrics` and spec it.

## Charts

`chartkick` + Chart.js, in their own `admin.js` bundle that only `layouts/admin` loads (keep them out of `application.js`: every angler downloads that). Use the Chartkick helpers (`line_chart`, `column_chart`, …) in views; no hand-rolled canvas.

## Gotcha: ThrottleLog retention

AI-usage trends read `ThrottleLog`, which `ThrottleLog.prune!` trims to ~2 days — prompt-trend charts only have that much history, and **changing how usage is logged breaks the analytics charts** (see the `skipper-ai` skill). Don't "fix" a short-looking chart by widening the query; the data simply isn't there.

## Testing

Request specs must cover both the admin path and the non-admin redirect. Prosopite applies here too — batch per-row lookups in queue/list views.
