# Points — iOS App Product Specification v1.0

## 1. Overview

### What Is Points?

Points is a native iOS nutrition tracker that replaces calorie counting with a simplified point/block system. Instead of logging specific foods and weighing portions, users count standardized "points" per macronutrient.

The system is derived from clinical nutrition exchange systems (similar to Zone Diet blocks by Barry Sears, 1995) and adapted for practical daily use by strength athletes and health-conscious individuals.

The fundamental insight: tracking 10-15 discrete points per day is cognitively trivial compared to tracking 2000-2500 individual calories. The accuracy trade-off (+/-100-200 kcal vs detailed logging) is within normal daily TDEE variance and is therefore irrelevant in practice.

### The Point System

| Point Type | Calories | Macro Content | Example Portions |
|---|---|---|---|
| **Protein (P)** | ~200 kcal | ~20-25g protein | 150g chicken breast, 4 eggs, 1 scoop protein + snack |
| **Carb (C)** | ~200 kcal | ~50g carbs | 1 cup cooked rice, 2 slices bread, 1 large potato |
| **Fat (F)** | ~120 kcal | ~13g fat | 1 tbsp olive oil, 30g nuts, 1/2 avocado |
| **Alcohol (A)** | ~200 kcal | ~1 standard drink | 1 beer, 1 glass wine, 1 shot spirit + mixer |
| **Cheat (X)** | ~200 kcal | generic | Anything that doesn't fit neatly into P/C/F |

### Design Philosophy

1. **Simplicity over features.** If it takes more than 3 seconds to log a meal, the app has failed.
2. **iOS-native feel.** SwiftUI, SF Symbols, system haptics, Dynamic Type. Should feel like Apple made it.
3. **No food database.** This is NOT MyFitnessPal. You don't search for "chicken breast 150g" — you tap the protein button once because you know a chicken breast is roughly one protein point. The knowledge lives in the user's head; the app just counts.
4. **Privacy-first.** All data on-device via SwiftData. No accounts, no servers, no analytics, no telemetry.
5. **The anti-pattern is complexity.** Every feature must pass: "Does this make the app simpler to use, or does it add friction?"

### Target User

**Primary:** Strength athletes and fitness-conscious people who have tried and abandoned MyFitnessPal-style trackers because the overhead of logging specific foods was unsustainable.

**Secondary:** Anyone who wants "good enough" tracking that they will actually stick with.

---

## 2. Information Architecture

### Tab Structure

Three tabs. No hamburger menus, no drawer navigation, no deep hierarchies.

```
[Today]        [Weight]        [Settings]
  (1)            (2)              (3)
```

- **Tab 1 — Today (default):** Main tracking screen. Where users spend 95% of their time.
- **Tab 2 — Weight:** Weight graph synced from Apple Health. Trend line analysis.
- **Tab 3 — Settings:** Goals, notifications, Apple Health, weekly summaries, reference.

### Navigation Map

```
Today (Tab 1)
├── Main tracking view (home)
├── Daily log (inline scrollable, below buttons)
└── [Long press entry] → Edit/Delete sheet

Weight (Tab 2)
├── Weight graph (default: monthly view)
├── Segment control: Week / Month / 3 Month / Year
└── Trend line overlay (exponential moving average)

Settings (Tab 3)
├── My Goals
│   ├── Quick adjust (inline steppers for P/C/F targets)
│   ├── Weekly Distribution (day types + assignments)
│   ├── Cheat Meal (preset, frequency, budget adjustment)
│   └── Goal Wizard (full recalculation flow)
├── Notifications
│   ├── Daily reminder toggle + time picker
│   └── Preview of reminder text
├── Apple Health
│   ├── Read weight (toggle + permission status)
│   └── Write nutrition (toggle + permission status)
├── Weekly Summary
│   └── Current week + historical weeks list
├── Reference
│   └── How the point system works (reference card)
└── About
    ├── Version info
    └── Privacy statement
```

---

## 3. Screen Specifications

### 3.1 Today Screen (Main Tracking View)

This is the heart of the app. Must be immediately usable with zero learning curve.

#### Layout (top to bottom)

**Header Section**
```
┌─────────────────────────────────┐
│         Today, March 31         │  ← Tap for date picker (view past days)
│          2,180 kcal             │  ← Large, real-time calorie total
│        of 2,260 target          │  ← Smaller, secondary text
│  ━━━━━━━━━━━━━━━━━━━━━░░░░░░░  │  ← Linear progress bar (green/yellow/red)
└─────────────────────────────────┘
```

- `(?)` button in top-right corner opens the Point Examples screen (Section 3.6) — always accessible for quick reference
- Calorie total computed in real-time: `(P × 200) + (C × 200) + (F × 120) + (A × 200) + (X × 200)`
- Progress bar colors: green under 100%, yellow 100-110%, red above 110%

**Main Buttons Section**

Three large circular buttons, horizontally centered:

```
       ╭─────╮   ╭─────╮   ╭─────╮
       │ ◯◯◯ │   │ ◯◯  │   │ ◯◯  │    ← Progress rings
       │  P  │   │  C  │   │  F  │    ← Macro letter (SF Rounded, heavy)
       │ 4.5 │   │ 2.0 │   │ 1.5 │    ← Current count (bold)
       │/6.5 │   │/3.0 │   │/3.0 │    ← Target (regular, low opacity)
       ╰─────╯   ╰─────╯   ╰─────╯
       ring=69%   ring=67%  ring=50%
```

Each button:
- **Circular progress ring**: 4pt stroke, fills clockwise from 12 o'clock. Background ring (gray), foreground ring (colored).
- **Ring colors**: P = `.blue`, C = `.orange`, F = `.green`
- **Size**: ~100pt diameter on iPhone 15 Pro, scaling with Dynamic Type and device size
- **At 100%**: Ring fully filled. Above 100%: color shifts to warning tint, subtle pulse animation once.

**Button Gestures**

| Gesture | Action | Haptic Feedback |
|---|---|---|
| **Tap** | +1.0 point | `.impact(.medium)` — ring animates forward, count increments with spring animation |
| **Swipe down** | -1.0 point (min 0) | `.impact(.light)` — ring animates backward |
| **Long press** (500ms) | Opens wheel picker sheet | `.impact(.heavy)` on activation, then standard picker haptics |

**Long-Press Wheel Picker**

Presented as a compact `.sheet` anchored to the tapped button:

```
┌─────────────────┐
│    Protein       │
│  ┌───────────┐  │
│  │    1.0    │  │
│  │  > 1.5 <  │  │  ← Native iOS wheel picker
│  │    2.0    │  │     with haptic clicks
│  └───────────┘  │     0.5 increments
│                  │
│   [Add +1.5 P]   │  ← Confirm button
│   [Cancel]        │
└─────────────────┘
```

- Values from 0.5 to 10.0 in 0.5 increments
- Each scroll step triggers `.selection` haptic
- Confirm button applies the value; cancel dismisses

**Sub-Category Buttons**

Below main buttons, horizontal row of smaller pill-shaped buttons:

```
    [ 🍷 Alcohol +1 ]    [ 🔥 Cheat +1 ]    [ 🍕 Cheat Meal ]
```

- Capsule shape with SF Symbol + label
- Alcohol: `wineglass` symbol, `.purple` color
- Cheat (generic): `flame` symbol, `.red` color
- Cheat Meal: `fork.knife` symbol, `.orange` color — see Section 3.7
- Alcohol and Cheat: Same gesture model as main buttons (tap +1, swipe down -1, long press for wheel)
- Cheat Meal: Single tap logs the full preset. Long press shows what it will log before confirming. No partial — it's all or nothing.
- **Custom (⚙️)**: `slider.horizontal.3` symbol, `.gray` color — opens the Fine-Grained Dial (see below)

**Fine-Grained Custom Dial**

For less common adjustments (e.g., +0.5F, +1.5C, -0.5A simultaneously), the Custom button opens a full-width sheet with dial-style controls for every category at once:

```
┌─────────────────────────────────┐
│          Custom Entry            │
│                                  │
│   P   ◀─────●─────▶   +1.0     │  ← Continuous slider, snaps to 0.5
│   C   ◀────●──────▶   +0.5     │
│   F   ◀───────────▶    0       │
│   A   ◀───────────▶    0       │
│   X   ◀───────────▶    0       │
│                                  │
│   Total: +1.5 pts  (+350 kcal)  │  ← Live calorie preview
│                                  │
│   [Log Custom Entry]             │
│   [Cancel]                       │
└─────────────────────────────────┘
```

- Each row is a **horizontal slider** (SwiftUI `Slider`) snapping to 0.5 increments, range -5.0 to +10.0
- Negative values = corrections (subtracting points)
- Each snap triggers `.selection` haptic
- The slider track is colored by category (blue for P, orange for C, etc.)
- Total calories computed live from all sliders
- "Log Custom Entry" creates one grouped log entry with all non-zero values
- This handles edge cases: logging a complex mixed meal, making multi-macro corrections, or fine-tuning at end of day

**Minimum Increment Setting**

Configurable in Settings > Preferences:

```
Minimum increment: [ 0.5 ▼ ]
Options: 0.25 | 0.5 (default) | 1.0
```

- Applies globally to all controls: wheel pickers, custom dial sliders, and the swipe gesture on main buttons
- **0.5** (default): Best balance of precision and simplicity for most users
- **0.25**: For users who want finer control (e.g., a small snack that's clearly less than half a point)
- **1.0**: Maximum simplicity — whole points only, no decimals. Ideal for users who find 0.5 increments unnecessarily precise
- The main tap gesture is always +1.0 regardless of this setting (tap = +1 is sacred for speed)

**Daily Log Section**

Scrollable list below buttons showing timestamped entries:

```
─────────────────────────────
  12:45 PM    +1 P
  12:45 PM    +1 C  +0.5 F
   6:15 PM    +1 P
   6:15 PM    +1 A
─────────────────────────────
```

- Newest entries at top (reverse chronological)
- Each row: timestamp (left, secondary color), point change (right, colored by type)
- Swipe-to-delete on individual entries (standard iOS destructive swipe)
- Empty state: "Tap a button above to start tracking"

**Shake to Undo**

- Standard iOS shake gesture triggers undo of last point action
- `UndoManager` integration, supports multiple undo levels
- Confirmation alert: "Undo +1 Protein?" with Undo / Cancel
- `.notification(.error)` haptic (standard iOS undo feel)

#### Auto-Balance System

The auto-balance system treats the **calorie budget as the hard constraint**, not individual macro targets. Protein is sacred; carbs and fats are fungible within the remaining calorie pool.

**Core Algorithm — Calorie Pool Model**

No if/else tree. One simple calculation runs on every point change:

```swift
struct BalanceState {
    let proteinPoints: Double
    let carbPoints: Double
    let fatPoints: Double
    let alcoholPoints: Double
    let cheatPoints: Double
    let targets: UserGoals

    /// Remaining calorie budget after all logged points
    var remainingKcal: Int {
        targets.targetCalories - currentKcal
    }

    var currentKcal: Int {
        Int((proteinPoints * 200) + (carbPoints * 200) + (fatPoints * 120)
            + (alcoholPoints * 200) + (cheatPoints * 200))
    }

    /// How many more points of each type can fit in remaining budget
    var remainingCapacity: [PointCategory: Double] {
        let remaining = Double(remainingKcal)
        return [
            .protein: max(0, remaining / 200),
            .carb:    max(0, remaining / 200),
            .fat:     max(0, remaining / 120),
        ]
    }

    /// Per-macro delta vs target (positive = over, negative = under)
    var deltas: [PointCategory: Double] {
        [
            .protein: proteinPoints - targets.proteinTarget,
            .carb:    carbPoints - targets.carbTarget,
            .fat:     fatPoints - targets.fatTarget,
        ]
    }

    /// Overall budget status
    var status: BudgetStatus {
        if remainingKcal > 100 {
            return .withinBudget
        } else if remainingKcal >= -50 {
            return .balanced     // Within ~50 kcal = effectively on target
        } else {
            return .overBudget(by: abs(remainingKcal))
        }
    }

    /// Human-readable balance explanation
    var balanceMessage: String? {
        let d = deltas
        let protOver = d[.protein]! > 0
        let carbOver = d[.carb]! > 0
        let fatUnder = d[.fat]! < 0
        let carbUnder = d[.carb]! < 0

        // Only show if macros shifted but calories are still OK
        guard status != .overBudget else { return nil }

        if carbOver && fatUnder {
            return "+\(d[.carb]!.formatted)C absorbed by \(d[.fat]!.formatted)F"
        } else if protOver && (fatUnder || carbUnder) {
            return "+\(d[.protein]!.formatted)P — extra protein is fine"
        }
        // ... pattern matching for other common swaps
        // Falls through to nil if no notable swap happened
        return nil
    }
}

enum BudgetStatus {
    case withinBudget
    case balanced          // Within ~50 kcal of target
    case overBudget(by: Int)
}
```

**Key Design Decisions:**

1. **Calorie pool, not macro rules** — the algorithm doesn't encode "if carbs > target AND fat < target THEN..." Instead it computes one number (remaining kcal) and derives everything from that. Adding new categories (alcohol, cheat) doesn't add complexity.

2. **Protein is never auto-reduced** — the `balanceMessage` never suggests eating less protein. Going over on protein is always fine (extra protein rarely converts to fat, per Helms/Schoenfeld research). The message says "+0.5P — extra protein is fine" rather than "reduce protein to compensate."

3. **Carbs and fats trade at their calorie rates** — 1 carb point (200 kcal) ≈ 1.67 fat points (200/120). The system doesn't force 1:1 point trades; it tracks calorie equivalence.

4. **Tolerance band** — ±50 kcal from target = `.balanced` (effectively on target). This prevents annoying "over by 20 kcal" warnings from 0.5-point rounding.

**UI Integration:**

The auto-balance info appears as a **contextual banner** below the progress bar, only when something noteworthy happened:

| State | Banner | Color |
|---|---|---|
| All macros on target | *(no banner)* | — |
| Macros shifted but calories balanced | `⚖️ Auto-balanced: +1C absorbed by -1F. Calories on target ✓` | Blue, subtle |
| Extra protein, calories OK | `✓ Extra protein — no impact on calorie budget` | Green, subtle |
| Over calorie budget | `⚠️ Over budget: +200 kcal. Consider skipping 1C or 1.5F later today` | Orange |
| Significantly over (>500 kcal) | `🔴 Over budget: +520 kcal. Hit protein tomorrow, don't stress today.` | Red, but compassionate |

The "Consider skipping" suggestion is computed dynamically from `remainingCapacity` — it shows the cheapest way to get back on budget using the point types the user has the most of.

**Ring Behavior with Auto-Balance:**

- Individual rings still show progress against **original targets** (not adjusted targets) — the user should see they went over on carbs, even if calories balanced
- But the ring for the *under* macro gets a small `⚖️` badge indicating it absorbed the swap
- The **calorie progress bar** is the source of truth — green = on budget regardless of per-macro distribution

---

#### Historical Day Viewing

- Tapping the date header opens `.graphical` calendar date picker
- Selecting a past date shows that day's final state in read-only mode
- Swiping left/right navigates between days with `.slide` transition
- Past days show a summary instead of interactive buttons:

```
    March 28, 2026
    2,340 kcal

    P: 6.5/6.5  ✓
    C: 3.0/3.0  ✓
    F: 3.5/3.0  ⚠️
    A: 1.0
```

---

### 3.2 Goal Setup Wizard

Full-screen sheet presented during onboarding or from Settings > My Goals > Recalculate.

#### Step 1: Body Stats

```
┌─────────────────────────────┐
│   Let's set up your goals   │
│                             │
│   Height     [179] cm       │  ← Wheel picker
│   Weight     [83.0] kg      │  ← Wheel picker (or read-only if from Health)
│   Age        [33]           │  ← Wheel picker
│   Sex        [Male ▼]       │  ← Segmented control
│                             │
│         [Continue →]        │
└─────────────────────────────┘
```

- Pre-populated from Apple Health if permission granted
- Weight shows "from Health" badge when synced

#### Step 2: Activity Level

```
┌─────────────────────────────┐
│   How active are you?       │
│                             │
│   ○ Sedentary               │
│     Desk job, < 5k steps    │
│                             │
│   ● Active                  │
│     Training 4-5x/week,     │
│     10k+ steps/day          │
│                             │
│   ○ Very Active             │
│     Training + physical     │
│     job or 2x/day training  │
│                             │
│         [Continue →]        │
└─────────────────────────────┘
```

TDEE multipliers: Sedentary = BW×29, Active = BW×33, Very Active = BW×37

#### Step 3: Goal

```
┌─────────────────────────────┐
│   What's your goal?         │
│                             │
│   ○ Lose fat slowly         │
│     ~0.35-0.45 kg/week      │
│     -400 kcal/day deficit   │
│                             │
│   ● Maintain weight         │
│     Stay where you are      │
│                             │
│   ○ Gain muscle slowly      │
│     ~0.15-0.25 kg/week      │
│     +250 kcal/day surplus   │
│                             │
│         [Continue →]        │
└─────────────────────────────┘
```

#### Step 4: Suggested Points

```
┌──────────────────────────────────┐
│   Your daily targets             │
│                                  │
│   Based on your stats:           │
│   BMR: 1,789 kcal               │
│   TDEE: ~2,739 kcal             │
│   Target: 2,339 kcal            │
│   (losing ~0.4 kg/week)         │
│                                  │
│   ┌──────────────────────────┐   │
│   │  P  7.5 pts  (1,500)    │   │
│   │  C  3.5 pts  (700)      │   │
│   │  F  4.5 pts  (540)      │   │
│   │                          │   │
│   │  Total: 2,740 kcal      │   │
│   └──────────────────────────┘   │
│                                  │
│   Pro tip: Protein is set        │
│   at ~2g/kg body weight.         │
│   Adjust carbs and fats          │
│   to fit your preference.        │
│                                  │
│   [Adjust manually]              │
│   [Looks good →]                 │
└──────────────────────────────────┘
```

"Adjust manually" reveals inline 0.5-increment steppers for P/C/F with real-time calorie recalculation.

See **Appendix A** for the full calculation algorithm.

#### Step 5: Weekly Distribution (Optional)

See **Section 3.8** for full spec. This step asks:
- Same targets every day, or different by day type (Training / Rest / Social)?
- If different: set targets per day type, assign days of the week
- Live weekly total vs target validation

#### Step 6: Cheat Meal (Optional)

See **Section 3.7** for full spec. This step shows:
- Suggested cheat meal preset (auto-calculated from targets)
- Frequency: 0, 1, or 2 per week
- Option to auto-adjust daily targets to account for the weekly cheat meal calorie cost

---

### 3.3 Weight Graph Screen

#### Layout

**Header**: "Weight" as large navigation title

**Segment Control**: `Week | Month | 3 Months | Year`

**Graph** (Swift Charts):
- **X-axis**: Dates
- **Y-axis**: Weight in kg (auto-scaled with 1kg padding)
- **Data points**: Blue circles at each weigh-in, connected by thin line
- **Trend line**: Thicker orange line — exponential moving average (EMA, 10-day window)
- **Target weight**: Horizontal dashed line (if goal is set)
- **Interaction**: Drag finger across graph for crosshair with exact date + weight + trend value

**Stats Below Graph**:
```
Current:      83.2 kg
Trend:        82.8 kg (EMA)
7-day avg:    83.0 kg
30-day delta: -0.8 kg
```

**Empty state**: Illustration + "Connect Apple Health in Settings to see your weight trend" + button to Settings.

See **Appendix B** for the EMA algorithm.

---

### 3.4 Settings Screen

Standard iOS grouped list style.

**Section: Goals**
- **Daily Targets**: Shows P/C/F inline. Tap opens edit view with 0.5-increment steppers + real-time calorie total. If weekly distribution is on, shows "varies by day type" with a link to the distribution editor.
- **Weekly Distribution**: Toggle + day type editor. Shows day assignments (Mon=Training, Tue=Rest, etc.) with per-type targets and live weekly average.
- **Cheat Meal**: Shows current preset (e.g., "2P + 1.5C + 1F = 820 kcal"), frequency (1x/week), and auto-adjust toggle. Tap to edit preset with steppers.
- **Recalculate**: Launches full Goal Wizard (including distribution and cheat meal steps).

**Section: Reminders**
- **Daily Reminder**: Toggle + time picker (default: 8:00 PM)
- **Preview**: "You have 2P + 1C remaining today"

**Section: Apple Health**
- **Read Weight**: Toggle + permission status indicator (✓ Authorized / ○ Not Set / ✗ Denied)
- **Write Nutrition**: Toggle + permission status indicator
- Permission request triggered on toggle if `.notDetermined`

**Section: Weekly Summary**
- **This Week**: Current in-progress summary
- **Past Weeks**: List of completed summaries, most recent first

**Section: Reference**
- **How Points Work**: Static reference card explaining the system, macro-to-calorie math
- **Point Examples**: Visual portion guide — see Section 3.6

**Section: About**
- Version + build number
- Privacy: "All your data stays on this device. Points does not collect, transmit, or store any data on external servers."

---

### 3.5 Weekly Summary Screen

#### Layout

```
┌─────────────────────────────────────┐
│  Week of March 24-30                │
│                                     │
│  Adherence: 85%  ★★★★☆             │
│                                     │
│  ┌─── Daily Breakdown ────────────┐ │
│  │ Mon  6.5P  3C  3F    ✓ 2,260  │ │
│  │ Tue  7P    3C  3F    ✓ 2,360  │ │
│  │ Wed  6P    3C  2.5F  ✓ 2,100  │ │
│  │ Thu  6.5P  3C  3F    ✓ 2,260  │ │
│  │ Fri  5P    4C  4F    ⚠ 2,480  │ │
│  │ Sat  4P    5C  5F    ✗ 2,800  │ │
│  │ Sun  6P    3C  3F    ✓ 2,160  │ │
│  └────────────────────────────────┘ │
│                                     │
│  Averages                           │
│  P: 5.9/6.5   C: 3.4/3   F: 3.4/3 │
│  Avg kcal: 2,346                    │
│                                     │
│  Weight Trend                       │
│  Start: 83.1 kg  →  End: 82.8 kg   │
│  Trend: -0.3 kg this week           │
│                                     │
│  [Share as Image]                   │
└─────────────────────────────────────┘
```

**Adherence Score**: For each day, check if each macro is within 1 point of target (protein: never penalize going over). Score = (days meeting all three) / 7 × 100%.

**Star rating**: 90%+ = 5★, 75%+ = 4★, 60%+ = 3★, 40%+ = 2★, below = 1★

**Share**: Renders as a shareable card image using `ImageRenderer`. Sized for Instagram Stories (1080×1920) or standard sharing. Uses app color scheme. Standard iOS share sheet.

---

### 3.6 Point Examples Screen ("What's a Point?")

A visually rich, Apple "What's New"-style presentation that teaches users how to estimate points without weighing anything. Accessible from Settings > Reference > Point Examples, from the onboarding "How It Works" screen, and via a persistent `(?)` button on the Today screen header.

#### Presentation Style

Uses the native SwiftUI `.sheet` with a scrollable `TabView` (page-style) — one page per macro category. Each page has the category color as a subtle background gradient, large SF Symbols, and clean typography. Identical to the iOS "What's New" sheets seen after OS updates.

**Navigation**: Horizontal swipe between categories (P → C → F → A → X), with page dots at bottom. Also a segmented picker at top for direct jumping.

#### Layout Per Page

```
┌───────────────────────────────────┐
│  [P] [C] [F] [A] [X]             │  ← Segmented picker (current highlighted)
│                                   │
│         🍗                        │  ← Large SF Symbol / emoji
│    Protein Points                 │  ← Category title
│    ~200 kcal · ~20-25g protein    │  ← Subtitle
│                                   │
│  ┌─────────────────────────────┐  │
│  │                             │  │
│  │  1 POINT                    │  │
│  │                             │  │
│  │  🍗  Chicken breast         │  │
│  │     150g / palm-sized       │  │
│  │                             │  │
│  │  🥩  Lean beef steak        │  │
│  │     150g / deck of cards    │  │
│  │                             │  │
│  │  🥚  Eggs                   │  │
│  │     4 whole eggs            │  │
│  │                             │  │
│  │  🫘  Tofu (firm)            │  │
│  │     250g / large block      │  │
│  │                             │  │
│  │  🥤  Protein shake          │  │
│  │     1 scoop + water         │  │
│  │                             │  │
│  └─────────────────────────────┘  │
│                                   │
│  ┌─────────────────────────────┐  │
│  │                             │  │
│  │  ½ POINT                    │  │
│  │                             │  │
│  │  🥚  Eggs                   │  │
│  │     2 whole eggs            │  │
│  │                             │  │
│  │  🍗  Chicken thigh          │  │
│  │     ~80g / small piece      │  │
│  │                             │  │
│  │  🐟  Canned tuna            │  │
│  │     1 small can (80g)       │  │
│  │                             │  │
│  │  🫘  Greek yogurt*          │  │
│  │     200g container          │  │
│  │     *dairy — see settings   │  │
│  │                             │  │
│  └─────────────────────────────┘  │
│                                   │
│  ┌─────────────────────────────┐  │
│  │  💡 TIP                     │  │
│  │  A palm-sized portion of    │  │
│  │  any lean meat ≈ 1 protein  │  │
│  │  point. No scale needed.    │  │
│  └─────────────────────────────┘  │
│                                   │
│           · · ● · ·              │  ← Page dots
└───────────────────────────────────┘
```

#### Content Per Category

**Protein (P) — 🍗**

| Amount | Examples | Visual Cue |
|---|---|---|
| **1 point** | 150g chicken breast | Palm of your hand |
| | 150g turkey breast | Palm of your hand |
| | 150g lean beef | Deck of cards |
| | 4 whole eggs | 4 eggs |
| | 250g firm tofu | Large block |
| | 1 scoop protein powder + water | 1 shaker bottle |
| | 150g white fish (cod, tilapia) | Palm + fingers |
| **½ point** | 2 whole eggs | 2 eggs |
| | 80g chicken thigh | Small piece |
| | 1 small can tuna (80g) | 1 can |
| | 200g Greek yogurt | 1 container |
| | 1 protein bar | 1 bar |
| | 100g cottage cheese | Small bowl |
| **Tip** | A palm-sized portion of any lean meat ≈ 1 protein point. No scale needed. |

**Carbs (C) — 🍚**

| Amount | Examples | Visual Cue |
|---|---|---|
| **1 point** | 1 cup cooked rice | Fist-sized |
| | 2 slices bread | 2 slices |
| | 1 large potato | Fist-sized |
| | 1 cup cooked pasta | Fist-sized |
| | 80g oats (dry) | Large handful |
| | 1 large banana + 1 apple | 2 fruits |
| | 1 large sweet potato | Fist-sized |
| **½ point** | ½ cup cooked rice | Half a fist |
| | 1 slice bread | 1 slice |
| | 1 medium fruit | 1 apple/banana |
| | 40g oats (dry) | Small bowl |
| | 1 small tortilla wrap | 1 wrap |
| **Tip** | A fist-sized portion of any cooked grain or starchy food ≈ 1 carb point. |

**Fat (F) — 🫒**

| Amount | Examples | Visual Cue |
|---|---|---|
| **1 point** | 1 tablespoon olive oil | 1 thumb |
| | 30g nuts (any type) | Small handful |
| | ½ avocado | Half |
| | 1 tablespoon peanut/almond butter | 1 thumb |
| | 15g butter | 1 pat |
| | 2 tablespoons hummus + drizzle oil | Small serving |
| **½ point** | ½ tablespoon olive oil | Half a thumb |
| | 15g nuts | Very small handful |
| | ¼ avocado | Quarter |
| | 1 teaspoon peanut butter | Fingertip |
| | 10g dark chocolate | 2 squares |
| **Tip** | A thumb-sized portion of any oil, butter, or nut butter ≈ 1 fat point. Fat is calorie-dense — small volumes add up fast. |

**Alcohol (A) — 🍷**

| Amount | Examples | Visual Cue |
|---|---|---|
| **1 point** | 1 beer (330ml) | 1 bottle/can |
| | 1 glass wine (150ml) | 1 standard pour |
| | 1 shot spirit + mixer | 1 drink |
| | 1 cocktail (simple) | 1 glass |
| **½ point** | 1 light beer | 1 bottle |
| | Small glass wine (100ml) | Short pour |
| **Tip** | Count 1 point per standard drink. If the cocktail is sweet/creamy, add ½ carb or ½ fat point too. |

**Cheat (X) — 🔥**

| Amount | Examples | Visual Cue |
|---|---|---|
| **1 point** | 1 slice pizza | 1 slice |
| | 1 small cookie/pastry | Palm-sized |
| | Small handful chips/crisps | 1 handful |
| | 1 scoop ice cream | 1 scoop |
| | 1 small chocolate bar | Fun-size |
| **½ point** | 2-3 bites of dessert | A taste |
| | A few chips | Small pinch |
| **Tip** | Cheat points exist so you don't have to overthink mixed foods. Ate something that's "a bit of everything"? Count a cheat point and move on. |

#### Mixed Meal Quick Estimates

An additional section at the end (after the category pages), presented as a horizontal scrollable card deck:

```
┌─────────────────────────────┐
│  🍽️  Common Meals            │
│                              │
│  ┌────────┐ ┌────────┐      │
│  │Chicken │ │ Steak  │      │  ← Scrollable cards
│  │+ Rice  │ │Dinner  │      │
│  │+ Salad │ │        │      │
│  │        │ │        │      │
│  │ 1P     │ │ 1.5P   │      │
│  │ 1C     │ │ 0.5C   │      │
│  │ 1F     │ │ 1.5F   │      │
│  └────────┘ └────────┘      │
└─────────────────────────────┘
```

Example meal cards:

| Meal | Points | Breakdown |
|---|---|---|
| Chicken breast + rice + salad w/ olive oil | 1P + 1C + 1F | Standard clean meal |
| 4 eggs + 2 toast + butter | 1P + 1C + 0.5F | Breakfast |
| Protein shake + banana | 1P + 0.5C | Post-workout |
| Steak dinner + potato + veggies | 1.5P + 1C + 1F | Hearty dinner |
| Tofu stir-fry + rice + peanut sauce | 0.5P + 1C + 1F | Plant-based meal |
| Salad + grilled chicken + dressing | 1P + 0.5F | Light lunch |
| Burger (homemade) + bun | 1.5P + 1C + 1F | Weekend BBQ |
| 2 slices pizza | 0.5P + 1.5C + 1F | Or just 2X (cheat) |
| Sushi (8 pieces) | 0.5P + 1.5C + 0.5F | Rough estimate |

#### Implementation Notes

**SwiftUI structure:**
```swift
struct PointExamplesView: View {
    @State private var selectedCategory: PointCategory = .protein

    var body: some View {
        NavigationStack {
            VStack {
                // Segmented picker for category
                Picker("Category", selection: $selectedCategory) {
                    ForEach(PointCategory.allCases, id: \.self) { cat in
                        Text(cat.shortLabel).tag(cat)
                    }
                }
                .pickerStyle(.segmented)
                .padding()

                // Scrollable content
                TabView(selection: $selectedCategory) {
                    ForEach(PointCategory.allCases, id: \.self) { cat in
                        PointExamplePage(category: cat)
                            .tag(cat)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
            }
            .navigationTitle("What's a Point?")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}

struct PointExamplePage: View {
    let category: PointCategory

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Hero section
                CategoryHeroView(category: category)

                // 1 Point examples
                ExampleSection(
                    title: "1 Point",
                    examples: category.fullPointExamples
                )

                // 0.5 Point examples
                ExampleSection(
                    title: "½ Point",
                    examples: category.halfPointExamples
                )

                // Tip callout
                TipCallout(text: category.estimationTip)
            }
            .padding()
        }
        .background(category.color.opacity(0.05))
    }
}

struct ExampleRow: View {
    let emoji: String
    let name: String
    let visualCue: String

    var body: some View {
        HStack(spacing: 16) {
            Text(emoji)
                .font(.system(size: 36))
            VStack(alignment: .leading) {
                Text(name)
                    .font(.body.weight(.medium))
                Text(visualCue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct TipCallout: View {
    let text: String

    var body: some View {
        HStack {
            Image(systemName: "lightbulb.fill")
                .foregroundStyle(.yellow)
            Text(text)
                .font(.callout)
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
```

**Data source**: All example data is hardcoded in the app (not fetched). Stored as a simple array of structs per category. No food database — this is a curated, opinionated list of common foods that the developer and target audience actually eat.

**Accessibility**: All emojis have accessibility labels (e.g., "chicken leg" for 🍗). Visual cue text doubles as accessible description. Full Dynamic Type support.

---

### 3.7 Cheat Meal System

A one-tap "cheat meal" button that logs a pre-configured bundle of points. The purpose: allow 1 planned indulgence per week that's **already accounted for** in the weekly calorie budget, removing guilt and improving long-term adherence.

#### Philosophy

- A cheat meal isn't "breaking the diet" — it's **a planned part of the diet**
- The weekly calorie budget (not daily) is what matters for fat loss
- Knowing you have a cheat meal coming reduces the psychological pressure that causes unplanned binges
- Per Helms: refeeds (planned higher-calorie meals) support leptin signaling and diet adherence
- The cheat meal is pre-sized relative to your stats so it doesn't blow the weekly budget

#### Cheat Meal Preset Calculation

Computed during goal setup, based on the user's daily targets:

```swift
struct CheatMealPreset {
    let proteinPoints: Double
    let carbPoints: Double
    let fatPoints: Double

    /// Generate a cheat meal that's roughly 1 extra meal's worth of points
    /// (~400-600 kcal above a normal meal, distributed as a balanced meal)
    static func calculate(from goals: UserGoals) -> CheatMealPreset {
        // Protein: ~1/3 of daily target (a real meal has protein)
        let protein = round(goals.proteinTarget / 3.0 * 2) / 2  // nearest 0.5

        // Carbs: slightly generous (cheat meals are usually carb-heavy)
        let carbs = round(goals.carbTarget / 2.5 * 2) / 2       // nearest 0.5

        // Fat: moderate (comes with the territory)
        let fat = round(goals.fatTarget / 3.0 * 2) / 2          // nearest 0.5

        return CheatMealPreset(
            proteinPoints: max(1.0, protein),
            carbPoints: max(1.0, carbs),
            fatPoints: max(0.5, fat)
        )
    }

    var totalCalories: Int {
        Int((proteinPoints * 200) + (carbPoints * 200) + (fatPoints * 120))
    }
}
```

**Example for Guy's stats** (targets: 6.5P / 3C / 3F):
- Protein: round(6.5 / 3) = 2.0 points
- Carbs: round(3 / 2.5) = 1.5 points (rounded up — cheat meals are carby)
- Fat: round(3 / 3) = 1.0 point
- **Cheat meal = 2P + 1.5C + 1F = 820 kcal**

This is roughly the equivalent of a restaurant burger with fries — realistic, satisfying, not destructive.

#### UI — Cheat Meal Button

On the Today screen, the 🍕 Cheat Meal button behaves differently from other sub-category buttons:

**Tap**: Opens a confirmation sheet (not instant-log, because it's a large entry):

```
┌───────────────────────────────┐
│                               │
│       🍕 Cheat Meal           │
│                               │
│   This will log:              │
│                               │
│   +2.0 P    (400 kcal)       │
│   +1.5 C    (300 kcal)       │
│   +1.0 F    (120 kcal)       │
│   ─────────────────           │
│   Total:     820 kcal         │
│                               │
│   Used this week: 0/1         │
│                               │
│   [Log Cheat Meal]            │
│   [Cancel]                    │
│                               │
└───────────────────────────────┘
```

**Long press**: Opens edit sheet to adjust the preset before logging (same 0.5 steppers, pre-filled with preset values). Changes are one-time — they don't update the saved preset.

**After logging**: The points are distributed to P, C, F individually (not a separate "cheat meal" category). They appear in the daily log as a grouped entry:

```
  7:30 PM    🍕 Cheat Meal
             +2P  +1.5C  +1F  (820 kcal)
```

#### Weekly Limit

- Default: **1 cheat meal per week** (configurable in Settings: 0, 1, or 2)
- The "Used this week: 0/1" counter shows in the confirmation sheet
- If already used this week: sheet shows `⚠️ You've already used your cheat meal this week. Log anyway?` with a secondary confirm. Not blocked — just informed.
- Week resets on Monday (consistent with weekly summary cycle)

#### Weekly Budget Accounting

The cheat meal's calories are **pre-subtracted from the weekly budget** when setting up targets. The Goal Wizard distributes this automatically:

```
Weekly budget = daily_target × 7
Cheat meal cost = cheat_meal_kcal (e.g., 820)
Adjusted daily budget = (weekly_budget - cheat_meal_cost) / 7

Example:
  Daily target: 2,260 kcal × 7 = 15,820 kcal/week
  Cheat meal: 820 kcal
  Adjusted: (15,820 - 820) / 7 = 2,143 kcal on non-cheat days
  Cheat day total: 2,143 + 820 = 2,963 kcal
```

This means the cheat meal is already "paid for" — the user's daily targets on normal days are slightly lower to accommodate it. **The weekly average stays on target.**

The user can see this in Settings > Goals:
```
Daily targets: 6P + 2.5C + 2.5F (2,100 kcal)
Cheat meal: 2P + 1.5C + 1F (820 kcal) — 1x/week
Weekly average: ~2,220 kcal/day ✓
```

#### Settings

Under Settings > Goals:
- **Cheat Meal Preset**: Shows current P/C/F. Tap to edit with steppers.
- **Cheat Meals Per Week**: Stepper (0, 1, 2). Default: 1.
- **Adjust Daily Targets**: Toggle. When ON (default), daily targets are automatically reduced to account for cheat meal calories in the weekly budget. When OFF, cheat meal is "extra" (user accepts the weekly surplus).

---

### 3.8 Weekly Day Distribution (Uneven Days)

Instead of identical targets every day, users can distribute calories unevenly across the week — higher on training days or weekends, lower on rest days. The **weekly total stays the same**; only the daily distribution changes.

#### Why This Matters

- Training days benefit from more carbs (fuel for heavy sessions)
- Rest days need less energy (lower NEAT, no training stimulus)
- Social days (Friday/Saturday) are predictably higher — planning for this prevents guilt
- This is exactly how the user already thinks about nutrition (see CLAUDE.md: weekdays tighter, weekends at maintenance)

#### Setup — In Goal Wizard (New Step) and Settings

After the point allocation step in the Goal Wizard, a new optional step:

```
┌──────────────────────────────────┐
│   Distribute across the week?    │
│                                  │
│   ○ Same every day (simple)      │
│     6.5P + 3C + 3F daily        │
│                                  │
│   ● Different by day type        │
│     More on training days,       │
│     less on rest days            │
│                                  │
│         [Continue →]             │
└──────────────────────────────────┘
```

If "Different by day type" is selected:

```
┌──────────────────────────────────┐
│   Set up your day types          │
│                                  │
│   ┌──────────────────────────┐   │
│   │  Training Day            │   │
│   │  P: [6.5]  C: [3.5]     │   │
│   │  F: [3.0]               │   │
│   │  = 2,360 kcal            │   │
│   └──────────────────────────┘   │
│                                  │
│   ┌──────────────────────────┐   │
│   │  Rest Day                │   │
│   │  P: [6.5]  C: [2.0]     │   │
│   │  F: [2.5]               │   │
│   │  = 2,000 kcal            │   │
│   └──────────────────────────┘   │
│                                  │
│   ┌──────────────────────────┐   │
│   │  Social Day              │   │
│   │  P: [6.5]  C: [3.5]     │   │
│   │  F: [3.5]               │   │
│   │  = 2,420 kcal            │   │
│   └──────────────────────────┘   │
│                                  │
│  Weekly avg: 2,234 kcal ✓       │  ← Live recalculation
│  (target: 2,260)                 │
│                                  │
│         [Continue →]             │
└──────────────────────────────────┘
```

#### Day Types

Three pre-defined day types (user assigns days of the week to each):

| Day Type | Default Distribution | Rationale |
|---|---|---|
| **Training Day** | Protein same, Carbs +0.5, Fat same | Extra carbs fuel the session |
| **Rest Day** | Protein same, Carbs -0.5 to -1, Fat -0.5 | Less energy demand |
| **Social Day** | Protein same, Carbs +0.5, Fat +0.5 | Room for social eating/drinking |

**Key rule: Protein stays the same across all day types.** Only carbs and fats flex. This is non-negotiable — protein target is always hit.

#### Day Assignment

```
┌──────────────────────────────────┐
│   Assign your days               │
│                                  │
│   Mon  [ Training Day  ▼ ]       │
│   Tue  [ Training Day  ▼ ]       │
│   Wed  [ Rest Day      ▼ ]       │
│   Thu  [ Training Day  ▼ ]       │
│   Fri  [ Social Day    ▼ ]       │
│   Sat  [ Social Day    ▼ ]       │
│   Sun  [ Training Day  ▼ ]       │
│                                  │
│  Weekly total: 15,680 kcal       │
│  Weekly avg:   2,240 kcal/day    │
│  Target avg:   2,260 kcal/day    │
│  Difference:   -20 kcal ✓        │  ← Green if within ±100
│                                  │
│         [Looks good →]           │
└──────────────────────────────────┘
```

- Each day uses a dropdown picker with the 3 day types
- **Weekly total is computed live** and shown vs target
- If weekly total drifts >100 kcal from target, show a warning with suggestion: "Add 0.5C to a Training Day to match your weekly target"
- User can also create the assignment intuitively and the system will suggest adjustments

#### Data Model Addition

```swift
@Model
final class UserGoals {
    // ... existing fields ...

    // Day distribution
    var useWeeklyDistribution: Bool                    // false = same targets daily
    var dayTypeAssignments: [Int: DayType]             // 1=Mon...7=Sun → DayType
    var dayTypeTargets: [DayType: DayTargets]          // Targets per day type

    // Cheat meal
    var cheatMealProtein: Double                       // Preset points
    var cheatMealCarbs: Double
    var cheatMealFat: Double
    var cheatMealsPerWeek: Int                         // 0, 1, or 2
    var adjustDailyForCheatMeal: Bool                  // Auto-reduce daily targets

    /// Returns the correct targets for a given date
    func targetsFor(date: Date) -> DayTargets {
        if useWeeklyDistribution {
            let weekday = Calendar.current.component(.weekday, from: date)
            let dayType = dayTypeAssignments[weekday] ?? .training
            return dayTypeTargets[dayType] ?? defaultTargets
        }
        return defaultTargets
    }
}

enum DayType: String, Codable, CaseIterable {
    case training
    case rest
    case social

    var label: String {
        switch self {
        case .training: return "Training Day"
        case .rest: return "Rest Day"
        case .social: return "Social Day"
        }
    }

    var sfSymbol: String {
        switch self {
        case .training: return "dumbbell"
        case .rest: return "bed.double"
        case .social: return "person.2"
        }
    }
}

struct DayTargets: Codable {
    var proteinTarget: Double
    var carbTarget: Double
    var fatTarget: Double

    var targetCalories: Int {
        Int((proteinTarget * 200) + (carbTarget * 200) + (fatTarget * 120))
    }
}
```

#### Today Screen Integration

When weekly distribution is enabled, the Today screen header shows the current day type:

```
┌─────────────────────────────────┐
│     Today, Monday  🏋️ Training  │  ← Day type badge
│          2,360 kcal             │
│        of 2,360 target          │
│  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━  │
└─────────────────────────────────┘
```

The P/C/F target values update automatically based on the day type. If the user overrides the day type for today (long press on the badge), they can switch (e.g., planned training but took a rest day instead).

#### Auto-Balance Integration

The auto-balance system (Section 3 auto-balance) uses `targetsFor(date:)` — it automatically picks the right targets for the current day type. No special handling needed.

---

## 4. Onboarding Flow

First launch only. Minimal, fast, skippable.

### Screen 1: Welcome

```
┌─────────────────────────────┐
│                             │
│       [App Icon]            │
│                             │
│   Welcome to Points         │
│                             │
│   The simplest way to       │
│   track your nutrition.     │
│   No food database.         │
│   No barcode scanning.      │
│   Just points.              │
│                             │
│   [Get Started]             │
│   [Skip — set up later]     │
└─────────────────────────────┘
```

### Screen 2: How It Works

```
┌─────────────────────────────┐
│                             │
│  1 Protein point ≈ 200 kcal │
│  (150g chicken breast)      │
│                             │
│  1 Carb point ≈ 200 kcal   │
│  (1 cup cooked rice)        │
│                             │
│  1 Fat point ≈ 120 kcal    │
│  (1 tbsp olive oil)         │
│                             │
│  [Set my targets →]         │
│  [I know my targets —       │
│   let me type them in]      │
└─────────────────────────────┘
```

"Set my targets" → Full Goal Wizard (Section 3.2)
"I know my targets" → Three steppers for P/C/F + calorie total

### Screen 3: Apple Health (Optional)

```
┌─────────────────────────────┐
│                             │
│   Connect Apple Health?     │
│                             │
│   ☐ Read weight data        │
│   ☐ Write nutrition data    │
│                             │
│   [Connect Health]          │
│   [Maybe Later]             │
└─────────────────────────────┘
```

### Screen 4: Ready

```
┌─────────────────────────────┐
│                             │
│   You're all set!           │
│                             │
│   Tap the buttons to log    │
│   your points. That's it.   │
│                             │
│   [Start Tracking]          │
└─────────────────────────────┘
```

"Skip" on Screen 1 sets default targets (7P + 3.5C + 3.5F ≈ 2,520 kcal) and jumps to Screen 4.

Onboarding state: `@AppStorage("hasCompletedOnboarding")` boolean.

---

## 5. Data Model (SwiftData)

### Entities

```swift
@Model
final class DailyLog {
    @Attribute(.unique) var date: String       // "2026-03-31" (ISO date, primary key)
    var proteinPoints: Double
    var carbPoints: Double
    var fatPoints: Double
    var alcoholPoints: Double
    var cheatPoints: Double
    var entries: [PointEntry]                   // Timestamped actions
    var createdAt: Date

    var estimatedCalories: Int {
        Int((proteinPoints * 200) + (carbPoints * 200) + (fatPoints * 120)
            + (alcoholPoints * 200) + (cheatPoints * 200))
    }
    var estimatedProteinGrams: Double { proteinPoints * 22.5 }
    var estimatedCarbGrams: Double { carbPoints * 50.0 }
    var estimatedFatGrams: Double { fatPoints * 13.0 }
}

@Model
final class PointEntry {
    var id: UUID
    var timestamp: Date
    var category: PointCategory                 // .protein, .carb, .fat, .alcohol, .cheat
    var delta: Double                           // +1.0, -1.0, +0.5, etc.
    var dailyLog: DailyLog?                     // Inverse relationship
}

enum PointCategory: String, Codable, CaseIterable {
    case protein, carb, fat, alcohol, cheat

    var caloriesPerPoint: Double {
        switch self {
        case .protein: return 200
        case .carb: return 200
        case .fat: return 120
        case .alcohol: return 200
        case .cheat: return 200
        }
    }
    var color: Color { ... }                    // .blue, .orange, .green, .purple, .red
    var sfSymbol: String { ... }                // p.circle.fill, c.circle.fill, etc.
    var shortLabel: String { ... }              // P, C, F, A, X
}

@Model
final class UserGoals {
    var proteinTarget: Double                   // e.g., 6.5
    var carbTarget: Double                      // e.g., 3.0
    var fatTarget: Double                       // e.g., 3.0

    // Stored from wizard for recalculation
    var heightCm: Double?
    var weightKg: Double?
    var age: Int?
    var sex: BiologicalSex?
    var activityLevel: ActivityLevel?
    var goal: NutritionGoal?
    var updatedAt: Date

    var targetCalories: Int {
        Int((proteinTarget * 200) + (carbTarget * 200) + (fatTarget * 120))
    }
}

enum ActivityLevel: String, Codable {
    case sedentary     // BW × 29
    case active        // BW × 33
    case veryActive    // BW × 37
}

enum NutritionGoal: String, Codable {
    case lose          // -400 kcal
    case maintain      // 0
    case gain          // +250 kcal
}

enum BiologicalSex: String, Codable {
    case male, female
}

@Model
final class WeightEntry {
    var date: Date
    var weightKg: Double
    var source: WeightSource                    // .appleHealth, .manual
    var trendWeightKg: Double?                  // Computed EMA
}

enum WeightSource: String, Codable {
    case appleHealth, manual
}

@Model
final class WeeklySummary {
    @Attribute(.unique) var weekStartDate: String  // ISO date of Monday
    var days: [DailySummarySnapshot]
    var adherenceScore: Double                  // 0.0–1.0
    var averageCalories: Int
    var weightStartKg: Double?
    var weightEndKg: Double?
    var weightTrendDeltaKg: Double?
    var generatedAt: Date
}

// Embedded Codable struct (not a @Model)
struct DailySummarySnapshot: Codable {
    var date: String
    var proteinPoints: Double
    var carbPoints: Double
    var fatPoints: Double
    var alcoholPoints: Double
    var cheatPoints: Double
    var estimatedCalories: Int
    var metTargets: Bool
}
```

### Data Flow

- `DailyLog`: One per calendar day. Primary working entity.
- Each tap/swipe/picker creates a `PointEntry` appended to today's `DailyLog.entries` and updates aggregate point values.
- `UserGoals`: Singleton — only one instance exists.
- `WeightEntry`: Created from Apple Health sync or manual entry.
- `WeeklySummary`: Generated Monday at midnight (or first app open after Monday) from previous 7 `DailyLog` records.

### SwiftData Configuration

```swift
let schema = Schema([
    DailyLog.self, PointEntry.self, UserGoals.self,
    WeightEntry.self, WeeklySummary.self
])
let config = ModelConfiguration(
    schema: schema,
    isStoredInMemoryOnly: false,
    cloudKitDatabase: .none   // No CloudKit for v1
)
```

---

## 6. Apple Health Integration

### Read: Body Weight

- **Data type**: `HKQuantityType(.bodyMass)`
- **Sync strategy**: `HKAnchoredObjectQuery` for efficient incremental sync. Query on app launch and `scenePhase` change to `.active`.
- **Range**: Up to 1 year historical on first sync, incremental thereafter.
- **Storage**: Fetched weights stored as `WeightEntry` with `.appleHealth` source. EMA trend recalculated on each new data point.

### Write: Nutrition Data

**Data types written:**
- `HKQuantityType(.dietaryEnergyConsumed)` — estimated calories
- `HKQuantityType(.dietaryProtein)` — estimated protein grams
- `HKQuantityType(.dietaryCarbohydrates)` — estimated carb grams
- `HKQuantityType(.dietaryFatTotal)` — estimated fat grams

**Strategy:**
- One sample per data type per day (midnight-to-midnight)
- Update on each point change: delete today's previous sample, write new one
- **Debounced**: Wait 3 seconds of inactivity before writing (prevents rapid successive writes during tap-tap-tap)
- Uses `HKDevice.local()` and custom metadata key (`PointsApp_DailyLog`) to only modify own samples

### Permissions

- Never prompt on first launch — wait until user enables in Settings or during onboarding
- Handle all states gracefully: `.notDetermined`, `.sharingAuthorized`, `.sharingDenied`
- If denied, show inline guidance: "Open Settings > Privacy > Health > Points to enable"
- SF Symbol indicators in Settings: `checkmark.circle.fill` / `xmark.circle`

---

## 7. iOS Widget Specs (WidgetKit)

### Small Widget (2×2)

```
┌──────────────────┐
│  Points          │
│                  │
│  (P) (C) (F)    │  ← Three mini progress rings
│  4/6  2/3  1/3  │
│                  │
│  1,460 kcal      │
└──────────────────┘
```

### Medium Widget (4×2) — Interactive

```
┌──────────────────────────────────────┐
│  Points                 March 31    │
│                                      │
│    (P)        (C)        (F)        │
│   4/6.5      2/3        1/3        │
│                                      │
│  [+1P]    [+1C]    [+1F]           │  ← Interactive AppIntent buttons
│                                      │
│  1,460 / 2,260 kcal                │
└──────────────────────────────────────┘
```

Interactive buttons use `AppIntent` to add points without opening the app:

```swift
struct AddPointIntent: AppIntent {
    static var title: LocalizedStringResource = "Add Point"

    @Parameter(title: "Category")
    var category: PointCategory

    func perform() async throws -> some IntentResult {
        // Update SwiftData via AppGroup
        // Reload widget timeline
        return .result()
    }
}
```

### Lock Screen Widgets

- **Circular**: Single progress ring (total calories as fraction) with "Pts" center label
- **Rectangular**: `P 4/6.5  C 2/3  F 1/3  |  1,460 kcal`
- **Inline**: `P:4/6.5 C:2/3 F:1/3`

### Widget Data Flow

- Main app writes to shared `UserDefaults(suiteName: "group.com.points.app")` on every point change
- Widget reads from shared UserDefaults
- Timeline: `.atEnd` policy, regenerated hourly + on each app update via `WidgetCenter.shared.reloadAllTimelines()`

---

## 8. Apple Watch App (watchOS 10+)

### Complication

Same data as lock screen widgets. Circular complication: single ring for calorie progress with "Pts" text.

### Watch App — Main Screen

```
┌──────────────────┐
│     March 31     │
│                  │
│   P  4.0 / 6.5  │
│   C  2.0 / 3.0  │
│   F  1.5 / 3.0  │
│                  │
│   1,460 kcal     │
│                  │
│ [+ P] [+ C] [+ F] │
└──────────────────┘
```

### Digital Crown Interaction

Tap a P/C/F row to highlight it. Then rotate Digital Crown:
- **Clockwise**: +0.5 increments
- **Counter-clockwise**: -0.5 increments (min 0)
- Each detent: `WKInterfaceDevice.current().play(.click)` haptic

### Data Sync

- `WCSession` for bidirectional sync (iPhone ↔ Watch)
- `updateApplicationContext` with current day's state on each point change
- Conflict resolution: last-write-wins by timestamp
- Watch operates independently if iPhone not nearby, syncs on reconnect

---

## 9. Notification System

### Daily Reminder

**Default**: 8:00 PM (configurable)

**Content variants:**

Remaining points:
```
Points Reminder
You have 2P + 1C remaining today (760 kcal to go)
```

All targets met:
```
Points ✓
All targets hit today! 6.5P + 3C + 3F
```

No logging:
```
Points
No points logged today. Tap to catch up.
```

**Implementation:**
- `UNCalendarNotificationTrigger`
- Rescheduled after each point change to keep "remaining" accurate
- Action buttons: "Log Protein (+1P)" via `UNNotificationAction` for quick logging from notification

### Weekly Summary Notification

**Schedule**: Monday 9:00 AM

```
Weekly Summary Ready
Last week: 85% adherence, avg 2,346 kcal. Weight trend: -0.3 kg.
```

Tapping opens Weekly Summary screen.

### Permission Flow

- Request only when user enables the reminder toggle in Settings
- Never prompt on first launch
- If denied: inline instructions to enable in iOS Settings

---

## 10. Technical Architecture

### Project Structure

```
Points/
├── PointsApp.swift                          # @main, scene config, model container
├── Info.plist
│
├── Models/
│   ├── DailyLog.swift
│   ├── PointEntry.swift
│   ├── UserGoals.swift
│   ├── WeightEntry.swift
│   ├── WeeklySummary.swift
│   └── PointCategory.swift
│
├── Views/
│   ├── Today/
│   │   ├── TodayView.swift                  # Main tracking screen
│   │   ├── MacroButton.swift                # Circular button + progress ring
│   │   ├── SubCategoryButton.swift          # Pill-shaped alcohol/cheat buttons
│   │   ├── DailyLogList.swift               # Timestamped entry list
│   │   ├── WheelPickerSheet.swift           # Long-press precision picker
│   │   └── HistoricalDayView.swift          # Read-only past day view
│   │
│   ├── Weight/
│   │   ├── WeightGraphView.swift            # Swift Charts weight graph
│   │   └── WeightStatsView.swift            # Stats below chart
│   │
│   ├── Settings/
│   │   ├── SettingsView.swift
│   │   ├── GoalEditorView.swift             # Inline target steppers
│   │   ├── GoalWizardView.swift             # Multi-step wizard
│   │   ├── HealthSettingsView.swift
│   │   ├── NotificationSettingsView.swift
│   │   ├── WeeklySummaryView.swift          # Summary card
│   │   ├── WeeklySummaryListView.swift      # Historical list
│   │   ├── ReferenceCardView.swift          # "How points work"
│   │   └── PointExamplesView.swift         # "What's a Point?" visual guide
│   │
│   ├── Onboarding/
│   │   ├── OnboardingContainerView.swift
│   │   ├── WelcomePageView.swift
│   │   ├── HowItWorksPageView.swift
│   │   └── HealthPermissionPageView.swift
│   │
│   └── Shared/
│       ├── ProgressRing.swift               # Reusable circular ring
│       ├── MacroColorScheme.swift            # Colors per category
│       └── HapticManager.swift              # Centralized haptics
│
├── Services/
│   ├── HealthKitService.swift               # All HealthKit operations
│   ├── NotificationService.swift            # UNNotificationCenter management
│   ├── WeeklySummaryService.swift           # Summary generation
│   ├── TrendCalculator.swift                # EMA weight trend
│   ├── GoalCalculator.swift                 # BMR/TDEE/point allocation
│   └── BalanceService.swift                 # Auto-balance calorie pool logic
│
├── Intents/
│   ├── AddPointIntent.swift                 # AppIntent for widgets + Shortcuts
│   └── PointsCategoryEntity.swift
│
├── Widget/
│   ├── PointsWidgetBundle.swift
│   ├── PointsWidget.swift                   # Timeline provider + views
│   ├── LockScreenWidget.swift
│   └── WidgetDataProvider.swift             # AppGroup UserDefaults reader
│
├── Watch/
│   ├── PointsWatchApp.swift
│   ├── WatchTodayView.swift
│   ├── WatchComplication.swift
│   └── WatchConnectivityManager.swift
│
├── Extensions/
│   ├── Date+Extensions.swift                # Calendar helpers, ISO strings
│   ├── Double+Extensions.swift              # Round to 0.5 increments
│   └── Color+Extensions.swift
│
└── Resources/
    ├── Assets.xcassets
    └── Localizable.strings
```

### Xcode Targets

1. **Points** — iOS app (iOS 17.0+)
2. **PointsWidget** — WidgetKit extension
3. **PointsWatch** — watchOS app (watchOS 10.0+)
4. **PointsWatchWidget** — Watch complication extension

### Entitlements & Capabilities

- `com.apple.developer.healthkit` (main app + watch)
- `com.apple.security.application-groups` (all targets)
- App Group: `group.com.points.shared`
- HealthKit with background delivery for weight updates
- Push Notifications (local only)

### Key Technical Decisions

- **Zero third-party dependencies.** Apple frameworks only: SwiftUI, SwiftData, Swift Charts, HealthKit, WidgetKit, WatchConnectivity, UserNotifications.
- **No MVVM ceremony.** `@Observable` + `@Query` provide sufficient separation for an app this simple.
- **Swift 6 strict concurrency.** All HealthKit operations async/await. `@MainActor` for view state. Services are `Sendable`.
- **Silent error handling.** HealthKit write failures: retry once, then log locally. No user-facing errors for background sync. Only surface permission denials with remediation guidance.

---

## 11. Design Guidelines

### Colors

| Element | Color | Usage |
|---|---|---|
| Protein | `.blue` (system) | P button, ring, log entries |
| Carbs | `.orange` (system) | C button, ring, log entries |
| Fat | `.green` (system) | F button, ring, log entries |
| Alcohol | `.purple` (system) | A button, log entries |
| Cheat | `.red` (system) | X button, log entries |
| Under target | `.green` | Calorie progress bar |
| Over target | `.red` | Calorie progress bar |

**System colors only.** No custom hex. Ensures automatic light/dark mode, high contrast, and future iOS adaptation.

### Typography

| Element | Style | Weight |
|---|---|---|
| Calorie total | `.largeTitle` | `.bold` |
| Date header | `.title2` | `.semibold` |
| Button letter (P/C/F) | `.system(size: 32, design: .rounded)` | `.heavy` |
| Button count | `.headline` | `.bold` (current), `.regular` (target) |
| Log timestamp | `.caption` | `.regular` |
| Log entry | `.body` | `.medium` |

### SF Symbols

| Concept | Symbol |
|---|---|
| Protein | `p.circle.fill` |
| Carbs | `c.circle.fill` |
| Fat | `f.circle.fill` |
| Alcohol | `wineglass` |
| Cheat | `flame` |
| Weight | `scalemass` |
| Settings | `gearshape` |
| Target met | `checkmark.circle.fill` |
| Over target | `exclamationmark.triangle.fill` |
| Health | `heart.fill` |
| Notification | `bell` |
| Share | `square.and.arrow.up` |

### Haptic Feedback

| Action | Haptic |
|---|---|
| Tap +1 | `.impact(.medium)` |
| Swipe -1 | `.impact(.light)` |
| Long press activate | `.impact(.heavy)` |
| Wheel picker step | `.selection` |
| Target reached | `.notification(.success)` |
| Over target | `.notification(.warning)` |
| Shake undo | `.notification(.error)` |

### Animations

- **Ring fill**: `Animation.spring(response: 0.4, dampingFraction: 0.7)`
- **Counter increment**: `.contentTransition(.numericText())` (iOS 17+)
- **Button tap**: Brief `scaleEffect(0.95)` on press, spring back
- **Sheets**: Default SwiftUI animation (don't customize)
- **Day transitions**: `.transition(.slide)`

### App Icon

Three overlapping circles (P, C, F) in blue, orange, green on white background, forming a Venn diagram pattern. Minimal, recognizable at small sizes, distinct from food-app icons.

---

## 12. Future Considerations (v2+)

### v1.1 — Polish
- Siri Shortcuts: "Hey Siri, add 2 protein points"
- iPad support: side-by-side weight graph + today view
- CSV data export
- iCloud sync via CloudKit + SwiftData

### v1.2 — Engagement
- Streak tracking (consecutive days hitting all targets)
- Achievements/milestones ("100 days tracked", "First perfect week")

### v2.0 — Intelligence
- **AI Photo Logging**: Point the camera at your plate, optionally add a text description ("chicken stir-fry with rice"), and the app estimates points using on-device Vision + a lightweight ML model. The user confirms/adjusts the suggestion before it's logged — never auto-logs. Uses Apple's on-device models (Core ML / Vision framework) for privacy. This is NOT a food database lookup — it's a visual estimate, consistent with the app's "good enough accuracy" philosophy. The description field helps disambiguate (is that white stuff rice or mashed potato? text hint resolves it). Falls back gracefully: "Can't estimate — log manually?" No cloud API dependency.
  **AI Photo Input Screen**: Free-text description field + optional portion hints. Three levels of precision:
  1. Photo only (~75% accuracy, zero effort)
  2. Photo + text description (~85-90%, 3 seconds)
  3. Photo + text + portion size hints (~90-95%, 10 seconds)

  Portion hints use two input modes (user picks whichever is easier):
  - **Gram fields**: Optional numeric input per macro component (protein/carb/fat in grams). For users who weighed something or read a label.
  - **Visual size chips**: Tappable chips reusing the hand-portion model from the Point Examples screen. Protein: `½ palm` / `palm` / `2 palms` (→ ~75g / ~150g / ~300g). Carb: `½ fist` / `fist` / `2 fists` (→ ~100g / ~200g / ~400g). Fat: `½ thumb` / `thumb` / `2 thumbs` (→ ~7g / ~14g / ~28g). Chips are one-tap, no typing required.

  All hints are optional — empty fields mean the model estimates from the image alone. Hints are injected as structured context into the Foundation Models prompt, significantly improving portion estimation (the weakest link in visual food AI).

  After estimation, the result opens in the **existing Custom Dial** (v1 feature) pre-filled with the AI's suggestion. User confirms or adjusts before logging. The AI never auto-logs.

- Smart suggestions: "You usually log 1P at 7 AM — did you eat breakfast?"
- Training day auto-detect (Hevy API integration → auto-suggest +0.5 carb points)
- Dynamic Island Live Activity during meal times

### Explicitly NOT on the Roadmap
- Food database / barcode scanning (the anti-pattern — the AI photo mode estimates *points*, not specific foods/calories)
- Social features / leaderboards
- Premium / subscription tier
- Android version
- Backend / server / user accounts

---

## Appendix A: Goal Calculator Algorithm

### BMR (Mifflin-St Jeor)

```
Male:   BMR = (10 × weight_kg) + (6.25 × height_cm) - (5 × age) + 5
Female: BMR = (10 × weight_kg) + (6.25 × height_cm) - (5 × age) - 161
```

### TDEE (BW Multiplier Method)

| Level | Multiplier |
|---|---|
| Sedentary | BW × 29 |
| Active | BW × 33 |
| Very Active | BW × 37 |

### Goal Adjustments

| Goal | Adjustment | Expected Rate |
|---|---|---|
| Lose | -400 kcal | ~0.35-0.45 kg/week |
| Maintain | 0 | — |
| Gain | +250 kcal | ~0.15-0.25 kg/week |

### Point Allocation

```
1. protein_points = round(weight_kg × 2.0 / 22.5, nearest 0.5)
   // Targets ~2.0g/kg protein. 22.5g avg protein per point.

2. remaining_kcal = target_kcal - (protein_points × 200)

3. carb_kcal = remaining_kcal × 0.58
   fat_kcal  = remaining_kcal × 0.42

4. carb_points = round(carb_kcal / 200, nearest 0.5)
   fat_points  = round(fat_kcal / 120, nearest 0.5)

5. actual_total = (protein_points × 200) + (carb_points × 200) + (fat_points × 120)
   // Display alongside target so user sees rounding variance
```

### Example (83kg, 179cm, 33yo male, Active, Lose)

```
BMR = (10 × 83) + (6.25 × 179) - (5 × 33) + 5 = 1,789 kcal
TDEE = 83 × 33 = 2,739 kcal
Target = 2,739 - 400 = 2,339 kcal

Protein: round(83 × 2.0 / 22.5) = 7.5 pts → 1,500 kcal, ~169g
Remaining: 2,339 - 1,500 = 839 kcal
Carbs: round(839 × 0.58 / 200) = 2.5 pts → 500 kcal, ~125g
Fats: round(839 × 0.42 / 120) = 3.0 pts → 360 kcal, ~39g
Total: 1,500 + 500 + 360 = 2,360 kcal

Suggested: 7.5P + 2.5C + 3F = 2,360 kcal
User may adjust to 6.5P + 3C + 3F = 2,260 kcal for more carb flexibility.
```

---

## Appendix B: EMA Weight Trend Algorithm

```swift
func calculateTrend(weights: [(date: Date, kg: Double)]) -> [(date: Date, kg: Double)] {
    guard let first = weights.first else { return [] }

    let alpha = 2.0 / (10.0 + 1.0)  // 10-day smoothing window ≈ 0.182
    var trend: [(date: Date, kg: Double)] = [(first.date, first.kg)]

    for i in 1..<weights.count {
        let smoothed = alpha * weights[i].kg + (1.0 - alpha) * trend[i - 1].kg
        trend.append((weights[i].date, smoothed))
    }
    return trend
}
```

On days with no weigh-in, trend carries forward (no interpolation). Graph plots actual data points only; trend line connects through all dates.

---

## Appendix C: Point System Reference Card

This content appears in Settings > Reference and during onboarding.

### What's a Point?

A point is a simplified portion unit. Instead of counting calories or weighing food, you count points per macronutrient.

**Protein Point (~200 kcal, ~20-25g protein)**
- 150g chicken breast = 1 point
- 4 whole eggs = 1 point
- 200g tofu = 0.5-1 point
- 1 scoop protein powder = 1 point
- 150g lean beef = 1 point

**Carb Point (~200 kcal, ~50g carbs)**
- 1 cup cooked rice = 1 point
- 2 slices bread = 1 point
- 1 large potato = 1 point
- 1 cup cooked pasta = 1 point
- 2 fruits = 1 point

**Fat Point (~120 kcal, ~13g fat)**
- 1 tablespoon olive oil = 1 point
- 30g nuts = 1 point
- 1/2 avocado = 1 point
- 1 tablespoon peanut butter = 1 point

**Alcohol Point (~200 kcal, 1 drink)**
- 1 beer (330ml) = 1 point
- 1 glass wine (150ml) = 1 point
- 1 shot spirit + mixer = 1 point

**Cheat Point (~200 kcal, generic)**
- Use for anything that doesn't fit neatly
- A slice of cake, a handful of chips, etc.

### Tips

- **You don't need to be exact.** The whole point is simplicity. If it's roughly a point, count it as a point.
- **Protein first.** Always hit your protein target. Carbs and fats are flexible.
- **Weekends are real.** Hit protein, accept the rest won't be perfect. 5 good days + 2 moderate days = progress.
- **Track points, not foods.** You know what you ate. The app just counts.
