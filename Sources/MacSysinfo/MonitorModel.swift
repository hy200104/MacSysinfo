import Foundation
import MonitorCore

/// Holds the latest in-memory snapshot. Nothing is written to disk.
@MainActor
final class MonitorModel: ObservableObject {
    @Published private(set) var snapshot: SensorSnapshot

    private let sampler: SensorSampler

    init() {
        let sampler = SensorSampler(source: AppleSMCReader())
        self.sampler = sampler
        self.snapshot = sampler.sample()
    }

    func refresh() {
        snapshot = sampler.sample()
    }
}
