//
//  RaftPhysics.swift
//  3D Payette Rafting
//
//  Created by David Nishimoto on 12/10/26.
//

import Foundation
import SwiftUI
import simd

final class RaftPhysics {

    private(set) var raft = RaftState()
    var controls = PaddleInput()

    func step(river: RiverAutomaton, guide: GuideAutomaton, dt: Float) {
        let halfL = RiverConfiguration.raftLengthMeters * 0.35
        let hullHalfW = RiverConfiguration.raftWidthMeters * 0.35

        let sampleOffsetsMeters: [SIMD2<Float>] = [
            SIMD2(-halfL, -hullHalfW), SIMD2(-halfL, 0), SIMD2(-halfL, hullHalfW),
            SIMD2(0.0,    -hullHalfW), SIMD2(0.0,    0), SIMD2(0.0,    hullHalfW),
            SIMD2(halfL,  -hullHalfW), SIMD2(halfL,  0), SIMD2(halfL,  hullHalfW)
        ]

        let forwardDir = SIMD2<Float>(cos(raft.yaw), sin(raft.yaw))
        let rightDir = SIMD2<Float>(-sin(raft.yaw), cos(raft.yaw))

        var avgWaterVelMPS = SIMD2<Float>.zero
        var leftWaterVelMPS = SIMD2<Float>.zero
        var rightWaterVelMPS = SIMD2<Float>.zero
        var bowHeightMeters: Float = 0.0
        var sternHeightMeters: Float = 0.0
        var avgTurbulence: Float = 0.0
        var avgHeightMeters: Float = 0.0

        for offset in sampleOffsetsMeters {
            let worldOffset = forwardDir * offset.x + rightDir * offset.y
            let water = river.sampleWorld(raft.positionMeters + worldOffset)
            avgWaterVelMPS += water.velocity
            avgTurbulence += water.turbulence
            avgHeightMeters += water.surfaceHeight

            if offset.y < -0.05 {
                leftWaterVelMPS += water.velocity
            } else if offset.y > 0.05 {
                rightWaterVelMPS += water.velocity
            }

            if offset.x > 0.1 {
                bowHeightMeters += water.surfaceHeight
            } else if offset.x < -0.1 {
                sternHeightMeters += water.surfaceHeight
            }
        }

        let sampleCount = Float(sampleOffsetsMeters.count)
        avgWaterVelMPS /= sampleCount
        avgTurbulence /= sampleCount
        avgHeightMeters /= sampleCount
        leftWaterVelMPS /= 3.0
        rightWaterVelMPS /= 3.0
        bowHeightMeters /= 3.0
        sternHeightMeters /= 3.0

        let relativeWaterVel = avgWaterVelMPS - raft.velocityMPS
        let waterAccel = relativeWaterVel * 1.65
        raft.velocityMPS += waterAccel * dt

        let forwardStroke = controls.forwardPaddle + (controls.leftPaddle + controls.rightPaddle) * 0.5
        let paddleThrustMPS2 = forwardDir * (forwardStroke * 4.2)

        let lateralSpeedMPS = simd_dot(raft.velocityMPS, rightDir)
        let lateralDragMPS2 = -rightDir * (lateralSpeedMPS * 1.15)

        raft.velocityMPS += (paddleThrustMPS2 + lateralDragMPS2) * dt

        if guide.isAssistingRecovery {
            let assistAccel = guide.recoveryDirection * 7.5
            raft.velocityMPS += assistAccel * dt
            let desiredYaw = atan2(guide.recoveryDirection.y, guide.recoveryDirection.x)
            let angleDiff = atan2(sin(desiredYaw - raft.yaw), cos(desiredYaw - raft.yaw))
            raft.yawVelocity += angleDiff * 4.5 * dt
        }

        let lateralFlowDiffMPS = rightWaterVelMPS.x - leftWaterVelMPS.x
        let currentTorque = lateralFlowDiffMPS * 0.35
        let paddleTorque = (controls.rightPaddle - controls.leftPaddle) * 1.4 + controls.steering * 1.2

        raft.yawVelocity += (currentTorque + paddleTorque) * dt
        raft.yawVelocity *= exp(-2.2 * dt)
        raft.yaw += raft.yawVelocity * dt

        let slopePitch = atan2(bowHeightMeters - sternHeightMeters, RiverConfiguration.raftLengthMeters * 0.7)
        let slopeRoll = atan2(lateralFlowDiffMPS, RiverConfiguration.raftWidthMeters * 2.0)
        let turbJitter = avgTurbulence * 0.08

        let blend = min(dt * 8.0, 1.0)
        raft.pitch += ((slopePitch + turbJitter * 0.5) - raft.pitch) * blend
        raft.roll += ((slopeRoll + turbJitter * 0.4) - raft.roll) * blend
        raft.verticalMotionMeters += (avgHeightMeters - raft.verticalMotionMeters) * min(dt * 10.0, 1.0)

        raft.positionMeters += raft.velocityMPS * dt

        // Boulder deflection so raft slides past obstacles smoothly.
        let cellSize = RiverConfiguration.cellSize
        for (idx, obstacle) in RiverConfiguration.obstacles.enumerated() {
            let rockWorldPos = SIMD2<Float>(
                (Float(obstacle.x) + 0.5) * cellSize,
                (Float(obstacle.y) + 0.5) * cellSize
            )
            let rockRadius = RiverConfiguration.obstacleRadiusMeters(for: idx)
            let minDist = RiverConfiguration.raftCollisionRadiusMeters + rockRadius

            let delta = raft.positionMeters - rockWorldPos
            let dist = simd_length(delta)

            if dist < minDist && dist > 0.0001 {
                let normal = delta / dist
                raft.positionMeters += normal * ((minDist - dist) + 0.04)

                let vn = simd_dot(raft.velocityMPS, normal)
                if vn < 0 {
                    let restitution: Float = 0.45
                    raft.velocityMPS -= normal * ((1.0 + restitution) * vn)
                }

                let tangent = SIMD2<Float>(-normal.y, normal.x)
                let slideSign: Float = tangent.x >= 0 ? 1.0 : -1.0
                raft.velocityMPS += tangent * (slideSign * 2.4 * dt) + normal * (3.2 * dt)
                if raft.velocityMPS.x < 1.8 {
                    raft.velocityMPS.x = 1.8
                }

                let vt = simd_dot(raft.velocityMPS, tangent)
                raft.yawVelocity += vt * 0.25 * dt
            }
        }

        // Clamp within actual winding channel width at raft.positionMeters.x.
        let centerZ = RiverConfiguration.centerlineZ(atWorldX: raft.positionMeters.x)
        let channelHalfW = RiverConfiguration.channelHalfWidthMeters(atWorldX: raft.positionMeters.x)
        let hullMargin = RiverConfiguration.raftWidthMeters * 0.55
        let minBankZ = max(centerZ - channelHalfW + hullMargin, 1.2)
        let maxBankZ = min(centerZ + channelHalfW - hullMargin, RiverConfiguration.riverWidth - 1.2)

        let minXMeters: Float = 3.0
        let maxXMeters = RiverConfiguration.riverLength - 3.0

        if raft.positionMeters.y < minBankZ {
            raft.positionMeters.y = minBankZ + 0.05
            raft.velocityMPS.y = max(abs(raft.velocityMPS.y) * 0.4, 1.2)
            raft.yawVelocity *= 0.8
        } else if raft.positionMeters.y > maxBankZ {
            raft.positionMeters.y = maxBankZ - 0.05
            raft.velocityMPS.y = -max(abs(raft.velocityMPS.y) * 0.4, 1.2)
            raft.yawVelocity *= 0.8
        }

        if raft.positionMeters.x < minXMeters {
            raft.positionMeters.x = minXMeters
            if raft.velocityMPS.x < 1.5 { raft.velocityMPS.x = 1.5 }
        } else if raft.positionMeters.x > maxXMeters {
            raft.positionMeters.x = maxXMeters
            if raft.velocityMPS.x > 0 { raft.velocityMPS.x = 0 }
        }

        let speed = simd_length(raft.velocityMPS)
        if speed < 1.2 {
            raft.stuckTimer += dt
        } else {
            raft.stuckTimer = max(raft.stuckTimer - dt * 2.0, 0.0)
        }
    }
}
