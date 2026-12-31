import Foundation
import Testing
@testable import TravelCore

struct OpeningHoursTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        return calendar
    }()

    private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0, year: Int = 2026) -> Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func state(_ text: String, _ date: Date, margin: TimeInterval = 0) -> Opening {
        OpeningHours(text).state(at: date, margin: margin, calendar: Self.calendar)
    }

    // 30 December 2026 is a Wednesday.
    @Test func ordinaryWeek() {
        let hours = "Mo-Fr 08:00-18:00; Sa,Su 10:00-15:00"
        #expect(state(hours, date(12, 30, 12)) == .open(until: date(12, 30, 18)))
        #expect(state(hours, date(12, 30, 7, 59)) == .closed)
        #expect(state(hours, date(12, 30, 18)) == .closed)
        #expect(state(hours, date(11, 29, 14)) == .open(until: date(11, 29, 15)))
        #expect(state("10:00-20:00", date(12, 30, 12)) == .open(until: date(12, 30, 20)))
        #expect(state("24/7", date(12, 25, 3)) == .always)
    }

    @Test func closingSoonCountsAsClosed() {
        #expect(state("Mo-Su 10:00-18:00", date(12, 30, 17, 40), margin: 1_800) == .closed)
        #expect(state("Mo-Su 10:00-18:00", date(12, 30, 17, 30), margin: 1_800).isOpen)
    }

    @Test func laterRulesReplaceEarlierAndCommasAdd() {
        #expect(state("Mo-Su 10:00-18:00; We off", date(12, 30, 12)) == .closed)
        #expect(state("Mo-Th 11:00-20:00, Fr 11:00-03:00", date(12, 30, 19)) == .open(until: date(12, 30, 20)))
        #expect(state("Tu-Fr 11:00-14:00, We-Sa 17:00-22:00", date(12, 30, 12)).isOpen)
        #expect(state("Tu-Fr 11:00-14:00, We-Sa 17:00-22:00", date(12, 30, 18)).isOpen)
        #expect(state("Tu-Fr 11:00-14:00,17:00-22:00", date(12, 30, 15)) == .closed)
        #expect(state("Mo-Fr 07:00-18:00;Sa 07:00-15:00", date(12, 30, 17)).isOpen)
        #expect(state("Mo closed; Tu-Su 11:00-21:00", date(12, 28, 12)) == .closed)
    }

    @Test func openPastMidnight() {
        #expect(state("Mo-Su 16:00-01:00", date(12, 30, 0, 30)) == .open(until: date(12, 30, 1)))
        #expect(state("Mo-Su 16:00-01:00", date(12, 30, 2)) == .closed)
        #expect(state("Mo-Su 16:00-01:00", date(12, 29, 23)) == .open(until: date(12, 30, 1)))
        #expect(state("Tu 18:00-02:00", date(12, 30, 1)).isOpen)
        #expect(state("Fr 16:00+", date(12, 4, 20)) == .open(until: nil))
    }

    @Test func seasons() {
        #expect(state("Jun-Aug 11:00-21:00", date(12, 30, 12)) == .closed)
        #expect(state("Jun-Aug 11:00-21:00", date(7, 15, 12)).isOpen)
        #expect(state("Jun-Aug: Mo-Su 10:00-22:00", date(7, 15, 12)).isOpen)
        #expect(state("Jun 11 - Jun 30 : Mo-Su 11:00-17:00; Jul 01 - Aug 14 : Mo-Su 10:00-18:00", date(7, 1, 10, 30)).isOpen)
        #expect(state("May-Jun Sa-Su 11:00-16:00; Jul 04-Aug 16 Mo-Su 11:00-17:00; Aug 17-Oct 18 Sa-Su 11:00-17:00", date(8, 16, 12)).isOpen)
        #expect(state("Oct-Mar We 10:00-16:00", date(1, 14, 12)).isOpen)
        #expect(state("Oct-Mar We 10:00-16:00", date(7, 15, 12)) == .closed)
        #expect(state("Jun-Aug", date(7, 15, 12)) == .unknown, "open, but no times")
        #expect(state("Jun-Aug", date(12, 30, 12)) == .closed)
    }

    @Test func holidaysAreOnlyKnownWhenStated() {
        #expect(state("Mo-Su 10:00-18:00", date(12, 25, 12)) == .unknown)
        #expect(state("Mo-Su 10:00-18:00", date(12, 31, 12)) == .unknown)
        #expect(state("Mo-Su 10:00-18:00; PH off", date(12, 25, 12)) == .closed)
        #expect(state("Mo-Su,PH 10:00-18:00", date(12, 25, 12)).isOpen)
        #expect(state("Mo-Su 10:00-18:00; Dec 24 off", date(12, 24, 12)) == .closed)
        #expect(state("Mo-Fr 10:00-18:00; PH off", date(12, 30, 12)).isOpen, "says nothing about ordinary days")
        #expect(state("PH 10:00-12:00", date(12, 30, 11)) == .closed)
    }

    @Test func anEveNeverOpensWhatIsUsuallyClosed() {
        // New Year's Eve 2026 is a Thursday.
        #expect(state("Mo-Th 12:00-15:00", date(12, 31, 7, 26)) == .closed)
        #expect(state("Mo-Th 12:00-15:00", date(12, 31, 13)) == .unknown)
        #expect(state("Mo-Th 12:00-15:00", date(12, 31, 14, 45), margin: 1_800) == .closed)
        #expect(state("Mo-We 12:00-15:00", date(12, 31, 13)) == .closed)
        #expect(state("Jun-Aug 11:00-21:00", date(12, 24, 12)) == .closed)
        #expect(state("Th 16:00+", date(12, 31, 18)) == .unknown)
        #expect(state("Mo-Th 12:00-15:00; Dec 31 10:00-12:00", date(12, 31, 11)).isOpen, "stated for the day")
        #expect(state("Mo-Fr 12:00-15:00", date(12, 25, 7)) == .unknown, "a holiday may have other hours")
        #expect(state("sunrise-sunset", date(12, 31, 7)) == .unknown)
    }

    @Test func whatIsNotUnderstoodIsUnknown() {
        for text in ["", "Helger, sommartid.", "\"Sorry, we are closed\"", "sunrise-sunset", "Mo[1] 10:00-12:00", "week 1-10 Mo 10:00-12:00", "SH Mo 10:00-12:00", "Mo-Fr", "10-18", "Mo 25:99-30:00"] {
            #expect(state(text, date(12, 30, 11)) == .unknown, "\(text)")
        }
        #expect(state("Mo-Fr 10:00-16:00 \"ring först\"", date(12, 30, 11)).isOpen)
    }

    @Test func movableHolidays() {
        // Easter Day 28 March 2027 and 5 April 2026.
        for day in [date(4, 3, 12), date(4, 6, 12), date(5, 14, 12), date(5, 24, 12), date(6, 20, 12), date(10, 31, 12), date(3, 26, 12, year: 2027)] {
            #expect(SwedishHolidays.isHoliday(day, calendar: Self.calendar), "\(day)")
        }
        #expect(SwedishHolidays.isEve(date(6, 19, 12), calendar: Self.calendar))
        #expect(!SwedishHolidays.isHoliday(date(4, 7, 12), calendar: Self.calendar))
        #expect(!SwedishHolidays.isHoliday(date(12, 30, 12), calendar: Self.calendar))
    }
}
