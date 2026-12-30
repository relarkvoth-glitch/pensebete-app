import Foundation

/// Once a month, on one day or during a period such as "from the 30th to the 2nd".
struct Monthly: Codable, Equatable {
    var from: Int, to: Int, hour = 9, minute = 0

    private func day(_ n: Int, _ month: Date, _ c: Calendar) -> Date {
        let last = c.range(of: .day, in: .month, for: month)!.count
        return c.date(byAdding: .day, value: min(n, last) - 1, to: month)!
    }
    private func start(_ ref: Date, _ offset: Int, _ c: Calendar) -> Date {
        let first = c.date(from: c.dateComponents([.year, .month], from: ref))!
        return c.date(bySettingHour: hour, minute: minute, second: 0, of: day(from, c.date(byAdding: .month, value: offset, to: first)!, c))!
    }
    /// The last day of the period that begins at `s`, at the same time of day.
    func end(_ s: Date, _ c: Calendar = .current) -> Date {
        let first = c.date(from: c.dateComponents([.year, .month], from: s))!
        return c.date(bySettingHour: hour, minute: minute, second: 0, of: day(to, to < from ? c.date(byAdding: .month, value: 1, to: first)! : first, c))!
    }
    /// The beginning of the period that `d` belongs to.
    func period(of d: Date, _ c: Calendar = .current) -> Date { [1, 0, -1].map { start(d, $0, c) }.first { c.startOfDay(for: $0) <= d } ?? start(d, 0, c) }
    func next(after d: Date, _ c: Calendar = .current) -> Date { let p = period(of: d, c); return (0...3).map { start(p, $0, c) }.first { $0 > p }! }
    /// The first reminder from now on. Inside the period, that is today.
    func first(_ now: Date, _ c: Calendar = .current) -> Date {
        let p = [-1, 0, 1, 2].map { start(now, $0, c) }.first { c.startOfDay(for: end($0, c)) >= c.startOfDay(for: now) }!
        if p > now { return p }
        let today = c.date(bySettingHour: hour, minute: minute, second: 0, of: now)!
        return today > now ? today : now.addingTimeInterval(1800)
    }
    /// One reminder for each day left in the period.
    func days(from d: Date, _ c: Calendar = .current) -> [Date] {
        let e = end(period(of: d, c), c); var out = [d], n = 1
        while n < 31, let x = c.date(byAdding: .day, value: n, to: c.startOfDay(for: d)), let y = c.date(bySettingHour: hour, minute: minute, second: 0, of: x), y <= e { out.append(y); n += 1 }
        return out
    }
}
