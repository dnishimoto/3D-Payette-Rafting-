//
//  RaftSimulation.swift
//  3D Payette Rafting
//
//  Created by David Nishimoto on 12/10/26.
//

import Foundation
import SwiftUI
import Combine
import simd

final class RaftGameSimulation: ObservableObject {

    let river = RiverAutomaton()
    let guide = GuideAutomaton()
    let physics = RaftPhysics()
    let spray = WaterSpraySystem()
    let partitionQueue = RiverPartitionQueue()

    @Published private(set) var revision = 0
    @Published private(set) var guideAssistActive = false

    var raft: RaftState {
        physics.raft
    }

    init() {
        partitionQueue.step(
            raftWorldX: physics.raft.positionMeters.x,
            onLoad: { _ in },
            onPop: { _ in }
        )
    }

    func step(dt: Float = RiverConfiguration.timeStep) {
        let clampedDt = min(max(dt, 1.0 / 120.0), 1.0 / 20.0)
        let activeCols = partitionQueue.activeColumnRange

        river.step(dt: clampedDt, activeColumns: activeCols)
        let speedMPS = simd_length(physics.raft.velocityMPS)
        guide.step(
            river: river,
            raftWorldPos: physics.raft.positionMeters,
            raftSpeedMPS: speedMPS,
            stuckTimer: physics.raft.stuckTimer,
            activeColumns: activeCols
        )
        physics.step(river: river, guide: guide, dt: clampedDt)
        spray.step(
            river: river,
            raftPosMeters: physics.raft.positionMeters,
            raftVelMPS: physics.raft.velocityMPS,
            paddleEffort: physics.controls.forwardPaddle,
            dt: clampedDt
        )

        guideAssistActive = guide.isAssistingRecovery
        revision += 1
    }
}
