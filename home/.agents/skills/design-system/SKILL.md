---
name: design-system
description: Establish or audit a product's UI design system, consolidate tokens and component conventions, write DESIGN.md, and verify consistency across rendered screens. Use for system-wide decisions or drift across views. Skip isolated changes covered by existing conventions.
---

# Design system

## Establish the baseline

Read project instructions, DESIGN.md, brand guidance, theme definitions and shared components. Map routes to distinct layouts and recurring patterns. Render representative screens with realistic local data before changing them. Identify the primary tasks, platforms and information density users need.

Trace visible inconsistencies back to their definitions. Distinguish intentional differences (compact rows vs touch controls) from drift (the same toolbar with three inset values). For an audit-only request, report evidence and proposed changes without editing files.

## Resolve gaps

Keep the product's established language. For unresolved decisions choose the closest official reference, read the relevant section and link it alongside the decision. Use a second source only for a distinct gap. Avoid importing competing scales or dependencies.

| Decision | Reference |
| --- | --- |
| Apple platform layout and safe areas | [Apple HIG](https://developer.apple.com/design/human-interface-guidelines/layout) |
| Adaptive list and detail layouts | [Material 3](https://m3.material.io/foundations/layout/canonical-examples/overview) |
| Grouping controls in productivity tools | [Fluent 2](https://fluent2.microsoft.design/layout) |
| Spacing in dense data views | [Carbon](https://carbondesignsystem.com/building-blocks/foundations/spacing/overview) |
| Shared spacing tokens across features | [Atlassian](https://atlassian.design/foundations/spacing/) |
| Dashboard grids and columns | [Ant Design](https://ant.design/docs/spec/layout/) |

## Encode decisions

Update the existing design guide or create DESIGN.md at the project root. Link to canonical files and real component examples. Cover the decisions another contributor needs to reproduce the UI:

- Content hierarchy, alignment, page gutters, grid, density and what stacks, wraps or collapses at each breakpoint.
- Token names and roles for spacing, typography, colour, surfaces, radii and control sizes. Keep values in code to prevent drift.
- Shared patterns and interaction states, including focus, disabled, loading, empty and error treatments. Explain intentional exceptions.
- A repeatable visual check with routes, fixtures, viewport sizes and expected behaviour.

When implementing, fix shared definitions first. Match tokens by purpose before numeric proximity. Check all consumers before changing a shared value, including any matching layout calculations in code. Preserve behaviour and keep migrations within scope.

## Verify visually

Compare before and after screenshots with the same data and viewport. Check narrow and wide layouts, both sides of changed breakpoints, supported themes, long labels and dense content. Exercise keyboard focus and overlays. Inspect alignment, whitespace, hierarchy, contrast, clipping and unintended scrolling. Fix defects and recapture affected states.

Run project checks. Report coverage, screenshot locations, remaining exceptions and anything blocked. Keep sensitive screenshots out of version control.
