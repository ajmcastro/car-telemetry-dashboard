import Foundation
import Observation
import Telemetry
import Trips

/// Plays a stored trip on the instruments. The stored values are one second apart; fast ones are drawn as a line
/// between them, or the needles would jump.
@MainActor @Observable
final class Replay {
    let trip: Trip
    let positions: [TripPosition]
    private let samples: [Signal: [TelemetryHub.Point]]
    @ObservationIgnored private(set) var hub = TelemetryHub()
    /// Seconds since 1970, within the trip.
    private(set) var time: Double
    var speed = 1.0
    var isPlaying = true
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ trip: Trip, _ samples: [Signal: [TelemetryHub.Point]], _ positions: [TripPosition]) {
        self.trip = trip
        self.samples = samples
        self.positions = positions
        time = trip.start
        fill()
        task = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                let now = ContinuousClock.now
                self?.advance((now - last) / .seconds(1))
                last = now
            }
        }
    }

    func stop() { task?.cancel() }
    func seek(_ t: Double) { time = min(max(t, trip.start), trip.last); hub = TelemetryHub(); fill() }

    private func advance(_ dt: Double) {
        guard isPlaying else { return }
        time = min(trip.last, time + dt * speed)
        if time >= trip.last { isPlaying = false }
        fill()
    }

    private func fill() {
        for (s, list) in samples {
            // The last sample not after now.
            var (low, high) = (0, list.count)
            while low < high { let mid = (low + high) / 2; if list[mid].time <= time { low = mid + 1 } else { high = mid } }
            guard low > 0 else { continue }
            let a = list[low - 1]
            var value = a.value
            // An unchanged value wasn't stored again, so only neighbours of one second are joined.
            if s.pace != .slow, s != .gear, low < list.count, list[low].time - a.time < 2.5 {
                value += (list[low].value - a.value) * (time - a.time) / (list[low].time - a.time)
            }
            hub.put(s, value, at: time)
        }
    }

    var position: TripPosition? { positions.last { $0.time <= time } }
}
