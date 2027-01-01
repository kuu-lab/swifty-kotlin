#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeCalendarTimeZoneStateTests {
    private enum Step {
        case set(Int, Int)
        case add(Int, Int)
        case setMillis(Int)
        case zone(String)
        case readMillis
        case readField(Int)
    }

    private let utc = Step.zone("UTC")
    private let tokyo = Step.zone("Asia/Tokyo")
    private let negative = Step.zone("GMT-05:30")
    private let losAngeles = Step.zone("America/Los_Angeles")

    private func check(_ cases: [(String, [Step], [Int])]) {
        let previousLocale = __kk_locale_get_default()
        __kk_locale_set_default(__kk_locale_for_language_tag(runtimeMakeStringRaw("en-US")))
        defer { __kk_locale_set_default(previousLocale) }
        let initialZone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw("UTC"))
        for (name, steps, expected) in cases {
            let calendar = __kk_calendar_create_fields(initialZone, 2024, 5, 15, 13, 27, 42)
            var actual: [Int] = []
            for step in steps {
                switch step {
                case let .set(field, value):
                    __kk_calendar_set_field(calendar, field, value)
                case let .add(field, amount):
                    __kk_calendar_add_field(calendar, field, amount)
                case let .setMillis(value):
                    __kk_calendar_set_time_in_millis(calendar, value)
                case let .zone(identifier):
                    let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw(identifier))
                    __kk_calendar_set_time_zone(calendar, zone)
                    let selected = __kk_calendar_get_time_zone(calendar)
                    #expect(runtimeStringFromRaw(__kk_time_zone_get_id(selected)) == identifier, "\(name)")
                case .readMillis:
                    actual.append(__kk_calendar_get_time_in_millis(calendar))
                case let .readField(field):
                    actual.append(__kk_calendar_get_field(calendar, field))
                }
            }
            actual.append(__kk_calendar_get_time_in_millis(calendar))
            actual += (0 ... 16).map { __kk_calendar_get_field(calendar, $0) }
            #expect(actual == expected, "\(name)")
        }
    }

    @Test func pendingDateSelectionDistinguishesTimeAndFieldReads() {
        check([
            ("pending-doy-month", [.set(6, 60), tokyo, .set(2, 8)],
             [1709180862000, 1, 2024, 1, 9, 5, 29, 60, 5, 5, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("pending-zone-time-month", [.set(6, 60), tokyo, .readMillis, .set(2, 8)],
             [1709180862000, 1727584062000, 1, 2024, 8, 40, 5, 29, 273, 1, 5, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("pending-time-zone-month", [.set(6, 60), .readMillis, tokyo, .set(2, 8)],
             [1709213262000, 1709180862000, 1, 2024, 1, 9, 5, 29, 60, 5, 5, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("pending-doy-year", [.set(6, 61), tokyo, .set(1, 2025)],
             [1740889662000, 1, 2025, 2, 10, 2, 2, 61, 1, 1, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("resolved-zone-read", [tokyo, .readMillis, .readField(11)],
             [1718458062000, 22, 1718458062000, 1, 2024, 5, 24, 3, 15, 167, 7, 3, 1, 10, 22, 27, 42, 0, 32400000, 0]),
            ("resolved-zone-month", [tokyo, .set(2, 8)],
             [1726374462000, 1, 2024, 8, 38, 3, 15, 259, 1, 3, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("resolved-zone-time-month", [tokyo, .readMillis, .set(2, 8)],
             [1718458062000, 1726374462000, 1, 2024, 8, 38, 3, 15, 259, 1, 3, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("resolved-zone-field-month", [tokyo, .readField(11), .set(2, 8)],
             [22, 1726406862000, 1, 2024, 8, 38, 3, 15, 259, 1, 3, 1, 10, 22, 27, 42, 0, 32400000, 0]),
            ("pending-field-zone-month", [.set(6, 60), .readField(5), tokyo, .set(2, 8)],
             [29, 1727584062000, 1, 2024, 8, 40, 5, 29, 273, 1, 5, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("pending-zone-field-month", [.set(6, 60), tokyo, .readField(5), .set(2, 8)],
             [29, 1727584062000, 1, 2024, 8, 40, 5, 29, 273, 1, 5, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("pending-time-zone-time-month", [.set(6, 60), .readMillis, tokyo, .readMillis, .set(2, 8)],
             [1709213262000, 1709213262000, 1709180862000, 1, 2024, 1, 9, 5, 29, 60, 5, 5, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("pending-time-zone-field-month", [.set(6, 60), .readMillis, tokyo, .readField(11), .set(2, 8)],
             [1709213262000, 22, 1727616462000, 1, 2024, 8, 40, 5, 29, 273, 1, 5, 1, 10, 22, 27, 42, 0, 32400000, 0]),
        ])
    }

    @Test func zoneChangesRetainWeekAndClockFieldsUntilCompleted() {
        check([
            ("same-zone-week", [.set(3, 8), .set(7, 4), .readMillis, utc, .set(2, 8)],
             [1708522062000, 1708522062000, 1, 2024, 1, 8, 4, 21, 52, 4, 3, 1, 1, 13, 27, 42, 0, 0, 0]),
            ("week-through-switches", [.set(3, 8), .set(7, 4), tokyo, negative, .set(1, 2025)],
             [1739991462000, 1, 2025, 1, 8, 4, 19, 50, 4, 3, 1, 1, 13, 27, 42, 0, -19800000, 0]),
            ("week-month-switch", [.set(4, 3), .set(7, 6), tokyo, .set(2, 8)],
             [1726806462000, 1, 2024, 8, 38, 3, 20, 264, 6, 3, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("ordinal-switch", [.set(8, 2), .set(7, 4), negative, .set(2, 8)],
             [1726081062000, 1, 2024, 8, 37, 2, 11, 255, 4, 2, 1, 1, 13, 27, 42, 0, -19800000, 0]),
            ("week-rollover", [.set(3, 54), .set(7, 2), .readMillis, tokyo, .set(1, 2025)],
             [1736170062000, 1736137662000, 1, 2025, 0, 2, 2, 6, 6, 2, 1, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("day-of-year-rollover", [.set(6, 400), .readMillis, tokyo, .set(2, 8)],
             [1738589262000, 1738556862000, 1, 2025, 1, 6, 2, 3, 34, 2, 1, 1, 1, 13, 27, 42, 0, 32400000, 0]),
            ("civil-clock-through-switches", [.set(5, 20), .set(11, 5), tokyo, tokyo, negative, .set(12, 31)],
             [1718881302000, 1, 2024, 5, 25, 4, 20, 172, 5, 3, 0, 5, 5, 31, 42, 0, -19800000, 0]),
            ("pending-hour-selection", [.set(11, 5), tokyo, .set(9, 0)],
             [1718382462000, 1, 2024, 5, 24, 3, 15, 167, 7, 3, 0, 1, 1, 27, 42, 0, 32400000, 0]),
            ("resolved-hour-selection", [.set(11, 5), .readMillis, tokyo, .set(10, 7)],
             [1718429262000, 1718404062000, 1, 2024, 5, 24, 3, 15, 167, 7, 3, 0, 7, 7, 27, 42, 0, 32400000, 0]),
            ("zone-time-zone-day", [tokyo, .readMillis, negative, .set(5, 20)],
             [1718458062000, 1718909862000, 1, 2024, 5, 25, 4, 20, 172, 5, 3, 1, 1, 13, 27, 42, 0, -19800000, 0]),
            ("zone-field-zone-day", [tokyo, .readField(5), negative, .set(5, 20)],
             [15, 1718942262000, 1, 2024, 5, 25, 4, 20, 172, 5, 3, 1, 10, 22, 27, 42, 0, -19800000, 0]),
        ])
    }

    @Test func resolvedInstantsRespectDateAndOffsetBoundaries() {
        check([
            ("previous-day-before-read", [.setMillis(1718416032321), negative, .readMillis, .set(12, 9)],
             [1718416032321, 1718433552321, 1, 2024, 5, 24, 3, 15, 167, 7, 3, 0, 1, 1, 9, 12, 321, -19800000, 0]),
            ("previous-day-after-read", [.setMillis(1718416032321), negative, .readField(5), .set(12, 9)],
             [14, 1718415552321, 1, 2024, 5, 24, 3, 14, 166, 6, 2, 1, 8, 20, 9, 12, 321, -19800000, 0]),
            ("next-year-after-read", [.setMillis(1735676862123), tokyo, .readField(1), .set(2, 8)],
             [2025, 1756672062123, 1, 2025, 8, 36, 1, 1, 244, 2, 1, 0, 5, 5, 27, 42, 123, 32400000, 0]),
            ("offset-before", [.setMillis(1710063042000), losAngeles, .readMillis, .readField(11)],
             [1710063042000, 1, 1710063042000, 1, 2024, 2, 11, 3, 10, 70, 1, 2, 0, 1, 1, 30, 42, 0, -28800000, 0]),
            ("offset-after", [.setMillis(1710066642000), losAngeles, .readMillis, .readField(11)],
             [1710066642000, 3, 1710066642000, 1, 2024, 2, 11, 3, 10, 70, 1, 2, 0, 3, 3, 30, 42, 0, -28800000, 3600000]),
            ("pending-across-offset", [.setMillis(1710063042000), .set(5, 15), losAngeles, .set(12, 5)],
             [1710518742000, 1, 2024, 2, 11, 3, 15, 75, 6, 3, 0, 9, 9, 5, 42, 0, -28800000, 3600000]),
            ("add-refreshes-week", [tokyo, .add(5, 1), .readMillis, negative, .set(3, 8)],
             [1718544462000, 1708315062000, 1, 2024, 1, 8, 4, 18, 49, 1, 3, 1, 10, 22, 27, 42, 0, -19800000, 0]),
            ("reset-zone", [.set(6, 60), tokyo, .setMillis(1718416032321), negative, .set(2, 8)],
             [1726417032321, 1, 2024, 8, 38, 3, 15, 259, 1, 3, 0, 10, 10, 47, 12, 321, -19800000, 0]),
        ])
    }
}
#endif

#if canImport(Testing)

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeDateTimeZoneIdentifierTests {
    @Test
    func customGMTIdentifiersFollowJavaGrammar() {
        // Fixed stock Kotlin/JDK custom-ID normalization and offset examples.
        let cases: [(String, String, Int)] = [
            ("GMT+9", "GMT+09:00", 32_400_000),
            ("GMT+09", "GMT+09:00", 32_400_000),
            ("GMT+0900", "GMT+09:00", 32_400_000),
            ("GMT+9:03", "GMT+09:03", 32_580_000),
            ("GMT-03:30", "GMT-03:30", -12_600_000),
            ("GMT+001", "GMT+00:01", 60_000),
            ("GMT+123", "GMT+01:23", 4_980_000),
            ("GMT+0123", "GMT+01:23", 4_980_000),
            ("GMT-0000", "GMT-00:00", 0),
            ("GMT+18:00", "GMT+18:00", 64_800_000),
            ("GMT-18:00", "GMT-18:00", -64_800_000),
            ("GMT+1:2", "GMT", 0),
            ("GMT+9:60", "GMT", 0),
            ("GMT+00000", "GMT", 0),
            ("GMT+24:00", "GMT", 0),
            ("gmt+9", "GMT", 0),
            ("UTC+09:00", "GMT", 0),
            ("GMT+０９", "GMT", 0),
            ("Bad/Zone", "GMT", 0),
            ("UTC", "UTC", 0),
        ]
        for (input, expectedID, offset) in cases {
            let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw(input))
            #expect(runtimeStringFromRaw(__kk_time_zone_get_id(zone)) == expectedID)
            #expect(__kk_time_zone_get_raw_offset(zone) == offset)
            #expect(__kk_time_zone_get_offset(zone, 0) == offset)
            #expect(__kk_time_zone_get_offset(zone, 1_782_864_000_000) == offset)
        }
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeDateTimeZoneOffsetTests {
    @Test
    func timeZoneRawOffsetUsesCurrentStandardOffset() throws {
        for identifier in ["UTC", "Asia/Almaty", "Asia/Qostanay", "Africa/Casablanca", "Asia/Amman", "America/New_York"] {
            let native = try #require(TimeZone(identifier: identifier))
            let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw(identifier))
            let now = Date()
            let standard = native.secondsFromGMT(for: now) * 1_000
                - Int(native.daylightSavingTimeOffset(for: now) * 1_000)
            #expect(__kk_time_zone_get_raw_offset(zone) == standard)
        }
    }

    @Test
    func calendarOffsetFieldsUseTheCalendarDate() {
        // Fixed historical Java Calendar oracle: Almaty changed its standard
        // offset from GMT+6 to GMT+5 in 2024; Morocco's Ramadan DST and New
        // York's summer saving must not be inferred from January/July 2020.
        let cases: [(String, Int, Int, Int)] = [
            ("Asia/Almaty", 1_579_046_400_000, 21_600_000, 0),
            ("Asia/Almaty", 1_740_787_200_000, 18_000_000, 0),
            ("Africa/Casablanca", 1_579_046_400_000, 0, 3_600_000),
            ("Africa/Casablanca", 1_588_550_400_000, 0, 0),
            ("America/New_York", 1_579_046_400_000, -18_000_000, 0),
            ("America/New_York", 1_594_771_200_000, -18_000_000, 3_600_000),
            ("Australia/Lord_Howe", 1_579_046_400_000, 37_800_000, 1_800_000),
            ("Australia/Lord_Howe", 1_594_771_200_000, 37_800_000, 0),
        ]
        for (identifier, millis, standard, daylight) in cases {
            let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw(identifier))
            let calendar = __kk_calendar_create(zone)
            __kk_calendar_set_time_in_millis(calendar, millis)
            #expect(__kk_calendar_get_field(calendar, 15) == standard)
            #expect(__kk_calendar_get_field(calendar, 16) == daylight)
            #expect(__kk_time_zone_get_offset(zone, millis) == standard + daylight)
        }
    }
}
#endif
