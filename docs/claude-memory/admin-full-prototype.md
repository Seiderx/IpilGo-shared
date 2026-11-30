---
name: admin-full-prototype
description: "2026-11-30 user asked to redesign whole admin fresh; built one full clickable prototype (every page, no switches); awaiting feedback, NOT built in code"
metadata:
  node_type: memory
  type: project
  originSessionId: 4e8397e5-476b-4a53-aafa-a1d2d6a3b8ab
  modified: 2026-11-30T00:54:52.838Z
---

**FINAL - USER CONFIRMED 2026-11-30 ("i am satisfied").** Not built in admin code yet; build only on explicit go. Copies: design-refs/admin-v2/ (gen-mock7.mjs + admin-full-prototype.html; untracked). Last extras: card hover (lift, shadow, coral edge, photo zoom), staggered blur-fade page transition (title letter reveal + blocks stagger, animation-fill backwards so hover still works).

2026-11-30 user said "redesign everything, hard time figuring out how this will turn out". Earlier mockups (see [[admin-popup-build]]) drew only 3 pages + option switches, so user could not picture the final admin.

New approach: ONE complete clickable prototype, all pages drawn, no option switches: https://claude.ai/artifact/3DdjfKNXpLkPv1xQQQfSXg (generator scratchpad gen-mock7.mjs, photos from old scratchpad 8092d2d1.../photos).
Layout: left side menu (flat plain words: Home, Tourists, Owners, Places, Events, Reviews, Booking problems; "More": Fares, Safety alerts, Analytics, Reports, Activity log, Admins), phone = menu button drawer. Inbox icon top right = To do (calm list, Review opens popup). Home = greeting, "N things waiting" line, 4 clickable stat cards, visitors chart, coming-up events, most visited cards. Lists = picture cards, short search right, chip filters with counts, load-as-you-scroll. Click card = center popup (photo/avatar, 3 facts, tabs, buttons lower right).

Style v2 (2026-11-30, from user's TikTok ref @settigation "Admin Dashboard V15": floating dark rounded icon rail, soft gradient bg, white rounded cards, dark selected chip): own "Ipil coast" palette - deep sea rail #0E3B47→#155566, sky #DDEFF2 → sand #F6EEE2 → blush #F9E6DE gradient bg, sunset coral #EE6C4D highlights (active marker, counts, latest chart bar, switches), white cards r20 soft shadow. Rail = icon + small label, extra pages behind "More" popover. Departs from old admin "no shadows/gradients" rule on purpose.

Lists = PAGINATION (user: scrolling is chaotic/tiring), 12 cards per page, pager below: "1–12 of 186" left, ‹ 1 … 4 5 6 … 16 › right; resets to page 1 on filter/search/sort. No load-as-you-scroll.

v3 (2026-11-30): To do IN rail (2nd item, coral count), removed from Home and top bar. To do page = tabs per task kind (New owners, Reopen accounts, New places, New admins, Reported reviews, Booking problems[open only]), each kind own card + 2 action buttons + "Open in <page> ↗" link that jumps to that page filtered, right page number, card ringed coral. Tourists/Owners/Places 15 per page, others 12. Rail icon-only with dark bubble label sliding out on hover (video's hover); phone drawer keeps labels.

Late refund rule (built 2026-11-30): owner ignoring an ordered refund 3 days after notice is auto-suspended (hourly cron, root cad1f34); suspended owner screen lists refunds + "I've refunded" + Contact IpilGo (owner 68d849c, needs release). Admin real panel has NO alert yet; mockup To do has "Owner sent late refund, reopen account?" (Keep suspended / Reopen account) - include when building new admin. Admin Booking problems Payments tab removed (admin 4cf3d3b): payments go to private owners.

How to apply: wait for user feedback; tweak prototype; build in admin code only after explicit go. Lesson: show whole product, not partial pages with toggles.
