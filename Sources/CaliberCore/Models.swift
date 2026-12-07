import Foundation

// MARK: - Money conventions
//
// All money is stored as `Int` cents. Percentages are stored as `Int` basis
// points (1 bp = 0.01%, so 2.7% = 270 bp). Distances are `Double` miles and
// durations are `Double` minutes; they are converted to cents exactly once per
// line item by `PricingEngine`.

public typealias Cents = Int
public typealias BasisPoints = Int

// MARK: - Geography

/// Where an endpoint of a trip is, for jurisdiction-specific rules
/// (DC airport minimum, Virginia 1-hour minimum).
public enum Jurisdiction: String, Codable, CaseIterable, Sendable {
    case dc
    case virginia
    case maryland
    case other
}

/// Airports served by the airport tier.
public enum AirportCode: String, Codable, CaseIterable, Sendable {
    case dca = "DCA"
    case iad = "IAD"
    case bwi = "BWI"

    /// The jurisdiction the airport itself sits in.
    public var jurisdiction: Jurisdiction {
        switch self {
        case .dca, .iad: return .virginia
        case .bwi: return .maryland
        }
    }
}

public struct Coordinate: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// One end of a trip as the pricing engine sees it.
public struct TripEndpoint: Codable, Hashable, Sendable {
    public var jurisdiction: Jurisdiction
    public var airport: AirportCode?

    public init(jurisdiction: Jurisdiction, airport: AirportCode? = nil) {
        self.jurisdiction = jurisdiction
        self.airport = airport
    }

    public static func airport(_ code: AirportCode) -> TripEndpoint {
        TripEndpoint(jurisdiction: code.jurisdiction, airport: code)
    }
}

// MARK: - Tiers

public enum PricingTier: String, Codable, CaseIterable, Sendable {
    case pointToPoint
    case hourlyCity
    case hourlyHighway
    case airport

    public var isHourly: Bool { self == .hourlyCity || self == .hourlyHighway }

    public var displayName: String {
        switch self {
        case .pointToPoint: return "Point-to-Point"
        case .hourlyCity: return "Hourly — City"
        case .hourlyHighway: return "Hourly — Highway"
        case .airport: return "Airport"
        }
    }
}

// MARK: - Rate card

public struct HourlyRate: Codable, Hashable, Sendable {
    public var hourlyRateCents: Cents
    public var minimumHours: Int
    public var includedMilesPerHour: Double
    public var extraMileCents: Cents

    public init(hourlyRateCents: Cents, minimumHours: Int, includedMilesPerHour: Double, extraMileCents: Cents) {
        self.hourlyRateCents = hourlyRateCents
        self.minimumHours = minimumHours
        self.includedMilesPerHour = includedMilesPerHour
        self.extraMileCents = extraMileCents
    }
}

/// Every number the pricing engine uses. Nothing in `PricingEngine` is hard-coded.
public struct RateCard: Codable, Hashable, Sendable {
    // Point-to-point
    public var p2pBaseCents: Cents
    public var p2pPerMileCents: Cents
    public var p2pPerMinuteCents: Cents
    public var p2pMinimumCents: Cents
    public var p2pFreeWaitMinutes: Int
    public var p2pWaitPerMinuteCents: Cents

    // Tier selection
    /// Trips estimated at or above this many minutes are suggested as hourly.
    public var hourlyThresholdMinutes: Double
    /// Hourly trips averaging at or above this speed are suggested as Highway.
    public var highwaySpeedThresholdMph: Double

    // Hourly (overtime is billed per minute at `p2pPerMinuteCents`)
    public var hourlyCity: HourlyRate
    public var hourlyHighway: HourlyRate

    // Airport
    public var airportBaseCents: Cents
    public var airportPerMileCents: Cents
    public var airportPerMinuteCents: Cents
    public var airportAccessFeeCents: Cents
    public var airportMinimumDCCents: Cents
    public var airportMinimumOtherCents: Cents
    public var airportFreeWaitDomesticMinutes: Int
    public var airportFreeWaitInternationalMinutes: Int
    public var airportWaitPerMinuteCents: Cents

    // Rules that apply across tiers
    /// Trips that start AND end in Virginia are charged at least this many
    /// hours at the Hourly City rate.
    public var virginiaMinimumHours: Int
    public var reservedWaitCents: Cents
    public var reservedWaitMinutes: Int
    public var noShowPercentBps: BasisPoints

    public init(
        p2pBaseCents: Cents, p2pPerMileCents: Cents, p2pPerMinuteCents: Cents, p2pMinimumCents: Cents,
        p2pFreeWaitMinutes: Int, p2pWaitPerMinuteCents: Cents,
        hourlyThresholdMinutes: Double, highwaySpeedThresholdMph: Double,
        hourlyCity: HourlyRate, hourlyHighway: HourlyRate,
        airportBaseCents: Cents, airportPerMileCents: Cents, airportPerMinuteCents: Cents,
        airportAccessFeeCents: Cents, airportMinimumDCCents: Cents, airportMinimumOtherCents: Cents,
        airportFreeWaitDomesticMinutes: Int, airportFreeWaitInternationalMinutes: Int,
        airportWaitPerMinuteCents: Cents,
        virginiaMinimumHours: Int, reservedWaitCents: Cents, reservedWaitMinutes: Int,
        noShowPercentBps: BasisPoints
    ) {
        self.p2pBaseCents = p2pBaseCents
        self.p2pPerMileCents = p2pPerMileCents
        self.p2pPerMinuteCents = p2pPerMinuteCents
        self.p2pMinimumCents = p2pMinimumCents
        self.p2pFreeWaitMinutes = p2pFreeWaitMinutes
        self.p2pWaitPerMinuteCents = p2pWaitPerMinuteCents
        self.hourlyThresholdMinutes = hourlyThresholdMinutes
        self.highwaySpeedThresholdMph = highwaySpeedThresholdMph
        self.hourlyCity = hourlyCity
        self.hourlyHighway = hourlyHighway
        self.airportBaseCents = airportBaseCents
        self.airportPerMileCents = airportPerMileCents
        self.airportPerMinuteCents = airportPerMinuteCents
        self.airportAccessFeeCents = airportAccessFeeCents
        self.airportMinimumDCCents = airportMinimumDCCents
        self.airportMinimumOtherCents = airportMinimumOtherCents
        self.airportFreeWaitDomesticMinutes = airportFreeWaitDomesticMinutes
        self.airportFreeWaitInternationalMinutes = airportFreeWaitInternationalMinutes
        self.airportWaitPerMinuteCents = airportWaitPerMinuteCents
        self.virginiaMinimumHours = virginiaMinimumHours
        self.reservedWaitCents = reservedWaitCents
        self.reservedWaitMinutes = reservedWaitMinutes
        self.noShowPercentBps = noShowPercentBps
    }

    public func hourlyRate(for tier: PricingTier) -> HourlyRate? {
        switch tier {
        case .hourlyCity: return hourlyCity
        case .hourlyHighway: return hourlyHighway
        case .pointToPoint, .airport: return nil
        }
    }

    /// Cadillac Lyriq rate card from SPEC §1.
    ///
    /// Open item: the P2P free wait was 10 min under an earlier policy (SPEC
    /// says confirm before shipping), and SPEC gives no P2P per-minute wait
    /// rate, so it defaults to the airport wait rate ($0.75/min).
    public static let cadillacLyriq = RateCard(
        p2pBaseCents: 750,
        p2pPerMileCents: 295,
        p2pPerMinuteCents: 40,
        p2pMinimumCents: 2000,
        p2pFreeWaitMinutes: 15,
        p2pWaitPerMinuteCents: 75,
        hourlyThresholdMinutes: 120,
        highwaySpeedThresholdMph: 20,
        hourlyCity: HourlyRate(hourlyRateCents: 6000, minimumHours: 2, includedMilesPerHour: 20, extraMileCents: 200),
        hourlyHighway: HourlyRate(hourlyRateCents: 9000, minimumHours: 2, includedMilesPerHour: 50, extraMileCents: 200),
        airportBaseCents: 750,
        airportPerMileCents: 360,
        airportPerMinuteCents: 50,
        airportAccessFeeCents: 700,
        airportMinimumDCCents: 12500,
        airportMinimumOtherCents: 4500,
        airportFreeWaitDomesticMinutes: 30,
        airportFreeWaitInternationalMinutes: 45,
        airportWaitPerMinuteCents: 75,
        virginiaMinimumHours: 1,
        reservedWaitCents: 2000,
        reservedWaitMinutes: 30,
        noShowPercentBps: 8000
    )
}

// MARK: - Card fees

/// How card processing cost is handled.
public enum FeeMode: String, Codable, CaseIterable, Sendable {
    /// A separate "Credit card processing fee" line, grossed up, capped, credit only.
    case passThrough
    /// No fee line; rates already include card cost. Optional cash/ACH discount.
    case priceIn
}

/// A processor's pricing: `percentBps` of the gross plus `fixedCents` per charge.
public struct CardFeeRate: Codable, Hashable, Sendable {
    public var percentBps: BasisPoints
    public var fixedCents: Cents

    public init(percentBps: BasisPoints, fixedCents: Cents) {
        self.percentBps = percentBps
        self.fixedCents = fixedCents
    }

    /// Stripe Terminal US: 2.7% + $0.05, plus $0.10 per authorization.
    public static let stripeTapToPay = CardFeeRate(percentBps: 270, fixedCents: 15)
    /// Stripe Payment Link / Checkout: 2.9% + $0.30.
    public static let stripeOnline = CardFeeRate(percentBps: 290, fixedCents: 30)
}

public struct FeeSettings: Codable, Hashable, Sendable {
    public var mode: FeeMode
    public var tapToPay: CardFeeRate
    public var online: CardFeeRate
    /// Extra percentage for Stripe instant payouts (1.5%).
    public var instantPayoutBps: BasisPoints
    public var instantPayoutEnabled: Bool
    /// The fee line may not exceed this share of (fare + tip). 3%.
    public var feeCapBps: BasisPoints
    /// Price-in mode only: discount on the fare for cash/ACH. 0 = none.
    public var cashDiscountBps: BasisPoints

    public init(
        mode: FeeMode = .passThrough,
        tapToPay: CardFeeRate = .stripeTapToPay,
        online: CardFeeRate = .stripeOnline,
        instantPayoutBps: BasisPoints = 150,
        instantPayoutEnabled: Bool = false,
        feeCapBps: BasisPoints = 300,
        cashDiscountBps: BasisPoints = 0
    ) {
        self.mode = mode
        self.tapToPay = tapToPay
        self.online = online
        self.instantPayoutBps = instantPayoutBps
        self.instantPayoutEnabled = instantPayoutEnabled
        self.feeCapBps = feeCapBps
        self.cashDiscountBps = cashDiscountBps
    }

    public func rate(for method: PaymentMethod) -> CardFeeRate? {
        switch method {
        case .tapToPay: return tapToPay
        case .paymentLink: return online
        case .cash, .ach: return nil
        }
    }

    public static let standard = FeeSettings()
}

public enum PaymentMethod: String, Codable, CaseIterable, Sendable {
    case tapToPay
    case paymentLink
    case cash
    case ach

    public var isCard: Bool { self == .tapToPay || self == .paymentLink }
}

/// Card funding as reported by Stripe (`card.funding`). `.unknown` before the
/// card is read, e.g. on an estimate.
public enum CardFunding: String, Codable, CaseIterable, Sendable {
    case credit
    case debit
    case prepaid
    case unknown
}

// MARK: - Tips

/// Tips are never automatic: the default is `.none`.
public enum TipOption: Codable, Hashable, Sendable {
    case none
    case percent(Int)
    case custom(Cents)

    /// The choices offered to the rider.
    public static let presets: [TipOption] = [.percent(15), .percent(20), .percent(25)]
}

// MARK: - Driver profile

public struct Vehicle: Codable, Hashable, Sendable {
    public var year: Int
    public var make: String
    public var model: String
    public var plate: String
    public var color: String

    public init(year: Int, make: String, model: String, plate: String, color: String = "") {
        self.year = year
        self.make = make
        self.model = model
        self.plate = plate
        self.color = color
    }

    public var displayName: String { "\(year) \(make) \(model)" }
}

public enum PermitKind: String, Codable, CaseIterable, Sendable {
    case virginiaForHire
    case dcNonDomiciledLicense

    public var displayName: String {
        switch self {
        case .virginiaForHire: return "VA For-Hire"
        case .dcNonDomiciledLicense: return "DC DFHV NDL"
        }
    }
}

public struct Permit: Codable, Hashable, Sendable {
    public var kind: PermitKind
    public var number: String
    public var expiresOn: Date?

    public init(kind: PermitKind, number: String = "", expiresOn: Date? = nil) {
        self.kind = kind
        self.number = number
        self.expiresOn = expiresOn
    }
}

public struct DriverProfile: Codable, Hashable, Sendable {
    public var businessName: String
    public var legalName: String
    public var phone: String
    public var email: String
    public var vehicle: Vehicle
    public var permits: [Permit]
    public var rateCard: RateCard
    public var feeSettings: FeeSettings
    public var logoPNGData: Data?

    public init(
        businessName: String, legalName: String, phone: String = "", email: String = "",
        vehicle: Vehicle, permits: [Permit], rateCard: RateCard,
        feeSettings: FeeSettings = .standard, logoPNGData: Data? = nil
    ) {
        self.businessName = businessName
        self.legalName = legalName
        self.phone = phone
        self.email = email
        self.vehicle = vehicle
        self.permits = permits
        self.rateCard = rateCard
        self.feeSettings = feeSettings
        self.logoPNGData = logoPNGData
    }

    /// Owner preset: Amariah Black Car, 2024 Cadillac Lyriq, plate AMRYAH.
    /// Phone, email and permit numbers are entered by the driver in onboarding.
    public static func cadillacLyriqPreset() -> DriverProfile {
        DriverProfile(
            businessName: "Amariah Black Car",
            legalName: "Amariah LLC",
            vehicle: Vehicle(year: 2024, make: "Cadillac", model: "Lyriq", plate: "AMRYAH"),
            permits: [Permit(kind: .virginiaForHire), Permit(kind: .dcNonDomiciledLicense)],
            rateCard: .cadillacLyriq
        )
    }
}

// MARK: - Trips

public enum TripStatus: String, Codable, CaseIterable, Sendable {
    case draft
    case scheduled
    case disregarded
    case inProgress
    case completed
    case noShow
}

public enum PaymentStatus: String, Codable, CaseIterable, Sendable {
    case unpaid
    case pending
    case paid
    case failed
    case refunded
}

public enum PauseReason: String, Codable, CaseIterable, Sendable {
    case charging
    case driverBreak
}

/// One charging/break pause. Paused distance and time are not billed.
public struct PauseLog: Codable, Hashable, Sendable {
    public var reason: PauseReason
    public var startedAt: Date
    public var endedAt: Date?
    public var maxMinutes: Double
    public var maxMiles: Double
    public var pausedMiles: Double
    public var pausedMinutes: Double

    public init(
        reason: PauseReason, startedAt: Date, endedAt: Date? = nil,
        maxMinutes: Double, maxMiles: Double, pausedMiles: Double = 0, pausedMinutes: Double = 0
    ) {
        self.reason = reason
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.maxMinutes = maxMinutes
        self.maxMiles = maxMiles
        self.pausedMiles = pausedMiles
        self.pausedMinutes = pausedMinutes
    }
}

public struct TripRecord: Codable, Hashable, Identifiable, Sendable {
    public static let asDirected = "As Directed"

    public var id: String
    public var status: TripStatus

    // Client
    public var clientName: String
    public var clientPhone: String
    public var passengerCount: Int
    public var flightNumber: String?
    public var isInternationalFlight: Bool

    // Route
    public var pickupAddress: String
    public var pickupCoordinate: Coordinate?
    public var dropoffAddress: String
    public var dropoffCoordinate: Coordinate?
    public var pickup: TripEndpoint
    public var dropoff: TripEndpoint

    // Times
    public var scheduledAt: Date
    /// Stamped when the quote is approved; proves the trip was pre-arranged.
    public var bookingCreatedAt: Date?

    // Pricing inputs
    public var tier: PricingTier
    public var bookedHours: Int?
    public var reservedWait: Bool
    public var estimatedMiles: Double
    public var estimatedMinutes: Double
    public var estimatedTotalCents: Cents
    public var actualBillableMiles: Double?
    public var actualBillableMinutes: Double?
    public var pickupWaitMinutes: Double
    public var pausedMiles: Double
    public var pausedMinutes: Double
    public var pauses: [PauseLog]
    public var passCardFee: Bool

    // Money (kept separate; see SPEC §2)
    public var netFareCents: Cents
    public var tipCents: Cents
    public var feeRecoveredCents: Cents
    public var tollsCents: Cents
    public var discountCents: Cents

    // Payment
    public var paymentStatus: PaymentStatus
    public var paymentMethod: PaymentMethod?
    public var stripePaymentIntentId: String?
    public var stripeCheckoutSessionId: String?

    public init(
        id: String = TripRecord.makeShortID(),
        status: TripStatus = .draft,
        clientName: String = "", clientPhone: String = "", passengerCount: Int = 1,
        flightNumber: String? = nil, isInternationalFlight: Bool = false,
        pickupAddress: String = "", pickupCoordinate: Coordinate? = nil,
        dropoffAddress: String = "", dropoffCoordinate: Coordinate? = nil,
        pickup: TripEndpoint = TripEndpoint(jurisdiction: .other),
        dropoff: TripEndpoint = TripEndpoint(jurisdiction: .other),
        scheduledAt: Date, bookingCreatedAt: Date? = nil,
        tier: PricingTier = .pointToPoint, bookedHours: Int? = nil, reservedWait: Bool = false,
        estimatedMiles: Double = 0, estimatedMinutes: Double = 0, estimatedTotalCents: Cents = 0,
        actualBillableMiles: Double? = nil, actualBillableMinutes: Double? = nil,
        pickupWaitMinutes: Double = 0, pausedMiles: Double = 0, pausedMinutes: Double = 0,
        pauses: [PauseLog] = [], passCardFee: Bool = true,
        netFareCents: Cents = 0, tipCents: Cents = 0, feeRecoveredCents: Cents = 0,
        tollsCents: Cents = 0, discountCents: Cents = 0,
        paymentStatus: PaymentStatus = .unpaid, paymentMethod: PaymentMethod? = nil,
        stripePaymentIntentId: String? = nil, stripeCheckoutSessionId: String? = nil
    ) {
        self.id = id
        self.status = status
        self.clientName = clientName
        self.clientPhone = clientPhone
        self.passengerCount = passengerCount
        self.flightNumber = flightNumber
        self.isInternationalFlight = isInternationalFlight
        self.pickupAddress = pickupAddress
        self.pickupCoordinate = pickupCoordinate
        self.dropoffAddress = dropoffAddress
        self.dropoffCoordinate = dropoffCoordinate
        self.pickup = pickup
        self.dropoff = dropoff
        self.scheduledAt = scheduledAt
        self.bookingCreatedAt = bookingCreatedAt
        self.tier = tier
        self.bookedHours = bookedHours
        self.reservedWait = reservedWait
        self.estimatedMiles = estimatedMiles
        self.estimatedMinutes = estimatedMinutes
        self.estimatedTotalCents = estimatedTotalCents
        self.actualBillableMiles = actualBillableMiles
        self.actualBillableMinutes = actualBillableMinutes
        self.pickupWaitMinutes = pickupWaitMinutes
        self.pausedMiles = pausedMiles
        self.pausedMinutes = pausedMinutes
        self.pauses = pauses
        self.passCardFee = passCardFee
        self.netFareCents = netFareCents
        self.tipCents = tipCents
        self.feeRecoveredCents = feeRecoveredCents
        self.tollsCents = tollsCents
        self.discountCents = discountCents
        self.paymentStatus = paymentStatus
        self.paymentMethod = paymentMethod
        self.stripePaymentIntentId = stripePaymentIntentId
        self.stripeCheckoutSessionId = stripeCheckoutSessionId
    }

    /// Hourly trips have no fixed drop-off.
    public var displayDropoffAddress: String {
        tier.isHourly && dropoffAddress.isEmpty ? TripRecord.asDirected : dropoffAddress
    }

    /// Total the rider pays: fare − discount + tolls + tip + fee.
    public var totalChargedCents: Cents {
        netFareCents - discountCents + tollsCents + tipCents + feeRecoveredCents
    }

    /// The pricing input for this trip. Uses actual billable metrics once the
    /// trip has them, otherwise the estimate.
    public func fareInput(useActuals: Bool = true) -> FareInput {
        FareInput(
            tier: tier,
            miles: useActuals ? (actualBillableMiles ?? estimatedMiles) : estimatedMiles,
            minutes: useActuals ? (actualBillableMinutes ?? estimatedMinutes) : estimatedMinutes,
            pickup: pickup,
            dropoff: dropoff,
            pickupWaitMinutes: useActuals ? pickupWaitMinutes : 0,
            isInternationalFlight: isInternationalFlight,
            reservedWait: reservedWait,
            bookedHours: bookedHours,
            tollsCents: tollsCents
        )
    }

    /// Copies the separated money fields from a settled charge.
    public mutating func apply(_ charge: ChargeBreakdown) {
        netFareCents = charge.netFareCents
        tipCents = charge.tipCents
        feeRecoveredCents = charge.feeRecoveredCents
        tollsCents = charge.tollsCents
        discountCents = charge.discountCents
        paymentMethod = charge.paymentMethod
    }

    /// Metadata attached to the Stripe PaymentIntent / Checkout Session.
    public func stripeMetadata() -> [String: String] {
        ["trip_id": id, "tip_cents": String(tipCents)]
    }

    // MARK: Short IDs

    /// Unambiguous characters (no 0/O, 1/I/L).
    public static let shortIDAlphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    /// A short, human-readable trip ID such as `CC-7K3M9Q`.
    public static func makeShortID() -> String {
        var generator = SystemRandomNumberGenerator()
        return makeShortID(using: &generator)
    }

    public static func makeShortID<G: RandomNumberGenerator>(using generator: inout G) -> String {
        let body = (0..<6).map { _ in shortIDAlphabet.randomElement(using: &generator)! }
        return "CC-" + String(body)
    }
}

// MARK: - Ledger

public enum PayoutType: String, Codable, CaseIterable, Sendable {
    case standard
    case instant
}

public enum LedgerStatus: String, Codable, CaseIterable, Sendable {
    case pending
    case succeeded
    case failed
    case refunded
}

public struct StripeLedgerEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var tripId: String
    public var grossCents: Cents
    public var stripeFeeCents: Cents
    public var tipCents: Cents
    public var payoutType: PayoutType
    public var status: LedgerStatus
    public var date: Date
    public var stripeObjectId: String?

    public init(
        id: UUID = UUID(), tripId: String, grossCents: Cents, stripeFeeCents: Cents, tipCents: Cents,
        payoutType: PayoutType = .standard, status: LedgerStatus = .pending, date: Date,
        stripeObjectId: String? = nil
    ) {
        self.id = id
        self.tripId = tripId
        self.grossCents = grossCents
        self.stripeFeeCents = stripeFeeCents
        self.tipCents = tipCents
        self.payoutType = payoutType
        self.status = status
        self.date = date
        self.stripeObjectId = stripeObjectId
    }

    public var netCents: Cents { grossCents - stripeFeeCents }
}

// MARK: - Clients

public struct Client: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var phone: String
    public var email: String
    public var notes: String

    public init(id: UUID = UUID(), name: String, phone: String = "", email: String = "", notes: String = "") {
        self.id = id
        self.name = name
        self.phone = phone
        self.email = email
        self.notes = notes
    }
}
