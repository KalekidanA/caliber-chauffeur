# Caliber Chauffeur — Progress Log

Read SPEC.md first. This file records what each phase built, the decisions it made, and what is still open.

## Phase 1 — Models + pricing math (2026-12-07) ✅

**Status:** done. 93 unit tests pass on Linux (Swift 6.0.3). The Xcode project has not been created yet: this phase is a Swift package that the app target will depend on.

### Layout
```
Package.swift                         CaliberCore library (iOS 18 / macOS 14), Swift 6 tools
Sources/CaliberCore/Models.swift      DriverProfile, RateCard, FeeSettings, TripRecord, PauseLog,
                                      StripeLedgerEntry, Client, enums (tier, status, payment, funding…)
Sources/CaliberCore/PricingEngine.swift  Pure pricing: tier suggestion, fares, minimums, wait,
                                      no-show, tips, card fee gross-up, settlement, estimate
Tests/CaliberCoreTests/               PricingEngineTests.swift, ModelsTests.swift
```

### Running the tests
- macOS with Xcode: `swift test`
- Linux: `swift test` with a Swift 6.0 toolchain. In the cloud container swift.org is blocked, so the
  tests were run with the official Docker image instead:
  `docker run --rm -v "$PWD":/pkg -w /pkg swift:6.0-noble swift test`
  (start the daemon first with `dockerd &` if `docker ps` fails).

### What is covered
| Rule (SPEC §1–2) | Where | Tests |
|---|---|---|
| Tier auto-suggest (P2P < 2 h, Airport endpoint, Hourly City < 20 mph / Highway ≥ 20 mph), driver override | `suggestTier` (override = pass any tier in `FareInput`) | `TierSuggestionTests` |
| P2P $7.50 + $2.95/mi + $0.40/min, $20 floor | `fare` | `PointToPointTests` |
| Hourly City $60/h & Highway $90/h, 2 h min, 20/50 mi/h included, $2/extra mi, overtime per min at P2P rate | `fare` | `HourlyTests` |
| Airport $7.50 + $3.60/mi + $0.50/min + $7 access; min $125 if either end in DC else $45 | `fare` | `AirportTests` |
| One wait rule for all non-hourly trips: 15 min free, then $0.75/min | `fare` | P2P + Airport tests |
| Reserved wait $20 for up to 30 min, not on hourly | `fare` | P2P, Airport, Hourly tests |
| VA-only trips (both ends VA): 1-hour minimum | `fare` | `VirginiaMinimumTests` |
| No-show / late cancel 80% of quoted fare | `noShowCents`, `noShowFare` | `NoShowTests` |
| Tips 15/20/25/custom/none, never automatic, stored separately | `tipCents`, `settle` | `TipTests`, `SettlementTests` |
| Gross-up (fare+tip+f)/(1−p) [/(1−0.015) instant]; rates are config | `cardFee` | `CardFeeTests` (incl. property test that the driver nets the full amount) |
| Fee line ≤ 3% of (fare + tip), driver absorbs the rest | `cardFee`, `settle` | `CardFeeTests`, `SettlementTests` |
| Credit only: no fee on debit/prepaid | `settle` | `SettlementTests.testNoFeeOnDebitOrPrepaid` |
| Total incl. fee shown up front; label "Credit card processing fee" | `estimate`, `ChargeBreakdown.feeLabel` | `EstimateTests` |
| Price-in mode: no fee line, optional cash/ACH discount | `settle` | `SettlementTests` |
| Money split `netFareCents` / `tipCents` / `feeRecoveredCents` / `tollsCents`; Stripe metadata `trip_id`, `tip_cents` | `ChargeBreakdown`, `TripRecord.apply`, `stripeMetadata` | `TripRecordTests` |

### Decisions made (change in `RateCard`/`FeeSettings` or the engine if wrong)
1. **Money** is `Int` cents; percentages are `Int` basis points (2.7% = 270). Each metered line (mi × rate, min × rate) is rounded half-up once.
2. **Minimums** (P2P $20 floor, airport $125/$45, VA 1 h) apply to the metered trip charge only. Wait, reserved wait, the airport access fee and tolls are added on top.
3. **VA 1-hour minimum** = `virginiaMinimumHours` × Hourly City rate ($60). The higher of it and the tier minimum wins. It applies to airport trips too when both ends are in VA (DCA and IAD are in VA). Hourly trips already exceed it.
4. **Hourly hours**: `bookedHours` if given (raised to the 2 h minimum with a warning), otherwise the estimate rounded up to whole hours. Included miles = hours × miles/h. Minutes beyond the booked hours are overtime.
5. **Wait** is billed in whole minutes past the allowance (partial minutes free). **Reserved wait** adds 30 min to the free allowance for a flat $20. Wait is never charged on hourly.
6. **Card fee base** = fare + tolls + tip (everything charged to the card). Gross is rounded **up** to the cent so the driver nets at least the base. The cap is 3% of the same base (rounded down).
7. **Card funding**: `.credit` → fee; `.debit`/`.prepaid` → no fee + warning; `.unknown` (estimates, before the card is read) → fee shown with a warning that it is removed for debit/prepaid. Cash/ACH never get a fee.
8. **Tips** are a percentage of the fare only (not tolls or fee).
9. **No-show** = 80% of the quoted fare, excluding tolls (never incurred).
10. **Cash/ACH discount** (price-in only) applies to the fare, not tolls or tip.
11. **Persistence**: models are `Codable` value types so the math runs on Linux. In Phase 2+, the app target either stores them in SwiftData `@Model` wrappers or adds `@Model` classes that map to these structs. Keep `PricingEngine` free of SwiftData.

### Open items — confirm with the owner before shipping
- **Free wait**: 15 min; an earlier policy said 10 (SPEC §1). One field: `RateCard.freeWaitMinutes`.
- **Stripe Terminal surcharging**: verify the current Stripe Terminal surcharge flow (read card funding after collect, before confirm) in the docs during Phase 5.
- Jurisdiction (DC/VA/MD) per endpoint is an input to the engine. Phase 3 must derive it from the geocoded address (`CLPlacemark.administrativeArea`).

### Change (2026-12-07, owner request)
- Wait is the same for every non-hourly trip (P2P and airport): `RateCard.freeWaitMinutes` (15) then
  `waitPerMinuteCents` ($0.75). The airport domestic/international free-wait split and the
  `isInternationalFlight` flag were removed. Flight # is still recorded on the trip. SPEC.md updated to match.
- Keep the app as simple as SPEC.md describes: no features beyond the spec.

### Build handoff for Phases 2–7 (2026-12-07)
The owner builds the app by hand in Xcode on a Mac, with Gemini writing the code step by step.
`gemini/` holds the handoff: `README.md` (how to use it), `00-MASTER-PROMPT.md` (rules, workflow,
project layout, persistence pattern, design tokens, CaliberCore API, pasted into every Gemini chat) and
`phase-2.md` … `phase-7.md` (detailed build plan and "Done when" checklist per phase). Keep these files in
step with SPEC.md if the spec changes.

### Next: Phase 2
Create the Xcode project (SwiftUI, iOS 18, SwiftData), add this package as a local dependency, then the design system and tab shell (see PHASES.md).
