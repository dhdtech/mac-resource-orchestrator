# Resource Orchestrator — Design System

LENS visual language + The Bouncer brand. Tokens are verified WCAG AA in both themes and are
implemented as a SwiftUI `Theme` / asset catalog color sets. The app follows macOS light/dark
automatically (`@Environment(\.colorScheme)`); there is no manual theme switch in the real app.

## 1. LENS color tokens

| Token | Light | Dark |
|---|---|---|
| Background (panel) | `rgba(250,250,252,.86)` | `rgba(30,31,35,.84)` |
| Card | `#FFFFFF` | `#232428` |
| Ink / Ink-2 / Muted | `#1C1C1E` / `#48484A` / `#636366` | `#F4F4F6` / `#B8B8BE` / `#A0A0A6` |
| Line / strong | `rgba(60,60,67,.14)` / `.22` | `rgba(255,255,255,.1)` / `.18` |
| Tint | `rgba(118,118,128,.08)` | `rgba(255,255,255,.08)` |
| Blue / blue-ink | `#0A84FF` / `#0057C2` | `#5FA8FF` / `#5FA8FF` |
| Green / green-ink | `#30B15A` / `#1F7A43` | `#4CC472` / `#4CC472` |
| Red / red-ink | `#FF3B30` / `#C81E1E` | `#FF6961` / `#FF8A80` |
| CPU stat / hot | `#C2410C` / `#C81E1E` | `#FDBA74` / `#FF7A6E` |
| RAM stat | `#52525B` | `#9A9AA1` |
| Rule armed | bg `rgba(48,177,90,.12)` / ink `#1F6B3A` | rgba(76,196,114,.16) / `#8EDCA6` |
| Focus | `#0A6EDB` | `#5FA8FF` |

## 2. Typography

System SF Pro: **SF Pro Display 700** for titles, **SF Pro Text 500–600** for rows, and
**SF Mono** for numbers and labels.

## 3. Radii

| Element | Radius |
|---|---|
| Panel | 18 |
| Cards | 13 |
| Controls | 7–9 |
| Switch | 11 |

## 4. Motion

- 120–180 ms ease for transitions and state changes.
- Pulse 2 s.
- `reduceMotion` disables all animation.

## 5. Row grid

One shared 4-column grid across group rows, single-process rows and expanded child rows:

```
name 1fr · CPU 46 · RAM 56 · actions 80
```

- Gaps: 8.
- Child indent: 50 (children align CPU/RAM/actions vertically with parent rows).
- Micro-labels `CPU` / `RAM` above the columns.
- Zero overflow in all states: longest plausible names ellipsize; `100%`, `12.8GB`, 3-digit
  counts fit their columns; `overflow-x: hidden` on the list.
- Row states: hover, focus-visible ring, pressed. Reduced motion respected.

## 6. The Bouncer — brand

Mascot: indigo suited doorman, sunglasses, red bow tie, gold badge and hand, tossing an orange
process cube. Tagline: **"39 Claudes? They're leaving."**

- Palette: suit `#6366F1` (gradient `#8B95FF → #6366F1 → #4338CA`), ink navy `#0A0F1C`,
  bow tie `#FF5A4F/#DC2626`, process orange `#F97316`, badge gold `#FBBF24`, focus blue `#818CF8`.
- App icon: `brand/bouncer/app-icon/AppIcon.icns`.
- Menu bar: `brand/bouncer/menubar/bouncer-template-18` as a template image (auto light/dark
  tint).
- Full asset index, palette, clear-space and rebuild rules: [`brand/bouncer/README.md`](../brand/bouncer/README.md).
  Visual sheet: [`brand/bouncer/brand-guide.html`](../brand/bouncer/brand-guide.html).
- The brand is locked: never redraw the character; edit SVGs in `brand/bouncer/svg/` and run
  `./build.sh`.
