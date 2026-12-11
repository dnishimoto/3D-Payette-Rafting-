//
///
//  RiverScene.swift
//  3D Payette Rafting
//
//  Created by David Nishimoto on 12/10/26.
//

import Combine
import Foundation
import RealityKit
import SwiftUI

struct RiverSceneView: View {

    @StateObject private var simulation = RaftGameSimulation()
    @State private var lastTick: Date?

    private let timer = Timer.publish(
        every: RiverConfiguration.timeStepInterval,
        on: .main,
        in: .common
    ).autoconnect()

    var body: some View {
        ZStack(alignment: .bottom) {
            RiverRealityView(simulation: simulation)
                .ignoresSafeArea()
                .onReceive(timer) { now in
                    let deltaInterval: TimeInterval
                    if let lastTick {
                        deltaInterval = now.timeIntervalSince(lastTick)
                    } else {
                        deltaInterval = RiverConfiguration.timeStepInterval
                    }
                    lastTick = now
                    simulation.step(dt: Float(deltaInterval))
                }

            VStack(spacing: 10) {
                if simulation.guideAssistActive {
                    Text("Guide Assist: Freeing Raft")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                }

                paddleControlsOverlay
            }
            .padding(.bottom, 28)
        }
    }

    private var paddleControlsOverlay: some View {
        HStack(spacing: 16) {
            Button {
                simulation.physics.controls.steering = -1.0
            } label: {
                Label("Left", systemImage: "arrow.turn.up.left")
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0).onEnded { _ in
                    simulation.physics.controls.steering = 0
                }
            )

            Button {
                simulation.physics.controls.forwardPaddle = 1.0
            } label: {
                Label("Paddle", systemImage: "figure.rowing")
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0).onEnded { _ in
                    simulation.physics.controls.forwardPaddle = 0
                }
            )

            Button {
                simulation.physics.controls.steering = 1.0
            } label: {
                Label("Right", systemImage: "arrow.turn.up.right")
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0).onEnded { _ in
                    simulation.physics.controls.steering = 0
                }
            )
        }
    }
}
