//
//  WaterSpraySystem.swift
//  3D Payette Rafting
//
//  Created by David Nishimoto on 12/10/26.
//

import Foundation
import SwiftUI
import simd

final class WaterSpraySystem {
    private let dropletCount = 320
    private let mistCount = 120

    private(set) var droplets: [SprayParticle]
    private(set) var mistPuffs: [SprayParticle]

    private var dropletCursor = 0
    private var mistCursor = 0
    private var rngState: UInt64 = 0x5EED_C0DE_1234_5678

    init() {
        droplets = Array(repeating: SprayParticle(isMist: false), count: dropletCount)
        mistPuffs = Array(repeating: SprayParticle(isMist: true), count: mistCount)
    }

    private func nextFloat() -> Float {
        rngState = rngState &* 6364136223846793005 &+ 1442695040888963407
        let bits = UInt32(truncatingIfNeeded: rngState >> 40) // top 24 bits
        return Float(bits) / 16_777_216.0                     // [0, 1)
    }

    private func nextSignedFloat() -> Float {
        nextFloat() * 2.0 - 1.0
    }

    private func spawnDroplet(
        at pos: SIMD3<Float>,
        currentVel: SIMD2<Float>,
        rapid: Float,
        extraUpward: Float = 0.0,
        spreadScale: Float = 1.0
    ) {
        let idx = dropletCursor
        dropletCursor = (dropletCursor + 1) % dropletCount

        var p = droplets[idx]

        let upwardSpeed = (1.7 + nextFloat() * 2.8 + extraUpward) * (0.72 + rapid * 0.95)
        let vx = currentVel.x * 0.78 + nextSignedFloat() * (1.45 * spreadScale)
        let vz = currentVel.y * 0.55 + nextSignedFloat() * (1.85 * spreadScale)

        p.position = pos
        p.velocity = SIMD3<Float>(vx, upwardSpeed, vz)
        p.age = 0.0
        p.maxAge = 0.42 + nextFloat() * 0.58
        p.baseScale = (0.035 + nextFloat() * 0.060) * (0.85 + rapid * 0.55)
        p.isMist = false
        p.active = true

        droplets[idx] = p
    }

    private func spawnMist(
        at pos: SIMD3<Float>,
        currentVel: SIMD2<Float>,
        rapid: Float,
        scaleBoost: Float = 1.0
    ) {
        let idx = mistCursor
        mistCursor = (mistCursor + 1) % mistCount

        var p = mistPuffs[idx]
        p.position = SIMD3<Float>(pos.x, pos.y + 0.14, pos.z)
        p.velocity = SIMD3<Float>(
            currentVel.x * 0.42 + nextSignedFloat() * 0.55,
            0.32 + nextFloat() * 0.62,
            nextSignedFloat() * 0.75
        )
        p.age = 0.0
        p.maxAge = 1.15 + nextFloat() * 1.15
        p.baseScale = (0.24 + nextFloat() * 0.34) * (0.8 + rapid * 0.85) * scaleBoost
        p.isMist = true
        p.active = true

        mistPuffs[idx] = p
    }

    func step(
        river: RiverAutomaton,
        raftPosMeters: SIMD2<Float>,
        raftVelMPS: SIMD2<Float> = .zero,
        paddleEffort: Float = 0.0,
        dt: Float
    ) {
        let cellSize = river.cellSize
        let gravity: Float = -9.8
        let breeze = SIMD3<Float>(0.25, 0.0, 0.18 * sin(river.elapsedTime * 0.7))

        // 1. Rapids & turbulent channel spray/mist.
        for z in stride(from: 1, to: river.rows - 1, by: 2) {
            for x in stride(from: 2, to: river.columns - 1, by: 2) {
                let wx = (Float(x) + 0.5) * cellSize
                let wz = (Float(z) + 0.5) * cellSize
                let centerZ = RiverConfiguration.centerlineZ(atWorldX: wx)
                let halfW = RiverConfiguration.channelHalfWidthMeters(atWorldX: wx)
                if abs(wz - centerZ) > halfW { continue }

                let rapid = RiverConfiguration.rapidIntensity(atWorldX: wx)
                let water = river.cell(x, z)
                let activity = max(water.turbulence, rapid * 0.88)

                if activity > 0.24 {
                    let dropChance = activity * dt * 18.0
                    if nextFloat() < dropChance {
                        let surfaceY = water.surfaceHeight + river.fractalWaveHeightMeters(
                            worldX: wx,
                            worldZ: wz,
                            speedMPS: simd_length(water.velocity),
                            turbulence: water.turbulence
                        )
                        spawnDroplet(
                            at: SIMD3<Float>(
                                wx + nextSignedFloat() * 0.45,
                                surfaceY + 0.06,
                                wz + nextSignedFloat() * 0.45
                            ),
                            currentVel: water.velocity,
                            rapid: rapid,
                            extraUpward: rapid * 0.8
                        )
                    }

                    let mistChance = rapid * dt * 7.5
                    if nextFloat() < mistChance {
                        spawnMist(
                            at: SIMD3<Float>(wx, water.surfaceHeight, wz),
                            currentVel: water.velocity,
                            rapid: rapid
                        )
                    }
                }
            }
        }

        // 2. Boulder wave-break spray.
        for (idx, obstacle) in RiverConfiguration.obstacles.enumerated() {
            let rockPos = SIMD2<Float>(
                (Float(obstacle.x) + 0.5) * cellSize,
                (Float(obstacle.y) + 0.5) * cellSize
            )
            let rockRadius = RiverConfiguration.obstacleRadiusMeters(for: idx)
            let water = river.sampleWorld(rockPos + SIMD2<Float>(-rockRadius * 0.6, 0))
            let flowSpeed = simd_length(water.velocity)
            let rapid = RiverConfiguration.rapidIntensity(atWorldX: rockPos.x)

            if nextFloat() < min(flowSpeed * 0.14 + rapid * 0.45, 0.95) * dt * 12.0 {
                let angle = nextFloat() * .pi * 2.0
                let rimDist = rockRadius * 0.88
                let spawnPos = SIMD3<Float>(
                    rockPos.x + cos(angle) * rimDist,
                    water.surfaceHeight + 0.18,
                    rockPos.y + sin(angle) * rimDist
                )
                spawnDroplet(
                    at: spawnPos,
                    currentVel: water.velocity,
                    rapid: max(rapid, 0.35),
                    extraUpward: 0.9,
                    spreadScale: 1.25
                )
                if nextFloat() < 0.35 {
                    spawnMist(at: spawnPos, currentVel: water.velocity, rapid: max(rapid, 0.35), scaleBoost: 1.1)
                }
            }
        }

        // 3. Raft hull wake & paddle splash driven by relative speed + paddle strokes.
        let raftSample = river.sampleWorld(raftPosMeters)
        let raftRapid = RiverConfiguration.rapidIntensity(atWorldX: raftPosMeters.x)
        let relativeSpeed = simd_length(raftVelMPS - raftSample.velocity)
        let splashIntensity = max(
            max(raftSample.turbulence, raftRapid * 0.75),
            min(relativeSpeed * 0.25 + abs(paddleEffort) * 0.45, 1.0)
        )
        let splashRate = splashIntensity * dt * 36.0

        for _ in 0..<4 {
            if nextFloat() < splashRate {
                let offsetX = nextSignedFloat() * (RiverConfiguration.raftLengthMeters * 0.48)
                let offsetZ = nextSignedFloat() * (RiverConfiguration.raftWidthMeters * 0.55)
                let combinedVel = raftSample.velocity * 0.6 + raftVelMPS * 0.4
                spawnDroplet(
                    at: SIMD3<Float>(
                        raftPosMeters.x + offsetX,
                        raftSample.surfaceHeight + 0.22,
                        raftPosMeters.y + offsetZ
                    ),
                    currentVel: combinedVel,
                    rapid: max(raftRapid, 0.4),
                    extraUpward: min(relativeSpeed * 0.35 + abs(paddleEffort) * 0.9, 1.6),
                    spreadScale: 1.15
                )
            }
        }

        // 4. Integrate droplets with gravity and subtle air drag.
        let dropletDragDecay = exp(-1.35 * dt)
        for i in droplets.indices where droplets[i].active {
            droplets[i].age += dt
            if droplets[i].age >= droplets[i].maxAge {
                droplets[i].active = false
                continue
            }
            droplets[i].velocity *= dropletDragDecay
            droplets[i].velocity.y += gravity * dt
            droplets[i].position += (droplets[i].velocity + breeze * 0.5) * dt
            if droplets[i].position.y < -0.15 {
                droplets[i].active = false
            }
        }

        // 5. Integrate mist puffs with gentle buoyant lift and drift.
        let mistDragDecay = exp(-0.9 * dt)
        for i in mistPuffs.indices where mistPuffs[i].active {
            mistPuffs[i].age += dt
            if mistPuffs[i].age >= mistPuffs[i].maxAge {
                mistPuffs[i].active = false
                continue
            }
            mistPuffs[i].velocity *= mistDragDecay
            mistPuffs[i].position += (mistPuffs[i].velocity + breeze) * dt
        }
    }
}
