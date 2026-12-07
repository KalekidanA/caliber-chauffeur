# PHASE 5 — Payments: Cloudflare Worker, Tap to Pay, payment link, tips, ledger

Paste this under the master prompt. Files to attach: `SPEC.md`, `PROGRESS.md`, `Models.swift`,
`PricingEngine.swift`, `TripMeter.swift`, and from the app: `Entities.swift`, `ProfileStore.swift`,
`Theme.swift`, `SettingsView.swift`, `ReceiptView.swift`, the Schedule Trip Detail view, the Records
tab view.

## Goal
SPEC §2 and §4D. Collect payment by **Tap to Pay on iPhone** (Stripe Terminal) or a **payment link**
(Stripe Checkout created by the Worker), or record **cash/ACH**. Tip picker 15/20/25%/Custom/None,
never automatic. Card fee only on **credit** cards, capped at 3%. Money stays separated
(`netFareCents`, `tipCents`, `feeRecoveredCents`, `tollsCents`); Stripe metadata carries `trip_id` and
`tip_cents`. A Cloudflare Worker holds the Stripe secret key, creates payments, receives webhooks and
keeps the ledger. The app polls the Worker for status. At the end, give me the **exact deploy and
Stripe setup steps**.

**Before writing Stripe code, check the current Stripe docs** (Terminal iOS SDK "Tap to Pay on
iPhone", "Collect card payments", "Surcharging"/updating a PaymentIntent after collecting, Checkout
Sessions, webhooks signature verification on Cloudflare Workers) and use the current SDK version's
exact names. Tell me the version you used.

## Part A — CaliberCore additions (optional properties + tests)
`StripeLedgerEntry` gains optional `paymentIntentId: String?`, `feeRecoveredCents: Cents?`,
`feeRefundedCents: Cents?`, `cardFunding: CardFunding?`, `paymentMethod: PaymentMethod?`.
Add `public struct PaymentRequest: Codable` built from a `ChargeBreakdown` + trip ID:
`tripId, amountCents (= charge.totalCents), netFareCents (fare − discount), tollsCents, tipCents,
feeCents, payoutType` with `init(tripId:charge:payoutType:)` and `var metadata: [String: String]`
(`trip_id`, `tip_cents`, `net_fare_cents`, `tolls_cents`, `fee_cents`, `payout_type`). Tests:
amounts match the charge, metadata keys/values, decode of old ledger JSON.

## Part B — Cloudflare Worker (`worker/` folder in the repo)
TypeScript, the official `stripe` npm package configured for Workers
(`httpClient: Stripe.createFetchHttpClient()`; webhook verification with
`stripe.webhooks.constructEventAsync(body, sig, secret, undefined, Stripe.createSubtleCryptoProvider())`).
Files: `package.json`, `tsconfig.json`, `wrangler.toml` (KV binding `LEDGER`), `src/index.ts`.
Secrets (never in code or git): `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `APP_KEY`.

Every route except `/webhook` and `/paid` requires header `X-App-Key` equal to `APP_KEY` (constant-time
compare), else 401. JSON in/out, amounts in cents, currency `usd`.

| Route | Does |
|---|---|
| `POST /terminal/connection_token` | `terminal.connectionTokens.create()` → `{ secret }` |
| `POST /terminal/payment_intents` | body `PaymentRequest` with fee 0 → PaymentIntent `{amount, currency, payment_method_types: ['card_present'], capture_method: 'automatic', metadata, description: "Trip <id>"}` → `{ id, client_secret }` |
| `POST /terminal/payment_intents/:id/amount` | body `{ amountCents, feeCents, cardFunding }` → update amount + metadata `fee_cents`, `card_funding` (used after the card is read, before confirm) |
| `POST /checkout` | body `PaymentRequest` + `businessName`, `clientName` → Checkout Session `mode: 'payment'`, `payment_method_types: ['card']`, one `price_data` line per non-zero part: "Ride fare — Trip <id>", "Tolls & parking", "Tip", "Credit card processing fee"; `payment_intent_data.metadata` = metadata; `success_url`/`cancel_url` = `<worker>/paid?trip=<id>`; expires in 24 h → `{ id, url }` |
| `POST /webhook` | verify signature; handle `payment_intent.succeeded`, `payment_intent.payment_failed`, `charge.refunded` (below) |
| `GET /status/:tripId` | ledger record for the trip or `{ status: "pending" }` |
| `GET /ledger?since=<ISO date>` | all ledger records since the date (KV list prefix `ledger:`) |
| `GET /paid` | small branded HTML page "Payment received — thank you." |

Webhook `payment_intent.succeeded`: retrieve the PaymentIntent with
`expand: ['latest_charge.balance_transaction']`. Card funding = `charge.payment_method_details.card?.funding`
or `card_present?.funding`. **Debit rule for online payments:** if it was an online card payment,
`fee_cents > 0` and funding is not `credit`, create a refund of exactly `fee_cents`
(metadata `reason: "no_fee_on_debit_or_prepaid"`) and record `feeRefundedCents`. Save to KV key
`ledger:<trip_id>`: `{ tripId, paymentIntentId, grossCents, stripeFeeCents (balance_transaction.fee),
netCents, tipCents, feeRecoveredCents, feeRefundedCents, cardFunding, paymentMethod (tapToPay or
paymentLink), payoutType, status: "succeeded", date }`. Failed → status `failed`; refunded → `refunded`.
Make the handler idempotent (same event twice = same record).

## Part C — App configuration
- Settings → new section **Payments**: Worker URL, App Key (stored in the **Keychain**, shown as
  dots, not in SwiftData), Stripe Terminal Location ID (`tml_…`), payout type (Standard / Instant —
  instant turns on `feeSettings.instantPayoutEnabled`). "Test connection" button calls
  `/terminal/connection_token` and shows OK / the error.
- `Services/KeychainStore.swift` (Security framework, generic password).
- `Services/WorkerClient.swift`: async `URLSession` client for every route, decoding errors into a
  friendly message.

## Part D — Tap to Pay (`Services/StripeService.swift`)
- Add the Stripe Terminal iOS SDK with Swift Package Manager (File → Add Package Dependencies… →
  `https://github.com/stripe/stripe-terminal-ios`, current major version) — give me exact steps.
- Entitlement: once Apple approves Tap to Pay for my team, add to the entitlements file
  `com.apple.developer.proximity-reader.payment.acceptance` = YES (give the steps, and what to do if
  the build fails because the profile lacks it). Requires a real iPhone XS or newer; not the simulator.
- `ConnectionTokenProvider` → WorkerClient. Discover and connect the Tap to Pay reader with the
  location ID. Show the Apple Tap to Pay education/terms flow the first time (required by Apple).
- **Charge flow (credit-only fee):**
  1. Compute the charge with `PricingEngine.settle(..., funding: .unknown)` and create the PaymentIntent
     **without** the fee (`fee_cents` 0).
  2. Collect the payment method with the SDK option that lets the PaymentIntent be updated after
     collection (verify the current name, e.g. `updatePaymentIntent`).
  3. Read the card's funding from the collected payment method (card-present details). Map to
     `CardFunding`.
  4. Recompute with `settle(..., funding: <actual>)`. If the fee is now > 0 (credit + fee on), call
     `/terminal/payment_intents/:id/amount` with the new total, then refresh the PaymentIntent in the
     SDK as the docs require.
  5. Show the final total ("Credit card processing fee" line included or "No fee — debit card") and
     confirm/process the payment.
  6. On success: `trip.apply(charge)`, `paymentMethod = .tapToPay`, `paymentStatus = .paid`,
     `stripePaymentIntentId`, save; poll `/status/:tripId` until the webhook's ledger entry arrives
     (every 3 s, up to 2 min) and save it as a `LedgerEntity`.
  Handle cancellation, declines and reader errors with clear messages and a Retry button.

## Part E — Payment Link
- From the charge with `funding: .unknown`, call `/checkout`. Show a sheet with a large QR code
  (`CIFilter.qrCodeGenerator`), the URL, a ShareLink (Messages/WhatsApp/email text: "Your Caliber
  Chauffeur receipt for trip <id>: <url>"), and a note "If the client pays with a debit card, the
  processing fee is refunded automatically."
- `paymentStatus = .pending`, save `stripeCheckoutSessionId`. Poll `/status/:tripId` every 3 s while
  the sheet is open (and on app foreground) until succeeded/failed. On success: apply the charge
  using the funding from the ledger (`settle(..., funding:)`), so a refunded fee ends up as 0 in
  `feeRecoveredCents`; mark paid; save the ledger entry.

## Part F — UI
- `CollectPaymentView` (from Receipt "Collect Payment", and from a no-show trip's detail):
  1. Tip picker: **None (selected by default)**, 15%, 20%, 25% (each shows its amount), Custom (MoneyField).
  2. Method: Tap to Pay · Payment Link · Cash · ACH.
  3. Pass-through mode: toggle "Add credit card processing fee" (starts from the trip's `passCardFee`).
  4. Live summary from `PricingEngine.settle`: fare, tolls, discount (price-in cash/ACH), tip, fee line,
     **Total**, and the warnings (cap absorbed, credit-only). Tip is always its own line.
  5. Big **Charge $X** button. Cash/ACH → "Mark as Paid" (applies the charge, no ledger entry).
  Success screen with checkmark, success haptic, total, "Share Receipt" (receipt now shows tip, fee,
  payment method and paid status).
- **Ledger** screen (Records tab → "Stripe Ledger"): pull-to-refresh calls `/ledger?since=` (last sync
  date) and upserts `LedgerEntity`. Rows: date, trip ID, gross, Stripe fee, net, tip, fee recovered,
  fee refunded, card funding, payout type, status. Totals at the top for the current month.

## Deliverable: exact setup steps (write them out in full at the end)
1. Install Node.js LTS on the Mac (nodejs.org), then `cd ~/Developer/caliber-chauffeur/worker && npm install`.
2. Cloudflare account → `npx wrangler login` → `npx wrangler kv namespace create LEDGER` → paste the id
   into `wrangler.toml`.
3. Stripe Dashboard in **Test mode**: copy the secret key; create a Terminal Location
   (Terminal → Locations) and copy its `tml_` ID.
4. `openssl rand -hex 32` for the app key; `npx wrangler secret put STRIPE_SECRET_KEY`,
   `npx wrangler secret put APP_KEY`; `npx wrangler deploy` → copy the Worker URL.
5. Stripe → Developers → Webhooks → Add endpoint `<worker URL>/webhook` with the three events →
   copy the signing secret → `npx wrangler secret put STRIPE_WEBHOOK_SECRET` → deploy again.
6. App Settings → Payments: Worker URL, App Key, Location ID → Test connection.
7. Test: a payment link paid with Stripe test cards (credit `4242 4242 4242 4242`, debit
   `4000 0566 5566 5556`) — the debit payment must get its fee refunded; Tap to Pay in test mode on the
   iPhone with the simulated reader / test card per Stripe's docs.
8. Going live: switch to live keys (`wrangler secret put` again), a live webhook endpoint and live
   location; confirm the Tap to Pay entitlement is approved for distribution.

## Done when
- [ ] Worker deployed; "Test connection" says OK.
- [ ] Payment link: credit test card → paid with fee; debit test card → paid and the fee is refunded
      automatically; ledger shows both correctly.
- [ ] Tap to Pay on a real iPhone (test mode): credit charges the fee, debit charges no fee.
- [ ] Tip defaults to None; a 20% tip shows as its own line and in Stripe metadata `tip_cents`.
- [ ] Cash/ACH marks paid without a fee (price-in mode applies the discount if set).
- [ ] The Stripe secret key appears nowhere in the app or git (`git grep sk_` finds nothing).
- [ ] CaliberCore tests pass; PROGRESS.md updated, committed and pushed.
