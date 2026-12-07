import XCTest
@testable import CaliberCore

/// Deterministic generator for short-ID tests.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

final class DriverProfileTests: XCTestCase {
    func testCadillacLyriqPreset() {
        let p = DriverProfile.cadillacLyriqPreset()
        XCTAssertEqual(p.businessName, "Amariah Black Car")
        XCTAssertEqual(p.legalName, "Amariah LLC")
        XCTAssertEqual(p.vehicle.displayName, "2024 Cadillac Lyriq")
        XCTAssertEqual(p.vehicle.plate, "AMRYAH")
        XCTAssertEqual(p.permits.map(\.kind), [.virginiaForHire, .dcNonDomiciledLicense])
        XCTAssertEqual(p.rateCard, .cadillacLyriq)
        XCTAssertEqual(p.feeSettings.mode, .passThrough)
    }

    func testPresetRateCardMatchesSpec() {
        let r = RateCard.cadillacLyriq
        XCTAssertEqual([r.p2pBaseCents, r.p2pPerMileCents, r.p2pPerMinuteCents, r.p2pMinimumCents], [750, 295, 40, 2000])
        XCTAssertEqual(r.hourlyCity, HourlyRate(hourlyRateCents: 6000, minimumHours: 2, includedMilesPerHour: 20, extraMileCents: 200))
        XCTAssertEqual(r.hourlyHighway, HourlyRate(hourlyRateCents: 9000, minimumHours: 2, includedMilesPerHour: 50, extraMileCents: 200))
        XCTAssertEqual([r.airportBaseCents, r.airportPerMileCents, r.airportPerMinuteCents, r.airportAccessFeeCents],
                       [750, 360, 50, 700])
        XCTAssertEqual([r.airportMinimumDCCents, r.airportMinimumOtherCents], [12500, 4500])
        XCTAssertEqual([r.airportFreeWaitDomesticMinutes, r.airportFreeWaitInternationalMinutes], [30, 45])
        XCTAssertEqual(r.airportWaitPerMinuteCents, 75)
        XCTAssertEqual(r.virginiaMinimumHours, 1)
        XCTAssertEqual([r.reservedWaitCents, r.reservedWaitMinutes], [2000, 30])
        XCTAssertEqual(r.noShowPercentBps, 8000)
    }

    func testFeeSettingsDefaults() {
        let s = FeeSettings.standard
        XCTAssertEqual(s.rate(for: .tapToPay), CardFeeRate(percentBps: 270, fixedCents: 15))
        XCTAssertEqual(s.rate(for: .paymentLink), CardFeeRate(percentBps: 290, fixedCents: 30))
        XCTAssertNil(s.rate(for: .cash))
        XCTAssertNil(s.rate(for: .ach))
        XCTAssertEqual(s.instantPayoutBps, 150)
        XCTAssertFalse(s.instantPayoutEnabled)
        XCTAssertEqual(s.feeCapBps, 300)
        XCTAssertEqual(s.cashDiscountBps, 0)
    }

    func testProfileCodableRoundTrip() throws {
        var p = DriverProfile.cadillacLyriqPreset()
        p.logoPNGData = Data([0x89, 0x50, 0x4E, 0x47])
        p.permits[0].number = "VA-123"
        let decoded = try JSONDecoder().decode(DriverProfile.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(decoded, p)
    }
}

final class TripRecordTests: XCTestCase {
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    func testShortIDFormat() {
        var rng = SplitMix64(state: 42)
        let id = TripRecord.makeShortID(using: &rng)
        XCTAssertTrue(id.hasPrefix("CC-"))
        XCTAssertEqual(id.count, 9)
        XCTAssertTrue(id.dropFirst(3).allSatisfy { TripRecord.shortIDAlphabet.contains($0) })
        for ambiguous in ["0", "O", "1", "I", "L"] {
            XCTAssertFalse(TripRecord.shortIDAlphabet.contains(Character(ambiguous)))
        }
    }

    func testShortIDDeterministicWithSeedAndUnique() {
        var a = SplitMix64(state: 7), b = SplitMix64(state: 7)
        XCTAssertEqual(TripRecord.makeShortID(using: &a), TripRecord.makeShortID(using: &b))
        let ids = Set((0..<1000).map { _ in TripRecord.makeShortID() })
        XCTAssertGreaterThan(ids.count, 995)
    }

    func testDefaults() {
        let t = TripRecord(scheduledAt: date)
        XCTAssertEqual(t.status, .draft)
        XCTAssertEqual(t.paymentStatus, .unpaid)
        XCTAssertNil(t.bookingCreatedAt)
        XCTAssertEqual(t.totalChargedCents, 0)
        XCTAssertTrue(t.passCardFee)
    }

    func testAsDirectedDropoffForHourly() {
        var t = TripRecord(scheduledAt: date, tier: .hourlyCity)
        XCTAssertEqual(t.displayDropoffAddress, "As Directed")
        t.dropoffAddress = "1600 Pennsylvania Ave"
        XCTAssertEqual(t.displayDropoffAddress, "1600 Pennsylvania Ave")
        let p2p = TripRecord(scheduledAt: date, tier: .pointToPoint)
        XCTAssertEqual(p2p.displayDropoffAddress, "")
    }

    func testFareInputUsesActualsWhenPresent() {
        var t = TripRecord(scheduledAt: date, tier: .pointToPoint, estimatedMiles: 10, estimatedMinutes: 20,
                           pickupWaitMinutes: 25, tollsCents: 300)
        XCTAssertEqual(t.fareInput().miles, 10)
        t.actualBillableMiles = 12
        t.actualBillableMinutes = 24
        let actual = t.fareInput()
        XCTAssertEqual(actual.miles, 12)
        XCTAssertEqual(actual.minutes, 24)
        XCTAssertEqual(actual.pickupWaitMinutes, 25)
        XCTAssertEqual(actual.tollsCents, 300)
        let estimate = t.fareInput(useActuals: false)
        XCTAssertEqual(estimate.miles, 10)
        XCTAssertEqual(estimate.pickupWaitMinutes, 0)
    }

    func testApplyChargeKeepsMoneySeparate() {
        var t = TripRecord(scheduledAt: date, tier: .airport, estimatedMiles: 30, estimatedMinutes: 50)
        t.pickup = .airport(.iad)
        t.dropoff = TripEndpoint(jurisdiction: .dc)
        t.tollsCents = 600
        let fare = PricingEngine.fare(t.fareInput(), rateCard: .cadillacLyriq)
        let charge = PricingEngine.settle(fare: fare, tip: .percent(20), method: .tapToPay, funding: .credit,
                                          settings: .standard)
        t.apply(charge)
        XCTAssertEqual(t.netFareCents, 14750)
        XCTAssertEqual(t.tipCents, 2950)
        XCTAssertEqual(t.tollsCents, 600)
        XCTAssertEqual(t.feeRecoveredCents, charge.feeRecoveredCents)
        XCTAssertEqual(t.paymentMethod, .tapToPay)
        XCTAssertEqual(t.totalChargedCents, charge.totalCents)
        XCTAssertEqual(t.stripeMetadata(), ["trip_id": t.id, "tip_cents": "2950"])
    }

    func testVirginiaOnlyAndDCFlags() {
        let input = FareInput(tier: .pointToPoint, miles: 1, minutes: 1,
                              pickup: TripEndpoint(jurisdiction: .virginia), dropoff: .airport(.dca))
        XCTAssertTrue(input.isVirginiaOnly)
        XCTAssertFalse(input.touchesDC)
    }

    func testTripCodableRoundTrip() throws {
        let t = TripRecord(
            status: .scheduled, clientName: "J. Doe", clientPhone: "555-0100", passengerCount: 3,
            flightNumber: "BA 293", isInternationalFlight: true,
            pickupAddress: "IAD", pickupCoordinate: Coordinate(latitude: 38.95, longitude: -77.45),
            dropoffAddress: "Georgetown", dropoffCoordinate: Coordinate(latitude: 38.91, longitude: -77.06),
            pickup: .airport(.iad), dropoff: TripEndpoint(jurisdiction: .dc),
            scheduledAt: date, bookingCreatedAt: date.addingTimeInterval(-86_400),
            tier: .airport, estimatedMiles: 26, estimatedMinutes: 40, estimatedTotalCents: 13_596,
            pauses: [PauseLog(reason: .charging, startedAt: date, maxMinutes: 30, maxMiles: 5)],
            netFareCents: 13_200, tipCents: 0, feeRecoveredCents: 396, tollsCents: 0,
            paymentStatus: .pending, paymentMethod: .paymentLink, stripeCheckoutSessionId: "cs_test_1"
        )
        let decoded = try JSONDecoder().decode(TripRecord.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(decoded, t)
    }

    func testTierProperties() {
        XCTAssertTrue(PricingTier.hourlyCity.isHourly)
        XCTAssertTrue(PricingTier.hourlyHighway.isHourly)
        XCTAssertFalse(PricingTier.airport.isHourly)
        XCTAssertFalse(PricingTier.pointToPoint.isHourly)
        XCTAssertEqual(PricingTier.allCases.count, 4)
    }

    func testStatuses() {
        XCTAssertEqual(TripStatus.allCases, [.draft, .scheduled, .disregarded, .inProgress, .completed, .noShow])
    }
}

final class LedgerAndClientTests: XCTestCase {
    func testLedgerNet() {
        let e = StripeLedgerEntry(tripId: "CC-ABC234", grossCents: 15_792, stripeFeeCents: 442, tipCents: 0,
                                  date: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(e.netCents, 15_350)
        XCTAssertEqual(e.payoutType, .standard)
        XCTAssertEqual(e.status, .pending)
    }

    func testClient() throws {
        let c = Client(name: "Repeat Rider", phone: "555-0101", notes: "Prefers quiet ride")
        XCTAssertEqual(try JSONDecoder().decode(Client.self, from: JSONEncoder().encode(c)), c)
        XCTAssertEqual(c.email, "")
    }

    func testPaymentMethodIsCard() {
        XCTAssertTrue(PaymentMethod.tapToPay.isCard)
        XCTAssertTrue(PaymentMethod.paymentLink.isCard)
        XCTAssertFalse(PaymentMethod.cash.isCard)
        XCTAssertFalse(PaymentMethod.ach.isCard)
    }
}
