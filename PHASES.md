# Caliber Chauffeur — build phases (one fresh Claude Code session each)

Paste the prompt for the phase. Each session reads SPEC.md + PROGRESS.md, so nothing else is needed.

**Before Phase 1 (you, not Claude):** request Apple's Tap to Pay on iPhone entitlement in your Apple Developer account (approval takes time). Put SPEC.md in the repo root.

## Phase 1 — Project + math
> Read SPEC.md. Create the Xcode project (SwiftUI, iOS 18, SwiftData) and PROGRESS.md. Build Models.swift and PricingEngine.swift (all tiers, minimums, wait, VA 1h min, no-show, fee gross-up with 3% cap/debit rule/price-in mode, tip separation) with full unit tests. Run the tests until they pass. Log progress.

## Phase 2 — Design system + shell
> Read SPEC.md and PROGRESS.md. Build the design system (colors, type, components) per SPEC §4G and the tab shell: Quote, Schedule, Trip, Manifest, Records. Add onboarding with "Load Cadillac Lyriq Preset" and Settings to edit the rate card. Log progress.

## Phase 3 — Quoter + share
> Read SPEC.md and PROGRESS.md. Build SPEC §4A–B: MapKit autocomplete/directions quoter, itemized Estimate Card, PNG+PDF share, Approve/Disregard, Quote Log, EventKit. Log progress.

## Phase 4 — Live trip tracker
> Read SPEC.md and PROGRESS.md. Build TripTrackingManager per SPEC §4C: background location, charging/break pause with caps, warnings, auto-resume, arrival geofence, final receipt. Add unit tests for pause math. Log progress.

## Phase 5 — Payments
> Read SPEC.md and PROGRESS.md. Build the Cloudflare Worker (connection token, PaymentIntent, Checkout link, webhook → ledger) and StripeService with Tap to Pay + payment link, tip picker, ledger screen. Give me the exact deploy + Stripe setup steps. Log progress.

## Phase 6 — Manifest + records
> Read SPEC.md and PROGRESS.md. Build SPEC §4E–F: DFHV Manifest tab, rate card/manifest/receipt PDFs, monthly summary PDF+CSV saved to Files. Log progress.

## Phase 7 — Polish + App Store
> Read SPEC.md and PROGRESS.md. Add StoreKit 2 subscriptions and the blank rate-card wizard (SPEC §5), then review every screen for polish, accessibility and empty states. Prepare App Store metadata, privacy labels and background-location justification. Log progress.

## Later — v1.1
Stripe Connect so other drivers get paid into their own accounts.
