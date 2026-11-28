---
name: admin-restructure-plan
description: "2026-11-29 admin restructure (menu by subject, row side panels, stat-card tabs, paging) - mockup stage, NOT built; awaiting user \"go\""
metadata:
  node_type: memory
  type: project
  originSessionId: e599243f-fd28-41d9-b2ba-1df820e1b0dd
  modified: 2026-11-28T21:09:02.704Z
---

2026-11-29 user asked to regroup admin by relations and stop long lists. Mockup only, no admin code changed.

Plan shown: same teal top bar, dropdowns renamed People (Tourists, Owners, Admins) / Places (Destinations, Events, Fares, Safety alerts) / Feedback (Reviews, Booking problems) / Insights (Analytics, Reports, Activity log). Number cards become clickable tabs (picked one teal). Click a row = side panel (reuse existing .split/.detail CSS) with photo cover or avatar header, 3 fact tiles, tabs of related items (latest 5 + Show all). Pages of 25 everywhere. Booking problems' refunds-owed list becomes a tab. Owner-managed places: panel button "View full details", admin-managed: "Edit". Server-side paging for big pages offered, no answer yet.

User feedback: first options page too chaotic (gave "heart attack") - show ONE plan, calm. Wants mockups that look exactly like the real admin; then said too plain, wanted life (real photos, avatars, stars, date tiles added in v5).

Mockup: https://claude.ai/artifact/Tt7jcaCbJtgHnRpuWSgcsg built by scratchpad gen-mock2.mjs from real index.css + logo + 14 destination photos (scratchpad may be wiped).

Related: [[admin-audit-2026-11-06]], [[neat-organized-ui]]
