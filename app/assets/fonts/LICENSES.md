# Fonts served by the app

Both fonts are served from the app's own fingerprinted assets (`/assets/…`),
never from a third-party host. Both licences permit redistribution and
self-hosting; the full texts sit next to the files.

| Files | Font | Licence | Source |
| --- | --- | --- | --- |
| `roboto-*.woff2` (nine scripts, one variable file each) | Roboto v3 (weight axis; faces declared for 400, 500, 700) | SIL Open Font License 1.1: `Roboto-OFL.txt`. Copyright 2011 The Roboto Project Authors. | Google Fonts, `family=Roboto:wght@400;500;700` (release v51), unmodified files |
| `material-symbols-outlined.woff2` | Material Symbols Outlined, subset to the icons in `material-symbols-icons.txt` (optical size 20-48, FILL 0-1, weight 400, grade 0) | Apache License 2.0: `Material-Symbols-LICENSE.txt`. Copyright Google LLC. | Google Fonts `icon_names=` subset (release v391) |

Notes

- OFL 1.1 allows bundling, embedding and redistribution with any software as
  long as the copyright notice and licence travel with the font files (they do,
  here) and the fonts are not sold on their own. "Roboto" is not a Reserved
  Font Name and the files are unmodified.
- Apache 2.0 allows redistribution of modified forms (the subset) with the
  licence included.
- The icon font is a subset. Using a new icon means rebuilding it:
  `bin/rails fonts:material_symbols` (rewrites the font and the list), then
  commit both. `spec/lib/material_symbols_spec.rb` fails when the source uses an
  icon the list does not have.
- The `@font-face` rules are in `app/assets/stylesheets/base/_fonts.scss`.
