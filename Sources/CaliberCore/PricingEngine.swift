import Foundation

// MARK: - Inputs and outputs

/// Everything needed to price one trip. Used for both the estimate (from
/// MapKit directions) and the final receipt (from actual billable GPS metrics,
/// which already exclude paused distance/time).
public struct FareInput: Codable, Hashable, Sendable {
    public var tier: PricingTier
    public var miles: Double
    public var minutes: Double
    public var pickup: TripEndpoint
    public var dropoff: TripEndpoint
    /// Minutes the driver waited at pickup (P2P and airport only).
    public var pickupWaitMinutes: Double
    public var isInternationalFlight: Bool
    /// $20 add-on reserving up to 30 extra minutes of wait. Not on hourly.
    public var reservedWait: Bool
    /// Hourly only. `nil` = derive from `minutes`, at least the tier minimum.
    public var bookedHours: Int?
    /// Tolls and parking, passed through at cost.
    public var tollsCents: Cents

    public init(
        tier: PricingTier, miles: Double, minutes: Double,
        pickup: TripEndpoint = TripEndpoint(jurisdiction: .other),
        dropoff: TripEndpoint = TripEndpoint(jurisdiction: .other),
        pickupWaitMinutes: Double = 0, isInternationalFlight: Bool = false,
        reservedWait: Bool = false, bookedHours: Int? = nil, tollsCents: Cents = 0
    ) {
        self.tier = tier
        self.miles = miles
        self.minutes = minutes
        self.pickup = pickup
        self.dropoff = dropoff
        self.pickupWaitMinutes = pickupWaitMinutes
        self.isInternationalFlight = isInternationalFlight
        self.reservedWait = reservedWait
        self.bookedHours = bookedHours
        self.tollsCents = tollsCents
    }

    /// Both ends in Virginia → the 1-hour minimum applies.
    public var isVirginiaOnly: Bool {
        pickup.jurisdiction == .virginia && dropoff.jurisdiction == .virginia
    }

    public var touchesDC: Bool {
        pickup.jurisdiction == .dc || dropoff.jurisdiction == .dc
    }
}

public enum LineItemKind: String, Codable, Sendable {
    case base
    case distance
    case time
    case hourly
    case extraMiles
    case overtime
    case minimumAdjustment
    case wait
    case reservedWait
    case airportAccessFee
    case noShow
    case tolls
    case discount
    case tip
    case cardFee
}

public struct LineItem: Codable, Hashable, Sendable {
    public var kind: LineItemKind
    public var label: String
    public var amountCents: Cents

    public init(kind: LineItemKind, label: String, amountCents: Cents) {
        self.kind = kind
        self.label = label
        self.amountCents = amountCents
    }
}

public enum MinimumRule: String, Codable, Sendable {
    case pointToPointFloor
    case airportDC
    case airportOther
    case virginiaOneHour
}

public enum PricingWarning: Codable, Hashable, Sendable {
    /// Reserved wait was requested on an hourly trip and was not charged.
    case reservedWaitNotAvailableOnHourly
    /// Booked hours were below the tier minimum and were raised to it.
    case bookedHoursRaisedToMinimum(Int)
    /// The fee was capped at 3% of (fare + tip); the driver absorbs the rest.
    case feeCapped(absorbedCents: Cents)
    /// No fee on debit or prepaid cards.
    case feeWaivedNonCreditCard(CardFunding)
    /// Card funding not known yet: the fee shown is removed if the card is debit/prepaid.
    case feeDependsOnCardFunding

    public var message: String {
        switch self {
        case .reservedWaitNotAvailableOnHourly:
            return "Reserved wait isn't offered on hourly trips; it was not charged."
        case .bookedHoursRaisedToMinimum(let hours):
            return "Hourly bookings have a \(hours)-hour minimum."
        case .feeCapped(let absorbed):
            return "Processing fee capped at 3% of fare + tip. You absorb \(PricingEngine.format(absorbed))."
        case .feeWaivedNonCreditCard(let funding):
            return "No processing fee on \(funding.rawValue) cards."
        case .feeDependsOnCardFunding:
            return "Processing fee applies to credit cards only; it is removed for debit or prepaid cards."
        }
    }
}

/// Itemized fare for an estimate or final receipt (before tip and card fee).
public struct FareBreakdown: Codable, Hashable, Sendable {
    public var tier: PricingTier
    public var lineItems: [LineItem]
    /// The fare: everything except tolls/parking. Stored as `netFareCents`.
    public var fareCents: Cents
    public var tollsCents: Cents
    public var minimumApplied: MinimumRule?
    public var billedHours: Int?
    public var freeWaitMinutes: Int
    public var chargeableWaitMinutes: Int
    public var warnings: [PricingWarning]

    /// Fare plus tolls: what the rider owes before tip and card fee.
    public var subtotalCents: Cents { fareCents + tollsCents }
}

/// The amounts actually charged, with money kept in separate buckets
/// (`netFareCents`, `tipCents`, `feeRecoveredCents`, `tollsCents`).
public struct ChargeBreakdown: Codable, Hashable, Sendable {
    public static let feeLabel = "Credit card processing fee"

    public var paymentMethod: PaymentMethod
    public var cardFunding: CardFunding
    public var netFareCents: Cents
    public var tollsCents: Cents
    public var tipCents: Cents
    /// Cash/ACH discount (price-in mode only).
    public var discountCents: Cents
    public var feeRecoveredCents: Cents
    /// Fee the driver eats because of the 3% cap.
    public var feeAbsorbedCents: Cents
    public var lineItems: [LineItem]
    public var warnings: [PricingWarning]

    public var totalCents: Cents {
        netFareCents - discountCents + tollsCents + tipCents + feeRecoveredCents
    }
}

/// Result of grossing a card amount up for the processor's fee.
public struct CardFeeResult: Codable, Hashable, Sendable {
    /// Amount the fee is added to (fare + tolls + tip − discount).
    public var amountCents: Cents
    /// What the gross charge would be with no cap.
    public var uncappedGrossCents: Cents
    public var uncappedFeeCents: Cents
    public var capCents: Cents
    /// Fee actually charged: `min(uncapped, cap)`.
    public var feeCents: Cents

    public var absorbedCents: Cents { uncappedFeeCents - feeCents }
    public var wasCapped: Bool { absorbedCents > 0 }
    public var grossCents: Cents { amountCents + feeCents }
}

public struct Estimate: Codable, Hashable, Sendable {
    public var fare: FareBreakdown
    public var charge: ChargeBreakdown
    /// Shown up front (VA disclosure), including any card fee.
    public var totalCents: Cents { charge.totalCents }
}

// MARK: - Engine

/// Pure pricing math. No state, no I/O; every rate comes from `RateCard` and
/// `FeeSettings`.
///
/// Conventions:
/// - Each metered line (miles × rate, minutes × rate) is rounded half-up to
///   whole cents once.
/// - Minimums (P2P floor, airport minimum, VA 1-hour minimum) apply to the
///   metered trip charge only: wait, reserved wait, the airport access fee and
///   tolls are added on top.
/// - Wait is billed in whole minutes past the free allowance (partial minutes
///   are not billed).
public enum PricingEngine {

    // MARK: Tier suggestion

    /// Airport if either end is an airport and the trip is under the hourly
    /// threshold; otherwise P2P under the threshold; otherwise Hourly City or
    /// Highway by average speed. The driver can override.
    public static func suggestTier(
        miles: Double, minutes: Double,
        pickup: TripEndpoint, dropoff: TripEndpoint,
        rateCard: RateCard
    ) -> PricingTier {
        let isShort = minutes < rateCard.hourlyThresholdMinutes
        if isShort {
            return (pickup.airport != nil || dropoff.airport != nil) ? .airport : .pointToPoint
        }
        return averageMph(miles: miles, minutes: minutes) >= rateCard.highwaySpeedThresholdMph
            ? .hourlyHighway : .hourlyCity
    }

    public static func averageMph(miles: Double, minutes: Double) -> Double {
        guard minutes > 0 else { return 0 }
        return max(0, miles) / (minutes / 60)
    }

    // MARK: Fare

    public static func fare(_ input: FareInput, rateCard: RateCard) -> FareBreakdown {
        let miles = max(0, input.miles)
        let minutes = max(0, input.minutes)
        var items: [LineItem] = []
        var warnings: [PricingWarning] = []
        var billedHours: Int?
        var tierMinimum: (cents: Cents, rule: MinimumRule)?
        var freeWait = 0
        var waitRate: Cents = 0

        switch input.tier {
        case .pointToPoint:
            items.append(LineItem(kind: .base, label: "Base", amountCents: rateCard.p2pBaseCents))
            items.append(LineItem(kind: .distance, label: "Distance (\(formatQuantity(miles)) mi)",
                                  amountCents: cents(miles, rateCard.p2pPerMileCents)))
            items.append(LineItem(kind: .time, label: "Time (\(formatQuantity(minutes)) min)",
                                  amountCents: cents(minutes, rateCard.p2pPerMinuteCents)))
            tierMinimum = (rateCard.p2pMinimumCents, .pointToPointFloor)
            freeWait = rateCard.p2pFreeWaitMinutes
            waitRate = rateCard.p2pWaitPerMinuteCents

        case .airport:
            items.append(LineItem(kind: .base, label: "Base", amountCents: rateCard.airportBaseCents))
            items.append(LineItem(kind: .distance, label: "Distance (\(formatQuantity(miles)) mi)",
                                  amountCents: cents(miles, rateCard.airportPerMileCents)))
            items.append(LineItem(kind: .time, label: "Time (\(formatQuantity(minutes)) min)",
                                  amountCents: cents(minutes, rateCard.airportPerMinuteCents)))
            tierMinimum = input.touchesDC
                ? (rateCard.airportMinimumDCCents, .airportDC)
                : (rateCard.airportMinimumOtherCents, .airportOther)
            freeWait = input.isInternationalFlight
                ? rateCard.airportFreeWaitInternationalMinutes
                : rateCard.airportFreeWaitDomesticMinutes
            waitRate = rateCard.airportWaitPerMinuteCents

        case .hourlyCity, .hourlyHighway:
            let rate = rateCard.hourlyRate(for: input.tier)!
            let hours = bookedHours(for: input, rate: rate, minutes: minutes, warnings: &warnings)
            billedHours = hours
            items.append(LineItem(kind: .hourly, label: "\(hours) h × \(format(rate.hourlyRateCents))/h",
                                  amountCents: hours * rate.hourlyRateCents))
            let includedMiles = Double(hours) * rate.includedMilesPerHour
            let extraMiles = max(0, miles - includedMiles)
            if extraMiles > 0 {
                items.append(LineItem(kind: .extraMiles,
                                      label: "Extra miles (\(formatQuantity(extraMiles)) mi over \(formatQuantity(includedMiles)))",
                                      amountCents: cents(extraMiles, rate.extraMileCents)))
            }
            let overtime = max(0, minutes - Double(hours * 60))
            if overtime > 0 {
                items.append(LineItem(kind: .overtime, label: "Overtime (\(formatQuantity(overtime)) min)",
                                      amountCents: cents(overtime, rateCard.p2pPerMinuteCents)))
            }
        }

        // Minimums on the metered trip charge.
        let metered = items.reduce(0) { $0 + $1.amountCents }
        var minimum = tierMinimum
        if input.isVirginiaOnly {
            let vaMinimum = rateCard.virginiaMinimumHours * rateCard.hourlyCity.hourlyRateCents
            if vaMinimum > (minimum?.cents ?? 0) {
                minimum = (vaMinimum, .virginiaOneHour)
            }
        }
        var minimumApplied: MinimumRule?
        if let minimum, metered < minimum.cents {
            minimumApplied = minimum.rule
            items.append(LineItem(kind: .minimumAdjustment, label: minimumLabel(minimum.rule, rateCard: rateCard),
                                  amountCents: minimum.cents - metered))
        }

        // Wait and reserved wait (not on hourly: time is already billed).
        var chargeableWait = 0
        if input.tier.isHourly {
            if input.reservedWait { warnings.append(.reservedWaitNotAvailableOnHourly) }
        } else {
            var allowance = freeWait
            if input.reservedWait {
                allowance += rateCard.reservedWaitMinutes
                items.append(LineItem(kind: .reservedWait,
                                      label: "Reserved wait (up to \(rateCard.reservedWaitMinutes) min)",
                                      amountCents: rateCard.reservedWaitCents))
            }
            chargeableWait = wholeMinutes(max(0, input.pickupWaitMinutes) - Double(allowance))
            if chargeableWait > 0 {
                items.append(LineItem(kind: .wait,
                                      label: "Wait (\(chargeableWait) min after \(allowance) free)",
                                      amountCents: chargeableWait * waitRate))
            }
        }

        if input.tier == .airport {
            items.append(LineItem(kind: .airportAccessFee, label: "Airport access fee",
                                  amountCents: rateCard.airportAccessFeeCents))
        }

        let fareCents = items.reduce(0) { $0 + $1.amountCents }
        let tolls = max(0, input.tollsCents)
        if tolls > 0 {
            items.append(LineItem(kind: .tolls, label: "Tolls & parking (at cost)", amountCents: tolls))
        }

        return FareBreakdown(
            tier: input.tier, lineItems: items, fareCents: fareCents, tollsCents: tolls,
            minimumApplied: minimumApplied, billedHours: billedHours,
            freeWaitMinutes: input.tier.isHourly ? 0 : freeWait,
            chargeableWaitMinutes: chargeableWait, warnings: warnings
        )
    }

    private static func bookedHours(
        for input: FareInput, rate: HourlyRate, minutes: Double, warnings: inout [PricingWarning]
    ) -> Int {
        if let booked = input.bookedHours {
            if booked < rate.minimumHours {
                warnings.append(.bookedHoursRaisedToMinimum(rate.minimumHours))
                return rate.minimumHours
            }
            return booked
        }
        let needed = Int((minutes / 60).rounded(.up))
        return max(rate.minimumHours, needed)
    }

    private static func minimumLabel(_ rule: MinimumRule, rateCard: RateCard) -> String {
        switch rule {
        case .pointToPointFloor: return "Minimum fare adjustment"
        case .airportDC: return "Airport minimum (DC) adjustment"
        case .airportOther: return "Airport minimum adjustment"
        case .virginiaOneHour:
            let hours = rateCard.virginiaMinimumHours
            return "Virginia \(hours)-hour minimum adjustment"
        }
    }

    // MARK: No-show / late cancel

    /// No-show or late cancel: `noShowPercentBps` (80%) of the quoted fare.
    /// Tolls were never incurred, so they are not included.
    public static func noShowCents(quotedFareCents: Cents, rateCard: RateCard) -> Cents {
        percentOf(max(0, quotedFareCents), bps: rateCard.noShowPercentBps)
    }

    public static func noShowFare(quote: FareBreakdown, rateCard: RateCard) -> FareBreakdown {
        let amount = noShowCents(quotedFareCents: quote.fareCents, rateCard: rateCard)
        let percent = formatPercent(rateCard.noShowPercentBps)
        return FareBreakdown(
            tier: quote.tier,
            lineItems: [LineItem(kind: .noShow, label: "No-show / late cancel (\(percent) of \(format(quote.fareCents)))",
                                 amountCents: amount)],
            fareCents: amount, tollsCents: 0, minimumApplied: nil, billedHours: nil,
            freeWaitMinutes: 0, chargeableWaitMinutes: 0, warnings: []
        )
    }

    // MARK: Tips

    /// Tip on the fare (tolls and fees excluded). Never automatic.
    public static func tipCents(_ option: TipOption, fareCents: Cents) -> Cents {
        switch option {
        case .none: return 0
        case .percent(let pct): return percentOf(max(0, fareCents), bps: max(0, pct) * 100)
        case .custom(let amount): return max(0, amount)
        }
    }

    // MARK: Card fee gross-up

    /// Gross = (amount + f) / (1 − p) [/ (1 − instant)], rounded up to the cent
    /// so the driver nets at least `amount`. Fee = Gross − amount, capped at
    /// `capBps` of `amount`.
    public static func cardFee(
        amountCents: Cents, rate: CardFeeRate, instantPayoutBps: BasisPoints = 0, capBps: BasisPoints
    ) -> CardFeeResult {
        let amount = max(0, amountCents)
        let scale = 10_000
        let numerator = (amount + rate.fixedCents) * scale * scale
        let denominator = (scale - rate.percentBps) * (scale - max(0, instantPayoutBps))
        let gross = ceilDiv(numerator, denominator)
        let uncappedFee = gross - amount
        let cap = amount * max(0, capBps) / scale
        return CardFeeResult(
            amountCents: amount, uncappedGrossCents: gross, uncappedFeeCents: uncappedFee,
            capCents: cap, feeCents: min(uncappedFee, cap)
        )
    }

    // MARK: Settlement

    /// Adds tip, discount and card fee to a fare.
    ///
    /// - Pass-through mode: fee only for card payments with `passCardFee` on and
    ///   a credit card. `.unknown` funding (estimates, before the card is read)
    ///   shows the fee with a warning that it is removed for debit/prepaid.
    /// - Price-in mode: never a fee line; cash/ACH get `cashDiscountBps` off the fare.
    public static func settle(
        fare: FareBreakdown, tip: TipOption, method: PaymentMethod,
        funding: CardFunding = .unknown, passCardFee: Bool = true, settings: FeeSettings
    ) -> ChargeBreakdown {
        let tip = tipCents(tip, fareCents: fare.fareCents)
        var items = fare.lineItems
        var warnings = fare.warnings
        var discount = 0
        var fee = 0
        var absorbed = 0

        switch settings.mode {
        case .priceIn:
            if !method.isCard, settings.cashDiscountBps > 0 {
                discount = percentOf(fare.fareCents, bps: settings.cashDiscountBps)
                if discount > 0 {
                    items.append(LineItem(kind: .discount,
                                          label: "\(method == .cash ? "Cash" : "ACH") discount (\(formatPercent(settings.cashDiscountBps)))",
                                          amountCents: -discount))
                }
            }

        case .passThrough:
            if let rate = settings.rate(for: method), passCardFee {
                switch funding {
                case .debit, .prepaid:
                    warnings.append(.feeWaivedNonCreditCard(funding))
                case .credit, .unknown:
                    if funding == .unknown { warnings.append(.feeDependsOnCardFunding) }
                    let result = cardFee(
                        amountCents: fare.subtotalCents + tip,
                        rate: rate,
                        instantPayoutBps: settings.instantPayoutEnabled ? settings.instantPayoutBps : 0,
                        capBps: settings.feeCapBps
                    )
                    fee = result.feeCents
                    absorbed = result.absorbedCents
                    if result.wasCapped { warnings.append(.feeCapped(absorbedCents: absorbed)) }
                }
            }
        }

        if tip > 0 { items.append(LineItem(kind: .tip, label: "Tip", amountCents: tip)) }
        if fee > 0 { items.append(LineItem(kind: .cardFee, label: ChargeBreakdown.feeLabel, amountCents: fee)) }

        return ChargeBreakdown(
            paymentMethod: method, cardFunding: funding,
            netFareCents: fare.fareCents, tollsCents: fare.tollsCents, tipCents: tip,
            discountCents: discount, feeRecoveredCents: fee, feeAbsorbedCents: absorbed,
            lineItems: items, warnings: warnings
        )
    }

    // MARK: Estimate

    /// Estimate shown to the client up front, including the card fee (VA
    /// disclosure). No tip: tips are never automatic.
    public static func estimate(
        _ input: FareInput, profile: DriverProfile,
        method: PaymentMethod = .tapToPay, passCardFee: Bool = true
    ) -> Estimate {
        let fare = fare(input, rateCard: profile.rateCard)
        let charge = settle(fare: fare, tip: .none, method: method, funding: .unknown,
                            passCardFee: passCardFee, settings: profile.feeSettings)
        return Estimate(fare: fare, charge: charge)
    }

    // MARK: Helpers

    /// `quantity × rate`, rounded half-up to whole cents. The tiny nudge keeps
    /// binary floating-point from turning an exact half (3.3 × 295 = 973.5)
    /// into 973.4999… and rounding it down.
    public static func cents(_ quantity: Double, _ rateCents: Cents) -> Cents {
        let raw = quantity * Double(rateCents)
        let nudge = raw >= 0 ? 1e-7 : -1e-7
        return Int((raw + nudge).rounded(.toNearestOrAwayFromZero))
    }

    /// `amount × bps / 10 000`, rounded half-up (amount ≥ 0).
    public static func percentOf(_ amount: Cents, bps: BasisPoints) -> Cents {
        (amount * bps + 5_000) / 10_000
    }

    static func ceilDiv(_ a: Int, _ b: Int) -> Int {
        precondition(b > 0 && a >= 0)
        return (a + b - 1) / b
    }

    /// Whole minutes, ignoring floating-point noise (14.9999999 → 15).
    static func wholeMinutes(_ minutes: Double) -> Int {
        guard minutes > 0 else { return 0 }
        return Int((minutes + 1e-9).rounded(.down))
    }

    /// `$1,234.56`-style formatting without locale dependence.
    public static func format(_ cents: Cents) -> String {
        let sign = cents < 0 ? "-" : ""
        let value = abs(cents)
        let dollars = value / 100
        let remainder = value % 100
        var digits = String(dollars)
        var grouped = ""
        while digits.count > 3 {
            grouped = "," + digits.suffix(3) + grouped
            digits = String(digits.dropLast(3))
        }
        return "\(sign)$\(digits)\(grouped).\(remainder < 10 ? "0" : "")\(remainder)"
    }

    static func formatPercent(_ bps: BasisPoints) -> String {
        let whole = bps / 100
        let fraction = bps % 100
        if fraction == 0 { return "\(whole)%" }
        if fraction % 10 == 0 { return "\(whole).\(fraction / 10)%" }
        return "\(whole).\(fraction < 10 ? "0" : "")\(fraction)%"
    }

    static func formatQuantity(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }
}
