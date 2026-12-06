import CryptoKit
import RealityKit
import UIKit

/// A shared mesh, at most three personalized GPU materials, and bounded stills.
/// Lazy library cells never own an ARView.
@MainActor final class TribeBookResources {
    static let shared = TribeBookResources()
    // Use the lightweight native key/fill/rim rig by default. Preserve the
    // compiled HDR as an optional art-direction enhancement.
    static let studioEnvironmentEnabled = false
    private var environmentTask: Task<EnvironmentResource?, Never>?
    private(set) var environmentLoaded = false
    private var template: Entity?
    private var templateTask: Task<Entity, Error>?
    private var materials: [String: PhysicallyBasedMaterial] = [:]
    private var materialTasks: [String: Task<PhysicallyBasedMaterial, Error>] = [:]
    private var recent: [String] = []
    let stills = NSCache<NSString, UIImage>()
    init() { stills.totalCostLimit = 16 * 1024 * 1024 }
    func environment() async -> EnvironmentResource? {
        guard Self.studioEnvironmentEnabled else { return nil }
        if let environmentTask { return await environmentTask.value }
        let task = Task { @MainActor in try? await EnvironmentResource(named: "TribeStudio", in: .main) }
        environmentTask = task
        let value = await task.value
        environmentLoaded = value != nil
        return value
    }
    func model() async throws -> Entity {
        if let template { return template.clone(recursive: true) }
        let task: Task<Entity, Error>
        if let pending = templateTask { task = pending }
        else {
            task = Task { @MainActor in try await Entity(named: "TribeBook", in: .main) }
            templateTask = task
        }
        do {
            let model = try await task.value
            template = model; templateTask = nil
            return model.clone(recursive: true)
        } catch { templateTask = nil; throw error }
    }
    func material(_ person: TribeBookPerson) async throws -> PhysicallyBasedMaterial {
        let key = person.cacheKey
        if let cached = materials[key] { touch(key); return cached }
        if let pending = materialTasks[key] { return try await pending.value }
        let task = Task { @MainActor () throws -> PhysicallyBasedMaterial in
            guard let cg = TribeCoverTexture.make(person).cgImage else { throw TribeBookRenderer.BookLoadError.invalidTexture }
            let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
            let color = try TextureResource(image: cg, withName: "book-color-\(digest)", options: .init(semantic: .color))
            let normalCG = try await TribeCoverTexture.makeNormal(person)
            let normal = try TextureResource(image: normalCG, withName: "book-normal-\(digest)", options: .init(semantic: .normal))
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(texture: .init(color))
            material.normal = .init(texture: .init(normal))
            material.roughness = .init(floatLiteral: 0.80)
            material.metallic = .init(floatLiteral: 0)
            return material
        }
        materialTasks[key] = task
        do {
            let material = try await task.value
            materials[key] = material; materialTasks[key] = nil; touch(key)
            while recent.count > 3 { materials[recent.removeFirst()] = nil }
            return material
        } catch { materialTasks[key] = nil; throw error }
    }
    private func touch(_ key: String) { recent.removeAll { $0 == key }; recent.append(key) }
    func saveStill(_ image: UIImage, key: String) {
        let thumb = image.preparingThumbnail(of: CGSize(width: 400, height: 500)) ?? image
        stills.setObject(thumb, forKey: key as NSString, cost: Int(thumb.size.width*thumb.size.height*thumb.scale*thumb.scale*4))
    }
}
