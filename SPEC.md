# Caliber Chauffeur — iOS App Spec (read before every phase)

App name: Caliber Chauffeur (published by Thalor Labs). Owner preset business: Amariah Black Car (Amariah LLC).

Native iOS 18+, Swift/SwiftUI, SwiftData, CoreLocation, MapKit, EventKit, PDFKit, StoreKit 2, Stripe Terminal iOS SDK.
Backend: one Cloudflare Worker (Stripe secret key lives ONLY here; never in the app).
Rules: pure, unit-tested math; money stored as Int cents; no placeholder code; build must pass after each phase; update PROGRESS.md at end of each phase.

## 1. Pricing (PricingEngine, cents, all values come from DriverProfile)
Lyriq preset (`DriverProfile.cadillacLyriqPreset()`):
- P2P (<~2h): $7.50 + $2.95/mi + $0.40/min, floor $20.00. Free pickup wait 15 min*, then $0.75/min (same wait rule for all non-hourly trips).
- Hourly City (≥2h, avg <20 mph): $60/h, 2h min, 20 mi/h included, $2.00/extra mi.
- Hourly Highway (≥2h, avg ≥20 mph): $90/h, 2h min, 50 mi/h included, $2.00/extra mi.
- Hourly overtime: per minute at the P2P per-minute rate.
- Airport (DCA/IAD/BWI): $7.50 + $3.60/mi + $0.50/min + $7.00 access fee. Min $125 if either end is in DC, else $45. Same wait rule as P2P (no domestic/international difference). Tolls/parking at cost.
- VA-only trips (start AND end in VA): 1-hour minimum charge.
- Reserved wait add-on: $20 for up to 30 min (not on hourly).
- No-show / late cancel: 80% of quoted fare.
- Tier auto-suggested from estimate; driver can override.
*Earlier policy said 10 min — confirm before shipping.

## 2. Card fee pass-through (toggle per trip)
Rates are config, not hard-coded:
- Tap to Pay (Stripe Terminal US): 2.7% + $0.05 + $0.10/auth → p=0.027, f=$0.15
- Online (Payment Link/Checkout): p=0.029, f=$0.30
- Instant payout (optional): extra 1.5% → divide again by (1−0.015)
Gross = (fare + tip + f) / (1−p) [/(1−0.015) if instant]. Fee = Gross − fare − tip.
Compliance guards (show inline warnings):
- Fee line must not exceed 3% of (fare + tip); cap it and driver absorbs the rest.
- Credit cards only: no fee on debit/prepaid (Tap: read card funding after collect, before confirm; verify current Stripe Terminal surcharge flow in docs).
- Total incl. fee shown up front on estimate (VA disclosure). Label "Credit card processing fee".
- Alternative mode "Price-in": no fee line, rates include card cost, optional cash/ACH discount.
Tips: options 15/20/25%/Custom/None, never automatic. Stored separately: `netFareCents`, `tipCents`, `feeRecoveredCents`, `tollsCents`; Stripe metadata `tip_cents`, `trip_id`.

## 3. Models (Models.swift)
- DriverProfile: business/LLC name, phone, email, vehicle (2024 Cadillac Lyriq, plate AMRYAH), permits (VA for-hire, DC NDL), rate card, fee mode, logo.
- TripRecord: id (short human ID), status .draft/.scheduled/.disregarded/.inProgress/.completed/.noShow, client name/phone, pax, flight #, pickup/drop addresses+coords ("As Directed" for hourly), scheduledAt, bookingCreatedAt (proves pre-arrangement), tier, estimated mi/min/total, actual billable mi/min, paused mi/min + [PauseLog], money fields above, paymentStatus, stripe IDs.
- StripeLedgerEntry: tripId, gross, stripeFee, net, tip, payout type, status, date.
- Client: name, phone, email, notes (for repeat clients).

## 4. Features
A. Quoter: MKLocalSearchCompleter + MKDirections fill miles/minutes (manual override). Inputs: client, pax, date/time, route, tier, tolls/parking, fee toggle. Output itemized Estimate Card + terms ("final bill = actual GPS distance/time, excluding driver breaks"). Share as PNG + PDF (ImageRenderer, ShareLink).
B. Approve → .scheduled, stamp bookingCreatedAt, optional EventKit event, appears in Schedule + Manifest. Disregard → searchable Quote Log with "Reopen & Schedule".
C. Live trip: background location (always on during trip only). Pause for Charging/Break: driver sets max min + max mi; paused metrics unbilled; notify 3 min before a cap; auto-resume at either cap + notify. Drop-off geofence (CLMonitor) → "Arrived — end trip and make receipt?". Final receipt from actual billable metrics.
D. Payment: Tap to Pay (Terminal) or Payment Link (Checkout via Worker). Worker: connection token, create PaymentIntent/Checkout, webhook → ledger. App polls Worker for status.
E. DFHV Manifest tab: inspection-ready view of current/next trip (operator, vehicle, plate, permit, booking timestamp, trip ID, pax, times, addresses, mileage, fare) + Master Rate Card. PDF export of rate card, manifest, receipt.
F. Monthly Summary: per-month table (trips, miles, billable/paused, fares, tips, fees, tolls, net) → PDF + CSV, auto-generated on the 1st, kept in app + Files/iCloud folder "Caliber Records/YYYY-MM". Never auto-delete.
G. Design: premium black-car look — black/charcoal, single warm accent, SF Pro, big tap targets, one-hand use, Dark Mode first, haptics. Receipts/estimates branded with logo.

## 5. Monetization (later phase)
StoreKit 2: $4.99/mo, $15.99/yr, free trial. Blank rate-card wizard for other drivers. Owner unlock via 100% offer code (no hidden backdoors — App Review). Other drivers' payments need Stripe Connect (each driver's own account) via the Worker — v1.1, not v1.
