
//  GuideAutomation.swift
//  3D Payette Rafting
//
//  Created by David Nishimoto on 12/10/26.
//

import Foundation
import SwiftUI
import simd

final class GuideAutomaton {

    private let columns = RiverConfiguration.columns
    private let rows = RiverConfiguration.rows
    private let cellSize = RiverConfiguration.cellSize

    private(set) var cells: [GuideCell]
    private(set) var recommendedLaneMeters: Float = RiverConfiguration.centerlineZ(atWorldX: 9.0)
    private(set) var isAssistingRecovery: Bool = false
    private(set) var recoveryDirection: SIMD2<Float> = SIMD2<Float>(1.0, 0.0)

    init() {
        cells = Array(repeating: GuideCell(), count: columns * rows)
    }

    private func index(_ x: Int, _ z: Int) -> Int {
        z * columns + x
    }

    func step(
        river: RiverAutomaton,
        raftWorldPos: SIMD2<Float>,
        raftSpeedMPS: Float,
        stuckTimer: Float,
        activeColumns: ClosedRange<Int>? = nil
    ) {
        let raftCol = min(max(Int((raftWorldPos.x / cellSize).rounded()), 0), columns - 1)
        let lookAheadCols = 14
        let targetCol = min(raftCol + lookAheadCols, columns - 1)

        let startX = max(0, min(activeColumns?.lowerBound ?? (raftCol - 12), raftCol - 8))
        let endX = min(columns - 1, max(activeColumns?.upperBound ?? targetCol, targetCol + 4))

        let oldCells = cells
        var nextCells = oldCells

        if startX <= endX {
            for z in 0..<rows {
                for x in startX...endX {
                    let water = river.cell(x, z)
                    let obstacleRisk: Float = water.isObstacle ? 1.0 : 0.0
                    let turbulenceRisk = min(water.turbulence, 1.0)

                    var nearbyRisk: Float = 0
                    for dz in -1...1 {
                        for dx in -1...1 {
                            if river.cell(x + dx, z + dz).isObstacle {
                                nearbyRisk += 0.18
                            }
                        }
                    }

                    let hazard = min(obstacleRisk + turbulenceRisk * 0.65 + nearbyRisk, 1.0)
                    let previousRisk = oldCells[index(x, z)].hazard
                    nextCells[index(x, z)].hazard = previousRisk * 0.35 + hazard * 0.65
                }
            }
        }

        var bestLaneMeters = recommendedLaneMeters
        var bestCost = Float.greatestFiniteMagnitude

        for lane in 2..<(rows - 2) {
            let laneZ = (Float(lane) + 0.5) * cellSize
            var cost: Float = 0

            for x in raftCol..<min(targetCol + 1, columns) {
                let wx = (Float(x) + 0.5) * cellSize
                let windCenterZ = RiverConfiguration.centerlineZ(atWorldX: wx)
                let halfW = RiverConfiguration.channelHalfWidthMeters(atWorldX: wx)

                cost += nextCells[index(x, lane)].hazard * 4.0

                let distFromCenter = abs(laneZ - windCenterZ) / max(halfW, 1.0)
                cost += distFromCenter * 1.1
            }

            cost += abs(laneZ - recommendedLaneMeters) * 0.14

            if cost < bestCost {
                bestCost = cost
                bestLaneMeters = laneZ
            }
        }

        recommendedLaneMeters += (bestLaneMeters - recommendedLaneMeters) * 0.14

        var awayFromRock = SIMD2<Float>.zero
        var nearRock = false
        for (idx, obstacle) in RiverConfiguration.obstacles.enumerated() {
            let rockWorldPos = SIMD2<Float>(
                (Float(obstacle.x) + 0.5) * cellSize,
                (Float(obstacle.y) + 0.5) * cellSize
            )
            if abs(rockWorldPos.x - raftWorldPos.x) > 12.0 { continue }

            let rockRadius = RiverConfiguration.obstacleRadiusMeters(for: idx)
            let delta = raftWorldPos - rockWorldPos
            let dist = simd_length(delta)
            let threshold = RiverConfiguration.raftCollisionRadiusMeters + rockRadius + 1.15
            if dist < threshold && dist > 0.0001 {
                nearRock = true
                awayFromRock += (delta / dist) * ((threshold - dist) / threshold)
            }
        }

        let stalled = stuckTimer > 0.25 || (nearRock && raftSpeedMPS < 1.8)
        isAssistingRecovery = stalled

        if stalled {
            let tangent = RiverConfiguration.flowTangent(atWorldX: raftWorldPos.x)
            let laneBiasY = (recommendedLaneMeters - raftWorldPos.y) * 0.35
            let shove = tangent * 1.6 + SIMD2<Float>(0.0, laneBiasY) + awayFromRock * 2.2
            recoveryDirection = simd_length(shove) > 0.001 ? simd_normalize(shove) : tangent
        } else {
            recoveryDirection = arrowDirection(from: raftWorldPos)
        }

        if startX <= endX {
            for z in 0..<rows {
                let cellZ = (Float(z) + 0.5) * cellSize
                for x in startX...endX {
                    nextCells[index(x, z)].preferred =
                        x >= raftCol &&
                        x <= targetCol &&
                        abs(cellZ - recommendedLaneMeters) < cellSize * 1.5
                }
            }
        }

        cells = nextCells
    }

    func arrowDirection(from worldPos: SIMD2<Float>) -> SIMD2<Float> {
        let tangent = RiverConfiguration.flowTangent(atWorldX: worldPos.x)
        let lateralDiff = recommendedLaneMeters - worldPos.y
        let combined = tangent + SIMD2<Float>(0.0, lateralDiff * 0.14)
        return simd_length(combined) > 0.001 ? simd_normalize(combined) : tangent
    }
}
