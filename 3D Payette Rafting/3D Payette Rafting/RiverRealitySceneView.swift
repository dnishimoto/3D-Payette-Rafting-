//
//  RiverRealitySceneView.swift
//  3D Payette Rafting
//
//  Created by David Nishimoto on 12/10/26.
//

import Combine
import Foundation
import RealityKit
import SwiftUI
import UIKit

struct RiverRealityView: UIViewRepresentable {

    @ObservedObject var simulation: RaftGameSimulation

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(
            frame: .zero,
            cameraMode: .nonAR,
            automaticallyConfigureSession: false
        )

        view.environment.background = .color(
            UIColor(red: 0.54, green: 0.74, blue: 0.86, alpha: 1)
        )

        context.coordinator.setup(view: view, simulation: simulation)
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.update(simulation: simulation)
    }

    // MARK: - SCENE COORDINATOR

    final class Coordinator {

        private var anchor: AnchorEntity?
        private var raftEntity: Entity?
        private var cameraEntity: PerspectiveCamera?
        private var waterTiles: [ModelEntity] = []
        private var arrowEntities: [Entity] = []
        private var dropletEntities: [ModelEntity] = []
        private var mistEntities: [ModelEntity] = []
        private var cloudClusters: [(entity: Entity, basePos: SIMD3<Float>, speedX: Float, phase: Float)] = []
        private var birdFlock: [(entity: Entity, center: SIMD3<Float>, radiusX: Float, radiusZ: Float, speed: Float, phase: Float)] = []
        private var lastRevision = -1

        private var calmWaterMat = PhysicallyBasedMaterial()
        private var choppyWaterMat = PhysicallyBasedMaterial()
        private var foamWaterMat = PhysicallyBasedMaterial()
        private var sprayDropletMat = PhysicallyBasedMaterial()
        private var mistMat = PhysicallyBasedMaterial()
        private var guideNormalMat = PhysicallyBasedMaterial()
        private var guideAssistMat = PhysicallyBasedMaterial()

        func setup(view: ARView, simulation: RaftGameSimulation) {
            let sceneAnchor = AnchorEntity(world: .zero)
            anchor = sceneAnchor

            prepareMaterials()
            addLighting(to: sceneAnchor)

            var bedMat = PhysicallyBasedMaterial()
            bedMat.baseColor = .init(tint: UIColor(red: 0.24, green: 0.18, blue: 0.12, alpha: 1))
            bedMat.roughness = .init(floatLiteral: 0.92)

            let riverbed = ModelEntity(
                mesh: .generateBox(
                    size: [
                        RiverConfiguration.riverLength + 30.0,
                        0.5,
                        RiverConfiguration.riverWidth + 50.0
                    ]
                ),
                materials: [bedMat]
            )
            riverbed.position = SIMD3(
                RiverConfiguration.riverLength * 0.5,
                -0.6,
                RiverConfiguration.riverWidth * 0.5
            )
            sceneAnchor.addChild(riverbed)

            createCanyonWalls(in: sceneAnchor)
            createTrees(in: sceneAnchor)
            createWater(in: sceneAnchor)
            createSprayParticles(in: sceneAnchor, spray: simulation.spray)
            createRocks(in: sceneAnchor)
            createRaft(in: sceneAnchor)
            createGuideArrows(in: sceneAnchor)
            createClouds(in: sceneAnchor)
            createBirds(in: sceneAnchor)

            view.scene.addAnchor(sceneAnchor)
            update(simulation: simulation)
        }

        private func prepareMaterials() {
            calmWaterMat.baseColor = .init(tint: UIColor(red: 0.07, green: 0.44, blue: 0.66, alpha: 0.80))
            calmWaterMat.roughness = .init(floatLiteral: 0.10)
            calmWaterMat.blending = .transparent(opacity: .init(floatLiteral: 0.80))

            choppyWaterMat.baseColor = .init(tint: UIColor(red: 0.16, green: 0.56, blue: 0.74, alpha: 0.82))
            choppyWaterMat.roughness = .init(floatLiteral: 0.16)
            choppyWaterMat.blending = .transparent(opacity: .init(floatLiteral: 0.82))

            foamWaterMat.baseColor = .init(tint: UIColor(red: 0.66, green: 0.85, blue: 0.93, alpha: 0.88))
            foamWaterMat.roughness = .init(floatLiteral: 0.24)
            foamWaterMat.blending = .transparent(opacity: .init(floatLiteral: 0.88))

            sprayDropletMat.baseColor = .init(tint: UIColor(red: 0.88, green: 0.95, blue: 1.0, alpha: 0.92))
            sprayDropletMat.roughness = .init(floatLiteral: 0.15)
            sprayDropletMat.blending = .transparent(opacity: .init(floatLiteral: 0.92))

            mistMat.baseColor = .init(tint: UIColor(red: 0.85, green: 0.92, blue: 0.97, alpha: 0.34))
            mistMat.roughness = .init(floatLiteral: 0.80)
            mistMat.blending = .transparent(opacity: .init(floatLiteral: 0.34))

            guideNormalMat.baseColor = .init(tint: UIColor(red: 1.0, green: 0.85, blue: 0.1, alpha: 0.9))
            guideNormalMat.roughness = .init(floatLiteral: 0.35)

            guideAssistMat.baseColor = .init(tint: UIColor(red: 0.20, green: 0.95, blue: 0.55, alpha: 0.95))
            guideAssistMat.roughness = .init(floatLiteral: 0.25)
        }

        private func addLighting(to anchor: AnchorEntity) {
            let sun = DirectionalLight()
            sun.light.color = UIColor(red: 1.0, green: 0.96, blue: 0.88, alpha: 1.0)
            sun.light.intensity = 2800
            sun.light.isRealWorldProxy = false
            sun.look(at: [0, 0, 0], from: [35, 50, 28], relativeTo: nil)
            anchor.addChild(sun)
        }

        // MARK: WINDING CANYON WALLS

        private func createCanyonWalls(in anchor: AnchorEntity) {
            var lowerCliffMat = PhysicallyBasedMaterial()
            lowerCliffMat.baseColor = .init(tint: UIColor(red: 0.42, green: 0.28, blue: 0.19, alpha: 1.0))
            lowerCliffMat.roughness = .init(floatLiteral: 0.90)

            var upperCliffMat = PhysicallyBasedMaterial()
            upperCliffMat.baseColor = .init(tint: UIColor(red: 0.52, green: 0.35, blue: 0.23, alpha: 1.0))
            upperCliffMat.roughness = .init(floatLiteral: 0.88)

            let segmentCount = 24
            let totalSpanX = RiverConfiguration.riverLength + 30.0
            let segLength = totalSpanX / Float(segmentCount)

            for side in [-1.0 as Float, 1.0 as Float] {
                for i in 0..<segmentCount {
                    let t = Float(i)
                    let xPos = -15.0 + (t + 0.5) * segLength
                    let centerZ = RiverConfiguration.centerlineZ(atWorldX: max(xPos, 0.0))
                    let halfW = RiverConfiguration.channelHalfWidthMeters(atWorldX: max(xPos, 0.0))
                    let bankZ = centerZ + side * (halfW + 3.2)

                    let h1 = 5.5 + 2.2 * sin(t * 0.85 + (side > 0 ? 1.2 : 0.0))
                    let h2 = 4.0 + 1.8 * cos(t * 1.35 + (side > 0 ? 0.5 : 2.1))

                    let lowerWall = ModelEntity(
                        mesh: .generateBox(size: [segLength + 0.4, h1, 7.0]),
                        materials: [lowerCliffMat]
                    )
                    lowerWall.position = SIMD3(xPos, h1 * 0.5 - 0.35, bankZ)
                    anchor.addChild(lowerWall)

                    let upperLedge = ModelEntity(
                        mesh: .generateBox(size: [segLength + 0.4, h2, 6.5]),
                        materials: [upperCliffMat]
                    )
                    upperLedge.position = SIMD3(xPos, h1 + h2 * 0.5 - 0.6, bankZ + side * 3.8)
                    anchor.addChild(upperLedge)
                }
            }
        }

        // MARK: TREES ALONG WINDING RIMS

        private func createTrees(in anchor: AnchorEntity) {
            var trunkMat = PhysicallyBasedMaterial()
            trunkMat.baseColor = .init(tint: UIColor(red: 0.28, green: 0.18, blue: 0.11, alpha: 1.0))
            trunkMat.roughness = .init(floatLiteral: 0.92)

            var foliageMatA = PhysicallyBasedMaterial()
            foliageMatA.baseColor = .init(tint: UIColor(red: 0.11, green: 0.34, blue: 0.15, alpha: 1.0))
            foliageMatA.roughness = .init(floatLiteral: 0.82)

            var foliageMatB = PhysicallyBasedMaterial()
            foliageMatB.baseColor = .init(tint: UIColor(red: 0.16, green: 0.42, blue: 0.18, alpha: 1.0))
            foliageMatB.roughness = .init(floatLiteral: 0.80)

            let trunkMesh = MeshResource.generateCylinder(height: 2.4, radius: 0.28)
            let tier1Mesh = MeshResource.generateCone(height: 3.8, radius: 1.75)
            let tier2Mesh = MeshResource.generateCone(height: 3.1, radius: 1.25)

            for side in [-1.0 as Float, 1.0 as Float] {
                for step in 0..<24 {
                    let x = 2.5 + Float(step) * 3.9 + 0.8 * sin(Float(step) * 2.1 + side)
                    let centerZ = RiverConfiguration.centerlineZ(atWorldX: x)
                    let halfW = RiverConfiguration.channelHalfWidthMeters(atWorldX: x)
                    let rimOffset = halfW + 2.6 + 1.4 * abs(cos(Float(step) * 1.7 + side))
                    let z = centerZ + side * rimOffset

                    let groundY: Float = 0.15 + 0.75 * abs(sin(Float(step) * 0.9))
                    let scale: Float = 0.8 + 0.45 * abs(sin(Float(step) * 1.4 + side * 2.0))

                    let tree = Entity()
                    tree.position = SIMD3(x, groundY, z)
                    tree.scale = SIMD3(repeating: scale)

                    let trunk = ModelEntity(mesh: trunkMesh, materials: [trunkMat])
                    trunk.position.y = 1.2
                    tree.addChild(trunk)

                    let mat = step.isMultiple(of: 2) ? foliageMatA : foliageMatB
                    let tier1 = ModelEntity(mesh: tier1Mesh, materials: [mat])
                    tier1.position.y = 3.3
                    tree.addChild(tier1)

                    let tier2 = ModelEntity(mesh: tier2Mesh, materials: [mat])
                    tier2.position.y = 5.0
                    tree.addChild(tier2)

                    anchor.addChild(tree)
                }
            }
        }

        // MARK: WATER SURFACE & SPRAY PARTICLE POOL

        private func createWater(in anchor: AnchorEntity) {
            waterTiles.removeAll()

            let cellSize = RiverConfiguration.cellSize
            let mesh = MeshResource.generatePlane(
                width: cellSize + 0.06,
                depth: cellSize + 0.06
            )

            for z in 0..<RiverConfiguration.rows {
                for x in 0..<RiverConfiguration.columns {
                    let tile = ModelEntity(mesh: mesh, materials: [calmWaterMat])
                    tile.position = SIMD3(
                        (Float(x) + 0.5) * cellSize,
                        0.0,
                        (Float(z) + 0.5) * cellSize
                    )
                    waterTiles.append(tile)
                    anchor.addChild(tile)
                }
            }
        }

        private func createSprayParticles(in anchor: AnchorEntity, spray: WaterSpraySystem) {
            dropletEntities.removeAll()
            mistEntities.removeAll()

            let dropMesh = MeshResource.generateSphere(radius: 1.0)
            for _ in spray.droplets.indices {
                let entity = ModelEntity(mesh: dropMesh, materials: [sprayDropletMat])
                entity.isEnabled = false
                anchor.addChild(entity)
                dropletEntities.append(entity)
            }

            let mistMesh = MeshResource.generateSphere(radius: 1.0)
            for _ in spray.mistPuffs.indices {
                let entity = ModelEntity(mesh: mistMesh, materials: [mistMat])
                entity.isEnabled = false
                anchor.addChild(entity)
                mistEntities.append(entity)
            }
        }

        private func updateWater(river: RiverAutomaton) {
            let cellSize = RiverConfiguration.cellSize

            for z in 0..<RiverConfiguration.rows {
                let worldZ = (Float(z) + 0.5) * cellSize
                for x in 0..<RiverConfiguration.columns {
                    let worldX = (Float(x) + 0.5) * cellSize
                    let index = z * RiverConfiguration.columns + x
                    let water = river.cell(x, z)
                    let tile = waterTiles[index]

                    let centerZ = RiverConfiguration.centerlineZ(atWorldX: worldX)
                    let halfW = RiverConfiguration.channelHalfWidthMeters(atWorldX: worldX)
                    let inChannel = abs(worldZ - centerZ) <= halfW + cellSize * 0.5
                    tile.isEnabled = inChannel
                    if !inChannel { continue }

                    let speedMPS = simd_length(water.velocity)
                    let wave = river.fractalWaveHeightMeters(
                        worldX: worldX,
                        worldZ: worldZ,
                        speedMPS: speedMPS,
                        turbulence: water.turbulence
                    )
                    let height = water.surfaceHeight + wave
                    tile.position.y = height

                    let nextX = worldX + cellSize
                    let nextZ = worldZ + cellSize
                    let hRight = river.cell(x + 1, z).surfaceHeight + river.fractalWaveHeightMeters(
                        worldX: nextX,
                        worldZ: worldZ,
                        speedMPS: speedMPS,
                        turbulence: water.turbulence
                    )
                    let hBelow = river.cell(x, z + 1).surfaceHeight + river.fractalWaveHeightMeters(
                        worldX: worldX,
                        worldZ: nextZ,
                        speedMPS: speedMPS,
                        turbulence: water.turbulence
                    )

                    let tiltZ = -atan2(hRight - height, cellSize) * 0.55
                    let tiltX = atan2(hBelow - height, cellSize) * 0.55
                    tile.orientation = simd_quatf(angle: tiltX, axis: [1, 0, 0]) * simd_quatf(angle: tiltZ, axis: [0, 0, 1])

                    if water.turbulence > 0.52 {
                        tile.model?.materials = [foamWaterMat]
                    } else if water.turbulence > 0.18 {
                        tile.model?.materials = [choppyWaterMat]
                    } else {
                        tile.model?.materials = [calmWaterMat]
                    }
                }
            }
        }

        private func updateSprayParticles(spray: WaterSpraySystem) {
            for i in spray.droplets.indices where i < dropletEntities.count {
                let p = spray.droplets[i]
                let entity = dropletEntities[i]
                entity.isEnabled = p.active
                if p.active {
                    let progress = p.age / max(p.maxAge, 0.01)
                    let fade = max(1.0 - progress * progress, 0.12)
                    let speed = simd_length(p.velocity)
                    let stretch = min(1.0 + speed * 0.18, 2.6)
                    let s = p.baseScale * fade

                    entity.position = p.position
                    entity.scale = SIMD3<Float>(s * stretch, s * 0.72, s * 0.72)

                    if speed > 0.05 {
                        let dir = p.velocity / speed
                        entity.orientation = simd_quatf(from: SIMD3<Float>(1, 0, 0), to: dir)
                    }
                }
            }

            for i in spray.mistPuffs.indices where i < mistEntities.count {
                let p = spray.mistPuffs[i]
                let entity = mistEntities[i]
                entity.isEnabled = p.active
                if p.active {
                    let progress = p.age / max(p.maxAge, 0.01)
                    let swell = 0.55 + sin(progress * .pi) * 0.95
                    let taper = 1.0 - max(progress - 0.65, 0.0) / 0.35 * 0.65
                    let s = p.baseScale * swell * taper
                    entity.position = p.position
                    entity.scale = SIMD3<Float>(s * 1.45, s * 0.62, s * 1.45)
                }
            }
        }

        // MARK: CLOUDS & BIRDS

        private func createClouds(in anchor: AnchorEntity) {
            cloudClusters.removeAll()

            var cloudMat = PhysicallyBasedMaterial()
            cloudMat.baseColor = .init(tint: UIColor(red: 0.97, green: 0.98, blue: 1.0, alpha: 0.92))
            cloudMat.roughness = .init(floatLiteral: 0.95)
            cloudMat.blending = .transparent(opacity: .init(floatLiteral: 0.92))

            let puffMesh = MeshResource.generateSphere(radius: 1.0)

            let cloudSpecs: [(x: Float, y: Float, z: Float, scale: Float, speed: Float)] = [
                (14, 19, 6, 2.4, 0.45),
                (34, 21, 18, 2.9, 0.38),
                (56, 20, 9, 3.2, 0.52),
                (76, 22, 16, 2.7, 0.42),
                (92, 19, 12, 2.5, 0.48)
            ]

            for (idx, spec) in cloudSpecs.enumerated() {
                let cluster = Entity()
                let basePos = SIMD3<Float>(spec.x, spec.y, spec.z)
                cluster.position = basePos

                let offsets: [(SIMD3<Float>, SIMD3<Float>)] = [
                    ([0, 0, 0], [spec.scale * 1.3, spec.scale * 0.65, spec.scale * 0.9]),
                    ([-spec.scale * 0.9, -0.2, 0.2], [spec.scale * 0.9, spec.scale * 0.5, spec.scale * 0.75]),
                    ([spec.scale * 0.95, -0.15, -0.2], [spec.scale * 0.95, spec.scale * 0.55, spec.scale * 0.75])
                ]

                for (off, sc) in offsets {
                    let puff = ModelEntity(mesh: puffMesh, materials: [cloudMat])
                    puff.position = off
                    puff.scale = sc
                    cluster.addChild(puff)
                }

                anchor.addChild(cluster)
                cloudClusters.append((cluster, basePos, spec.speed, Float(idx) * 1.3))
            }
        }

        private func createBirds(in anchor: AnchorEntity) {
            birdFlock.removeAll()

            var bodyMat = PhysicallyBasedMaterial()
            bodyMat.baseColor = .init(tint: UIColor(red: 0.14, green: 0.14, blue: 0.16, alpha: 1.0))
            bodyMat.roughness = .init(floatLiteral: 0.7)

            let bodyMesh = MeshResource.generateBox(size: [0.55, 0.10, 0.16])
            let wingMesh = MeshResource.generateBox(size: [0.22, 0.04, 0.65])

            let centers: [SIMD3<Float>] = [
                [68, 12.5, 11],
                [72, 13.2, 13],
                [65, 12.0, 9],
                [44, 13.5, 12],
                [48, 14.0, 10]
            ]

            for (i, c) in centers.enumerated() {
                let bird = Entity()

                let body = ModelEntity(mesh: bodyMesh, materials: [bodyMat])
                bird.addChild(body)

                let wing = ModelEntity(mesh: wingMesh, materials: [bodyMat])
                wing.position.y = 0.02
                bird.addChild(wing)

                anchor.addChild(bird)
                birdFlock.append((
                    entity: bird,
                    center: c,
                    radiusX: 7.5 + Float(i % 3) * 2.0,
                    radiusZ: 5.5 + Float(i % 2) * 2.2,
                    speed: 0.55 + Float(i) * 0.05,
                    phase: Float(i) * 1.15
                ))
            }
        }

        private func updateSkyEntities(elapsedTime: Float) {
            let spanX = RiverConfiguration.riverLength + 40.0
            for item in cloudClusters {
                let wrappedX = ((item.basePos.x + elapsedTime * item.speedX + 20.0).truncatingRemainder(dividingBy: spanX)) - 20.0
                item.entity.position = SIMD3<Float>(wrappedX, item.basePos.y, item.basePos.z)
            }

            for bird in birdFlock {
                let angle = elapsedTime * bird.speed + bird.phase
                let x = bird.center.x + cos(angle) * bird.radiusX
                let z = bird.center.z + sin(angle) * bird.radiusZ
                let y = bird.center.y + sin(angle * 2.0 + bird.phase) * 0.45

                let dx = -sin(angle) * bird.radiusX
                let dz = cos(angle) * bird.radiusZ
                let heading = atan2(-dz, dx)

                bird.entity.position = SIMD3<Float>(x, y, z)
                let bankRoll = cos(angle) * 0.25
                bird.entity.orientation = simd_quatf(angle: heading, axis: [0, 1, 0]) * simd_quatf(angle: bankRoll, axis: [1, 0, 0])
            }
        }

        // MARK: ROCKS

        private func createRocks(in anchor: AnchorEntity) {
            let cellSize = RiverConfiguration.cellSize
            for (rockIndex, location) in RiverConfiguration.obstacles.enumerated() {
                let radius = RiverConfiguration.obstacleRadiusMeters(for: rockIndex)

                var rockMat = PhysicallyBasedMaterial()
                rockMat.baseColor = .init(
                    tint: UIColor(
                        red: rockIndex.isMultiple(of: 2) ? 0.34 : 0.29,
                        green: rockIndex.isMultiple(of: 2) ? 0.31 : 0.27,
                        blue: rockIndex.isMultiple(of: 2) ? 0.27 : 0.24,
                        alpha: 1.0
                    )
                )
                rockMat.roughness = .init(floatLiteral: 0.88)

                let rock = ModelEntity(
                    mesh: .generateSphere(radius: radius),
                    materials: [rockMat]
                )
                rock.scale = SIMD3(1.15, 0.72, 0.95)
                rock.position = SIMD3(
                    (Float(location.x) + 0.5) * cellSize,
                    radius * 0.22,
                    (Float(location.y) + 0.5) * cellSize
                )

                anchor.addChild(rock)
            }
        }

        // MARK: RAFT & FIRST-PERSON CAMERA

        private func createRaft(in anchor: AnchorEntity) {
            let raftRoot = Entity()
            raftEntity = raftRoot

            var tubeMat = PhysicallyBasedMaterial()
            tubeMat.baseColor = .init(tint: UIColor(red: 0.93, green: 0.28, blue: 0.07, alpha: 1.0))
            tubeMat.roughness = .init(floatLiteral: 0.45)

            var floorMat = PhysicallyBasedMaterial()
            floorMat.baseColor = .init(tint: UIColor(red: 0.20, green: 0.22, blue: 0.24, alpha: 1.0))
            floorMat.roughness = .init(floatLiteral: 0.75)

            let cylinderLength: Float = 3.0
            let pontoonRadius: Float = 0.36
            let cylinderMesh = MeshResource.generateCylinder(height: cylinderLength, radius: pontoonRadius)
            let capMesh = MeshResource.generateSphere(radius: pontoonRadius)

            for sideSign: Float in [-1, 1] {
                let zPos = sideSign * 0.95
                let tube = ModelEntity(mesh: cylinderMesh, materials: [tubeMat])
                tube.orientation = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
                tube.position = SIMD3(0, 0.14, zPos)
                raftRoot.addChild(tube)

                for endSign: Float in [-1, 1] {
                    let cap = ModelEntity(mesh: capMesh, materials: [tubeMat])
                    cap.position = SIMD3(endSign * (cylinderLength * 0.5), 0.14, zPos)
                    raftRoot.addChild(cap)
                }
            }

            let floor = ModelEntity(mesh: .generateBox(size: [3.3, 0.14, 1.65]), materials: [floorMat])
            floor.position.y = -0.02
            raftRoot.addChild(floor)

            let thwartMesh = MeshResource.generateBox(size: [0.34, 0.26, 1.90])
            for xOffset: Float in [-0.75, 0.75] {
                let thwart = ModelEntity(mesh: thwartMesh, materials: [tubeMat])
                thwart.position = SIMD3(xOffset, 0.14, 0)
                raftRoot.addChild(thwart)
            }

            let camera = PerspectiveCamera()
            cameraEntity = camera
            let eyePos = SIMD3<Float>(-0.35, 1.35, 0.0)
            camera.look(at: [10.0, 0.85, 0.0], from: eyePos, relativeTo: raftRoot)

            raftRoot.addChild(camera)
            anchor.addChild(raftRoot)
        }

        private func updateRaft(state: RaftState) {
            guard let raftEntity else { return }

            raftEntity.position = SIMD3(
                state.positionMeters.x,
                0.28 + state.verticalMotionMeters,
                state.positionMeters.y
            )

            let yawQuat = simd_quatf(angle: -state.yaw, axis: [0, 1, 0])
            let pitchQuat = simd_quatf(angle: state.pitch, axis: [0, 0, 1])
            let rollQuat = simd_quatf(angle: state.roll, axis: [1, 0, 0])

            raftEntity.orientation = yawQuat * pitchQuat * rollQuat
        }

        // MARK: GUIDE ARROWS

        private func createGuideArrows(in anchor: AnchorEntity) {
            arrowEntities.removeAll()

            for _ in 0..<7 {
                let arrow = Entity()

                let shaft = ModelEntity(mesh: .generateBox(size: [1.3, 0.08, 0.18]), materials: [guideNormalMat])
                let arrowHead = ModelEntity(mesh: .generateBox(size: [0.38, 0.10, 0.55]), materials: [guideNormalMat])
                arrowHead.position.x = 0.72

                arrow.addChild(shaft)
                arrow.addChild(arrowHead)
                anchor.addChild(arrow)
                arrowEntities.append(arrow)
            }
        }

        private func updateGuide(simulation: RaftGameSimulation) {
            let raftPos = simulation.raft.positionMeters
            let laneMeters = simulation.guide.recommendedLaneMeters
            let assisting = simulation.guide.isAssistingRecovery
            let maxX = RiverConfiguration.riverLength - RiverConfiguration.cellSize * 2.0
            let activeMat = assisting ? guideAssistMat : guideNormalMat

            for index in arrowEntities.indices {
                let arrow = arrowEntities[index]
                for child in arrow.children {
                    if let model = child as? ModelEntity {
                        model.model?.materials = [activeMat]
                    }
                }

                let distanceMeters = Float(index + 1) * 6.0
                let x = min(raftPos.x + distanceMeters, maxX)
                let windCenter = RiverConfiguration.centerlineZ(atWorldX: x)
                let blendedLane = (laneMeters + windCenter) * 0.5
                let targetZ = raftPos.y + (blendedLane - raftPos.y) * min(distanceMeters / 24.0, 1.0)
                let direction = assisting
                    ? simulation.guide.recoveryDirection
                    : simulation.guide.arrowDirection(from: SIMD2(x, targetZ))

                arrow.position = SIMD3(x, 0.42, targetZ)

                let angle = atan2(direction.y, direction.x)
                arrow.orientation = simd_quatf(angle: -angle, axis: [0, 1, 0])
            }
        }

        func update(simulation: RaftGameSimulation) {
            guard lastRevision != simulation.revision else { return }
            lastRevision = simulation.revision

            updateWater(river: simulation.river)
            updateSprayParticles(spray: simulation.spray)
            updateSkyEntities(elapsedTime: simulation.river.elapsedTime)
            updateRaft(state: simulation.raft)
            updateGuide(simulation: simulation)
        }
    }
}
