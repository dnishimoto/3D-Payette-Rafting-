//
//  RiverAutomation.swift
//  3D Payette Rafting
//
//  Created by David Nishimoto on 12/10/26.
//

import Foundation
import SwiftUI
import simd

final class RiverAutomaton {

    let columns = RiverConfiguration.columns
    let rows = RiverConfiguration.rows
    let cellSize = RiverConfiguration.cellSize

    private(set) var cells: [WaterCell]
    private(set) var elapsedTime: Float = 0.0

    /// Obstacles bucketed by grid column for O(1) nearby lookup.
    private let obstaclesByColumn: [[Int]]

    init() {
        cells = Array(
            repeating: WaterCell(),
            count: columns * rows
        )

        var buckets = Array(repeating: [Int](), count: columns)
        for (idx, obstacle) in RiverConfiguration.obstacles.enumerated() {
            let cx = min(max(obstacle.x, 0), columns - 1)
            let cz = min(max(obstacle.y, 0), rows - 1)
            buckets[cx].append(idx)

            let index = cz * columns + cx
            cells[index].isObstacle = true
            cells[index].velocity = .zero
            cells[index].depth = 0.0
            let r = RiverConfiguration.obstacleRadiusMeters(for: idx)
            cells[index].surfaceHeight = r * 0.14
        }
        self.obstaclesByColumn = buckets
    }

    private func index(_ x: Int, _ z: Int) -> Int {
        z * columns + x
    }

    func cell(_ x: Int, _ z: Int) -> WaterCell {
        let cx = min(max(x, 0), columns - 1)
        let cz = min(max(z, 0), rows - 1)
        return cells[index(cx, cz)]
    }

    func fractalWaveHeightMeters(worldX: Float, worldZ: Float, speedMPS: Float, turbulence: Float) -> Float {
        let effectiveSpeed = max(speedMPS, 0.5)
        let centerZ = RiverConfiguration.centerlineZ(atWorldX: worldX)
        let localZ = worldZ - centerZ
        let advectedX = worldX - effectiveSpeed * elapsedTime

        let rapid = RiverConfiguration.rapidIntensity(atWorldX: worldX)
        let rapidScale = 0.75 + rapid * 1.75

        let oct1 = sin(advectedX * 0.55 + localZ * 0.42) * 0.095
        let oct2 = cos(advectedX * 1.15 - (localZ + elapsedTime * 0.45) * 0.95) * 0.055
        let oct3 = sin(advectedX * 2.35 + (localZ - elapsedTime * 0.80) * 1.85) * 0.028
        let oct4 = cos(advectedX * 4.50 - localZ * 3.40) * 0.014

        let ampScale = (0.65 + min(turbulence, 1.0) * 1.65) * rapidScale
        return (oct1 + oct2 + oct3 + oct4) * ampScale
    }

    func sampleWorld(_ worldPos: SIMD2<Float>) -> WaterCell {
        let gx = min(max(worldPos.x / cellSize, 0.0), Float(columns - 1))
        let gz = min(max(worldPos.y / cellSize, 0.0), Float(rows - 1))

        let x0 = Int(floor(gx))
        let z0 = Int(floor(gz))
        let x1 = min(x0 + 1, columns - 1)
        let z1 = min(z0 + 1, rows - 1)

        let tx = gx - Float(x0)
        let tz = gz - Float(z0)

        let c00 = cells[index(x0, z0)]
        let c10 = cells[index(x1, z0)]
        let c01 = cells[index(x0, z1)]
        let c11 = cells[index(x1, z1)]

        func lerp<T: SIMD>(_ a: T, _ b: T, _ t: Float) -> T where T.Scalar == Float {
            a + (b - a) * t
        }

        let vel = lerp(
            lerp(c00.velocity, c10.velocity, tx),
            lerp(c01.velocity, c11.velocity, tx),
            tz
        )

        let h0 = c00.surfaceHeight + (c10.surfaceHeight - c00.surfaceHeight) * tx
        let h1 = c01.surfaceHeight + (c11.surfaceHeight - c01.surfaceHeight) * tx
        let baseH = h0 + (h1 - h0) * tz

        let t0 = c00.turbulence + (c10.turbulence - c00.turbulence) * tx
        let t1 = c01.turbulence + (c11.turbulence - c01.turbulence) * tx
        let turb = t0 + (t1 - t0) * tz

        let speed = simd_length(vel)
        let waveH = fractalWaveHeightMeters(
            worldX: worldPos.x,
            worldZ: worldPos.y,
            speedMPS: speed,
            turbulence: turb
        )

        var out = WaterCell()
        out.velocity = vel
        out.turbulence = turb
        out.surfaceHeight = baseH + waveH
        out.isObstacle = c00.isObstacle || c10.isObstacle || c01.isObstacle || c11.isObstacle
        return out
    }

    private func targetVelocityMPS(atCol x: Int, row z: Int, worldX: Float, worldZ: Float) -> SIMD2<Float> {
        let centerZ = RiverConfiguration.centerlineZ(atWorldX: worldX)
        let halfWidth = RiverConfiguration.channelHalfWidthMeters(atWorldX: worldX)
        let offsetFromCenter = worldZ - centerZ
        let normalizedOffset = min(abs(offsetFromCenter) / max(halfWidth, 1.0), 1.2)

        let channelFactor = max(0.35, 1.12 - 0.65 * pow(normalizedOffset, 1.6))

        let rapid = RiverConfiguration.rapidIntensity(atWorldX: worldX)
        let localSpeed = RiverConfiguration.baseCurrentSpeedMPS +
            (RiverConfiguration.rapidBoostSpeedMPS - RiverConfiguration.baseCurrentSpeedMPS) * rapid

        let tangent = RiverConfiguration.flowTangent(atWorldX: worldX)
        let centeringY = -offsetFromCenter * 0.25
        return tangent * (localSpeed * channelFactor) + SIMD2<Float>(0.0, centeringY)
    }

    func step(dt: Float, activeColumns: ClosedRange<Int>? = nil) {
        elapsedTime += dt

        let startX = max(0, activeColumns?.lowerBound ?? 0)
        let endX = min(columns - 1, activeColumns?.upperBound ?? (columns - 1))
        guard startX <= endX else { return }

        let oldCells = cells
        var nextCells = oldCells

        for z in 0..<rows {
            let worldZ = (Float(z) + 0.5) * cellSize

            for x in startX...endX {
                let i = index(x, z)
                let current = oldCells[i]
                let worldX = (Float(x) + 0.5) * cellSize
                let desiredVel = targetVelocityMPS(atCol: x, row: z, worldX: worldX, worldZ: worldZ)
                let rapid = RiverConfiguration.rapidIntensity(atWorldX: worldX)

                if current.isObstacle {
                    nextCells[i].velocity = .zero
                    continue
                }

                let left = oldCells[index(max(x - 1, 0), z)]
                let right = oldCells[index(min(x + 1, columns - 1), z)]
                let above = oldCells[index(x, max(z - 1, 0))]
                let below = oldCells[index(x, min(z + 1, rows - 1))]

                let averageVelocity = (left.velocity + right.velocity + above.velocity + below.velocity) * 0.25
                let averageHeight = (left.surfaceHeight + right.surfaceHeight + above.surfaceHeight + below.surfaceHeight) * 0.25

                let heightGradient = SIMD2<Float>(
                    right.surfaceHeight - left.surfaceHeight,
                    below.surfaceHeight - above.surfaceHeight
                ) / cellSize

                let pressureForce = -heightGradient * 2.2
                let diffusion = (averageVelocity - current.velocity) * 2.0

                var velocity = current.velocity + (pressureForce + diffusion) * dt
                velocity += (desiredVel - velocity) * (1.8 + rapid * 1.4) * dt

                var obstacleInfluence: Float = 0
                var deflection = SIMD2<Float>.zero

                let colMin = max(0, x - 4)
                let colMax = min(columns - 1, x + 4)
                for bucketCol in colMin...colMax {
                    for idx in obstaclesByColumn[bucketCol] {
                        let obstacle = RiverConfiguration.obstacles[idx]
                        let rockWorldPos = SIMD2<Float>(
                            (Float(obstacle.x) + 0.5) * cellSize,
                            (Float(obstacle.y) + 0.5) * cellSize
                        )
                        let rockRadius = RiverConfiguration.obstacleRadiusMeters(for: idx)
                        let influenceRadius = rockRadius + cellSize * 3.0

                        let delta = SIMD2<Float>(worldX, worldZ) - rockWorldPos
                        let dist = simd_length(delta)

                        if dist > 0.05 && dist < influenceRadius {
                            let falloff = 1.0 - (dist / influenceRadius)
                            let strength = falloff * falloff
                            obstacleInfluence += strength

                            let dir = delta / dist
                            var push = dir * (strength * 5.5)
                            if delta.x > 0 && abs(delta.y) < rockRadius * 1.8 {
                                push.x -= strength * 2.4
                            }
                            deflection += push
                        }
                    }
                }

                velocity += deflection * dt
                let speed = simd_length(velocity)
                let maxSpeed = RiverConfiguration.rapidBoostSpeedMPS * 1.35
                if speed > maxSpeed {
                    velocity = (velocity / speed) * maxSpeed
                }

                let rapidTurb = rapid * (0.45 + 0.22 * sin(worldX * 0.7 - elapsedTime * 5.0))
                let turbulenceTarget = min(obstacleInfluence * 0.75 + rapidTurb, 1.0)
                let turbulence = current.turbulence + (turbulenceTarget - current.turbulence) * min(dt * 4.5, 1.0)

                let wave = fractalWaveHeightMeters(
                    worldX: worldX,
                    worldZ: worldZ,
                    speedMPS: max(speed, simd_length(desiredVel)),
                    turbulence: turbulence
                )

                let heightAccel =
                    (averageHeight - current.surfaceHeight) * 14.0 -
                    (current.surfaceHeight - oldCells[i].surfaceHeight) * 2.5
                let simHeight = max(min(current.surfaceHeight + heightAccel * dt * dt * 20.0, 0.35), -0.35)

                nextCells[i].velocity = velocity
                nextCells[i].turbulence = turbulence
                nextCells[i].surfaceHeight = simHeight + wave * 0.35
            }
        }

        cells = nextCells
    }
}
