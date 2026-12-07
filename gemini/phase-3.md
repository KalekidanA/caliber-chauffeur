# PHASE 3 — Quoter, Estimate Card, PNG + PDF share, Approve / Disregard, Quote Log, Calendar

Paste this under the master prompt. Files to attach: `SPEC.md`, `PROGRESS.md`, `Models.swift`,
`PricingEngine.swift`, `MoneyParsing.swift`, and from the app: `Entities.swift`, `ProfileStore.swift`,
`Theme.swift`, `MainTabView.swift`, the Quote tab view file, and the Schedule tab view file.

## Goal
SPEC §4A–B. The driver builds a quote with MapKit (address autocomplete + driving directions fill in
miles and minutes, which the driver can override), sees an itemized, branded Estimate Card with the
total **including** the card fee up front, shares it as PNG and PDF, then **Approves** (→ scheduled,
booking timestamp, optional calendar event) or **Disregards** (→ searchable Quote Log with
"Reopen & Schedule").

## Part A — CaliberCore additions (pure, unit-tested)
1. `Sources/CaliberCore/Geo.swift`:
   - `public static func Jurisdiction.from(administrativeArea: String?) -> Jurisdiction`
     ("DC", "District of Columbia" → .dc; "VA", "Virginia" → .virginia; "MD", "Maryland" → .maryland;
     case-insensitive, trims spaces; anything else or nil → .other).
   - `public enum Geo { static func distanceMiles(_ a: Coordinate, _ b: Coordinate) -> Double }`
     (haversine, Earth radius 3958.8 mi).
   - `AirportCode.coordinate`: DCA 38.8512, −77.0402 · IAD 38.9531, −77.4565 · BWI 39.1754, −76.6683.
   - `AirportCode.matching(coordinate: Coordinate, withinMiles: Double = 2.5) -> AirportCode?` (nearest
     airport within range).
   - `AirportCode.matching(name: String) -> AirportCode?` (case-insensitive contains: "DCA",
     "Reagan" → .dca; "IAD", "Dulles" → .iad; "BWI", "Thurgood Marshall" → .bwi).
   - `TripEndpoint.resolve(administrativeArea: String?, coordinate: Coordinate?, name: String?) ->
     TripEndpoint` (airport by name first, then by coordinate; jurisdiction from the airport if found,
     else from administrativeArea).
2. `TripRecord` new **optional** properties (add to the struct, its init with `= nil` defaults, and
   keep Codable synthesized): `quotedFareCents: Cents?` (the quote's `fareCents`, used for no-show),
   `calendarEventID: String?`, `tierWasOverridden: Bool?`.
3. Tests: `GeoTests.swift` (each mapping, known distance DCA→IAD ≈ 23.47 mi ±0.1, DCA→BWI ≈ 30.0 mi ±0.1, airport matching
   inside/outside radius, resolve priority) and extend `ModelsTests` with a decode test proving old JSON
   without the new keys still decodes.

## Part B — Services (`Services/`)
- `LocationSearchService` (`@MainActor @Observable`): wraps `MKLocalSearchCompleter`
  (`resultTypes = [.address, .pointOfInterest]`, region centered on Washington DC, ~150 km). Publishes
  `results: [MKLocalSearchCompletion]` for a query string. `func resolve(_ completion:) async throws ->
  MKMapItem` via `MKLocalSearch`.
- `RouteService`: `func route(from: MKMapItem, to: MKMapItem, departure: Date) async throws ->
  (miles: Double, minutes: Double)` using `MKDirections` (`transportType = .automobile`,
  `departureDate`), first route; miles = meters / 1609.344, minutes = seconds / 60.
- `CalendarService`: EventKit, `requestWriteOnlyAccessToEvents()` (iOS 17+). `func addEvent(for trip:
  TripRecord, durationMinutes: Double) async throws -> String` (event ID). Title
  "Trip \(id) — \(clientName)", location = pickup address, notes = dropoff (or "As Directed"),
  pax, flight #, phone. Info.plist key `NSCalendarsWriteOnlyAccessUsageDescription` = "Adds approved
  trips to your calendar." (Tell me exactly how to add it: Target → Info tab → `+`.)

## Part C — Quoter (`Features/Quote/`)
`QuoteView` replaces the Phase 2 Quote tab content (keep a toolbar button "Rate Card" that opens the
rate card summary as a sheet). Built around a `@MainActor @Observable QuoteModel` that holds the draft
and recalculates the estimate on every change by calling `PricingEngine.estimate` — no pricing math in
the view.

Form sections (dark Cards, big fields, one-hand friendly; Continue button pinned at the bottom):
1. **Client**: name, phone. A "Choose saved client" button lists `ClientEntity` (searchable). On
   Approve, save a new client if the name+phone isn't saved yet.
2. **Passengers**: stepper 1–8. **Date & time**: DatePicker (default: next quarter hour).
3. **Route**: Pickup and Drop-off address search fields with live suggestions (LocationSearchService).
   Selecting both runs RouteService and fills miles/minutes. Each endpoint becomes a `TripEndpoint` via
   `TripEndpoint.resolve(...)` using the map item's `placemark.administrativeArea`, coordinate and name.
   For hourly tiers, drop-off is optional and shows "As Directed".
   Under the route: "Miles" and "Minutes" fields, pre-filled, editable (manual override). Once edited,
   show a small "Manual" tag and a "Use route" button to restore the MapKit values.
4. **Tier**: shows the suggested tier (`PricingEngine.suggestTier`) as "Suggested: Airport". A
   segmented/menu picker lets the driver override (sets `tierWasOverridden`). Hourly → "Booked hours"
   stepper (default max(min hours, ceil(minutes/60)), minimum = tier minimum). Airport → "Flight #"
   field. Non-hourly → "Reserved wait (+$20, up to 30 min)" toggle (use rate card values in the label).
5. **Tolls & parking**: MoneyField (at cost).
6. **Payment for estimate**: picker Tap to Pay / Payment Link (cash/ACH aren't offered on estimates).
   In pass-through mode, a toggle "Add credit card processing fee" (per-trip, default on). In price-in
   mode no toggle.

Then the **Estimate Card** (`EstimateCardView`, reused for share images):
- Header: logo (if any) + business name, "ESTIMATE", trip ID, date created.
- Trip: client, pax, date/time, pickup → drop-off (or As Directed), tier, miles, minutes, booked hours, flight #.
- All `charge.lineItems` as MoneyRows (fare items, tolls, the "Credit card processing fee" line),
  then **Total** emphasized. In pass-through mode with the fee on, a note under the total:
  "Includes a credit card processing fee (credit cards only, max 3%). No fee for debit cards." In
  price-in mode, no fee text.
- `PricingWarning.message`s for the driver appear above the card as WarningBanners (driver only, not in
  the shared image).
- Terms footer (in the card): "Final bill = actual GPS distance/time, excluding driver breaks. Wait:
  first {freeWaitMinutes} min free, then {rate}/min. No-show or late cancel: {noShow%} of quoted fare.
  Tolls and parking at cost."
- Fixed width 390 pt for rendering.

Actions under the card:
- **Share** → `ShareLink` with two files: `Estimate-<ID>.png` (ImageRenderer, scale 3) and
  `Estimate-<ID>.pdf` (ImageRenderer `render { size, ctx in }` into a PDF CGContext of the card's
  size). Files written to the temporary directory. Helper in `Services/EstimateExporter.swift`.
- **Approve** (PrimaryButton) → confirm sheet with toggle "Add to Calendar" (default on) → builds the
  `TripRecord`: status `.scheduled`, `bookingCreatedAt = Date()`, estimated miles/minutes,
  `estimatedTotalCents = estimate.totalCents`, `quotedFareCents = estimate.fare.fareCents`,
  `tollsCents`, `passCardFee`, `reservedWait`, `bookedHours`, endpoints, addresses, coordinates. Saves
  `TripEntity`, optionally the calendar event (store `calendarEventID`; if access is denied show a note,
  still schedule). Success haptic, reset the quoter, switch to the Schedule tab.
- **Disregard** (SecondaryButton) → saves the trip with status `.disregarded` (no booking timestamp)
  and resets the quoter.

## Part D — Quote Log and Schedule
- `QuoteLogView` (toolbar button "Quote Log" on the Quote tab): list of `.disregarded` trips, newest
  first, `.searchable` over `searchText` (ID, client, addresses). Row: client, date, route, total.
  Detail screen shows the Estimate Card (re-priced with the current rate card) and
  **"Reopen & Schedule"**, which loads the trip into the quoter with the same trip ID so the driver can
  adjust and Approve.
- Schedule tab: trips with status `.scheduled`, grouped by day (section headers "Today", "Tomorrow",
  "Mon, Dec 14"), sorted by time. Row: time, client, pax, pickup, tier, estimated total, StatusBadge.
  Tapping opens a read-only Trip Detail with the Estimate Card and these actions:
  - **No-show / Late cancel** (DestructiveButton, confirmation dialog) → status `.noShow`,
    `netFareCents = PricingEngine.noShowCents(quotedFareCents:rateCard:)`, `tollsCents = 0`, saved.
    (Collecting that payment comes in Phase 5.)
  - **Edit** → reopens it in the quoter (keeps ID and original `bookingCreatedAt`).
  - The "Start trip" action is added in Phase 4; don't add it now.

## Done when
- [ ] Typing "Dulles" suggests IAD; picking IAD → an address in DC fills miles/minutes and suggests
      Airport; the total shows the $125 DC minimum when the fare is below it.
- [ ] An Arlington → Alexandria short trip applies the Virginia 1-hour minimum ($60).
- [ ] Changing tier to Hourly shows Booked hours and "As Directed"; reserved wait toggle disappears.
- [ ] Editing miles shows "Manual" and changes the total; "Use route" restores it.
- [ ] Estimate shows "Credit card processing fee" and a total including it; toggling the fee off removes it.
- [ ] Share produces a PNG and a PDF that look like the card.
- [ ] Approve creates a calendar event and the trip appears in Schedule with the booking time.
- [ ] Disregard puts it in the Quote Log; search finds it; Reopen & Schedule works.
- [ ] No-show sets 80% of the quoted fare.
- [ ] All CaliberCore tests pass; PROGRESS.md updated, committed and pushed.
