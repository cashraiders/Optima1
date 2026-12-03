import SceneKit
import UIKit
import simd

enum OLGlobeMesh {
    private static let earthLatitudes = 96
    private static let earthLongitudes = 192
    private static let pathSides = 7

    static func sphere(radius: Float) -> SCNGeometry {
        var positions: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var coordinates: [CGPoint] = []
        var indices: [UInt32] = []
        let vertexCount = (earthLatitudes + 1) * (earthLongitudes + 1)
        positions.reserveCapacity(vertexCount)
        normals.reserveCapacity(vertexCount)
        coordinates.reserveCapacity(vertexCount)
        indices.reserveCapacity(earthLatitudes * earthLongitudes * 6)

        for row in 0...earthLatitudes {
            for column in 0...earthLongitudes {
                let u = Float(column) / Float(earthLongitudes)
                let v = Float(row) / Float(earthLatitudes)
                let unit = OLGlobeCoordinate.scenePoint(latitude: (.pi * 0.5) - v * .pi, longitude: u * .pi * 2 - .pi)
                positions.append(OLGlobeCoordinate.scn(unit * radius))
                normals.append(OLGlobeCoordinate.scn(unit))
                coordinates.append(CGPoint(x: CGFloat(u), y: CGFloat(v)))
                appendSphereCell(row: row, column: column, indices: &indices)
            }
        }

        let sources = [
            SCNGeometrySource(vertices: positions),
            SCNGeometrySource(normals: normals),
            SCNGeometrySource(textureCoordinates: coordinates)
        ]

        return SCNGeometry(sources: sources, elements: [triangles(indices)])
    }

    static func makeGrid(radius: Float, primary: Bool) -> SCNGeometry {
        let meridians = stride(from: -180, to: 180, by: 30).filter { ($0 % 90 == 0) == primary }
        let parallels = stride(from: -60, through: 60, by: 30).filter { ($0 == 0) == primary }
        let vertical = meridians.map { meridian(at: OLGlobeCoordinate.radians(Float($0)), radius: radius) }
        let horizontal = parallels.map { parallel(at: OLGlobeCoordinate.radians(Float($0)), radius: radius) }
        return lines(vertical + horizontal)
    }

    static func orbit(track: OLGlobeTrack, selected: Bool) -> SCNGeometry? {
        let paths = viableOrbitSections(of: track.path)
        guard paths.contains(where: { $0.count > 1 }) else { return nil }

        let stroke: Float = selected ? 0.0054 : 0.0034
        let radius = stroke * min(max(1, track.frameRadius * 0.7), 8)
        var vertices: [SCNVector3] = []
        var indices: [UInt32] = []
        for path in paths where path.count > 1 {
            appendTube(through: path, radius: radius, vertices: &vertices, indices: &indices)
        }

        return SCNGeometry(sources: [SCNGeometrySource(vertices: vertices)], elements: [triangles(indices)])
    }

    static func viableOrbitSections(of points: [OLGlobePoint]) -> [[SIMD3<Float>]] {
        var sections: [[SIMD3<Float>]] = []
        var active: [SIMD3<Float>] = []
        for point in points {
            let position = point.scenePosition
            guard point.isFinite, simd_length(position) >= 0.9999 else {
                finishSection(&active, sections: &sections)
                continue
            }
            let previous = active.last
            if previous.map({ simd_distance_squared(position, $0) > 1e-10 }) ?? true {
                active.append(position)
            }
        }
        finishSection(&active, sections: &sections)
        if sections.count == 1 {
            closeOrbitIfComplete(&sections[0])
        }
        return sections
    }

    static func guide(at angleDegrees: Float, radius: Float, depth: Float) -> SCNGeometry {
        let angle = OLGlobeCoordinate.radians(angleDegrees)
        let transform = simd_quatf(angle: angle, axis: SIMD3<Float>(0, 0, 1))
        let samples = (0...160).map { index in
            let phase = Float(index) * OLGlobeCoordinate.fullTurn / 160
            let point = SIMD3<Float>(cos(phase) * radius, depth, sin(phase) * radius)
            return transform.act(point)
        }
        return lines([samples])
    }

    private static func appendSphereCell(row: Int, column: Int, indices: inout [UInt32]) {
        guard row < earthLatitudes, column < earthLongitudes else { return }
        let width = earthLongitudes + 1
        let topLeft = UInt32(row * width + column)
        let bottomLeft = topLeft + UInt32(width)
        indices += [topLeft, bottomLeft, topLeft + 1, topLeft + 1, bottomLeft, bottomLeft + 1]
    }

    private static func meridian(at longitude: Float, radius: Float) -> [SIMD3<Float>] {
        (0...100).map { index in
            let latitude = .pi * (Float(index) / 100 - 0.5)
            return OLGlobeCoordinate.scenePoint(latitude: latitude, longitude: longitude, radius: radius)
        }
    }

    private static func parallel(at latitude: Float, radius: Float) -> [SIMD3<Float>] {
        (0...180).map { index in
            let longitude = OLGlobeCoordinate.fullTurn * Float(index) / 180
            return OLGlobeCoordinate.scenePoint(latitude: latitude, longitude: longitude, radius: radius)
        }
    }

    private static func lines(_ paths: [[SIMD3<Float>]]) -> SCNGeometry {
        var positions: [SCNVector3] = []
        var indices: [UInt32] = []
        for path in paths where path.count > 1 {
            let start = UInt32(positions.count)
            positions += path.map(OLGlobeCoordinate.scn)
            for index in 1..<path.count {
                indices += [start + UInt32(index - 1), start + UInt32(index)]
            }
        }
        let source = SCNGeometrySource(vertices: positions)
        let data = indices.withUnsafeBytes { Data($0) }
        let element = SCNGeometryElement(data: data, primitiveType: .line, primitiveCount: indices.count / 2, bytesPerIndex: MemoryLayout<UInt32>.size)
        return SCNGeometry(sources: [source], elements: [element])
    }

    private static func triangles(_ indices: [UInt32]) -> SCNGeometryElement {
        SCNGeometryElement(indices: indices, primitiveType: .triangles)
    }

    private static func finishSection(_ active: inout [SIMD3<Float>], sections: inout [[SIMD3<Float>]]) {
        if active.count > 1 {
            sections.append(active)
        }
        active.removeAll(keepingCapacity: true)
    }

    private static func closeOrbitIfComplete(_ path: inout [SIMD3<Float>]) {
        guard path.count >= 4 else { return }
        let closing = simd_distance(path[0], path[path.count - 1])
        let edgeSpan = max(simd_distance(path[0], path[1]), simd_distance(path[path.count - 2], path[path.count - 1]))
        if closing > 1e-5, closing <= edgeSpan * 1.65 {
            path.append(path[0])
        }
    }

    private static func appendTube(through path: [SIMD3<Float>], radius: Float, vertices: inout [SCNVector3], indices: inout [UInt32]) {
        let offset = UInt32(vertices.count)
        for index in path.indices {
            let tangent = tangent(in: path, at: index)
            let reference = abs(tangent.y) < 0.94 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(1, 0, 0)
            let right = simd_normalize(simd_cross(tangent, reference))
            let up = simd_cross(tangent, right)
            vertices += tubeSection(at: path[index], right: right, up: up, radius: radius)
        }

        for segment in 0..<(path.count - 1) {
            appendTubeFaces(start: offset + UInt32(segment * pathSides), indices: &indices)
        }
    }

    private static func tangent(in path: [SIMD3<Float>], at index: Int) -> SIMD3<Float> {
        let left = path[max(index - 1, 0)]
        let right = path[min(index + 1, path.count - 1)]
        let direction = right - left
        if simd_length_squared(direction) > 1e-12 { return simd_normalize(direction) }
        return SIMD3<Float>(0, 0, 1)
    }

    private static func tubeSection(at point: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>, radius: Float) -> [SCNVector3] {
        (0..<pathSides).map { side in
            let phase = OLGlobeCoordinate.fullTurn * Float(side) / Float(pathSides)
            let offset = (right * cos(phase) + up * sin(phase)) * radius
            return OLGlobeCoordinate.scn(point + offset)
        }
    }

    private static func appendTubeFaces(start: UInt32, indices: inout [UInt32]) {
        let width = UInt32(pathSides)
        for side in 0..<width {
            let current = start + side
            let next = start + (side + 1) % width
            indices += [current, next, current + width, next, next + width, current + width]
        }
    }
}
