

import Foundation

struct RiverPartition: Identifiable, Equatable {
    let id: Int
    let index: Int
    let startX: Float
    let endX: Float
    let startColumn: Int
    let endColumn: Int

    var columnRange: Range<Int> {
        startColumn..<endColumn
    }

    func contains(worldX: Float) -> Bool {
        worldX >= startX && worldX <= endX
    }
}

final class RiverPartitionQueue {

    let partitionLengthMeters: Float
    let loadAheadMeters: Float
    let unloadBehindMeters: Float

    /// Active partitions ordered upstream-to-downstream; passed sections pop from the front.
    private(set) var queue: [RiverPartition] = []

    private let catalog: [RiverPartition]
    private var nextCatalogIndex: Int = 0

    var activeColumnRange: ClosedRange<Int>? {
        guard let first = queue.first, let last = queue.last else { return nil }
        let lo = max(0, min(RiverConfiguration.columns - 1, first.startColumn))
        let hi = max(lo, min(RiverConfiguration.columns - 1, last.endColumn - 1))
        return lo...hi
    }

    init(
        partitionLengthMeters: Float = RiverConfiguration.partitionLengthMeters,
        loadAheadMeters: Float = RiverConfiguration.loadAheadMeters,
        unloadBehindMeters: Float = RiverConfiguration.unloadBehindMeters
    ) {
        self.partitionLengthMeters = max(partitionLengthMeters, RiverConfiguration.cellSize * 4.0)
        self.loadAheadMeters = loadAheadMeters
        self.unloadBehindMeters = unloadBehindMeters

        var built: [RiverPartition] = []
        var cursorX: Float = 0.0
        var idx = 0
        let totalCols = RiverConfiguration.columns
        let cell = RiverConfiguration.cellSize

        while cursorX < RiverConfiguration.riverLength - 0.001 {
            let nextX = min(cursorX + self.partitionLengthMeters, RiverConfiguration.riverLength)
            let startCol = max(0, min(totalCols - 1, Int(floor(cursorX / cell))))
            let endCol = max(startCol + 1, min(totalCols, Int(ceil(nextX / cell))))

            built.append(
                RiverPartition(
                    id: idx,
                    index: idx,
                    startX: cursorX,
                    endX: nextX,
                    startColumn: startCol,
                    endColumn: endCol
                )
            )
            cursorX = nextX
            idx += 1
        }
        self.catalog = built
    }

    func reset(aroundWorldX x: Float, onLoad: (RiverPartition) -> Void, onPop: (RiverPartition) -> Void) {
        while let old = queue.first {
            queue.removeFirst()
            onPop(old)
        }
        nextCatalogIndex = 0
        step(raftWorldX: x, onLoad: onLoad, onPop: onPop)
    }

    func step(raftWorldX: Float, onLoad: (RiverPartition) -> Void, onPop: (RiverPartition) -> Void) {
        // Pop upstream partitions that have fallen behind the unload threshold.
        while let front = queue.first, front.endX < raftWorldX - unloadBehindMeters {
            let popped = queue.removeFirst()
            onPop(popped)
        }

        // Load downstream partitions within the look-ahead window.
        let horizonX = min(raftWorldX + loadAheadMeters, RiverConfiguration.riverLength)
        while nextCatalogIndex < catalog.count {
            let candidate = catalog[nextCatalogIndex]
            if candidate.startX > horizonX {
                break
            }
            queue.append(candidate)
            nextCatalogIndex += 1
            onLoad(candidate)
        }
    }
}
