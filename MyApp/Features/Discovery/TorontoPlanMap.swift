import CoreLocation
import SceneKit
import SwiftUI

/// A small, bundled ODbL extract. Coordinates are local metres east/north of
/// the curated venue; there is no geocoder that can substitute a city centre.
struct TorontoMapGeometry: Decodable, Sendable {
    struct Feature: Decodable, Sendable {
        let osmID: Int64
        let kind: String
        let points: [[Double]]
        let height: Double?
        let base: Double?
        let width: Double?
        let name: String?
    }
    let id: String
    let latitude: Double
    let longitude: Double
    let dataDate: String
    let features: [Feature]
    static func load(_ id: String) -> Self? {
        guard let url = Bundle.main.url(forResource: id, withExtension: "json", subdirectory: "Maps"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}

/// Native, one-shot city miniatures. Only the resulting pixels are cached;
/// scrolling cards never retain a running map or a SceneKit view.
@MainActor final class TorontoMapSnapshots {
    static let shared = TorontoMapSnapshots()
    private let images = NSCache<NSString, UIImage>()
    private var pending: [String: Task<UIImage?, Never>] = [:]
    private let queue = DispatchQueue(label: "oracle.venue-maps", qos: .userInitiated)
    init() { images.countLimit = 30 }
    func image(for adventure: TorontoAdventure, size: CGSize) async -> UIImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let key = "\(adventure.id)-\(Int(size.width))-\(Int(size.height))-paper-city-1"
        if let image = images.object(forKey: key as NSString) { return image }
        if let task = pending[key] { return await task.value }
        let task = Task<UIImage?, Never> {
            let image: UIImage? = await withCheckedContinuation { reply in
                queue.async {
                    let image = autoreleasepool {
                        TorontoMapGeometry.load(adventure.id).flatMap { PaperCityRenderer.render($0, size: size) }
                    }
                    reply.resume(returning: image)
                }
            }
            if let image { images.setObject(image, forKey: key as NSString) }
            return image
        }
        pending[key] = task
        let image = await task.value
        pending[key] = nil
        return image
    }
}

private enum PaperCityRenderer {
    static let paper = UIColor(red: 0.94, green: 0.925, blue: 0.88, alpha: 1)
    static let sage = UIColor(red: 0.68, green: 0.76, blue: 0.64, alpha: 1)
    static func material(_ color: UIColor, constant: Bool = false) -> SCNMaterial {
        let value = SCNMaterial()
        value.diffuse.contents = color
        value.lightingModel = constant ? .constant : .blinn
        value.roughness.contents = 1
        value.shininess = 0
        value.isDoubleSided = true
        return value
    }
    static func path(_ points: [[Double]]) -> UIBezierPath {
        let path = UIBezierPath()
        for (i, p) in points.enumerated() where p.count == 2 {
            let point = CGPoint(x: p[0], y: p[1])
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
    static func surface(_ path: UIBezierPath, color: UIColor, elevation: Float = 0) -> SCNNode {
        let shape = SCNShape(path: path, extrusionDepth: 0)
        shape.firstMaterial = material(color)
        let node = SCNNode(geometry: shape)
        node.eulerAngles.x = -.pi / 2
        node.position.y = elevation
        return node
    }
    static func render(_ map: TorontoMapGeometry, size: CGSize) -> UIImage? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let scene = SCNScene()
        scene.background.contents = paper
        let ground = SCNPlane(width: 2600, height: 2600)
        ground.firstMaterial = material(paper)
        let plane = SCNNode(geometry: ground); plane.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(plane)
        let buildings = SCNNode()
        let groundDetails = SCNNode()
        var namedRoads: [String: TorontoMapGeometry.Feature] = [:]
        for feature in map.features {
            if feature.kind == "road" {
                let width = feature.width ?? 2
                let line = path(feature.points).cgPath.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2)
                groundDetails.addChildNode(surface(UIBezierPath(cgPath: line), color: UIColor(red: 0.99, green: 0.98, blue: 0.95, alpha: 1), elevation: 0.2))
                if let name = feature.name, namedRoads[name] == nil { namedRoads[name] = feature }
            } else if feature.kind == "park" || feature.kind == "water" {
                let outline = path(feature.points); outline.close()
                groundDetails.addChildNode(surface(outline, color: feature.kind == "water" ? UIColor(red: 0.66, green: 0.79, blue: 0.8, alpha: 1) : sage, elevation: 0.08))
            } else if feature.kind == "building" {
                let outline = path(feature.points); outline.close()
                // Heights are deliberately softened for a legible paper miniature.
                let base = feature.base ?? 0
                let height = max(2, (feature.height ?? 9.6) - base) * 0.55
                let shape = SCNShape(path: outline, extrusionDepth: height)
                shape.chamferRadius = 0.25
                let tint = CGFloat(abs(feature.osmID % 7)) * 0.007
                let body = material(UIColor(red: 0.83 + tint, green: 0.81 + tint, blue: 0.75 + tint, alpha: 1))
                let roof = material(UIColor(red: 0.92 + tint, green: 0.90 + tint, blue: 0.84 + tint, alpha: 1))
                shape.materials = [roof, body, body, roof, body]
                let node = SCNNode(geometry: shape); node.eulerAngles.x = -.pi / 2
                node.position.y = Float(base * 0.55 + height / 2 + 0.3)
                buildings.addChildNode(node)
            }
        }
        scene.rootNode.addChildNode(groundDetails)
        scene.rootNode.addChildNode(buildings)
        let ambient = SCNNode(); ambient.light = SCNLight(); ambient.light?.type = .ambient
        ambient.light?.intensity = 650; ambient.light?.color = UIColor.white
        scene.rootNode.addChildNode(ambient)
        let sun = SCNNode(); sun.light = SCNLight(); sun.light?.type = .directional
        sun.eulerAngles = SCNVector3(-0.9, -0.55, -0.3)
        sun.light?.intensity = 850; sun.light?.color = UIColor(red: 1, green: 0.98, blue: 0.92, alpha: 1)
        sun.light?.castsShadow = true; sun.light?.shadowRadius = 5; sun.light?.shadowSampleCount = 16
        sun.light?.shadowColor = UIColor(red: 0.25, green: 0.3, blue: 0.24, alpha: 0.2)
        sun.light?.orthographicScale = 1000; sun.light?.zNear = 1; sun.light?.zFar = 2400
        scene.rootNode.addChildNode(sun)
        let camera = SCNNode(); camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = 240
        camera.camera?.zNear = 1; camera.camera?.zFar = 3000
        camera.position = SCNVector3(-320, 820, 720)
        camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene; renderer.pointOfView = camera
        let pixels = CGSize(width: size.width * 2, height: size.height * 2)
        let rendered = renderer.snapshot(atTime: 0, with: pixels, antialiasingMode: .multisampling4X)
        // Use the same camera projection for street names and venue pin. Labels
        // are selected from real mapped roads and remain flat and readable.
        let output = UIGraphicsImageRenderer(size: size)
        return output.image { _ in
            rendered.draw(in: CGRect(origin: .zero, size: size))
            var occupied: [CGRect] = [CGRect(x: size.width/2 - 26, y: size.height/2 - 35, width: 52, height: 50)]
            let roads = namedRoads.values.sorted { ($0.width ?? 0) > ($1.width ?? 0) }
            for road in roads {
                guard occupied.count < 4, let name = road.name else { continue }
                let nearest = road.points.filter { $0.count == 2 }.min { hypot($0[0], $0[1]) < hypot($1[0], $1[1]) }
                guard let p = nearest else { continue }
                let position = renderer.projectPoint(SCNVector3(p[0], 1, -p[1]))
                let point = CGPoint(x: CGFloat(position.x)/2, y: size.height-CGFloat(position.y)/2)
                let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 9, weight: .medium), .foregroundColor: UIColor(red: 0.39, green: 0.43, blue: 0.37, alpha: 1)]
                let label = NSAttributedString(string: name, attributes: attributes)
                let measured = label.size()
                let rect = CGRect(x: point.x-measured.width/2, y: point.y-measured.height/2, width: measured.width, height: measured.height)
                guard CGRect(origin: .zero, size: size).insetBy(dx: 12, dy: 12).contains(rect), !occupied.contains(where: { $0.insetBy(dx: -10, dy: -12).intersects(rect) }) else { continue }
                UIColor.white.withAlphaComponent(0.65).setFill()
                UIBezierPath(roundedRect: rect.insetBy(dx: -4, dy: -2), cornerRadius: 4).fill()
                label.draw(in: rect); occupied.append(rect)
            }
        }
    }
}

extension TorontoAdventure {
    var coordinate: CLLocationCoordinate2D {
        let points: [String: (Double, Double)] = ["ago": (43.6536, -79.3925), "balzacs": (43.6508, -79.3597), "brickworks": (43.6840, -79.3652), "pai": (43.6479, -79.3887), "snakes": (43.6655, -79.4096), "rom": (43.6677, -79.3948), "tiff": (43.6467, -79.3900), "allan": (43.6617, -79.3748), "riverdale": (43.6709, -79.3542), "drom": (43.6480, -79.4045)]
        let p = points[id] ?? (43.6532, -79.3832)
        return .init(latitude: p.0, longitude: p.1)
    }
}

struct TorontoMapCredit: View {
    var body: some View {
        Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
            .font(.system(size: 10)).foregroundStyle(.secondary)
            .accessibilityLabel("Map data: OpenStreetMap contributors, license")
    }
}

struct TorontoPlanMap: View {
    let adventure: TorontoAdventure
    var compact = false
    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(red: 0.94, green: 0.925, blue: 0.88)
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                    VStack(spacing: 0) {
                        Image(systemName: adventure.symbol).font(.system(size: compact ? 13 : 17)).foregroundStyle(.white)
                            .frame(width: compact ? 32 : 40, height: compact ? 32 : 40).background(DiscoveryStyle.forest, in: Circle())
                            .overlay(Circle().stroke(.white, lineWidth: 2)).shadow(color: .black.opacity(0.18), radius: 6, y: 4)
                        Image(systemName: "triangle.fill").font(.system(size: 12)).rotationEffect(.degrees(180))
                            .foregroundStyle(DiscoveryStyle.forest).offset(y: -3)
                    }.offset(y: compact ? -18 : -23)
                } else if failed {
                    Button { failed = false; attempt += 1 } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).accessibilityLabel("Reload map")
                } else { ProgressView().tint(DiscoveryStyle.forest) }
            }.clipped().task(id: "\(Int(geometry.size.width))-\(Int(geometry.size.height))-\(attempt)") {
                let result = await TorontoMapSnapshots.shared.image(for: adventure, size: geometry.size)
                guard !Task.isCancelled else { return }; image = result; failed = result == nil
            }
        }.accessibilityLabel("3D map of \(adventure.venue), \(adventure.area)")
            .accessibilityValue(image == nil ? "Loading" : "Map loaded")
            .accessibilityIdentifier("activity.map.\(adventure.id)")
    }
}
