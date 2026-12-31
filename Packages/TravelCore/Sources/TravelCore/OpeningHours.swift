import Foundation

/// Whether a place is open at a certain time.
public enum Opening: Hashable, Sendable {
    /// `until` is nil when the closing time is not stated.
    case open(until: Date?)
    case closed
    case unknown
    case always

    public var isOpen: Bool {
        switch self {
        case .open, .always: true
        case .closed, .unknown: false
        }
    }
}

/// Reads opening hours as written in OpenStreetMap, such as "Mo-Fr 08:00-18:00; Sa 10:00-15:00; Jun-Aug Su 11:00-16:00".
/// What it does not understand gives `unknown` rather than a guess.
public struct OpeningHours: Sendable {
    private struct Day: Comparable {
        var month: Int, day: Int
        static func < (a: Day, b: Day) -> Bool { (a.month, a.day) < (b.month, b.day) }
    }

    private struct Rule {
        /// Empty means all year.
        var dates: [(first: Day, last: Day)] = []
        /// 0 is Monday. nil means every day.
        var weekdays: Set<Int>?
        var onHolidays = false
        /// Minutes after midnight. Past 1440 when the place closes after midnight. nil when no times are stated.
        var times: [(from: Int, to: Int?)]?
        /// Adds to the rule before instead of replacing it.
        var adds = false
        var isSingleDay: Bool { !dates.isEmpty && dates.allSatisfy { $0.first == $0.last } }
    }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let weekdays = ["mo", "tu", "we", "th", "fr", "sa", "su"]

    /// nil when the text could not be read.
    private var rules: [Rule]?
    private var isAlways = false

    public init(_ text: String) {
        let text = Self.withoutComments(text).lowercased()
        isAlways = text.trimmingCharacters(in: .whitespaces) == "24/7"
        guard !isAlways else { return }
        var rules: [Rule] = []
        for part in text.split(separator: ";") {
            for (index, piece) in Self.additions(in: Self.tokens(part)).enumerated() where !piece.isEmpty {
                guard var rule = Self.rule(piece) else { return }
                if index > 0 {
                    rule.adds = true
                    if rule.dates.isEmpty { rule.dates = rules.last?.dates ?? [] }
                }
                rules.append(rule)
            }
        }
        if !rules.isEmpty { self.rules = rules }
    }

    /// - Parameter margin: A place that closes sooner than this, in seconds, counts as closed.
    public func state(at date: Date, margin: TimeInterval = 0, calendar: Calendar = .current) -> Opening {
        if isAlways { return .always }
        let midnight = calendar.startOfDay(for: date)
        // The usual hours say nothing sure about a holiday. On an eve places close early or stay closed, but do not open when they usually are closed.
        let isEve = SwedishHolidays.isEve(midnight, calendar: calendar)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: midnight), let (today, isSure) = times(on: midnight, calendar), isSure || isEve else { return .unknown }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0), needed = Int(margin / 60)
        // Early in the morning a place may still be open since the evening before.
        let before = times(on: yesterday, calendar).flatMap { $0.isSure ? $0.times : nil } ?? []
        let late = before.compactMap { time in time.to.map { (from: time.from - 1440, to: Optional($0 - 1440)) } }
        for time in today + late where time.from <= minute {
            guard let end = time.to else { return isSure ? .open(until: nil) : .unknown }
            if minute + needed <= end, minute < end { return isSure ? .open(until: calendar.date(byAdding: .minute, value: end, to: midnight)) : .unknown }
        }
        return .closed
    }

    /// Opening times on a day. Empty when closed, nil when not known. Not sure when they are the usual ones on a holiday or an eve.
    private func times(on day: Date, _ calendar: Calendar) -> (times: [(from: Int, to: Int?)], isSure: Bool)? {
        guard let rules else { return nil }
        let parts = calendar.dateComponents([.month, .day, .weekday], from: day)
        let date = Day(month: parts.month ?? 1, day: parts.day ?? 1), weekday = ((parts.weekday ?? 1) + 5) % 7
        let isHoliday = SwedishHolidays.isHoliday(day, calendar: calendar)
        // Few keep their usual hours then, and few write down what they do instead.
        var isSure = !(isHoliday || SwedishHolidays.isEve(day, calendar: calendar))
        var result: [(from: Int, to: Int?)]? = []
        for rule in rules {
            if !rule.dates.isEmpty {
                guard rule.dates.contains(where: { $0.first <= $0.last ? $0.first <= date && date <= $0.last : date >= $0.first || date <= $0.last }) else { continue }
            }
            let isForHoliday = isHoliday && rule.onHolidays
            guard isForHoliday || rule.weekdays?.contains(weekday) ?? !rule.onHolidays else { continue }
            if isForHoliday || rule.isSingleDay { isSure = true }
            if rule.adds, let times = rule.times, let before = result { result = before + times } else { result = rule.times }
        }
        return result.map { ($0, isSure) }
    }

    // MARK: Reading

    private static func withoutComments(_ text: String) -> String {
        text.split(separator: "\"", omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 0 }.map(\.element).joined()
    }

    /// Words, numbers and single signs: "Mo-Fr 08:00" gives mo - fr 08 : 00.
    private static func tokens(_ text: Substring) -> [Substring] {
        var result: [Substring] = []
        var rest = text
        while let first = rest.first {
            if first.isWhitespace { rest.removeFirst(); continue }
            let word = first.isLetter ? rest.prefix(while: \.isLetter) : first.isNumber ? rest.prefix(while: \.isNumber) : rest.prefix(1)
            result.append(word)
            rest = rest[word.endIndex...]
        }
        return result
    }

    /// "Mo-Th 11:00-20:00, Fr 11:00-03:00" is two rules although there is only a comma between them.
    private static func additions(in tokens: [Substring]) -> [[Substring]] {
        var result: [[Substring]] = [[]]
        var hasTimes = false
        for (i, token) in tokens.enumerated() {
            if token == ",", hasTimes, i + 1 < tokens.count, tokens[i + 1].first?.isLetter == true {
                result.append([]); hasTimes = false
                continue
            }
            if token == ":", i > 0, tokens[i - 1].first?.isNumber == true { hasTimes = true }
            result[result.count - 1].append(token)
        }
        return result
    }

    private static func rule(_ tokens: [Substring]) -> Rule? {
        var rule = Rule()
        var i = 0
        func peek(_ offset: Int = 0) -> Substring? { i + offset < tokens.count ? tokens[i + offset] : nil }
        func number(_ offset: Int = 0) -> Int? { peek(offset).flatMap { Int($0) } }
        /// A day of the month, not the hour of a time.
        func dayOfMonth(_ offset: Int = 0) -> Int? { peek(offset + 1) == ":" && number(offset + 2) != nil ? nil : number(offset).flatMap { (1...31).contains($0) ? $0 : nil } }

        while let month = peek().flatMap({ months.firstIndex(of: String($0)) }).map({ $0 + 1 }) {
            i += 1
            var days: [(Day, Day)] = []
            func readRange(from first: Int?) {
                let start = Day(month: month, day: first ?? 1)
                if peek() == "-", let last = peek(1).flatMap({ months.firstIndex(of: String($0)) }) {
                    i += 2
                    let day = dayOfMonth()
                    if day != nil { i += 1 }
                    days.append((start, Day(month: last + 1, day: day ?? 31)))
                } else if first != nil, peek() == "-", let last = dayOfMonth(1) {
                    i += 2
                    days.append((start, Day(month: month, day: last)))
                } else {
                    days.append((start, Day(month: month, day: first ?? 31)))
                }
            }
            let first = dayOfMonth()
            if first != nil { i += 1 }
            readRange(from: first)
            while first != nil, peek() == ",", let next = dayOfMonth(1) { i += 2; readRange(from: next) }
            rule.dates += days
            if peek() == ",", peek(1).map({ months.contains(String($0)) }) == true { i += 1 }
        }
        if peek() == ":" { i += 1 }

        while let word = peek() {
            if word == "ph" { rule.onHolidays = true; i += 1 }
            else if word == "sh" { return nil }
            else if let from = weekdays.firstIndex(of: String(word)) {
                i += 1
                var to = from
                if peek() == "-", let last = peek(1).flatMap({ weekdays.firstIndex(of: String($0)) }) { to = last; i += 2 }
                if peek() == "[" { return nil }  // the first Sunday of the month and the like
                var day = from
                rule.weekdays = (rule.weekdays ?? []).union([from])
                while day != to { day = (day + 1) % 7; rule.weekdays?.insert(day) }
            } else { break }
            if peek() == ",", peek(1)?.first?.isLetter == true { i += 1 }
        }
        if peek() == ":" { i += 1 }

        guard let word = peek() else { return rule.dates.isEmpty && rule.weekdays == nil && !rule.onHolidays ? nil : rule }
        if word == "off" || word == "closed" { rule.times = []; return i + 1 == tokens.count ? rule : nil }
        if word == "open", i + 1 == tokens.count { return rule }

        func time() -> Int? {
            guard let hour = number(), hour <= 48, peek(1) == ":" || peek(1) == ".", let minute = number(2), minute < 60 else { return nil }
            i += 3
            return hour * 60 + minute
        }
        var times: [(from: Int, to: Int?)] = []
        while i < tokens.count {
            guard let from = time() else { return nil }
            var to: Int?
            if peek() == "-" || peek() == "–" {
                i += 1
                guard let end = time() else { return nil }
                to = end <= from ? end + 1440 : end
            } else if peek() != "+" { return nil }
            if peek() == "+" { to = nil; i += 1 }
            times.append((from, to))
            if peek() == "," { i += 1 } else if i < tokens.count { return nil }
        }
        rule.times = times
        return rule
    }
}

/// Days when shops and restaurants seldom keep their usual hours.
enum SwedishHolidays {
    static func isHoliday(_ date: Date, calendar: Calendar) -> Bool {
        let p = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        guard let year = p.year, let month = p.month, let day = p.day else { return false }
        if [(1, 1), (1, 6), (5, 1), (6, 6), (12, 25), (12, 26)].contains(where: { $0 == (month, day) }) { return true }
        // Midsummer Day and All Saints' Day are Saturdays.
        if p.weekday == 7, (month == 6 && (20...26).contains(day)) || (month == 10 && day == 31) || (month == 11 && day <= 6) { return true }
        // Good Friday, Easter Day, Easter Monday, Ascension Day and Whit Sunday.
        return daysAfterEaster(date, year: year, calendar: calendar).map { [-2, 0, 1, 39, 49].contains($0) } ?? false
    }

    static func isEve(_ date: Date, calendar: Calendar) -> Bool {
        let p = calendar.dateComponents([.month, .day, .weekday], from: date)
        return (p.month == 12 && (p.day == 24 || p.day == 31)) || (p.month == 6 && p.weekday == 6 && (19...25).contains(p.day ?? 0))
    }

    private static func daysAfterEaster(_ date: Date, year: Int, calendar: Calendar) -> Int? {
        let a = year % 19, b = year / 100, c = year % 100
        let h = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30
        let l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7
        let m = (a + 11 * h + 22 * l) / 451, n = h + l - 7 * m + 114
        return calendar.date(from: DateComponents(year: year, month: n / 31, day: n % 31 + 1))
            .flatMap { calendar.dateComponents([.day], from: $0, to: calendar.startOfDay(for: date)).day }
    }
}
