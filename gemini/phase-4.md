# PHASE 4 — Live trip tracker (GPS meter, charging/break pauses, arrival, final receipt)

Paste this under the master prompt. Files to attach: `SPEC.md`, `PROGRESS.md`, `Models.swift`,
`PricingEngine.swift`, `Geo.swift`, and from the app: `Entities.swift`, `ProfileStore.swift`,
`Theme.swift`, `MainTabView.swift`, the Schedule tab and Trip Detail view files, the Trip tab view
file, `EstimateCardView.swift`, `EstimateExporter.swift`.

## Goal
SPEC §4C. Background location **only while a trip is running**. A meter tracks distance and time.
The driver can pause for **Charging** or **Break** with a max minutes and max miles. Paused distance
and time are not billed. Notify 3 minutes before a cap, auto-resume at either cap and notify. A
drop-off geofence asks "Arrived — end trip and make receipt?". The final receipt is priced from
actual billable metrics with `PricingEngine`.

## Part A — CaliberCore: `TripMeter` (pure, unit-tested) — do this first
`Sources/CaliberCore/TripMeter.swift`:

```swift
public enum PauseCapKind: String, Codable, Sendable { case time, distance }
public enum MeterEvent: Equatable, Sendable {
    case capWarning(PauseCapKind)      // ~3 min before a cap, once per cap per pause
    case autoResumed(PauseCapKind)     // a cap was reached; meter is running again
}
public enum MeterPhase: String, Codable, Sendable { case notStarted, atPickup, running, paused, ended }

public struct TripMeter: Codable, Hashable, Sendable {
    public private(set) var phase: MeterPhase
    public private(set) var arrivedAtPickup: Date?
    public private(set) var startedAt: Date?          // passenger on board
    public private(set) var endedAt: Date?
    public private(set) var pickupWaitMinutes: Double
    public private(set) var totalMiles: Double        // includes paused miles
    public private(set) var totalMinutes: Double      // includes paused minutes
    public private(set) var pauses: [PauseLog]
    public var pausedMiles: Double { get }            // sum of pauses
    public var pausedMinutes: Double { get }
    public var billableMiles: Double { get }          // total − paused, never < 0
    public var billableMinutes: Double { get }
    public var currentPause: PauseLog? { get }

    public init()
    public mutating func arriveAtPickup(at: Date)
    /// Wait = minutes from max(arrivedAtPickup, scheduledAt) to `at`, never < 0.
    public mutating func startTrip(at: Date, scheduledAt: Date)
    public mutating func pause(reason: PauseReason, maxMinutes: Double, maxMiles: Double, at: Date)
    public mutating func resume(at: Date)
    /// Adds a segment of movement/time. While paused, the part of the segment up to the first cap
    /// reached is paused; the rest is billable and the meter auto-resumes.
    public mutating func record(miles: Double, minutes: Double, speedMph: Double, at: Date) -> [MeterEvent]
    public mutating func end(at: Date)
}

public enum GPSFilter {
    /// Miles between two fixes, or nil if the fix should be ignored:
    /// accuracy < 0 or > 50 m, seconds <= 0, or implied speed > 100 mph.
    public static func acceptedMiles(from: Coordinate, to: Coordinate, seconds: Double,
                                     horizontalAccuracyMeters: Double) -> Double?
}
```
Rules:
- `record` does nothing unless phase is `.running` or `.paused`. Negative inputs count as 0.
- Cap split while paused: remaining time `rt = maxMinutes − pause.pausedMinutes`, remaining miles
  `rm = maxMiles − pause.pausedMiles`. Fraction of the segment that is paused
  `f = min(1, rt / minutes (if minutes > 0), rm / miles (if miles > 0))`. Paused part = f × segment.
  If f < 1 (or a remaining amount reaches 0): end the pause at `at`, phase → `.running`, emit
  `.autoResumed(kind of the cap reached first; time wins a tie)`.
- Warnings (only while still paused after the segment): time — remaining minutes ≤ 3; distance —
  speed > 3 mph and remaining miles ÷ speed × 60 ≤ 3. Each emitted at most once per pause.
- `pause` when not running, or `resume` when not paused, does nothing.
- `end` closes any open pause and sets phase `.ended`.

Tests (`TripMeterTests.swift`), at least:
- running segments add to total and billable; paused segments add to paused only.
- cap split: maxMinutes 30, 28 min paused, record 4 min / 0 mi → paused 30, billable +2, `.autoResumed(.time)`.
- distance cap split: maxMiles 2, 1.5 mi paused, record 1 mi / 1 min at 60 mph → paused +0.5 mi,
  billable +0.5 mi, `.autoResumed(.distance)`.
- time warning fires once at ≤ 3 min left; distance warning uses speed; no warnings while running.
- pickup wait uses max(arrival, scheduled): arrive 10 min early, board 20 min after scheduled → 20.
- two separate pauses sum correctly; `end` closes an open pause; Codable round trip.
- GPSFilter rejects bad accuracy, zero seconds and 150 mph jumps; accepts a normal fix (≈ 0.1 mi).

Also add to `TripRecord` (optional, `= nil` defaults): `meter: TripMeter?`, `startedAt: Date?`,
`endedAt: Date?`. Add a helper `mutating func syncFromMeter()` that copies `pickupWaitMinutes`,
`actualBillableMiles`, `actualBillableMinutes`, `pausedMiles`, `pausedMinutes`, `pauses`,
`startedAt`, `endedAt` from `meter`. Test it.

## Part B — Capabilities and permissions (click-by-click)
- Target → Signing & Capabilities → `+ Capability` → **Background Modes** → tick **Location updates**.
- Info tab keys:
  - `NSLocationWhenInUseUsageDescription`: "Caliber Chauffeur uses your location only during an
    active trip to measure billable distance and time and to detect arrival at drop-off."
  - `NSLocationAlwaysAndWhenInUseUsageDescription`: same text.
- Notifications: request authorization (alert, sound) the first time a trip starts.

## Part C — `TripTrackingManager` (`Services/`, `@MainActor @Observable`, one shared instance)
- Holds the active `TripRecord` and its `TripMeter`. Exposes the state the UI needs: phase, billable
  miles/minutes, paused miles/minutes, current pause and its remaining time/miles, live fare
  (`PricingEngine.fare(trip.fareInput(useActuals: true), rateCard:)`), pickup wait timer.
- Location: when the trip starts (passenger on board) begin a `CLBackgroundActivitySession` and
  iterate `CLLocationUpdate.liveUpdates(.automotiveNavigation)`. For each update with a location, use
  `GPSFilter.acceptedMiles` against the last accepted fix, speed = `location.speed` (m/s → mph, use 0
  if negative), and call `meter.record(...)`. Elapsed minutes come from timestamps, so time still adds
  up when parked.
- A 15-second timer (and on returning to foreground) calls `record(miles: 0, minutes: elapsed, ...)`
  so time and time caps progress when there are no location updates.
- **Location runs only during a trip**: stop the updates task, invalidate the background session and
  remove monitors when the trip ends or is cancelled. Nothing tracks location outside a trip.
- Pause: `pause(reason:maxMinutes:maxMiles:)` also schedules two local notifications with
  `UNTimeIntervalNotificationTrigger`: "3 minutes left on your {charging/break} — billing resumes soon"
  at maxMinutes − 3 (if > 0), and "Billing resumed" at maxMinutes. Cancel them on manual resume or
  distance auto-resume. When a `MeterEvent` arrives in the foreground: warning haptic + in-app banner;
  `.autoResumed` also posts an immediate notification if the app is in the background.
- Arrival: if the trip has a drop-off coordinate, add a `CLMonitor` circular condition (radius 150 m)
  named "dropoff-<tripID>". Also check the distance to drop-off on every location update (fallback).
  The first to fire shows (once) an alert/sheet: **"Arrived — end trip and make receipt?"** with
  "End Trip" / "Not yet"; also posts a notification if backgrounded. Hourly trips without a drop-off
  have no geofence.
- Persistence: save the trip (with `meter`, after `syncFromMeter()`) to its `TripEntity` on every
  phase change, every pause event, and at least every 30 s while running. On app launch, if a trip is
  `.inProgress`, restore it and resume tracking.

## Part D — UI
- Schedule Trip Detail gets **Start Trip** (PrimaryButton) → status `.inProgress`, opens the Trip tab.
  Only one trip can be in progress (disable Start on others, with a note).
- Trip tab (`Features/Trip/TripView`), big, glanceable, one-hand:
  1. **Heading to pickup** → button **"Arrived at Pickup"** (starts the wait timer). Show client,
     phone (tap to call), pickup address (tap → Apple Maps directions), flight #.
  2. **At pickup**: big wait timer and "Free wait ends at 3:45 PM" (scheduled + free minutes), then the
     wait charge so far (from `PricingEngine.fare` with current wait). Button **"Passenger On Board"**.
  3. **Running**: large live billable miles and minutes, live fare (`PricingEngine.format`), tier,
     drop-off (or As Directed). Buttons: **Pause** (sheet: reason Charging / Break, max minutes stepper
     default 30, max miles stepper default 5, Start Pause) and **End Trip** (confirmation).
  4. **Paused**: banner in warning color "Paused — Charging · not billed", remaining minutes and miles
     until auto-resume, paused totals. Button **Resume**.
  5. **Ended** → Final Receipt screen.
- **Final Receipt** (`ReceiptView`): same branded card style as the estimate, titled "RECEIPT":
  trip ID, booking timestamp, pickup time, end time, billable miles/minutes, paused miles/minutes
  ("not billed"), each pause (reason, duration, miles), pickup wait, line items from
  `PricingEngine.fare(trip.fareInput(useActuals: true), rateCard:)`, tolls, total before tip/fee.
  Tolls/parking MoneyField editable on this screen (driver enters actual tolls). Terms line: "Billed on
  actual GPS distance/time, excluding driver breaks." Share as PNG/PDF (reuse the exporter). Status
  → `.completed`, `endedAt` set, `netFareCents = fare.fareCents`, `tollsCents` saved.
  Button "Collect Payment" is added in Phase 5; don't add it now.

## Done when
- [ ] All `TripMeter`/`GPSFilter` tests pass (⌘U / `swift test`).
- [ ] Simulator: Features → Location → Freeway Drive; start a trip; miles and fare increase.
- [ ] Pause for Charging with max 4 min: the 3-min warning arrives (~1 min in), auto-resume at 4 min
      with a notification; paused time isn't billed.
- [ ] App in background during a trip keeps counting (location arrow shows only during the trip).
- [ ] Simulated location at the drop-off shows "Arrived — end trip and make receipt?".
- [ ] Force-quit mid-trip and relaunch: the trip resumes with its totals.
- [ ] Receipt shows billable vs paused, correct total, and shares as PNG/PDF.
- [ ] PROGRESS.md updated, committed and pushed.
