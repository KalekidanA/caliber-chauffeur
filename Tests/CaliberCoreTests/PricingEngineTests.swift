import XCTest
@testable import CaliberCore

private let card = RateCard.cadillacLyriq
private let other = TripEndpoint(jurisdiction: .other)
private let dc = TripEndpoint(jurisdiction: .dc)
private let va = TripEndpoint(jurisdiction: .virginia)
private let md = TripEndpoint(jurisdiction: .maryland)

private func amount(_ fare: FareBreakdown, _ kind: LineItemKind) -> Cents? {
    let matches = fare.lineItems.filter { $0.kind == kind }
    return matches.isEmpty ? nil : matches.reduce(0) { $0 + $1.amountCents }
}

private func amount(_ charge: ChargeBreakdown, _ kind: LineItemKind) -> Cents? {
    let matches = charge.lineItems.filter { $0.kind == kind }
    return matches.isEmpty ? nil : matches.reduce(0) { $0 + $1.amountCents }
}

// MARK: - Tier suggestion

final class TierSuggestionTests: XCTestCase {
    func suggest(_ miles: Double, _ minutes: Double, _ a: TripEndpoint = other, _ b: TripEndpoint = other) -> PricingTier {
        PricingEngine.suggestTier(miles: miles, minutes: minutes, pickup: a, dropoff: b, rateCard: card)
    }

    func testShortTripIsPointToPoint() {
        XCTAssertEqual(suggest(10, 20), .pointToPoint)
        XCTAssertEqual(suggest(60, 119.9), .pointToPoint)
    }

    func testShortTripToOrFromAirportIsAirport() {
        XCTAssertEqual(suggest(26, 40, .airport(.iad), dc), .airport)
        XCTAssertEqual(suggest(26, 40, dc, .airport(.dca)), .airport)
        XCTAssertEqual(suggest(30, 45, md, .airport(.bwi)), .airport)
    }

    func testTwoHoursOrMoreIsHourly() {
        XCTAssertEqual(suggest(30, 120), .hourlyCity)      // 15 mph
        XCTAssertEqual(suggest(30, 150), .hourlyCity)      // 12 mph
        XCTAssertEqual(suggest(150, 180), .hourlyHighway)  // 50 mph
    }

    func testTwentyMphExactlyIsHighway() {
        XCTAssertEqual(suggest(40, 120), .hourlyHighway)
        XCTAssertEqual(suggest(39.9, 120), .hourlyCity)
    }

    func testLongAirportTripIsHourly() {
        XCTAssertEqual(suggest(30, 150, .airport(.iad), dc), .hourlyCity)
    }

    func testAverageMph() {
        XCTAssertEqual(PricingEngine.averageMph(miles: 30, minutes: 90), 20, accuracy: 1e-9)
        XCTAssertEqual(PricingEngine.averageMph(miles: 30, minutes: 0), 0)
    }
}

// MARK: - Point-to-point

final class PointToPointTests: XCTestCase {
    func fare(_ miles: Double, _ minutes: Double, from a: TripEndpoint = other, to b: TripEndpoint = other,
              wait: Double = 0, reserved: Bool = false, tolls: Cents = 0) -> FareBreakdown {
        PricingEngine.fare(FareInput(tier: .pointToPoint, miles: miles, minutes: minutes, pickup: a, dropoff: b,
                                     pickupWaitMinutes: wait, reservedWait: reserved, tollsCents: tolls),
                           rateCard: card)
    }

    func testMeteredFare() {
        // $7.50 + 10 × $2.95 + 20 × $0.40 = $45.00
        let f = fare(10, 20)
        XCTAssertEqual(amount(f, .base), 750)
        XCTAssertEqual(amount(f, .distance), 2950)
        XCTAssertEqual(amount(f, .time), 800)
        XCTAssertEqual(f.fareCents, 4500)
        XCTAssertNil(f.minimumApplied)
        XCTAssertNil(amount(f, .minimumAdjustment))
    }

    func testFractionalUnitsRoundHalfUpPerLine() {
        // 3.3 × 295 = 973.5 → 974; 7.25 × 40 = 290
        let f = fare(3.3, 7.25)
        XCTAssertEqual(amount(f, .distance), 974)
        XCTAssertEqual(f.fareCents, 750 + 974 + 290)
    }

    func testTwentyDollarFloor() {
        // 750 + 590 + 200 = 1540 → floor 2000
        let f = fare(2, 5)
        XCTAssertEqual(f.fareCents, 2000)
        XCTAssertEqual(f.minimumApplied, .pointToPointFloor)
        XCTAssertEqual(amount(f, .minimumAdjustment), 460)
    }

    func testZeroAndNegativeInputsClampToFloor() {
        XCTAssertEqual(fare(0, 0).fareCents, 2000)
        XCTAssertEqual(fare(-5, -10).fareCents, 2000)
    }

    func testFreeWaitIsFifteenMinutes() {
        XCTAssertEqual(card.p2pFreeWaitMinutes, 15)
        XCTAssertNil(amount(fare(10, 20, wait: 15), .wait))
        XCTAssertNil(amount(fare(10, 20, wait: 15.9), .wait)) // partial minute not billed
        XCTAssertEqual(amount(fare(10, 20, wait: 16), .wait), 75)
        let f = fare(10, 20, wait: 20)
        XCTAssertEqual(f.chargeableWaitMinutes, 5)
        XCTAssertEqual(f.freeWaitMinutes, 15)
        XCTAssertEqual(amount(f, .wait), 375)
        XCTAssertEqual(f.fareCents, 4500 + 375)
    }

    func testWaitIsAddedOnTopOfFloor() {
        let f = fare(2, 5, wait: 20)
        XCTAssertEqual(f.fareCents, 2000 + 375)
    }

    func testFloatingPointWaitNoise() {
        XCTAssertEqual(fare(10, 20, wait: 15 + 4.9999999999).chargeableWaitMinutes, 5)
    }

    func testReservedWaitExtendsAllowanceForFlatTwentyDollars() {
        let covered = fare(10, 20, wait: 45, reserved: true)
        XCTAssertEqual(amount(covered, .reservedWait), 2000)
        XCTAssertNil(amount(covered, .wait))
        XCTAssertEqual(covered.fareCents, 4500 + 2000)

        let over = fare(10, 20, wait: 50, reserved: true)
        XCTAssertEqual(over.chargeableWaitMinutes, 5)
        XCTAssertEqual(over.fareCents, 4500 + 2000 + 375)
    }

    func testTollsAreSeparateFromFare() {
        let f = fare(10, 20, tolls: 650)
        XCTAssertEqual(f.fareCents, 4500)
        XCTAssertEqual(f.tollsCents, 650)
        XCTAssertEqual(f.subtotalCents, 5150)
        XCTAssertEqual(amount(f, .tolls), 650)
    }

    func testNegativeTollsIgnored() {
        XCTAssertEqual(fare(10, 20, tolls: -100).tollsCents, 0)
    }

    func testLineItemsSumToSubtotal() {
        let f = fare(12.4, 33, wait: 22, reserved: false, tolls: 300)
        XCTAssertEqual(f.lineItems.reduce(0) { $0 + $1.amountCents }, f.subtotalCents)
    }
}

// MARK: - Hourly

final class HourlyTests: XCTestCase {
    func fare(_ tier: PricingTier, miles: Double, minutes: Double, booked: Int? = nil,
              from a: TripEndpoint = other, to b: TripEndpoint = other,
              wait: Double = 0, reserved: Bool = false) -> FareBreakdown {
        PricingEngine.fare(FareInput(tier: tier, miles: miles, minutes: minutes, pickup: a, dropoff: b,
                                     pickupWaitMinutes: wait, reservedWait: reserved, bookedHours: booked),
                           rateCard: card)
    }

    func testCityTwoHourMinimum() {
        let f = fare(.hourlyCity, miles: 10, minutes: 90)
        XCTAssertEqual(f.billedHours, 2)
        XCTAssertEqual(f.fareCents, 12000)
    }

    func testBookedHoursBelowMinimumAreRaisedWithWarning() {
        let f = fare(.hourlyCity, miles: 10, minutes: 60, booked: 1)
        XCTAssertEqual(f.billedHours, 2)
        XCTAssertEqual(f.fareCents, 12000)
        XCTAssertTrue(f.warnings.contains(.bookedHoursRaisedToMinimum(2)))
    }

    func testDerivedHoursRoundUpFromEstimate() {
        let f = fare(.hourlyCity, miles: 30, minutes: 150)
        XCTAssertEqual(f.billedHours, 3)
        XCTAssertEqual(f.fareCents, 18000)
        XCTAssertNil(amount(f, .overtime))
    }

    func testCityIncludedAndExtraMiles() {
        // 2 h includes 40 mi
        XCTAssertEqual(fare(.hourlyCity, miles: 40, minutes: 120, booked: 2).fareCents, 12000)
        let f = fare(.hourlyCity, miles: 55, minutes: 120, booked: 2)
        XCTAssertEqual(amount(f, .extraMiles), 15 * 200)
        XCTAssertEqual(f.fareCents, 15000)
    }

    func testHighwayRateAndIncludedMiles() {
        // 3 h × $90 = $270; includes 150 mi; 20 extra × $2 = $40
        let f = fare(.hourlyHighway, miles: 170, minutes: 180, booked: 3)
        XCTAssertEqual(amount(f, .hourly), 27000)
        XCTAssertEqual(amount(f, .extraMiles), 4000)
        XCTAssertEqual(f.fareCents, 31000)
    }

    func testHighwayTwoHourMinimum() {
        XCTAssertEqual(fare(.hourlyHighway, miles: 50, minutes: 70).fareCents, 18000)
    }

    func testOvertimeBilledPerMinuteAtP2PRate() {
        // Booked 2 h, used 137.5 min → 17.5 × $0.40 = $7.00
        let f = fare(.hourlyCity, miles: 30, minutes: 137.5, booked: 2)
        XCTAssertEqual(amount(f, .overtime), 700)
        XCTAssertEqual(f.fareCents, 12700)
    }

    func testOvertimeAndExtraMilesTogether() {
        let f = fare(.hourlyHighway, miles: 120, minutes: 130, booked: 2)
        XCTAssertEqual(amount(f, .extraMiles), 20 * 200)
        XCTAssertEqual(amount(f, .overtime), 10 * 40)
        XCTAssertEqual(f.fareCents, 18000 + 4000 + 400)
    }

    func testNoWaitOrReservedWaitOnHourly() {
        let f = fare(.hourlyCity, miles: 10, minutes: 120, wait: 60, reserved: true)
        XCTAssertNil(amount(f, .wait))
        XCTAssertNil(amount(f, .reservedWait))
        XCTAssertEqual(f.freeWaitMinutes, 0)
        XCTAssertEqual(f.fareCents, 12000)
        XCTAssertTrue(f.warnings.contains(.reservedWaitNotAvailableOnHourly))
    }

    func testVirginiaMinimumDoesNotAffectHourly() {
        let f = fare(.hourlyCity, miles: 10, minutes: 120, from: va, to: va)
        XCTAssertNil(f.minimumApplied)
        XCTAssertEqual(f.fareCents, 12000)
    }
}

// MARK: - Airport

final class AirportTests: XCTestCase {
    func fare(_ miles: Double, _ minutes: Double, from a: TripEndpoint, to b: TripEndpoint,
              wait: Double = 0, international: Bool = false, reserved: Bool = false, tolls: Cents = 0) -> FareBreakdown {
        PricingEngine.fare(FareInput(tier: .airport, miles: miles, minutes: minutes, pickup: a, dropoff: b,
                                     pickupWaitMinutes: wait, isInternationalFlight: international,
                                     reservedWait: reserved, tollsCents: tolls),
                           rateCard: card)
    }

    func testMeteredFarePlusAccessFee() {
        // IAD → DC, 30 mi / 50 min: 750 + 10800 + 2500 = 14050 ≥ 12500; + 700 access
        let f = fare(30, 50, from: .airport(.iad), to: dc)
        XCTAssertEqual(amount(f, .distance), 10800)
        XCTAssertEqual(amount(f, .time), 2500)
        XCTAssertEqual(amount(f, .airportAccessFee), 700)
        XCTAssertNil(f.minimumApplied)
        XCTAssertEqual(f.fareCents, 14750)
    }

    func testDCMinimumIs125() {
        // 750 + 9360 + 2000 = 12110 → 12500, + 700
        let f = fare(26, 40, from: .airport(.iad), to: dc)
        XCTAssertEqual(f.minimumApplied, .airportDC)
        XCTAssertEqual(amount(f, .minimumAdjustment), 390)
        XCTAssertEqual(f.fareCents, 13200)

        // Either end in DC counts.
        XCTAssertEqual(fare(5, 15, from: dc, to: .airport(.dca)).minimumApplied, .airportDC)
    }

    func testNonDCMinimumIs45() {
        // BWI → MD, 3 mi / 8 min: 750 + 1080 + 400 = 2230 → 4500, + 700
        let f = fare(3, 8, from: .airport(.bwi), to: md)
        XCTAssertEqual(f.minimumApplied, .airportOther)
        XCTAssertEqual(f.fareCents, 5200)
    }

    func testAboveNonDCMinimum() {
        // 750 + 3600 + 1000 = 5350, + 700
        let f = fare(10, 20, from: .airport(.bwi), to: md)
        XCTAssertNil(f.minimumApplied)
        XCTAssertEqual(f.fareCents, 6050)
    }

    func testVirginiaOnlyAirportTripUsesOneHourMinimumWhenHigher() {
        // DCA → Arlington: both ends VA. 3150 < max($45, $60) → $60, + 700
        let f = fare(5, 12, from: .airport(.dca), to: va)
        XCTAssertEqual(f.minimumApplied, .virginiaOneHour)
        XCTAssertEqual(f.fareCents, 6000 + 700)
    }

    func testDomesticFreeWait30ThenSeventyFiveCents() {
        XCTAssertNil(amount(fare(10, 20, from: .airport(.bwi), to: md, wait: 30), .wait))
        let f = fare(10, 20, from: .airport(.bwi), to: md, wait: 40)
        XCTAssertEqual(f.freeWaitMinutes, 30)
        XCTAssertEqual(amount(f, .wait), 10 * 75)
        XCTAssertEqual(f.fareCents, 6050 + 750)
    }

    func testInternationalFreeWait45() {
        XCTAssertNil(amount(fare(10, 20, from: .airport(.bwi), to: md, wait: 40, international: true), .wait))
        let f = fare(10, 20, from: .airport(.bwi), to: md, wait: 50, international: true)
        XCTAssertEqual(f.freeWaitMinutes, 45)
        XCTAssertEqual(amount(f, .wait), 375)
    }

    func testReservedWaitOnAirport() {
        let f = fare(10, 20, from: .airport(.bwi), to: md, wait: 70, reserved: true)
        // allowance 30 + 30 → 10 chargeable
        XCTAssertEqual(amount(f, .reservedWait), 2000)
        XCTAssertEqual(amount(f, .wait), 750)
        XCTAssertEqual(f.fareCents, 6050 + 2000 + 750)
    }

    func testTollsAndParkingAtCost() {
        let f = fare(30, 50, from: .airport(.iad), to: dc, tolls: 600)
        XCTAssertEqual(f.fareCents, 14750)
        XCTAssertEqual(f.tollsCents, 600)
        XCTAssertEqual(f.subtotalCents, 15350)
    }

    func testAirportCodesJurisdictions() {
        XCTAssertEqual(AirportCode.dca.jurisdiction, .virginia)
        XCTAssertEqual(AirportCode.iad.jurisdiction, .virginia)
        XCTAssertEqual(AirportCode.bwi.jurisdiction, .maryland)
    }
}

// MARK: - Virginia 1-hour minimum

final class VirginiaMinimumTests: XCTestCase {
    func p2p(_ a: TripEndpoint, _ b: TripEndpoint) -> FareBreakdown {
        // 750 + 2360 + 600 = 3710
        PricingEngine.fare(FareInput(tier: .pointToPoint, miles: 8, minutes: 15, pickup: a, dropoff: b), rateCard: card)
    }

    func testVirginiaOnlyTripChargedAtLeastOneHourAtCityRate() {
        let f = p2p(va, va)
        XCTAssertEqual(f.minimumApplied, .virginiaOneHour)
        XCTAssertEqual(amount(f, .minimumAdjustment), 6000 - 3710)
        XCTAssertEqual(f.fareCents, 6000)
    }

    func testOnlyWhenBothEndsInVirginia() {
        XCTAssertEqual(p2p(va, dc).fareCents, 3710)
        XCTAssertEqual(p2p(dc, va).fareCents, 3710)
        XCTAssertEqual(p2p(va, md).fareCents, 3710)
    }

    func testVirginiaTripAboveOneHourIsUnchanged() {
        let f = PricingEngine.fare(FareInput(tier: .pointToPoint, miles: 25, minutes: 40, pickup: va, dropoff: va),
                                   rateCard: card)
        XCTAssertNil(f.minimumApplied)
        XCTAssertEqual(f.fareCents, 750 + 7375 + 1600)
    }

    func testVirginiaMinimumFollowsRateCard() {
        var custom = card
        custom.hourlyCity.hourlyRateCents = 7500
        custom.virginiaMinimumHours = 2
        let f = PricingEngine.fare(FareInput(tier: .pointToPoint, miles: 8, minutes: 15, pickup: va, dropoff: va),
                                   rateCard: custom)
        XCTAssertEqual(f.fareCents, 15000)
    }

    func testWaitAddedAfterVirginiaMinimum() {
        let f = PricingEngine.fare(FareInput(tier: .pointToPoint, miles: 8, minutes: 15, pickup: va, dropoff: va,
                                             pickupWaitMinutes: 25), rateCard: card)
        XCTAssertEqual(f.fareCents, 6000 + 10 * 75)
    }
}

// MARK: - No-show

final class NoShowTests: XCTestCase {
    func testEightyPercentOfQuotedFare() {
        XCTAssertEqual(PricingEngine.noShowCents(quotedFareCents: 4500, rateCard: card), 3600)
        XCTAssertEqual(PricingEngine.noShowCents(quotedFareCents: 2014, rateCard: card), 1611) // 1611.2
        XCTAssertEqual(PricingEngine.noShowCents(quotedFareCents: 0, rateCard: card), 0)
        XCTAssertEqual(PricingEngine.noShowCents(quotedFareCents: -100, rateCard: card), 0)
    }

    func testNoShowFareExcludesTolls() {
        let quote = PricingEngine.fare(FareInput(tier: .airport, miles: 30, minutes: 50,
                                                 pickup: .airport(.iad), dropoff: dc, tollsCents: 600), rateCard: card)
        let noShow = PricingEngine.noShowFare(quote: quote, rateCard: card)
        XCTAssertEqual(noShow.fareCents, 11800) // 80% of 14750
        XCTAssertEqual(noShow.tollsCents, 0)
        XCTAssertEqual(noShow.lineItems.count, 1)
        XCTAssertEqual(noShow.lineItems.first?.kind, .noShow)
        XCTAssertTrue(noShow.lineItems.first!.label.contains("80%"))
    }

    func testNoShowPercentFromRateCard() {
        var custom = card
        custom.noShowPercentBps = 5000
        XCTAssertEqual(PricingEngine.noShowCents(quotedFareCents: 4500, rateCard: custom), 2250)
    }
}

// MARK: - Tips

final class TipTests: XCTestCase {
    func testPresetsAreFifteenTwentyTwentyFive() {
        XCTAssertEqual(TipOption.presets, [.percent(15), .percent(20), .percent(25)])
    }

    func testPercentTipsOnFare() {
        XCTAssertEqual(PricingEngine.tipCents(.percent(15), fareCents: 4500), 675)
        XCTAssertEqual(PricingEngine.tipCents(.percent(20), fareCents: 4500), 900)
        XCTAssertEqual(PricingEngine.tipCents(.percent(25), fareCents: 4500), 1125)
    }

    func testTipRoundsHalfUp() {
        XCTAssertEqual(PricingEngine.tipCents(.percent(15), fareCents: 2010), 302) // 301.5
        XCTAssertEqual(PricingEngine.tipCents(.percent(15), fareCents: 2014), 302) // 302.1
    }

    func testCustomAndNone() {
        XCTAssertEqual(PricingEngine.tipCents(.custom(500), fareCents: 4500), 500)
        XCTAssertEqual(PricingEngine.tipCents(.custom(-1), fareCents: 4500), 0)
        XCTAssertEqual(PricingEngine.tipCents(.none, fareCents: 4500), 0)
        XCTAssertEqual(PricingEngine.tipCents(.percent(-10), fareCents: 4500), 0)
    }
}

// MARK: - Card fee gross-up

final class CardFeeTests: XCTestCase {
    func testTapToPayGrossUpUnderCap() {
        // (10000 + 15) / 0.973 = 10292.9 → 10293
        let r = PricingEngine.cardFee(amountCents: 10000, rate: .stripeTapToPay, capBps: 300)
        XCTAssertEqual(r.uncappedGrossCents, 10293)
        XCTAssertEqual(r.feeCents, 293)
        XCTAssertEqual(r.capCents, 300)
        XCTAssertFalse(r.wasCapped)
        XCTAssertEqual(r.grossCents, 10293)
    }

    func testTapToPayCappedOnSmallFare() {
        // (2000 + 15) / 0.973 = 2070.9 → 2071, fee 71 > cap 60
        let r = PricingEngine.cardFee(amountCents: 2000, rate: .stripeTapToPay, capBps: 300)
        XCTAssertEqual(r.uncappedFeeCents, 71)
        XCTAssertEqual(r.feeCents, 60)
        XCTAssertEqual(r.absorbedCents, 11)
        XCTAssertTrue(r.wasCapped)
        XCTAssertEqual(r.grossCents, 2060)
    }

    func testOnlineAlwaysCappedAtThreePercent() {
        // (10000 + 30) / 0.971 = 10329.6 → 10330, fee 330 > 300
        let r = PricingEngine.cardFee(amountCents: 10000, rate: .stripeOnline, capBps: 300)
        XCTAssertEqual(r.uncappedFeeCents, 330)
        XCTAssertEqual(r.feeCents, 300)
        XCTAssertEqual(r.absorbedCents, 30)

        let big = PricingEngine.cardFee(amountCents: 100_000, rate: .stripeOnline, capBps: 300)
        XCTAssertEqual(big.uncappedGrossCents, 103_018) // 100030 / 0.971 = 103017.5 → 103018
        XCTAssertEqual(big.feeCents, 3000)
        XCTAssertEqual(big.absorbedCents, 18)
    }

    func testInstantPayoutDividesAgain() {
        // 10015 / (0.973 × 0.985) = 10449.65 → 10450; fee 450 capped to 300
        let r = PricingEngine.cardFee(amountCents: 10000, rate: .stripeTapToPay, instantPayoutBps: 150, capBps: 300)
        XCTAssertEqual(r.uncappedGrossCents, 10450)
        XCTAssertEqual(r.feeCents, 300)
        XCTAssertEqual(r.absorbedCents, 150)

        // With a looser cap the full gross-up shows.
        let loose = PricingEngine.cardFee(amountCents: 10000, rate: .stripeTapToPay, instantPayoutBps: 150, capBps: 1000)
        XCTAssertEqual(loose.feeCents, 450)
    }

    func testUncappedGrossCoversProcessorCost() {
        // For every amount, gross × (1 − p)(1 − i) − f ≥ amount: the driver nets the full amount.
        for rate in [CardFeeRate.stripeTapToPay, .stripeOnline] {
            for instant in [0, 150] {
                for amountCents in stride(from: 0, through: 50_000, by: 37) {
                    let r = PricingEngine.cardFee(amountCents: amountCents, rate: rate,
                                                  instantPayoutBps: instant, capBps: 10_000)
                    let net = Double(r.uncappedGrossCents) * (1 - Double(rate.percentBps) / 10_000)
                        * (1 - Double(instant) / 10_000) - Double(rate.fixedCents)
                    XCTAssertGreaterThanOrEqual(net + 1e-6, Double(amountCents))
                    // …and is the smallest such whole-cent gross.
                    let less = Double(r.uncappedGrossCents - 1) * (1 - Double(rate.percentBps) / 10_000)
                        * (1 - Double(instant) / 10_000) - Double(rate.fixedCents)
                    XCTAssertLessThan(less, Double(amountCents) + 1e-6)
                }
            }
        }
    }

    func testFeeNeverExceedsThreePercent() {
        for amountCents in stride(from: 0, through: 200_000, by: 113) {
            for rate in [CardFeeRate.stripeTapToPay, .stripeOnline] {
                let r = PricingEngine.cardFee(amountCents: amountCents, rate: rate, instantPayoutBps: 150, capBps: 300)
                XCTAssertLessThanOrEqual(r.feeCents * 10_000, amountCents * 300)
                XCTAssertGreaterThanOrEqual(r.feeCents, 0)
            }
        }
    }

    func testZeroAmountHasNoFee() {
        XCTAssertEqual(PricingEngine.cardFee(amountCents: 0, rate: .stripeTapToPay, capBps: 300).feeCents, 0)
    }

    func testRatesAreConfigurable() {
        XCTAssertEqual(CardFeeRate.stripeTapToPay, CardFeeRate(percentBps: 270, fixedCents: 15))
        XCTAssertEqual(CardFeeRate.stripeOnline, CardFeeRate(percentBps: 290, fixedCents: 30))
        let custom = CardFeeRate(percentBps: 0, fixedCents: 0)
        XCTAssertEqual(PricingEngine.cardFee(amountCents: 10000, rate: custom, capBps: 300).feeCents, 0)
    }
}

// MARK: - Settlement: debit rule, price-in, tip separation

final class SettlementTests: XCTestCase {
    let passThrough = FeeSettings.standard
    let p2pFare = PricingEngine.fare(FareInput(tier: .pointToPoint, miles: 10, minutes: 20), rateCard: card) // 4500
    let airportFare = PricingEngine.fare(FareInput(tier: .airport, miles: 30, minutes: 50,
                                                   pickup: .airport(.iad), dropoff: dc, tollsCents: 600),
                                         rateCard: card) // 14750 + 600 tolls

    func testCreditCardTapToPayUncapped() {
        // (15350 + 15) / 0.973 = 15791.4 → 15792; fee 442 ≤ cap 460
        let c = PricingEngine.settle(fare: airportFare, tip: .none, method: .tapToPay, funding: .credit,
                                     settings: passThrough)
        XCTAssertEqual(c.feeRecoveredCents, 442)
        XCTAssertEqual(c.feeAbsorbedCents, 0)
        XCTAssertEqual(c.totalCents, 15792)
        XCTAssertEqual(amount(c, .cardFee), 442)
        XCTAssertEqual(c.lineItems.last?.label, "Credit card processing fee")
        XCTAssertTrue(c.warnings.isEmpty)
    }

    func testCapIncludesTipInBase() {
        // fare 4500 + tip 900 = 5400; (5415)/0.973 → 5566, fee 166 > cap 162
        let c = PricingEngine.settle(fare: p2pFare, tip: .percent(20), method: .tapToPay, funding: .credit,
                                     settings: passThrough)
        XCTAssertEqual(c.tipCents, 900)
        XCTAssertEqual(c.feeRecoveredCents, 162)
        XCTAssertEqual(c.feeAbsorbedCents, 4)
        XCTAssertTrue(c.warnings.contains(.feeCapped(absorbedCents: 4)))
        XCTAssertEqual(c.totalCents, 4500 + 900 + 162)
    }

    func testPaymentLinkUsesOnlineRate() {
        // (15350 + 30) / 0.971 = 15839.3 → 15840, fee 490 → cap 460
        let c = PricingEngine.settle(fare: airportFare, tip: .none, method: .paymentLink, funding: .credit,
                                     settings: passThrough)
        XCTAssertEqual(c.feeRecoveredCents, 460)
        XCTAssertEqual(c.feeAbsorbedCents, 30)
    }

    func testInstantPayoutSetting() {
        var s = passThrough
        s.instantPayoutEnabled = true
        let c = PricingEngine.settle(fare: airportFare, tip: .none, method: .tapToPay, funding: .credit, settings: s)
        // (15365) / 0.958405 = 16031.8 → fee 682 → capped at 460
        XCTAssertEqual(c.feeRecoveredCents, 460)
        XCTAssertEqual(c.feeAbsorbedCents, 16032 - 15350 - 460)
    }

    func testNoFeeOnDebitOrPrepaid() {
        for funding in [CardFunding.debit, .prepaid] {
            for method in [PaymentMethod.tapToPay, .paymentLink] {
                let c = PricingEngine.settle(fare: airportFare, tip: .percent(20), method: method, funding: funding,
                                             settings: passThrough)
                XCTAssertEqual(c.feeRecoveredCents, 0)
                XCTAssertNil(amount(c, .cardFee))
                XCTAssertTrue(c.warnings.contains(.feeWaivedNonCreditCard(funding)))
                XCTAssertEqual(c.totalCents, 14750 + 600 + 2950)
            }
        }
    }

    func testUnknownFundingShowsFeeWithWarning() {
        let c = PricingEngine.settle(fare: airportFare, tip: .none, method: .tapToPay, funding: .unknown,
                                     settings: passThrough)
        XCTAssertEqual(c.feeRecoveredCents, 442)
        XCTAssertTrue(c.warnings.contains(.feeDependsOnCardFunding))
    }

    func testFeeToggleOffPerTrip() {
        let c = PricingEngine.settle(fare: airportFare, tip: .none, method: .tapToPay, funding: .credit,
                                     passCardFee: false, settings: passThrough)
        XCTAssertEqual(c.feeRecoveredCents, 0)
        XCTAssertTrue(c.warnings.isEmpty)
    }

    func testNoFeeForCashOrACH() {
        for method in [PaymentMethod.cash, .ach] {
            let c = PricingEngine.settle(fare: airportFare, tip: .none, method: method, funding: .unknown,
                                         settings: passThrough)
            XCTAssertEqual(c.feeRecoveredCents, 0)
            XCTAssertEqual(c.discountCents, 0) // discount is a price-in feature
            XCTAssertEqual(c.totalCents, 15350)
        }
    }

    func testPriceInModeHasNoFeeLine() {
        let s = FeeSettings(mode: .priceIn)
        for funding in CardFunding.allCases {
            let c = PricingEngine.settle(fare: airportFare, tip: .percent(20), method: .tapToPay, funding: funding,
                                         settings: s)
            XCTAssertEqual(c.feeRecoveredCents, 0)
            XCTAssertNil(amount(c, .cardFee))
            XCTAssertFalse(c.warnings.contains(.feeDependsOnCardFunding))
            XCTAssertEqual(c.totalCents, 14750 + 600 + 2950)
        }
    }

    func testPriceInCashAndACHDiscount() {
        let s = FeeSettings(mode: .priceIn, cashDiscountBps: 300)
        let cash = PricingEngine.settle(fare: airportFare, tip: .none, method: .cash, settings: s)
        XCTAssertEqual(cash.discountCents, 443) // 3% of 14750 = 442.5 → 443; tolls not discounted
        XCTAssertEqual(amount(cash, .discount), -443)
        XCTAssertTrue(cash.lineItems.contains { $0.label == "Cash discount (3%)" })
        XCTAssertEqual(cash.totalCents, 14750 - 443 + 600)

        let ach = PricingEngine.settle(fare: airportFare, tip: .none, method: .ach, settings: s)
        XCTAssertEqual(ach.discountCents, 443)
        XCTAssertTrue(ach.lineItems.contains { $0.label == "ACH discount (3%)" })

        let card = PricingEngine.settle(fare: airportFare, tip: .none, method: .tapToPay, settings: s)
        XCTAssertEqual(card.discountCents, 0)
    }

    func testPriceInWithoutDiscount() {
        let c = PricingEngine.settle(fare: airportFare, tip: .none, method: .cash, settings: FeeSettings(mode: .priceIn))
        XCTAssertEqual(c.discountCents, 0)
        XCTAssertNil(amount(c, .discount))
    }

    func testTipSeparationAndTipExcludesTolls() {
        let c = PricingEngine.settle(fare: airportFare, tip: .percent(20), method: .tapToPay, funding: .credit,
                                     settings: passThrough)
        XCTAssertEqual(c.netFareCents, 14750)
        XCTAssertEqual(c.tollsCents, 600)
        XCTAssertEqual(c.tipCents, 2950) // 20% of fare, not of fare + tolls
        XCTAssertEqual(amount(c, .tip), 2950)
        XCTAssertEqual(c.totalCents, c.netFareCents + c.tollsCents + c.tipCents + c.feeRecoveredCents)
        XCTAssertEqual(c.lineItems.reduce(0) { $0 + $1.amountCents }, c.totalCents)
    }

    func testNoTipByDefaultInEstimate() {
        let e = PricingEngine.estimate(FareInput(tier: .pointToPoint, miles: 10, minutes: 20),
                                       profile: .cadillacLyriqPreset())
        XCTAssertEqual(e.charge.tipCents, 0)
        XCTAssertNil(amount(e.charge, .tip))
    }

    func testLineItemsSumToTotalEverywhere() {
        let settings: [FeeSettings] = [.standard, FeeSettings(mode: .priceIn, cashDiscountBps: 250)]
        for s in settings {
            for method in PaymentMethod.allCases {
                for funding in CardFunding.allCases {
                    for tip in [TipOption.none, .percent(15), .custom(1234)] {
                        let c = PricingEngine.settle(fare: airportFare, tip: tip, method: method, funding: funding,
                                                     settings: s)
                        XCTAssertEqual(c.lineItems.reduce(0) { $0 + $1.amountCents }, c.totalCents)
                    }
                }
            }
        }
    }
}

// MARK: - Estimate (up-front disclosure)

final class EstimateTests: XCTestCase {
    func testEstimateShowsTotalIncludingFeeUpFront() {
        // 4500: (4515) / 0.973 = 4640.3 → fee 141, cap 135
        let e = PricingEngine.estimate(FareInput(tier: .pointToPoint, miles: 10, minutes: 20),
                                       profile: .cadillacLyriqPreset())
        XCTAssertEqual(e.fare.fareCents, 4500)
        XCTAssertEqual(e.charge.feeRecoveredCents, 135)
        XCTAssertEqual(e.totalCents, 4635)
        XCTAssertTrue(e.charge.warnings.contains(.feeDependsOnCardFunding))
        XCTAssertTrue(e.charge.warnings.contains(.feeCapped(absorbedCents: 6)))
        XCTAssertTrue(e.charge.lineItems.contains { $0.label == ChargeBreakdown.feeLabel })
    }

    func testEstimateWithFeeToggledOff() {
        let e = PricingEngine.estimate(FareInput(tier: .pointToPoint, miles: 10, minutes: 20),
                                       profile: .cadillacLyriqPreset(), passCardFee: false)
        XCTAssertEqual(e.totalCents, 4500)
    }

    func testEstimateInPriceInMode() {
        var profile = DriverProfile.cadillacLyriqPreset()
        profile.feeSettings.mode = .priceIn
        let e = PricingEngine.estimate(FareInput(tier: .pointToPoint, miles: 10, minutes: 20), profile: profile)
        XCTAssertEqual(e.totalCents, 4500)
        XCTAssertTrue(e.charge.warnings.isEmpty)
    }
}

// MARK: - Formatting helpers

final class FormattingTests: XCTestCase {
    func testCurrency() {
        XCTAssertEqual(PricingEngine.format(0), "$0.00")
        XCTAssertEqual(PricingEngine.format(5), "$0.05")
        XCTAssertEqual(PricingEngine.format(2000), "$20.00")
        XCTAssertEqual(PricingEngine.format(123_456), "$1,234.56")
        XCTAssertEqual(PricingEngine.format(100_000_000), "$1,000,000.00")
        XCTAssertEqual(PricingEngine.format(-250), "-$2.50")
    }

    func testPercent() {
        XCTAssertEqual(PricingEngine.formatPercent(300), "3%")
        XCTAssertEqual(PricingEngine.formatPercent(270), "2.7%")
        XCTAssertEqual(PricingEngine.formatPercent(150), "1.5%")
        XCTAssertEqual(PricingEngine.formatPercent(1005), "10.05%")
        XCTAssertEqual(PricingEngine.formatPercent(8000), "80%")
    }

    func testWarningMessages() {
        XCTAssertEqual(PricingWarning.feeCapped(absorbedCents: 30).message,
                       "Processing fee capped at 3% of fare + tip. You absorb $0.30.")
        XCTAssertFalse(PricingWarning.feeDependsOnCardFunding.message.isEmpty)
    }
}
