---
name: frontend
description: Material 3 + Stimulus conventions for views, JS, and SCSS. Use when building or changing UI — buttons, cards, Stimulus controllers, styles.
---

# Frontend conventions

## Material 3

- Buttons: existing classes only — `m3-btn m3-btn--{filled,outlined,tonal,text}`.
- `md-*` web components (icon buttons etc.) come from `app/javascript/material/`.
- **Gotcha:** `data-action` on an `md-*` component needs an explicit event prefix (`data-action="click->foo#bar"`); the bare `foo#bar` shorthand silently fails to bind on web components.

## Stimulus

- Controllers in `app/javascript/controllers/`; after adding one, regenerate the manifest: `bin/rails stimulus:manifest:update` (`index.js` is auto-generated — don't hand-edit).
- Every controller with real logic gets a Vitest unit test in `spec/javascript/controllers/` (`yarn test`), plus system-spec coverage where it matters.
- Pages are Turbo-driven — no full-page-load assumptions; clean up in `disconnect()`.
- Turbo 8, with hover prefetch switched off in `layouts/_turbo_meta` (a new layout must render it; `spec/requests/turbo_prefetch_spec.rb` enforces that). Morphing refreshes and view transitions are not enabled. Turbo-runtime behaviour the app leans on is pinned in `spec/javascript/turbo_runtime.test.js` and `spec/system/turbo_drive_spec.rb`.

## SCSS & bundling

- Styles live in `app/assets/stylesheets/components/_*.scss`, one partial per component, imported from `application.scss`. Add a new partial rather than growing an existing one.
- esbuild bundles `app/javascript/*.*` → `app/assets/builds/`; `bin/dev` runs the watchers. If a change isn't showing, the watcher isn't running (`yarn build` / `yarn build:css` to force).
- `abraham.js` (onboarding tour) is a separate non-deferred bundle — `Shepherd`/`Abraham`/`Cookies` must exist before body-end scripts; don't fold it into `application.js`.

## Fonts & third parties

- Fonts are self-hosted (`app/assets/fonts`, `@font-face` in `base/_fonts.scss`); never link a third-party stylesheet or a blocking third-party script from a layout (`spec/requests/font_loading_spec.rb`, `e2e/gates/third_party.spec.ts`).
- The icon font is a **subset**: after using a new Material Symbols icon run `bin/rails fonts:material_symbols` and commit the font + list, or it renders as its name in text (`spec/lib/material_symbols_spec.rb` fails first).

## Mobile

- Everything ships at phone width too — system specs run desktop **and** mobile viewports (`across_viewports`). Prefer scrollable/wrapping layouts over fixed widths (see `_segmented.scss`); the tour skips steps whose target is hidden on mobile.
