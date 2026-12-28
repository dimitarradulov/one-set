# OneSet Design System

## 1. Design direction

OneSet is a focused iOS workout app for lifters following guided HIT programs. The interface should feel **strong, quiet, fast, and trustworthy**: high contrast, minimal decoration, compact information density, and obvious interaction states.

The visual system should support the core workout loop without competing with it: see previous performance, enter weight and reps, complete the set, rest, and continue. Reliability and clarity take priority over novelty.

### Principles

1. **Training first** - the active workout is the highest-priority experience. Reduce taps, navigation, and visual noise.
2. **One clear action** - each screen should have an obvious primary next action.
3. **Dense, not cramped** - show useful performance context close to inputs while preserving comfortable touch targets.
4. **State must be unmistakable** - draft, completed, pending sync, unavailable, destructive, and selected states must not rely on color alone.
5. **Progressive disclosure** - keep routine logging compact; reveal instructions, warmups, notes, video, and replacement controls on demand.
6. **Trust through consistency** - inputs, completion controls, timers, status language, and destructive actions behave consistently everywhere.
7. **Dark by design** - the launch theme is intentionally dark, not a light interface inverted after the fact.

---

## 2. Brand foundations

### Core palette

| Token | Hex | Use |
| --- | --- | --- |
| `color.background` | `#1A1A1A` | App background and primary canvas |
| `color.text.primary` | `#E5E5E5` | Primary text, key values, active icons |
| `color.accent` | `#D97706` | Primary actions, active/selected emphasis, progress accents |

The accent is intentionally warm against the neutral charcoal UI. Use it selectively so an orange element reliably signals emphasis or action rather than becoming general decoration.

### Extended neutral tokens

The three brand colors are the source palette; derived neutrals create hierarchy without introducing competing hues.

| Token | Value | Recommended use |
| --- | --- | --- |
| `color.surface.1` | `#222222` | Cards, grouped content, input containers |
| `color.surface.2` | `#2A2A2A` | Elevated/expanded rows, pressed neutral surfaces |
| `color.border` | `#3A3A3A` | Dividers, input outlines, card boundaries |
| `color.text.secondary` | `#A3A3A3` | Metadata, labels, supporting copy |
| `color.text.tertiary` | `#737373` | Disabled/low-priority metadata only |
| `color.accent.pressed` | `#B86105` | Pressed primary action |
| `color.accent.subtle` | `rgba(217,119,6,0.14)` | Selected backgrounds and restrained emphasis |
| `color.overlay` | `rgba(0,0,0,0.64)` | Modal/sheet backdrop where needed |

### Semantic feedback

Prefer icon + copy + shape/state changes over introducing many status colors. When platform-standard semantic colors are needed for errors or destructive actions, use iOS semantic system colors so accessibility behavior remains predictable.

- **Success/completed:** check icon + primary text; accent may reinforce completion.
- **Pending/syncing:** sync/clock icon + “Pending” or “Syncing”; never communicate this only with orange.
- **Error:** platform semantic red + error icon + actionable copy.
- **Disabled:** reduced emphasis, but retain readable contrast and never encode unavailable state through opacity alone.
- **Destructive:** platform semantic red reserved for delete/discard confirmations, not ordinary navigation.

### Color usage rules

- Keep most screens approximately neutral; accent should occupy a small visual share.
- Do not use accent for long body text.
- Do not use `#737373` for essential instructions or small text on `#1A1A1A` without contrast validation.
- Do not place orange text on low-contrast orange-tinted surfaces without testing the final pair.
- Selected state should combine accent with another cue: border, icon, checkmark, weight, or label.

---

## 3. Typography

### Font families

- **Headings / display:** Bebas Neue
- **Body / UI / data:** Montserrat
- **Fallback:** use the closest system sans-serif fallback while custom fonts are unavailable; never block rendering on font loading.

Bebas Neue gives OneSet a condensed athletic display voice. Montserrat provides a geometric sans-serif voice for body copy, controls, and workout data.

### Critical typography rule

**Bebas Neue is display-only.** Do not use it for form labels, instructions, buttons, navigation labels, alerts, or dense workout data. Its condensed all-caps character is strongest in short headings and becomes harder to scan in functional UI.

### Type scale

| Style | Font | Size | Weight | Line height | Use |
| --- | --- | ---: | --- | ---: | --- |
| `display` | Bebas Neue | 40 | Regular | 44 | Welcome / major branded moments |
| `h1` | Bebas Neue | 32 | Regular | 36 | Screen titles |
| `h2` | Bebas Neue | 24 | Regular | 28 | Major section titles |
| `body` | Montserrat | 16 | Regular | 24 | Default readable copy |
| `bodyStrong` | Montserrat | 16 | Medium | 24 | Important values and row titles |
| `label` | Montserrat | 14 | Medium | 20 | Form/component labels |
| `caption` | Montserrat | 12 | Regular | 16 | Metadata and secondary status |
| `metric` | Montserrat | 20 | Medium | Weight, reps, timer, important workout values |
| `metric.large` | Montserrat | 36 | Medium | Live Activity timer and exercise count, where the number is the whole point |
| `button` | Montserrat | 16 | Medium | 20 | Buttons |

### Typography rules

- Prefer sentence case for functional copy.
- Bebas Neue may render headings in uppercase where visually appropriate; do not force body/UI copy to uppercase.
- Use tabular numerals for weights, reps, timers, and historical values if supported by the chosen Montserrat build; verify numeric alignment and timer stability on-device.
- Avoid letter-spacing tricks in body text. For Bebas Neue, keep tracking restrained and test on-device.
- Support Dynamic Type. Do not lock workout rows to a fixed height that clips enlarged text.
- At accessibility sizes, allow metadata and controls to stack vertically rather than shrinking type.

---

## 4. Layout and spacing

Use a **4 pt base grid** with an **8 pt primary rhythm**.

### Spacing tokens

| Token | Value | Use |
| --- | ---: | --- |
| `space.1` | 4 | Tight icon/text relationships |
| `space.2` | 8 | Inline gaps, compact row spacing |
| `space.3` | 12 | Internal component spacing |
| `space.4` | 16 | Standard card padding / screen gutter minimum |
| `space.5` | 20 | Comfortable card padding |
| `space.6` | 24 | Section spacing |
| `space.8` | 32 | Major section separation |
| `space.10` | 40 | Large layout break |
| `space.12` | 48 | Hero/top spacing where appropriate |

### Screen layout

- Standard horizontal screen padding: **16 pt** on compact widths; **20–24 pt** where space permits.
- Keep primary content aligned to one dominant vertical grid.
- Prefer full-width workout rows/cards rather than multiple narrow columns on iPhone.
- Respect safe areas. Sticky workout actions may sit above the bottom safe area with a solid background and divider.
- Avoid decorative whitespace that pushes active workout inputs below the fold.

### Corner radius

| Token | Value | Use |
| --- | ---: | --- |
| `radius.sm` | 8 | Inputs, small chips |
| `radius.md` | 12 | Buttons, compact cards |
| `radius.lg` | 16 | Main cards, sheets |
| `radius.pill` | 999 | Status chips only |

Do not round every container. Use radius to define interactive/grouped surfaces, not as decoration.

---

## 5. Iconography

Use **SF Symbols** as the default iOS icon system.

- Default icon size: 18–20 pt; 24 pt for primary standalone controls.
- Pair ambiguous icons with labels.
- Keep stroke/weight visually compatible with Montserrat Medium.
- Use filled variants primarily for selected/active states.
- Do not create custom icons for standard actions such as back, close, play, settings, history, check, search, or delete unless the system symbol fails the use case.

### Program identity icons

Use the **Hardcore Stencil Emblem** family: bold, high-contrast geometric symbols with stencil negative-space cuts and a focused amber accent inside a **44 pt chamfered octagon tile** (6 pt corner chamfer). They suit OneSet's serious HIT coach, training partner, and logbook character while remaining instantly distinguishable at small card sizes.

- **Default state:** dark recessed tile (`#181818`) with a 1 pt `#3A3A3A` border, chalk `#E5E5E5` foreground, `#181818` stencil cutouts, and a single `color.accent` (`#D97706`) focal mark.
- **Selected state:** inverted solid `color.accent` (`#D97706`) badge with a 1 pt `#F59E0B` border, dark `#141414` ink, and `#D97706` stencil cutouts.

Program identity comes from distinct emblem shape rather than a separate color per program.

#### Approved program icon set

Apply the set to the twelve programs in the [program catalog](worker/catalog/) on Choose Your Program, within the existing card layout.

| Program | Stencil emblem concept |
| --- | --- |
| Full Body | Power diamond with inner cutout and amber cross-bar |
| Upper / Lower | Opposing upward/downward chevrons split by an amber horizon bar |
| Push / Pull / Legs | Force triangle with stencil cuts and an amber core dot |
| Bro Split | Four angled tally bars slashed by a fifth diagonal amber bar |
| Minimalist Full Body | Forged single-set monolith pillar with vertical channel and amber lock-bar |
| V-Taper | Winged V-shield with inner V-cutout and amber top wedge |
| Powerhouse | Heavy anvil/yoke crest with chamber cutout and amber core block |
| Classic Physique | Symmetrical double-column pedestal with flute cutouts and amber keystone |
| Free-Weight Full Body | Olympic barbell tilted -24 degrees with amber outer plates and center cut |
| Machine Full Body | Weight stack with plate-gap cutouts and amber selector pin |
| HIT Upper / Lower Rotation | Opposing rotation chevrons framing a central amber pivot bar |
| Heavy Upper Mass | Broad trap/yoke trapezoid with collar cutouts and amber shoulder bar |

The icons identify programs beside their names; they do not replace the descriptions or indicate difficulty. Preserve the explicit selected label, checkmark, and border.

The implemented artwork lives in `ProgramIcon` as native SwiftUI vector paths (`ChamferedRect` tile + three-layer `ScaledPathShape` stencil) keyed by stable program ID. Program cards render the artwork at 28 pt inside the 44 pt chamfered tile. Development routes `--ui-programs`, `--ui-programs-selected`, and `--ui-programs-minimalist` show the default list, a selected Push / Pull / Legs card, and a selected Minimalist Full Body card for visual verification.

---

## 6. Core components

### Primary button

Use for the single dominant action: Start workout, Finish, Continue, Select program.

- Height: minimum **52 pt**.
- Background: `color.accent`.
- Label: dark text only if the final contrast passes WCAG; otherwise use the accessible foreground pair established in implementation testing.
- Radius: `radius.md`.
- Pressed: `color.accent.pressed` plus native pressed feedback.
- Loading: retain button width and label context; add progress indicator without causing layout shift.
- Disabled: visible label + reduced emphasis; never make disabled text illegible.

### Secondary button

For non-primary actions such as Preview, Replace, Add note, Manage subscription.

- Surface or transparent background.
- `color.text.primary` label.
- 1 pt `color.border` outline when boundary is useful.
- Minimum 44 pt touch height; prefer 48–52 pt for standalone actions.

### Text button

Use for low-emphasis actions such as Skip, Not now, Restore purchases.

- Montserrat 14–16 Medium.
- Minimum 44 × 44 pt hit target even when visual text is smaller.
- Do not use orange for every text link; reserve accent for priority/selection.

### Inputs

Workout numeric entry is a primary interaction and should feel immediate.

- Minimum height: **52 pt**.
- Surface: `color.surface.1`.
- Border: `color.border`; focused state uses accent border plus another focus cue where appropriate.
- Numeric value: `metric` style.
- Unit appears persistently adjacent to or inside the field; never rely on placeholder text for units.
- Weight and reps should remain visually distinct and consistently ordered.
- Empty fields must not look completed.
- Validation occurs without clearing entered values.

### Cards

Use cards only when they establish a meaningful group: program, workout/day, exercise, history session.

- Background: `color.surface.1`.
- Radius: `radius.lg` for program/workout cards; `radius.md` for compact workout rows.
- Padding: 16 pt typical.
- Border: optional 1 pt `color.border`; do not combine strong shadow + border + tinted background.
- Dark theme elevation should rely mainly on surface contrast and borders, not heavy shadows.

### Chips / status pills

Use sparingly for short states such as `IN PROGRESS`, `PENDING`, or rep ranges.

- Montserrat 12 Medium.
- Height: 28–32 pt.
- Do not place long sentences in chips.
- Completion must include icon/text, not color alone.

### Dividers

- 1 physical pixel where possible.
- `color.border` or a lower-opacity equivalent.
- Prefer spacing over dividers when grouping is already clear.

---

## 7. Navigation

Launch navigation is deliberately minimal:

- **Program**
- **History**
- **Settings**

The menu foundation is approved: Program, History, and Settings are three independent primary tabs. Program opens the user's current program screen; Settings opens the app-wide settings list. Existing destinations keep their implemented content; unfinished destinations open a titled placeholder with a short “Coming soon” explanation.

Retain iOS 17 support. Use standard native navigation controls so iOS 26 and later provide the system Liquid Glass appearance; earlier versions use their native appearance. The menu does not require raising the deployment target.

The tab interface appears after completed setup, including continuing without a trial, and when restoring an account with completed setup. Open Program by default, remove the overview's onboarding progress dots, and move its Sign out action into Settings. Unfinished onboarding retains its current flow.

### Approved menu scope

[Issue #31](https://github.com/dimitarradulov/one-set/issues/31) records the implementation spec and the selected Variant A from the [archived menu prototype](https://github.com/dimitarradulov/one-set/tree/prototype/menu-navigation/OneSet/App/MenuPrototype), updated to use three independent tabs after the navigation clarification.

Settings uses grouped sections, with each destination directly reachable from the list:

- **Training:** Units, Training frequency, Rest alerts.
- **Downloads:** Downloaded videos.
- **Account:** Subscription, Account deletion, Sign out.

These headings group rows; they are not additional navigation destinations. Variant B's continuous list and Variant C's nested categories were not selected. Use native controls and materials in the app; the browser prototype establishes grouping and navigation, not the exact Liquid Glass rendering.

| Destination | Behavior in this implementation |
| --- | --- |
| Program | Existing program overview, workout previews, and exercise details |
| History | Titled “Coming soon” placeholder for chronological session history |
| Settings | Its own primary tab containing the grouped settings list |
| Settings → Units | Grouped kg/lb list with a checkmark on the current choice; saves on tap. While a session is active the row is disabled and the Training section reads “Finish or discard your workout to change units.” |
| Settings → Training frequency | Grouped 2-5 days per week list with a checkmark; saves on tap and only changes which programs are listed first |
| Settings → Rest alerts | Plain grouped list with a switch and a short explanation. Off by default and stored on this device only. Turning it on is when notification permission is requested; starting a rest never asks. A denial returns the switch to off and explains how to allow notifications in iOS Settings. When the switch is on but iOS notifications are off, the screen shows “Notifications are off for OneSet” with an Open Settings button |
| Settings → Downloaded videos | Space-used summary with a 200 MB capacity bar, video count, and automatic caching note. Lists cached exercise videos (thumbnail, name, file size) ordered largest first with immediate swipe-to-delete. Automatically removes superseded files no longer referenced by the catalog or active workout. Shows a calm "No downloaded videos" row when empty. Confirmed "Remove all downloaded videos" action when non-empty |
| Settings → Subscription | Titled “Coming soon” placeholder |
| Settings → Account deletion | Titled “Coming soon” placeholder |
| Settings → Sign out | Always confirm sign-out, using the pending-setup or pending-workout warning when applicable, and preserve error handling |

Rest alerts permission copy and accessibility: after a denial the switch returns to off and the section reads “Rest alerts need notification permission. Allow notifications for OneSet in iOS Settings, then turn this on again.” with an Open Settings button. When the switch is on but iOS notifications are off, the section reads “Notifications are off for OneSet” and “Rest alerts stay on. Allow notifications for OneSet in iOS Settings to receive them.” with the same button. Each state is also announced to VoiceOver when it appears, the switch carries a hint that points to the explanation below it, and the disabled Units row reads the lock note as its hint. When rest alerts are on and iOS reports time-sensitive notifications are off for OneSet, the section reads “Time-sensitive alerts are off for OneSet, so Focus modes may silence rest alerts” with the same Open Settings button. The explanation under the switch notes that alerts vibrate instead of playing a sound when the silent switch is on.

Downloaded videos shows exercise-video cache storage inside `Caches/ExerciseVideos/` (leaving exercise thumbnails untouched), removes superseded files not referenced by the catalog or active workout when inspecting storage, supports immediate swipe-to-delete for individual videos, and offers a confirmed "Remove all downloaded videos" action. Removing videos stays available while a workout is active.

Sync status and retry belong beside the affected content, with no separate Settings route. Preserve the current setup-upload message and retry action. For workouts, the [completed-session save decisions](https://github.com/dimitarradulov/one-set/issues/40) supersede routine sync-status proposals elsewhere in this document: uploads and retries run automatically with no pending/synced status or Retry button. Actionable storage, authentication and conflicting-cycle failures still surface.

Keep the tab bar visible while browsing Program, workout previews, exercise details, History, and Settings. Preserve each tab's navigation state when switching between them during use. Keep the bar expanded while scrolling. Focused experiences such as active workout recording or fullscreen video may hide it when implemented.

This pass adds menu navigation and placeholders. Workout recording and program-management actions remain outside its scope. Global History means chronological session history; the exercise detail's existing History section continues to mean results for that exercise.

Use native iOS navigation behavior and predictable back gestures. Avoid custom gesture-only navigation.

### Tab/navigation treatment

- Inactive: secondary text/icon.
- Active: primary text plus accent/filled icon treatment.
- Do not hide the current location solely through a thin orange line.
- During an active workout, prioritize workout context and completion controls over global navigation; prevent accidental program switching when the product state does not permit it.

---

## 8. Screen patterns

### Program overview

Hierarchy:

1. Program name (`h1`)
2. Compact program context/frequency
3. Week selector
4. Day/workout cards

Workout card content should prioritize: day/workout name → completion state → completed/total exercises → disclosure to preview. Avoid oversized hero art; this screen is an operational dashboard.

#### Program switching

Approved interaction decisions:

- Place a compact `Switch` action at the top right of the Program screen's native navigation bar, without adding a content row.
- Push the program list onto the Program tab's navigation stack, using normal Back navigation. Let users review program details before committing. Use an explicit `Switch to this program` action for a program they have not followed, or `Resume this program` for a previously followed program. Browsing or going back leaves the current program unchanged.
- Block entry to the chooser while a session is unfinished. The user must finish the workout or confirm discard through the workout flow before browsing other programs.
- Allow switching offline, including to a program not previously followed, using the catalog available on the device. Save the choice locally and sync automatically when connectivity returns.
- Hide all removed programs from the chooser, including previously followed programs. A removed program can remain the current program, but switching away prevents returning to it while it remains removed. Preserve its training history.

The [requirements](docs/requirements.md) govern progress preservation: returning to an available program resumes its previous cycle and completion marks.

Retain the existing program cards and frequency-first ordering without changing the user's training-frequency preference. Label the current program and prevent reselecting it from creating a cycle. After a successful switch, return to the selected program's overview: a new program begins at training week 1, while a returning program resumes its saved progress. Starting a new cycle remains a separate action. If an unfinished session blocks `Switch`, explain the requirement and offer to return to the workout. If saving the new choice locally fails, keep the current program and let the user retry.

### Week selector

- Horizontally scrollable when needed.
- Minimum 44 pt target.
- Selected week uses accent + text/shape cue.
- Keep Week 9+ labels stable rather than compressing into ambiguous numbers.

### Workout preview

Keep exercise order and rep targets easy to scan. Video availability and exercise guidance are supporting information. **Preview must look distinct from an active workout** so users do not mistake browsing for recording.

Primary action: `Start workout`, shown as a full-width button pinned above the bottom safe area while preview content scrolls.

Workout previews do not show `Warmup` controls. After starting or resuming a session, each exercise has a `Warmup` link opening its guidance and percentage ranges in a sheet. Label any previous working weight as a starting estimate; allow an optional planned weight to calculate loads. Without a previous weight, show percentages until a weight is entered. This guidance never logs warmup sets or changes working-set inputs.

#### Banner artwork

[Issue #26](https://github.com/dimitarradulov/one-set/issues/26) records the approved Variant A layout: a full-width photo beneath native navigation, with the day, workout title, and program name over its faded lower edge.

- Ship banner images bundled with the iOS app. New or replacement image files arrive through app updates; artwork does not need independent remote delivery initially.
- Workout templates with the same focus may share appropriate artwork. Each template does not need a unique image.
- Select each template's banner explicitly in the catalog YAML, allowing multiple templates to select the same bundled image. New templates can reuse images already present in the installed app without an app update.
- Artwork conveys workout identity rather than instructions for a specific exercise. The approved squat image represents Lower A and must not be used indiscriminately for unrelated workouts.
- If a template has no banner assignment or its selected image is unavailable in the installed app version, use a bundled neutral gym/equipment photo behind the usual workout title overlay.

The initial collection uses seven shared banners:

- General gym: full-body templates and the neutral fallback.
- Upper body: mixed upper-body templates.
- Lower body: the approved squat image.
- Chest / push.
- Back / pull.
- Shoulders.
- Arms.

Mixed-focus templates select the closest appropriate banner through their explicit catalog assignment. Review the exact photos and per-template assignments during implementation. Published programs must still be usable without an app update, as required by FR-02 in the [requirements](docs/requirements.md).

### Exercise detail

Approved through the exercise-screen prototype: Variant C, with heaviest weight as the main statistic. [Issue #23](https://github.com/dimitarradulov/one-set/issues/23) tracks implementation and links the archived prototype variants and verdict.

- Open by tapping an exercise in the workout preview. Standard back navigation returns to the same preview position; no next/previous exercise controls.
- Show the exercise name, video area, expandable technique/stopping instructions, then personal performance.
- Omit the program/day subtitle and workout prescription block (working-set count, rep target, and rest summary). Rep targets remain in the workout preview.
- Use `Records` and `History` tabs below the guidance. Records emphasizes **Heaviest weight** as the large primary value, with estimated one-rep max and the most recent result as smaller summaries. Include supporting reps/dates and clearly label the estimate. History shows dated past results, newest first, with program/workout context.
- Personal performance combines the same exercise across programs; different exercise variations retain separate results. Use completed working sets from finished sessions, excluding drafts and warmups. Historical edits and deletions update the statistics.
- Tapping a past result opens its session detail for review or correction. This screen provides guidance and performance review; logging stays in the session flow. Notes belong to completed sessions; there is no exercise notes section.
- Until videos are supplied, show a static “Exercise video coming soon” placeholder without an inactive play button.
- Until recorded results are available, show empty values and “No recorded sets yet.” Prototype sample results are fictional and must not appear as personal performance in the app. Charts remain deferred.

Estimate one-rep max with the Epley formula (weight × (1 + reps / 30)), using completed sets of 1–10 reps. Display the highest eligible estimate in the preferred weight unit.

### Active workout

This is the design system's most important pattern.

Each compact exercise row should contain:

- exercise name;
- rep target;
- previous performance/context;
- weight input;
- reps input;
- explicit completion control;
- tappable exercise heading with a chevron opening instructions, video, and performance on the exercise detail screen;
- a `Warmup` link opening the exercise-specific guidance sheet described above, using captured session guidance.

Recommended hierarchy inside a row:

`Exercise name` → `target / previous` → `today's inputs` → `complete`.

Do not make video thumbnails or long coaching text dominate the collapsed state. The user must be able to log an entire workout efficiently without expanding any exercise.

#### Exercise states

- **Ready:** empty/current draft inputs, neutral surface.
- **Draft:** entered values remain visibly editable; no completion check.
- **Completed:** check icon + completed values; use accent as reinforcement, not the only signal.
- **Expanded:** surface elevation/contrast changes; content opens inline or in a sheet depending on density.
- **Skipped at finish:** explicit skipped label in final/history representation, not visually confused with incomplete draft.

#### Completion control

Prefer a labeled or unmistakable check control with at least a 44 pt target. A tiny checkbox beside dense numeric inputs is too error-prone for gym use.

### Rest timer

Rest is secondary to logging and must not lock the screen.

- Show one compact rest card immediately below the standalone exercise or superset that started it. Place a superset's timer below its second displayed exercise, regardless of logging order. Rest is due only for a completed standalone exercise or fully logged superset with a later row in the workout and at least one working set still unlogged.
- Gently reveal the card if it is outside the viewport, respecting Reduce Motion.
- Timer uses `metric` style.
- Show `Skip` and adjustment access without making them more prominent than the countdown.
- Start each superset countdown at 3:00. Skip and adjustments apply to the current countdown.
- Timer state survives navigation/relaunch; visual design should communicate continuity rather than modal interruption.
- When rest completes, send a time-sensitive rest alert when rest alerts are on and update the bar to a clear ready state.
- Keep “Rest complete” in the same position until the next completion. Skip dismisses the card; finishing a workout does not require waiting for rest.

#### Session Live Activity

Shown on the Lock Screen and in the Dynamic Island for the whole active session (FR-29). Display only.

- **Resting:** the rest countdown is the dominant element in `metric.large` style, with the workout name and completed count (e.g. 3/7) secondary.
- **Not resting:** session duration counts up in the same position, with the same secondary line.
- **Rest complete:** replaces the countdown with “Rest complete” after the deadline passes while OneSet is in the background, until OneSet is next opened.
- Never name a current or next exercise; exercises may be logged out of order.
- Compact and minimal Dynamic Island presentations show only the countdown or duration.

### Supersets

Use one visible **Superset** label to connect two adjacent exercise rows in the workout preview, active session, and completed session detail. Keep each exercise name, working-set controls, and recorded result on its own row where applicable. Session detail uses the pairing captured at session start.

### Finish workout

Present:

- completed/total exercises;
- duration;
- optional collapsed Add note;
- clear Finish confirmation.

If work is incomplete, communicate the count before confirmation. Do not use guilt-oriented language for partial completion.

When the session has new exercise substitutions, include one scope choice in this sheet: `This workout only` or `Remember all for this program`. It covers all substitutions, including unperformed exercises, with no individual selection. Apply remembered choices only when finishing saves successfully. Cancelling returns to training; discarding the session remembers nothing.

### History

Start with a chronological session list. Each row should expose date, workout/program context, and completion summary without requiring charts. Session detail prioritizes actual exercises and recorded weight/reps.

Edits must look like deliberate history correction, not like starting a new workout. Destructive deletion belongs behind a clear confirmation and should never visually resemble ordinary row actions.

### Exercise replacement

Flow during an active session: exercise menu → Replace → search → select → return to training. A completed working set must be explicitly undone before replacing its exercise.

Selecting a different exercise immediately clears the current weight and reps without a separate confirmation. Show the selected movement's own history and guidance. Defer scope to the existing finish sheet:

- **This workout only**
- **Remember all for this program**

Remembering applies to the respective slots in this user's program across future cycles, leaving other slots and programs unchanged. A session-only substitution preserves an earlier remembered choice; remembering the original prescribed exercise restores the slot's prescription. Do not preselect the broader persistent option in a way that can silently change future workouts. Omit the scope question when there are no new substitutions.

Compare final choices with the exercises captured at session start. Multiple swaps in a slot count only as its final choice; returning to its starting exercise removes that slot from the scope choice. Using an existing remembered replacement unchanged does not prompt again.

---

## 9. Onboarding pattern

Use focused sequential screens with a visible but quiet progress indicator.

Welcome combines the product introduction with Continue with Apple, Continue with Google, and Continue with email actions. These actions serve both new and returning users. After authentication, restore existing account state or open training preferences for a new account; there is no separate account-choice screen.

Visual hierarchy per step:

1. short Bebas Neue heading;
2. concise Montserrat explanation;
3. primary selection/content;
4. persistent Continue action when appropriate;
5. secondary back/dismiss action.

Keep each step centered on one decision. Avoid feature-tour carousels and permission prompts unrelated to the current task. Notification permission should be contextual to enabling rest alerts, not part of generic onboarding.

---

## 10. Interaction and motion

Motion should communicate state, not personality for its own sake.

### Timing

- Micro feedback: **100–150 ms**.
- Standard state transition: **180–240 ms**.
- Sheet/navigation motion: use native iOS behavior.
- Avoid long spring animations during workout logging.

### Recommended motion

- Set completion: immediate check/state change; timer appears without blocking input.
- Expand exercise: short height/content transition while preserving scroll position.
- Week selection: subtle selection transition; do not animate the entire program screen.
- Sync: small non-blocking status change; never use a full-screen success animation for routine sync.

Respect Reduce Motion. No critical state may depend on animation being perceived.

### Haptics

Use native haptics sparingly:

- successful working-set completion;
- destructive confirmation where appropriate;
- timer completion when app state permits.

Do not haptic on every field tap or navigation action.

---

## 11. Accessibility

Target **WCAG 2.2 AA** principles while following current iOS accessibility conventions.

### Required behavior

- Minimum interactive target: **44 × 44 pt**.
- Support Dynamic Type and content reflow.
- Provide VoiceOver labels, values, hints, and logical reading order.
- Do not communicate completed/pending/error/selected state by color alone.
- Maintain visible units (`kg`, `lb`, `reps`) in text accessible to assistive technology.
- Ensure focused inputs and validation errors are announced meaningfully.
- Videos require usable text instructions so unavailable media never blocks understanding.
- Respect Reduce Motion and increased contrast settings where applicable.
- Test the custom font combination at accessibility sizes; fall back to system text behavior if custom typography harms legibility.

### Contrast caution

The supplied primary text `#E5E5E5` on background `#1A1A1A` provides strong contrast. Derived secondary/tertiary colors and all accent foreground combinations must be verified in implementation rather than assumed accessible.

---

## 12. Content and UX copy

OneSet copy should be **short, literal, and action-oriented**.

Prefer:

- `Start workout`
- `Set saved`
- `Rest 2:30`
- `5 of 7 exercises completed`
- `Finish or discard your current workout first.`
- `Saved on this device · Sync pending`

Avoid:

- motivational filler during logging;
- ambiguous labels such as `Done` when the object/action is unclear;
- technical sync terminology users do not need;
- implying cloud backup when a workout exists only on the device;
- aggressive language around failure, missed workouts, or partial sessions.

---

## 13. System states

Every data-bearing screen should define these states before implementation:

| State | Design expectation |
| --- | --- |
| Loading | Preserve layout where possible; avoid blocking active workout data already stored locally |
| Empty | Explain what will appear and give the relevant next action |
| Offline | Keep locally available functionality usable; label unavailable network-only actions |
| Pending sync | Non-blocking status with retry path when needed |
| Sync failure | Retain user data; explain retry/action without implying loss |
| Auth expired during workout | Do not interrupt active logging; defer account action |
| Missing video | Keep text instructions and logging available |
| Validation error | Keep entered value visible; identify the exact correction |
| Destructive confirm | Name what is being removed and whether recovery exists |

---

## 14. Design tokens - starter specification

```text
color.background       = #1A1A1A
color.surface.1        = #222222
color.surface.2        = #2A2A2A
color.border           = #3A3A3A
color.text.primary     = #E5E5E5
color.text.secondary   = #A3A3A3
color.text.tertiary    = #737373
color.accent           = #D97706
color.accent.pressed   = #B86105

font.display           = "Bebas Neue"
font.body              = "Montserrat"

space.1 = 4
space.2 = 8
space.3 = 12
space.4 = 16
space.5 = 20
space.6 = 24
space.8 = 32
space.10 = 40
space.12 = 48

radius.sm   = 8
radius.md   = 12
radius.lg   = 16
radius.pill = 999

target.minimum = 44
button.height  = 52
input.height   = 52
```

These should become semantic SwiftUI tokens rather than repeated literal values throughout views.

---

## 15. SwiftUI implementation guidance

- Centralize color, type, spacing, radius, and component styles in a small design-system module.
- Prefer semantic names (`textPrimary`, `surfaceRaised`, `actionPrimary`) over visual names (`lightGray`, `orange`).
- Wrap Bebas Neue and Montserrat in Dynamic Type-aware text styles.
- Use native controls/behaviors where they improve accessibility, keyboard behavior, focus, navigation, sheets, alerts, and haptics.
- Build reusable components around product semantics: `WorkoutCard`, `ExerciseRow`, `PerformanceInput`, `RestTimerBar`, `SyncStatus`, `WeekSelector`, and `SessionRow`.
- Components must expose states explicitly rather than hiding business state inside visual modifiers.
- Snapshot/test important states at compact widths, largest supported Dynamic Type sizes, offline mode, and long localized strings.

---

## 16. Design QA checklist

Before a screen is considered ready:

- Is the primary action obvious within two seconds?
- Can the core task be completed without relying on color alone?
- Are all tap targets at least 44 pt?
- Does the screen survive large text without clipping or horizontal truncation of essential values?
- Are units always visible and unambiguous?
- Are loading, empty, offline, error, pending, completed, and destructive states designed?
- Does active-workout logging remain usable without opening guidance/video?
- Does any network or authentication state unnecessarily block local workout logging?
- Is accent orange reserved for meaningful emphasis rather than decoration?
- Is Bebas Neue limited to short display headings?
- Does the interface clearly distinguish preview, draft, completed, skipped, and historical states?
- Are destructive actions explicit about permanence?

---

## 17. Design-system boundary

This file defines OneSet's launch visual and interaction language. It does **not** add product scope. Nutrition, social features, charts, custom programs, extra working-set logging, and other deferred features should not create speculative components in the launch design system.

When a new pattern is needed, first determine whether an existing component can represent the state clearly. Add a new component or token only when it solves a repeated product need rather than a one-off visual preference.

---

## 18. Completed session summary

The post-workout summary uses the **Monolith** direction: a centered, borderless typographic composition on `color.background` (`#1A1A1A`) that keeps finishing a workout calm, strong, and free of card chrome.

### Layout & content

- **Header:** 52 pt circular checkmark badge (`color.accent.subtle` fill with subtle amber border), uppercase program name (`label`, `color.text.secondary`), and workout name (`display`, Bebas Neue).
- **Center hero:** `TOTAL VOLUME` caption above a large tabular numeric total (`metric.hero`, Montserrat 60 pt with monospaced digits) paired with the session unit (`kg` or `lb`).
- **Conditional PR pill:** Shown **only when `personalRecordCount > 0`**. Separated from total volume by a 64 × 1 pt `color.border` hairline and rendered as a capsule (`color.accent.subtle` fill, `color.accent` foreground, `trophy.fill` icon, `1 NEW PR` / `N NEW PRs`). Omitted completely when zero PRs are hit so total volume breathes alone.
- **Metadata row:** Compact duration and completed exercise ratio (`42:15 · 6/6 exercises`).
- **Actions:** Full-width amber `Share workout` primary button (52 pt) launching the native iOS Share Sheet, and a quiet `Done` text button (44 pt) returning to Program Overview.
- **Notes excluded:** Session notes are never displayed on the completed session summary screen or on the share card.

### Motion

- Staggered fade-in and gentle 10 pt rise (ease-out, 300 ms) with a 500 ms ease-out numeric count-up for total volume (and PR count when > 0).
- A light `.success` haptic fires when the PR count finishes revealing (`personalRecordCount > 0`).
- Respects `accessibilityReduceMotion` by displaying final values immediately with no count-up, scale, or haptic motion.

### 4:5 share card

Both the completed session summary and History session detail share the same rendered 4:5 portrait PNG (`1080 × 1350`, rendered from a `360 × 450` pt SwiftUI view at `3x` scale via `ImageRenderer`). It carries the `OneSetBrandMark`, date, program name, workout name, total volume with unit, an amber PR badge when `personalRecordCount > 0` (omitted when zero), duration, and completed exercise count. Notes are never included.

### Preview routes

- `--ui-completed-session-prs` — opens the summary with 2 PRs (`Push A`, `4,820 kg`, `42:15`, `6/6`).
- `--ui-completed-session-no-prs` — opens the summary with 0 PRs (`Lower B`, `6,140 kg`, `38:40`, `5/5`).
