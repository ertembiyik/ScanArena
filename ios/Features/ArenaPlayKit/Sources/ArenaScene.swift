import Combine
import RealityKit
import simd
import UIKit

/// The map, its collision, and a first-person player driven by `step`.
final class ArenaScene {

    // MARK: Types

    private enum Tuning {
        static let capsuleRadius: Float = 0.25
        static let capsuleHeight: Float = 1.7
        static let eyeAboveCentre: Float = 0.75
        static let walkSpeed: Float = 3
        static let gravity: Float = 9.8
        static let lookRadiansPerPoint: Float = 0.005
        static let pitchLimit: Float = 1.4
        static let fallLimit: Float = 20
    }

    // MARK: Properties

    let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)

    private(set) var splatChunkCount = 0
    /// The grey LiDAR mesh; collision stays active when it is hidden.
    var isMeshVisible = true {
        didSet { map.model = isMeshVisible ? mapModel : nil }
    }

    private let root = AnchorEntity(world: .zero)
    private let player = Entity()
    private let camera = PerspectiveCamera()
    private let spawn: SIMD3<Float>
    private let map: ModelEntity
    private let mapModel: ModelComponent
    private var yaw: Float = 0
    private var pitch: Float = 0
    private var verticalSpeed: Float = 0
    private var update: any Cancellable?

    // MARK: Lifecycle

    init(geometry: ArenaGeometry, splat: URL?, input: PlayInputView) async throws {
        spawn = geometry.spawn
        view.environment.background = .color(.black)
        view.scene.addAnchor(root)

        var descriptor = MeshDescriptor(name: "arena")
        descriptor.positions = MeshBuffer(geometry.positions)
        descriptor.normals = MeshBuffer(geometry.normals)
        descriptor.primitives = .triangles(geometry.indices)
        let mesh = try await MeshResource(from: [descriptor])

        // Scans are seen from inside; winding is not guaranteed to face the player.
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: .lightGray)
        material.roughness = 0.9
        material.faceCulling = .none
        let mapModel = ModelComponent(mesh: mesh, materials: [material])
        self.mapModel = mapModel
        map = ModelEntity()
        map.model = mapModel
        map.collision = try await CollisionComponent(shapes: [.generateStaticMesh(from: mesh)])
        map.physicsBody = PhysicsBodyComponent(mode: .static)
        root.addChild(map)

        if let splat {
            let chunks = try SplatLoader.entities(contentsOf: splat)
            for chunk in chunks { root.addChild(chunk) }
            splatChunkCount = chunks.count
            // Property observers don't run inside init, so hide the mesh directly.
            isMeshVisible = false
            map.model = nil
        }

        player.position = spawn
        player.components.set(CharacterControllerComponent(radius: Tuning.capsuleRadius, height: Tuning.capsuleHeight))
        camera.camera.fieldOfViewInDegrees = 75
        camera.camera.near = 0.05
        camera.position.y = Tuning.eyeAboveCentre
        let lamp = PointLight()
        lamp.light.intensity = 30000
        lamp.light.attenuationRadius = 12
        camera.addChild(lamp)
        player.addChild(camera)
        root.addChild(player)

        update = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self, weak input] event in
            guard let self, let input else {
                return
            }
            step(deltaTime: Float(event.deltaTime), input: input)
        }
    }

    // MARK: Functions

    private func step(deltaTime: Float, input: PlayInputView) {
        guard deltaTime > 0 else {
            return
        }
        let look = input.consumeLook() * Tuning.lookRadiansPerPoint
        yaw -= look.x
        pitch = min(max(pitch - look.y, -Tuning.pitchLimit), Tuning.pitchLimit)
        player.orientation = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0))
        camera.orientation = simd_quatf(angle: pitch, axis: SIMD3(1, 0, 0))

        let onGround = player.components[CharacterControllerStateComponent.self]?.isOnGround ?? false
        verticalSpeed = onGround ? -1 : verticalSpeed - Tuning.gravity * deltaTime
        let walk = player.orientation.act(SIMD3(input.move.x, 0, -input.move.y)) * Tuning.walkSpeed
        player.moveCharacter(by: (walk + SIMD3(0, verticalSpeed, 0)) * deltaTime, deltaTime: deltaTime, relativeTo: nil)

        if player.position.y < spawn.y - Tuning.fallLimit {
            verticalSpeed = 0
            player.teleportCharacter(to: spawn, relativeTo: nil)
        }
    }
}
