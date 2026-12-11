//
//  RiverConfiguration.swift
//  3D Payette Rafting
//
//  Created by David Nishimoto on 12/10/26.
//

import Foundation
import simd

// MARK: - WORLD CONFIGURATION (7-MILE / 11,265.4 METERS & 5 MPH BASE CURRENT)

enum RiverConfiguration {
    static let metersPerMile: Float = 1_609.344
    static let riverLengthMiles: Float = 7.0
    static let mphToMPS: Float = 0.44704

    /// Full 7-mile river length in meters (~11,265.41 m).
    static let riverLength: Float = riverLengthMiles * metersPerMile

    /// Nominal canyon river width in meters (~24 m).
    static let nominalRiverWidthMeters: Float = 24.0

    static let rows = 16

    /// Cell size derived from actual river width so cross-channel scale is exact in meters.
    static var cellSize: Float {
        nominalRiverWidthMeters / Float(rows) // 1.5 m per cell
    }

    /// Total grid columns spanning the full 7-mile river at `cellSize` resolution.
    static var columns: Int {
        Int((riverLength / cellSize).rounded(.up)) // ~7,511 columns
    }

    /// Partition & streaming window settings for 60 fps rendering.
    static let partitionLengthMeters: Float = 60.0
    static let loadAheadMeters: Float = 180.0
    static let unloadBehindMeters: Float = 45.0

    static var riverWidth: Float {
        nominalRiverWidthMeters // 24.0 m
    }

    static let timeStepInterval: TimeInterval = 1.0 / 60.0
    static let timeStep: Float = Float(timeStepInterval)

    /// Payette-inspired current speeds in meters per second (m/s).
    static let baseCurrentSpeedMPS: Float = 5.0 * mphToMPS   // ~2.235 m/s (5.0 mph)
    static let rapidBoostSpeedMPS: Float = 9.0 * mphToMPS   // ~4.023 m/s (9.0 mph)

    /// Raft physical hull dimensions in meters (~3.6 m x 1.8 m).
    static let raftLengthMeters: Float = 3.6
    static let raftWidthMeters: Float = 1.8
    static let raftCollisionRadiusMeters: Float = 1.35

    /// Procedurally distributed boulders across the 7-mile run (avoiding start/finish entry & exit).
    static let obstacles: [SIMD2<Int>] = {
        let cell = Self.nominalRiverWidthMeters / Float(Self.rows)
        let maxCol = Int((Self.riverLength / cell).rounded(.up))
        var list: [SIMD2<Int>] = []
        var col = 18
        var stepIndex = 0

        while col < maxCol - 24 {
            let rowFloat = 8.0 + sin(Float(stepIndex) * 1.35) * 3.8 + cos(Float(stepIndex) * 0.65) * 1.4
            let row = min(max(Int(rowFloat.rounded()), 3), Self.rows - 4)
            list.append(SIMD2<Int>(col, row))

            // Add a paired boulder in heavier rapid zones.
            let worldX = (Float(col) + 0.5) * cell
            if Self.rapidIntensity(atWorldX: worldX) > 0.55 {
                let offsetRow = row > 8 ? row - 4 : row + 4
                list.append(SIMD2<Int>(col + 3, min(max(offsetRow, 3), Self.rows - 4)))
            }

            col += 14 + (stepIndex % 5) * 3
            stepIndex += 1
        }
        return list
    }()

    /// Boulder radii in meters.
    static func obstacleRadiusMeters(for index: Int) -> Float {
        index.isMultiple(of: 2) ? 1.40 : 1.00
    }

    /// Winding canyon centerline Z coordinate (meters) across the full 7-mile downstream X (meters).
    static func centerlineZ(atWorldX x: Float) -> Float {
        let midZ = Self.riverWidth * 0.5
        let broadSinuosity = sin(x * 0.0042) * 5.2
        let midBend = cos(x * 0.013 + 0.7) * 2.4
        let localMeander = sin(x * 0.045 - 0.4) * 1.1
        return midZ + broadSinuosity + midBend + localMeander
    }

    /// Derivative dZ/dX of the winding centerline for downstream tangent calculation.
    static func centerlineSlope(atWorldX x: Float) -> Float {
        let dBroad = cos(x * 0.0042) * 5.2 * 0.0042
        let dMid = -sin(x * 0.013 + 0.7) * 2.4 * 0.013
        let dLocal = cos(x * 0.045 - 0.4) * 1.1 * 0.045
        return dBroad + dMid + dLocal
    }

    /// Unit downstream flow tangent (dx, dz) along the winding canyon centerline.
    static func flowTangent(atWorldX x: Float) -> SIMD2<Float> {
        let slope = Self.centerlineSlope(atWorldX: x)
        return simd_normalize(SIMD2<Float>(1.0, slope))
    }

    /// Actual active channel half-width in meters: widens in pools and constricts in rapids.
    static func channelHalfWidthMeters(atWorldX x: Float) -> Float {
        let rapid = Self.rapidIntensity(atWorldX: x)
        let poolWave = sin(x * 0.0085 + 1.2) * 1.4
        return max(11.2 - rapid * 2.6 + poolWave, 8.0)
    }

    /// Returns a 0...1 rapid intensity across the 7-mile run, building into strong rapids on the right/downstream stretch.
    static func rapidIntensity(atWorldX x: Float) -> Float {
        let mile1Rapid = exp(-pow((x - Self.metersPerMile * 1.3) / 420.0, 2.0)) * 0.55
        let mile3Rapid = exp(-pow((x - Self.metersPerMile * 3.2) / 550.0, 2.0)) * 0.70
        let mile5Rapid = exp(-pow((x - Self.metersPerMile * 5.1) / 600.0, 2.0)) * 0.80

        // Sustained right/downstream rapid push over the final ~2.2 miles.
        let rightSpanStart = Self.riverLength * 0.68
        let rightRamp = Self.smoothstep(edge0: rightSpanStart, edge1: Self.riverLength * 0.94, x: x)
        let rightPeak = exp(-pow((x - Self.riverLength * 0.86) / 950.0, 2.0)) * 0.65

        let combined = max(
            max(mile1Rapid, max(mile3Rapid, mile5Rapid)),
            rightRamp * 0.92 + rightPeak
        )
        return min(max(combined, 0.0), 1.0)
    }

    private static func smoothstep(edge0: Float, edge1: Float, x: Float) -> Float {
        let t = min(max((x - edge0) / max(edge1 - edge0, 0.0001), 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }
}
