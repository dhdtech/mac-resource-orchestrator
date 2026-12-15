# The Bouncer — brand kit

Mascot and asset system for **Resource Orchestrator** (macOS menu bar app).

The Bouncer: a blue-indigo suited doorman in sunglasses, red bow tie, gold badge and gold brass knuckle, tossing an orange process cube out of the door. Tagline: **"39 Claudes? They're leaving."**

## Asset index

| Path | What it is | Where it goes |
|---|---|---|
| `svg/` | Vector masters (all assets) — edit here, then run `./build.sh` | source of truth |
| `app-icon/icon-1024.png` | 1024² app icon master (macOS grid, 100/1024 margin, squircle r185) | App Store, docs |
| `app-icon/AppIcon.iconset/` | 16→1024 iconset | — |
| `app-icon/AppIcon.icns` | macOS app icon | Xcode `Assets.xcassets/AppIcon.appiconset` or bundle `AppIcon.icns` (used on Dock + desktop) |
| `menubar/bouncer-template-18@{1,2,3}x.png` | 18pt monochrome template glyph (black + alpha) | macOS `Image Set` → Render As **Template Image** |
| `menubar/bouncer-color-18@{1,2,3}x.png` | 18pt full-color variant | optional, when template is not desired |
| `lockup-horizontal.png` | Icon + wordmark on transparent | docs, slides |
| `github/avatar-1024.png` | Org/repo avatar (character inside circular safe area) | GitHub org avatar |
| `github/social-preview-1280x640.png` | Repo social preview | GitHub → Settings → Social preview |
| `github/readme-banner-1280x320.png` | README header banner | top of README |
| `ads/square-1080x1080.png` | Square ad | Instagram/social feed |
| `ads/story-1080x1920.png` | Story ad | Stories/Reels/TikTok |
| `ads/wide-1200x628.png` | Wide ad / OG card | X, Open Graph, newsletters |
| `brand-guide.html` | Visual sheet of the whole kit (open in browser) | review |

## Rebuild everything

```bash
./build.sh
```

Uses headless Google Chrome to rasterise the SVGs and macOS `sips` + `iconutil` for the `.icns`. No other dependencies. Override Chrome with `CHROME=/path/to/chrome ./build.sh`.

## Brand tokens

| Token | Hex | Use |
|---|---|---|
| Suit / primary | `#6366F1` (gradient `#8B95FF → #6366F1 → #4338CA`) | body, primary buttons |
| Ink navy | `#0A0F1C` / bg `#182136` / `#2E3B57` | icon background, dark surfaces |
| Bow tie red | `#FF5A4F` / `#DC2626` | tie, danger accents |
| Process orange | `#F97316` / `#FDBA74` | ejected process cube, CPU heat |
| Badge gold | `#FBBF24` | badge, brass knuckle |
| Text light | `#F4F4F6`, secondary `#B8B8BE`, muted `#8E8E93` | dark-surface typography |
| Focus blue | `#818CF8` | eyebrows, highlights |

**Type:** system stack — `SF Pro Display` (headlines, 700, tight −1 to −3 tracking) / `SF Pro Text` (body, 500–600).

**Clear space:** leave at least 25% of the icon width around the app icon. **Minimum sizes:** app icon 32 px; menu bar glyph 16 pt; never redraw the character, recolor the suit away from indigo, or place the template glyph on a busy background without a vibrancy surface.

## Notes for future growth

- Every raster is generated from `svg/`; never edit PNGs by hand — change the SVG and rerun `build.sh`.
- The character is drawn in a 120×120 grid inside each SVG; reuse that group for new surfaces (onboarding, splash, website).
- Lockup/tagline copy lives in the SVG text nodes, easy to localize or swap per campaign.
- The menu bar glyph is intentionally just the sunglasses silhouette so it stays legible at 16–18 pt.
