import Foundation

/// Fixture mode's clock: a second later on every read, so two loads never show the same time however fast they run.
final class FixtureClock {
    private var next: Date

    init(startingAt start: Date) {
        next = start
    }

    func now() -> Date {
        defer { next += 1 }
        return next
    }
}
