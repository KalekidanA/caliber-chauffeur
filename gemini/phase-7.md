# PHASE 7 — Subscriptions, blank rate-card wizard, polish, App Store prep

Paste this under the master prompt. Files to attach: `SPEC.md`, `PROGRESS.md`, `Models.swift`,
`PricingEngine.swift`, and from the app: `CaliberChauffeurApp.swift`, `RootView.swift`,
`OnboardingView.swift`, `SettingsView.swift`, `Theme.swift`, `MainTabView.swift`. Ask me for any
other screen's file before you change it.

## Goal
SPEC §5 and the final polish: StoreKit 2 subscriptions ($4.99/month, $15.99/year, free trial), owner
unlock through a 100% offer code (no hidden backdoors), a blank rate-card wizard so other drivers can
use the app, a full polish and accessibility pass with empty states, and everything I need to submit
to the App Store. Stripe Connect for other drivers is **v1.1, not now**: don't build it. In v1, card payments
work through whichever Worker is entered in Settings → Payments; other drivers can use quoting, trips,
cash/ACH and records.

## Part A — StoreKit 2 (`Services/StoreService.swift`, `Features/Paywall/`)
- Products (one subscription group "Caliber Pro"):
  `com.thalorlabs.CaliberChauffeur.pro.monthly` ($4.99/month) and
  `com.thalorlabs.CaliberChauffeur.pro.yearly` ($15.99/year), each with a **7-day free trial**
  introductory offer.
- Give me click-by-click steps for: App Store Connect → My Apps → create the app record → Monetization →
  Subscriptions → group, both products, prices, free trial, localization, review screenshot; the Paid
  Apps agreement, tax and banking (required before subscriptions work).
- A local **StoreKit Configuration File** (`Caliber.storekit`) with the same products for simulator
  testing; set it in the scheme (Product → Scheme → Edit Scheme → Run → Options → StoreKit Configuration).
- `StoreService` (`@MainActor @Observable`): load products, `purchase`, listen to
  `Transaction.updates` from app launch, `isPro` from `Transaction.currentEntitlements` (verified
  transactions only), `AppStore.sync()` for Restore.
- Paywall: `SubscriptionStoreView(groupID:)` styled to the theme (dark, gold), with title
  "Caliber Pro", 3 bullet benefits, Restore Purchases, Terms of Use (Apple's standard EULA link) and
  Privacy Policy links, and **Redeem Code** (`.offerCodeRedemption(isPresented:)`).
- Gating: onboarding is free; after onboarding, if `!isPro`, show the paywall full-screen (a trial
  starts the subscription). Payments in progress, trips in progress and saved records must never be
  blocked or lost if a subscription lapses: then show the paywall but keep Records and the Manifest
  readable.
- **Owner unlock**: App Store Connect → Subscriptions → Offer Codes → create a one-time-use code for
  the yearly product at the longest free duration allowed; redeem it in the app via Redeem Code. Tell
  me the current maximum duration and that it must be renewed. No hard-coded owner checks, no secret
  gestures, no debug unlocks in release builds.

## Part B — Blank rate-card wizard (`Features/Onboarding/RateCardWizard`)
Onboarding gets a second button under "Load Cadillac Lyriq Preset": **"Set Up My Own Rates"**.
Step-by-step pages (progress dots, Back/Next, Next disabled until valid, reuse MoneyField/PercentField):
1. Business: name, legal name, phone, email, logo (optional).
2. Vehicle: year, make, model, plate, color. Permits: VA For-Hire and DC DFHV NDL numbers (optional).
3. Point-to-Point: base, per mile, per minute, minimum.
4. Hourly City and Hourly Highway: rate, minimum hours, included miles/hour, extra mile.
5. Airport: base, per mile, per minute, access fee, minimum if DC, minimum otherwise.
6. Wait: free minutes and per-minute rate; reserved wait price and minutes; VA minimum hours;
   no-show %.
7. Card fees: pass-through or price-in; cap 3% (fixed text: legal maximum we allow); cash/ACH discount.
8. Review: the full rate card in Cards → **Save & Start**.
Fields start **empty** (no Lyriq values). Thresholds (hourly at 120 min, highway at 20 mph) start at
those defaults with a note. Saves a `DriverProfile` exactly like the preset path.

## Part C — Polish pass (go screen by screen; ask me for each file)
For every screen: Dynamic Type up to accessibility sizes without clipping (use `ViewThatFits` or
scrolling), VoiceOver labels for icons and money ("Total, 46 dollars and 35 cents"), 44 pt minimum
targets, contrast ≥ 4.5:1 for text, designed empty states, loading states (ProgressView with text),
error states with Retry, haptics per master prompt §5, no layout jumps, keyboard "Done" toolbar on
number pads, and the warnings visible but calm. Check Reduce Motion. Give me a checklist per screen
and fix issues one file at a time.

## Part D — App Store submission pack (write these out in full)
1. **App icon**: 1024 × 1024, black background, gold monogram "CC" — give me a prompt for an image
   generator and the steps to add it to `Assets.xcassets` → AppIcon.
2. **Metadata**: app name "Caliber Chauffeur", subtitle (≤ 30 chars), promotional text, description,
   keywords (≤ 100 chars), category (Business; secondary Navigation or Finance), age rating answers,
   support URL and marketing URL placeholders I must replace, copyright "© 2026 Thalor Labs".
3. **Screenshots**: which 6 screens to capture on the 6.9" simulator (iPhone 16 Pro Max) and caption
   text for each.
4. **Privacy policy** text (simple, accurate: trip and client data stay on the device; location only
   during active trips and never sent to us; payment data goes to Stripe through the owner's Worker:
   amounts, trip ID, tip; no tracking, no ads, no analytics).
5. **App Privacy labels** answers in App Store Connect, field by field, consistent with the policy
   (e.g. Purchases via Apple; Financial Info/Payment info handled by Stripe; Precise Location not
   collected by the developer unless it leaves the device; no tracking).
6. **Background location justification** for App Review: "Caliber Chauffeur is a professional
   black-car meter. Location runs in the background only while the driver has an active trip, to
   measure billable distance and time (paused during charging and breaks) and to detect arrival at
   drop-off. It stops when the trip ends. The blue location indicator is shown." Plus a short demo
   video plan (what to record).
7. **Tap to Pay on iPhone** review notes: entitlement, the Apple-required education screen, how a
   reviewer can test (Stripe test mode reader or a demo mode), and Apple's Tap to Pay marketing
   guidelines for the button text.
8. **Review notes**: a demo account isn't needed; explain the offer-code owner unlock and that
   subscriptions start with a free trial.
9. **Archive and upload**: Product → Archive → Distribute App → App Store Connect → Upload; then
   TestFlight internal testing; then Submit for Review. Step by step.

## Done when
- [ ] Simulator with the StoreKit config: trial purchase unlocks the app; Restore works; lapsed
      subscription shows the paywall but Records and Manifest stay readable.
- [ ] Redeem Code sheet opens.
- [ ] "Set Up My Own Rates" builds a working profile from empty fields; quotes use those rates.
- [ ] Every screen passes the polish checklist at the largest Dynamic Type size and with VoiceOver.
- [ ] App icon, metadata, privacy policy, privacy labels, background-location text and review notes
      are written and saved in `docs/app-store/` in the repo.
- [ ] Archive uploads to App Store Connect; TestFlight build installs on my iPhone.
- [ ] PROGRESS.md updated (v1 complete, v1.1 = Stripe Connect), committed and pushed.
