# PHASE 6 — DFHV Manifest, PDFs, Monthly Summary (PDF + CSV) saved to Files

Paste this under the master prompt. Files to attach: `SPEC.md`, `PROGRESS.md`, `Models.swift`,
`PricingEngine.swift`, `TripMeter.swift`, and from the app: `Entities.swift`, `ProfileStore.swift`,
`Theme.swift`, `MainTabView.swift`, the Manifest tab view, the Records tab view, `ReceiptView.swift`,
`EstimateExporter.swift`.

## Goal
SPEC §4E–F. An inspection-ready **Manifest** tab for the current or next trip plus the Master Rate
Card; PDF export of the rate card, manifest and receipt; and a **Monthly Summary** (PDF + CSV)
generated automatically on the 1st, kept in the app and in Files under
`Caliber Records/YYYY-MM`. **Never auto-delete anything.**

## Part A — CaliberCore: `MonthlySummary` (pure, unit-tested) — do this first
`Sources/CaliberCore/MonthlySummary.swift`:

```swift
public struct MonthKey: Codable, Hashable, Comparable, Sendable {
    public var year: Int; public var month: Int          // 1–12
    public var folderName: String { get }                 // "2026-12"
    public static func of(_ date: Date, in timeZone: TimeZone) -> MonthKey
    public func previous() -> MonthKey
    public func contains(_ date: Date, in timeZone: TimeZone) -> Bool
}
public struct MonthlySummaryRow: Codable, Hashable, Sendable {
    public var tripId: String; public var date: Date; public var clientName: String
    public var status: TripStatus; public var tier: PricingTier
    public var billableMiles: Double; public var pausedMiles: Double
    public var billableMinutes: Double; public var pausedMinutes: Double
    public var fareCents: Cents        // netFare − discount
    public var tipCents: Cents; public var feeRecoveredCents: Cents; public var tollsCents: Cents
    public var stripeFeeCents: Cents   // from the matching ledger entries (0 for cash/ACH)
    public var netCents: Cents         // fare + tip + fee + tolls − stripe fee
    public var paymentMethod: PaymentMethod?
}
public struct MonthlySummary: Codable, Hashable, Sendable {
    public var month: MonthKey
    public var rows: [MonthlySummaryRow]                  // sorted by date
    public var tripCount: Int                             // completed + no-show
    public var totals: MonthlySummaryTotals               // sums of every mileage, minutes and money field of the rows
    public static func build(month: MonthKey, trips: [TripRecord], ledger: [StripeLedgerEntry],
                             timeZone: TimeZone) -> MonthlySummary
    public func csv() -> String
}
```
Rules: include trips with status `.completed` or `.noShow` whose `scheduledAt` falls in the month in
`timeZone` (the app uses `America/New_York`). Billable/paused metrics come from the trip's actual
fields (0 if nil). Stripe fee = sum of `stripeFeeCents` of ledger entries with the same `tripId` and
status succeeded. CSV: RFC 4180 (comma-separated, fields with commas/quotes/newlines quoted, quotes
doubled), header row `Trip ID,Date,Client,Status,Tier,Billable mi,Paused mi,Billable min,Paused min,
Fare,Tip,Card fee recovered,Tolls,Stripe fees,Net,Payment`; money as plain decimals (`45.00`), miles
and minutes with 1 decimal, date `yyyy-MM-dd HH:mm` in the time zone; a final `TOTAL` row.
Tests: month boundaries in New York time (Nov 30 23:30 ET is November even though it's Dec 1 in UTC),
status filtering, ledger matching, totals, CSV escaping (client `Smith, "Jr"`), empty month,
`previous()` across January.

## Part B — Files and storage (`Services/RecordsStore.swift`)
- Info tab keys so files show in the Files app: `UIFileSharingEnabled` = YES and
  `LSSupportsOpeningDocumentsInPlace` = YES. Records live in
  `Documents/Caliber Records/YYYY-MM/` → visible as Files → On My iPhone → Caliber Chauffeur →
  Caliber Records. Tell me how to check.
- File names: `Monthly-Summary-YYYY-MM.pdf`, `Monthly-Summary-YYYY-MM.csv`. **Never overwrite or
  delete**: regenerating creates `-v2`, `-v3`… versions.
- Optional (separate, clearly marked step; skip if I say so): also copy to iCloud Drive
  (iCloud capability with iCloud Documents, container `iCloud.com.thalorlabs.CaliberChauffeur`,
  `NSUbiquitousContainers` Info.plist entry so the folder is visible in iCloud Drive). If iCloud is
  unavailable, keep the local copy and show a note.
- Auto-generate: on launch and whenever the app becomes active (`scenePhase == .active`), if the
  previous month has no summary file yet, build it and save PDF + CSV. (Optionally also register a
  `BGAppRefreshTask`; launch/foreground is the guaranteed path.) Show a banner "December 2026 summary
  saved to Files".

## Part C — PDFs (`Services/PDFRenderer.swift`)
US Letter (612 × 792 pt), white print style per master prompt §5, rendered from SwiftUI views with
`ImageRenderer` into a PDF context, one view per page. Header on every page: logo, business name,
legal name, phone, email; footer: page X of Y and generated date.
- **Rate Card PDF**: all `RateCard` values grouped (P2P, Hourly City, Hourly Highway, Airport, Wait,
  Reserved wait, VA minimum, No-show, Card fee policy text for the current fee mode).
- **Manifest PDF**: the manifest content below for one trip.
- **Receipt PDF**: print version of the receipt (replace the Phase 4 dark receipt PDF only in the
  "Print/Records" export; the client share keeps the dark branded card).
- **Monthly Summary PDF**: title "Monthly Summary — December 2026", totals block first (trips,
  billable miles, paused miles, billable/paused hours, fares, tips, fees recovered, tolls, Stripe fees,
  net), then the trip table, ~25 rows per page, paginated.

## Part D — Manifest tab (`Features/Manifest/`)
Inspection-ready, very high contrast, large type, readable at arm's length:
- Picks the **current trip** (`.inProgress`) or else the **next scheduled** trip; empty state if none
  ("No current or upcoming trip", still showing operator/vehicle/rate card below).
- Sections: **Operator** (business, legal name, phone) · **Vehicle** (year make model, plate in large
  monospaced type) · **Permits** (VA For-Hire #, DC DFHV NDL #, expiry dates; red warning if
  expired or missing) · **Trip** (trip ID, **booking created timestamp** — label "Pre-arranged booking
  made", scheduled time, passengers, pickup address, drop-off or "As Directed", estimated or actual
  mileage, quoted/estimated fare) · **Master Rate Card** (collapsible).
- Toolbar: "Inspector Mode" (hides tab bar, raises screen brightness while shown, restores on exit,
  keeps screen awake with `isIdleTimerDisabled`), Share menu: Manifest PDF, Rate Card PDF.

## Part E — Records tab (`Features/Records/`)
- List of months (newest first) built from trips + saved files: month name, trips, net total, and
  "Saved" badge if the files exist. Tap → Month detail: the summary on screen (totals + rows), buttons
  "Share PDF", "Share CSV", "Regenerate" (creates a new version, never overwrites), "Open in Files".
- Completed trip rows open the receipt with "Share Receipt PDF".
- Keep the Stripe Ledger entry point from Phase 5.

## Done when
- [ ] `MonthlySummary` tests pass, including the New York month boundary and CSV escaping.
- [ ] Manifest shows the in-progress trip (or next scheduled) with the booking timestamp; Inspector
      Mode is bright, big and hides the tab bar.
- [ ] Rate Card, Manifest and Receipt PDFs look right (white, letter size, header/footer).
- [ ] Changing the device date to the 1st of next month and opening the app saves last month's PDF
      and CSV in Files → On My iPhone → Caliber Chauffeur → Caliber Records → YYYY-MM.
- [ ] Regenerate creates `-v2` without touching the original. Nothing is ever deleted.
- [ ] CSV opens correctly in Numbers.
- [ ] PROGRESS.md updated, committed and pushed.
