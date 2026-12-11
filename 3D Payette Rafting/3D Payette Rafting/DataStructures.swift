//
//  DataStructures.swift
//  3D Payette Rafting
//
//  Created by David Nishimoto on 12/10/26.
//

import Foundation
import simd

struct SprayParticle {
    var position = SIMD3<Float>.zero
    var velocity = SIMD3<Float>.zero
    var age: Float = 0
    var maxAge: Float = 1.0
    var baseScale: Float = 0.1
    var isMist: Bool = false
    var active: Bool = false
}
struct GuideCell {
    var hazard: Float = 0
    var routeCost: Float = 0
    var preferred = false
}
struct PaddleInput {
    var leftPaddle: Float = 0
    var rightPaddle: Float = 0
    var forwardPaddle: Float = 0
    var steering: Float = 0
}

struct RaftState {
    var positionMeters = SIMD2<Float>(9.0, RiverConfiguration.centerlineZ(atWorldX: 9.0))
    var velocityMPS = RiverConfiguration.flowTangent(atWorldX: 9.0) * (RiverConfiguration.baseCurrentSpeedMPS * 0.85)

    var yaw: Float = 0.0
    var yawVelocity: Float = 0.0

    var pitch: Float = 0.0
    var roll: Float = 0.0
    var verticalMotionMeters: Float = 0.0
    var stuckTimer: Float = 0.0
}

struct WaterCell {
    /// Velocity in world meters per second (m/s) along (X downstream, Y = world Z cross-channel).
    var velocity = SIMD2<Float>(RiverConfiguration.baseCurrentSpeedMPS, 0.0)
    var surfaceHeight: Float = 0.0
    var depth: Float = 2.5
    var turbulence: Float = 0.0
    var isObstacle = false
}

