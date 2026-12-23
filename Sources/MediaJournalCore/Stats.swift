import Foundation

public struct Stats: Sendable, Equatable {
    public var total = 0, finished = 0, ongoing = 0, planned = 0, onHold = 0, dropped = 0, cantEnd = 0
    public var rated = 0, tens = 0
    public var average: Double?
    /// Câte titluri au nota 1…10 (indexul 0 este nota 1), rotunjit.
    public var distribution = Array(repeating: 0, count: 10)

    public init(_ items: [MediaItem]) {
        total = items.count
        for i in items {
            switch i.status {
            case .finished: finished += 1; case .ongoing: ongoing += 1; case .planned: planned += 1
            case .onHold: onHold += 1; case .dropped: dropped += 1; case .cantEnd: cantEnd += 1
            }
        }
        let notes = items.compactMap(\.rating)
        rated = notes.count
        tens = notes.filter { $0 >= 10 }.count
        average = notes.isEmpty ? nil : notes.reduce(0, +) / Double(notes.count)
        for n in notes { distribution[min(max(Int(n.rounded()), 1), 10) - 1] += 1 }
    }
}

extension Library {
    /// `nil` înseamnă toți anii.
    public func items(in year: Int?, kind: MediaKind? = nil) -> [MediaItem] {
        items.filter { (year == nil || $0.years.contains(year!)) && (kind == nil || $0.kind == kind) }
    }
    public func years(including current: Int) -> [Int] {
        Array(Set(items.flatMap(\.years) + [current])).sorted(by: >)
    }
    public func top(_ n: Int, in year: Int?, kind: MediaKind? = nil) -> [MediaItem] {
        Array(items(in: year, kind: kind).filter { $0.rating != nil }.sorted {
            ($0.rating!, $0.enjoyment ?? 0, $0.trustedScore ?? 0, $1.title) > ($1.rating!, $1.enjoyment ?? 0, $1.trustedScore ?? 0, $0.title)
        }.prefix(n))
    }
}
