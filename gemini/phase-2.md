# PHASE 2 — Xcode project, design system, tab shell, onboarding, settings

Paste this under the master prompt. Files to attach: `SPEC.md`, `PROGRESS.md`, `Models.swift`,
`PricingEngine.swift`.

## Goal
Create the Xcode app project, connect it to the existing `CaliberCore` package, set up SwiftData
storage, build the design system (SPEC §4G), the 5-tab shell (Quote, Schedule, Trip, Manifest,
Records), onboarding with **"Load Cadillac Lyriq Preset"**, and Settings to edit the profile, rate
card and fee settings. Nothing from later phases (no maps, no quoting, no payments yet).

## Part A — Create the project (give me click-by-click steps)
1. Xcode → File → New → Project… → iOS → App → Next.
   - Product Name: `CaliberChauffeur`
   - Team: my Apple Developer team
   - Organization Identifier: `com.thalorlabs` → bundle ID `com.thalorlabs.CaliberChauffeur`
   - Interface: SwiftUI · Language: Swift · Storage: **None** (we add SwiftData ourselves) · no tests
     target (tests live in the package).
   - Save it in the repo at `~/Developer/caliber-chauffeur/App/` (create the `App` folder). Untick
     "Create Git repository" (the repo already exists).
2. Target settings: General → Minimum Deployments **iOS 18.0**; Supported Destinations: iPhone only
   (remove iPad/Mac/Vision); Deployment Info → iPhone Orientation: Portrait only.
3. Add the local package: File → Add Package Dependencies… → Add Local… → choose the repo root folder
   (the one with `Package.swift`) → Add Package → add the `CaliberCore` library to the
   `CaliberChauffeur` target. Check: Target → General → Frameworks, Libraries… shows `CaliberCore`.
4. Create groups (folders) matching the master prompt layout: `Persistence`, `DesignSystem`,
   `DesignSystem/Components`, `Features/Onboarding`, `Features/Settings`, `Features/Quote`,
   `Features/Schedule`, `Features/Trip`, `Features/Manifest`, `Features/Records`, `Services`.
   Delete the template `ContentView.swift`.
5. Add `App/` build products to `.gitignore` if needed (`xcuserdata/`, `DerivedData/` are already ignored).
6. Build (⌘B) and run once.

## Part B — CaliberCore additions (pure, unit-tested)
Add `Sources/CaliberCore/MoneyParsing.swift` and `Tests/CaliberCoreTests/MoneyParsingTests.swift`.
In Xcode the package files show under "Package Dependencies → CaliberCore" in the navigator; or edit
them in any text editor. Tell me exactly where.

```swift
public enum MoneyParsing {
    /// "$7.50", "7.5", "1,234.56", " 20 " → cents. nil for empty, negative, letters, or >2 decimals.
    public static func cents(from text: String) -> Cents?
    /// Cents → editable text without "$" or grouping: 750 → "7.50", 2000 → "20.00".
    public static func editableText(_ cents: Cents) -> String
    /// "2.7" or "2.7%" → 270 bp. nil for invalid, negative, >2 decimals, or > 100%.
    public static func basisPoints(fromPercent text: String) -> BasisPoints?
    /// 270 → "2.7", 300 → "3", 1005 → "10.05"
    public static func editablePercent(_ bps: BasisPoints) -> String
}
```
Use integer/string arithmetic only (no `Double` for money). Tests cover every example above plus
edge cases ("0", "0.05", ".5", "5.", "1.234" → nil, "-1" → nil, "abc" → nil, "" → nil,
"100%" → 10000, "100.01" → nil). Tell me to run ⌘U (CaliberCore scheme) or `swift test`.

## Part C — Persistence (`Persistence/`)
- `JSONCoding.swift`: shared encoder/decoder (ISO-8601 dates).
- `Entities.swift`: `ProfileEntity`, `TripEntity`, `ClientEntity`, `LedgerEntity` exactly per the
  master-prompt pattern (payload JSON + copied fields; `init(_:)`, `decoded()`, `update(_:)`).
  - `ProfileEntity`: `payload`, `updatedAt`.
  - `TripEntity`: `tripID` (unique), `statusRaw`, `scheduledAt`, `clientName`, `searchText`, `payload`, `updatedAt`.
  - `ClientEntity`: `clientID` (unique UUID), `name`, `phone`, `payload`, `updatedAt`.
  - `LedgerEntity`: `entryID` (unique UUID), `tripID`, `date`, `statusRaw`, `payload`, `updatedAt`.
- `ProfileStore.swift`: small `@MainActor` helper with `static func load(in: ModelContext) -> DriverProfile?`
  and `static func save(_: DriverProfile, in: ModelContext) throws` (creates or updates the single row).
- `CaliberChauffeurApp.swift`: `.modelContainer(for: [ProfileEntity.self, TripEntity.self,
  ClientEntity.self, LedgerEntity.self])`, root view `RootView`, `.preferredColorScheme(.dark)`,
  `.tint(Theme.Colors.accent)`.

## Part D — Design system (`DesignSystem/`)
Exactly the tokens in master prompt §5.
- `Theme.swift`: `Theme.Colors`, `Theme.Spacing`, `Theme.Radius`, `Theme.Fonts` (title, money,
  label, body), `Color(hex:)` initializer.
- `Haptics.swift`: `success()`, `warning()`, `tap()` using `UINotificationFeedbackGenerator` /
  `UIImpactFeedbackGenerator(style: .light)`.
- `Components/`:
  - `PrimaryButton` (gold fill, black label, 56 pt, full width, disabled state 40% opacity, tap haptic)
  - `SecondaryButton` (outlined gold, 56 pt)
  - `DestructiveButton` (outlined danger)
  - `Card` (container: surface color, radius 16, padding 16)
  - `SectionHeader` (small caps style label in textSecondary)
  - `MoneyRow(label:cents:emphasized:)` (label left, `PricingEngine.format` right, monospaced digits;
    negative amounts shown with a minus; emphasized = bold, larger, for totals)
  - `InfoRow(label:value:)`
  - `LabeledField` (title above a text field on surfaceRaised, radius 12, 52 pt tall)
  - `MoneyField(title:cents: Binding<Cents>)` (decimal pad, uses `MoneyParsing`; shows red helper
    text "Enter an amount like 7.50" when invalid; only writes valid values back)
  - `PercentField(title:bps: Binding<BasisPoints>)` (same idea with `MoneyParsing.basisPoints`)
  - `NumberField(title:value: Binding<Double> or Binding<Int>)` for minutes, miles, hours
  - `StatusBadge(status: TripStatus)` (pill: draft gray, scheduled gold, inProgress green,
    completed white, disregarded gray, noShow red)
  - `WarningBanner(text:)` (warning color icon + text, used for PricingWarning messages)
  - `EmptyStateView(symbol:title:message:actionTitle?:action?)`
  Each component gets a `#Preview` that shows it in dark mode.

## Part E — Shell, onboarding, settings
- `RootView`: if no `ProfileEntity` exists → `OnboardingView`; otherwise `MainTabView`.
- `OnboardingView` (`Features/Onboarding/`): full-screen dark welcome: app name "Caliber Chauffeur",
  tagline "Quotes, trips and receipts for your black-car business", one `PrimaryButton`
  **"Load Cadillac Lyriq Preset"** that saves `DriverProfile.cadillacLyriqPreset()` with a success haptic,
  then shows `MainTabView`. Below it, small text: "You can edit every rate in Settings." (The blank
  rate-card wizard comes in Phase 7, so don't add it now.)
- `MainTabView`: `TabView` with 5 tabs, each in its own `NavigationStack`, SF Symbols:
  Quote (`doc.text.magnifyingglass`), Schedule (`calendar`), Trip (`car.fill`),
  Manifest (`list.clipboard`), Records (`folder`).
  Each tab shows its large title and a real empty state for now:
  - Quote: show the Master Rate Card from the profile in Cards (P2P, Hourly City, Hourly Highway,
    Airport, Wait, VA minimum, reserved wait, no-show %), so the tab is useful now. Don't show a
    "coming soon" message. Phase 3 replaces this screen with the quoter and keeps the rate card one
    tap away.
  - Schedule: queries `TripEntity` with status scheduled, sorted by date. Empty state "No trips
    scheduled" / "Approved quotes appear here." When trips exist, show rows (time, client, pickup,
    StatusBadge).
  - Trip: empty state "No trip in progress" / "Start a scheduled trip from the Schedule tab."
  - Manifest: shows operator, vehicle, plate, permits from the profile in Cards (the full DFHV manifest
    comes in Phase 6).
  - Records: empty state "No records yet" / "Completed trips and monthly summaries appear here."
  Every tab has a toolbar gear button (`gearshape`) that opens Settings as a sheet.
- `SettingsView` (`Features/Settings/`): a `Form` styled dark, with sections, editing a local copy of
  the `DriverProfile`, with **Save** (validates, saves, success haptic, dismisses) and **Cancel**:
  1. Business: business name, legal/LLC name, phone (phone pad), email (email keyboard), logo
     (`PhotosPicker`, stored as PNG data scaled to max 512 px; show the logo; "Remove logo").
  2. Vehicle: year (Int), make, model, plate (uppercased), color.
  3. Permits: for each `PermitKind`: number and optional expiry date (toggle "Has expiry" + DatePicker).
  4. Point-to-Point: base, per mile, per minute, minimum fare (MoneyField).
  5. Hourly City / Hourly Highway: hourly rate, minimum hours, included miles per hour, extra mile.
  6. Airport: base, per mile, per minute, access fee, minimum if DC, minimum otherwise.
  7. Wait: free minutes, per-minute rate. Reserved wait price and minutes.
  8. Rules: VA minimum hours, no-show % (PercentField), hourly threshold minutes, highway speed mph.
  9. Card fees: mode picker ("Pass fee to client" = passThrough / "Price-in" = priceIn); Tap to Pay
     % and fixed ¢; Online % and fixed ¢; fee cap %; instant payout toggle and %; cash/ACH discount %
     (only shown in price-in mode). Footer text explains the 3% cap and credit-only rule.
  Validation: no negative numbers; minimum hours ≥ 1; percent ≤ 100. Show inline errors; disable Save
  while invalid.

## Done when
- [ ] App builds and runs on the iPhone 16 simulator in dark mode.
- [ ] First launch shows onboarding; "Load Cadillac Lyriq Preset" goes to the tabs; relaunching skips onboarding.
- [ ] All 5 tabs show with icons and real content or designed empty states.
- [ ] Settings opens from every tab; changing P2P per-mile to 3.10 and saving persists after relaunch;
      Quote tab's rate card shows the new value.
- [ ] Invalid input ("abc" in a money field) shows an error and blocks Save.
- [ ] `MoneyParsing` tests and all Phase 1 tests pass (⌘U or `swift test`).
- [ ] PROGRESS.md updated, committed and pushed.
