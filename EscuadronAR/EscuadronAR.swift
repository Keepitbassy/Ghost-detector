import SwiftUI
import RealityKit
import ARKit
import Combine
import AVFoundation
import UIKit
import GameController

// ESCUADRÓN COMETA AR
// Your ship flies around your real room while you stay seated and watch
// through the phone. The LiDAR mesh makes walls and furniture solid:
// ships slide along them, hide behind them, and shots crash into them.

@main
struct EscuadronARApp: App {
    var body: some SwiftUI.Scene {
        WindowGroup {
            GameView()
                .preferredColorScheme(.dark)
                .statusBarHidden()
        }
    }
}

// MARK: - HUD

struct ScreenArrow: Equatable {
    let point: CGPoint
    let angle: CGFloat
}

struct GameView: View {
    @StateObject private var game = GameEngine()

    var body: some View {
        GeometryReader { geo in
            content(landscape: geo.size.width > geo.size.height)
        }
    }

    private func content(landscape: Bool) -> some View {
        ZStack {
            GameARView(game: game)
                .ignoresSafeArea()

            Color.red.opacity(game.hitFlash)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            // Points to your ship when it leaves the screen
            if game.phase == .playing, let arrow = game.shipArrow {
                Image(systemName: "arrowtriangle.up.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.cyan)
                    .shadow(color: .cyan, radius: 6)
                    .rotationEffect(.radians(Double(arrow.angle)))
                    .position(arrow.point)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            VStack(spacing: 10) {
                if landscape {
                    HStack(alignment: .top, spacing: 12) {
                        if game.phase == .playing { radar }
                        topBar
                    }
                } else {
                    topBar
                    if game.phase == .playing {
                        HStack {
                            radar
                            Spacer()
                        }
                    }
                }
                Spacer()
                if game.phase == .playing {
                    if game.padConnected {
                        HStack {
                            Label("Control conectado", systemImage: "gamecontroller.fill")
                                .font(.caption.monospaced().bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(.black.opacity(0.5), in: Capsule())
                                .foregroundStyle(.cyan)
                            Spacer()
                        }
                        .allowsHitTesting(false)
                    } else {
                        controls
                    }
                }
            }
            .padding()

            if let banner = game.banner {
                Text(banner)
                    .font(.system(size: 32, weight: .black, design: .monospaced))
                    .foregroundStyle(.yellow)
                    .shadow(color: .orange, radius: 8)
                    .multilineTextAlignment(.center)
                    .padding(.top, landscape ? 90 : 200)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
            }

            switch game.phase {
            case .scanning: startPanel(landscape: landscape)
            case .gameOver: gameOverPanel
            case .playing: EmptyView()
            }
        }
    }

    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("PUNTOS")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                Text(String(format: "%06d", game.score))
                    .font(.title2.monospaced().bold())
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text("OLEADA \(game.wave)")
                    .font(.caption.monospaced().bold())
                HStack(spacing: 6) {
                    if game.invincible {
                        Image(systemName: "shield.fill").foregroundStyle(.cyan)
                    }
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.15))
                        Capsule()
                            .fill(game.shield > 0.4 ? Color.cyan : Color.red)
                            .frame(width: 120 * game.shield)
                    }
                    .frame(width: 120, height: 10)
                }
            }
        }
        .padding(12)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
        .allowsHitTesting(false)
    }

    private var radar: some View {
        let size: CGFloat = 96
        return ZStack {
            Circle().fill(Color.black.opacity(0.5))
            Circle().stroke(Color.green.opacity(0.6), lineWidth: 1)
            Circle().stroke(Color.green.opacity(0.25), lineWidth: 1)
                .frame(width: size / 2, height: size / 2)
            Image(systemName: "location.north.fill")
                .font(.system(size: 10))
                .foregroundStyle(.cyan)
            ForEach(Array(game.radarDots.enumerated()), id: \.offset) { _, p in
                Circle()
                    .fill(Color.red)
                    .frame(width: 7, height: 7)
                    .offset(x: p.x * size * 0.45, y: -p.y * size * 0.45)
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }

    private var controls: some View {
        HStack(alignment: .bottom) {
            Joystick { game.stick = $0 }
            Spacer()
            HStack(alignment: .bottom, spacing: 12) {
                VStack(spacing: 12) {
                    HoldButton(systemImage: "arrow.up", size: 56, tint: .cyan) { game.climbUp = $0 }
                    HoldButton(systemImage: "arrow.down", size: 56, tint: .cyan) { game.climbDown = $0 }
                }
                VStack(spacing: 12) {
                    Button {
                        game.barrelRoll()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .background(Circle().fill(Color.yellow.opacity(0.45)))
                            .overlay(Circle().stroke(Color.yellow, lineWidth: 2))
                    }
                    HoldButton(systemImage: "scope", size: 84, tint: .red) { game.firing = $0 }
                }
            }
        }
    }

    private func startPanel(landscape: Bool) -> some View {
        let title = Text("ESCUADRÓN\nCOMETA AR")
            .font(.system(size: landscape ? 28 : 34, weight: .black, design: .monospaced))
            .multilineTextAlignment(.center)
            .foregroundStyle(.cyan)
        let status = Text(game.meshReady
                          ? "Cuarto escaneado. ¡Listos para despegar!"
                          : "Mueve el teléfono despacio por el cuarto para escanearlo…")
            .font(.callout.monospaced())
            .multilineTextAlignment(.center)
        let help = VStack(alignment: .leading, spacing: 8) {
            Label("Joystick: mueve tu nave por el cuarto", systemImage: "gamecontroller.fill")
            Label("Flechas: subir y bajar", systemImage: "arrow.up.arrow.down")
            Label("Botón rojo: disparar (apunta solo)", systemImage: "scope")
            Label("Botón amarillo: giro de barril, esquiva todo", systemImage: "arrow.triangle.2.circlepath")
            Label("Escóndete detrás de tus muebles", systemImage: "sofa.fill")
            Label(game.padConnected
                  ? "Control: stick izq. mover · RT/A disparar · RB/LB subir/bajar · B giro · A despegar"
                  : "También puedes conectar un control (Xbox, PlayStation…)",
                  systemImage: "gamecontroller")
        }
        .font(.footnote)
        let button = Button {
            game.start()
        } label: {
            Text("DESPEGAR")
                .font(.title3.monospaced().bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .buttonStyle(.borderedProminent)
        .tint(.cyan)
        .disabled(!game.meshReady)

        return Group {
            if landscape {
                HStack(spacing: 24) {
                    VStack(spacing: 14) { title; status; button }
                    help
                }
                .frame(maxWidth: 720)
            } else {
                VStack(spacing: 16) { title; status; help; button }
            }
        }
        .padding(24)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 20))
        .padding(landscape ? 12 : 24)
    }

    private var gameOverPanel: some View {
        VStack(spacing: 14) {
            Text("MISIÓN FALLIDA")
                .font(.system(size: 30, weight: .black, design: .monospaced))
                .foregroundStyle(.red)
            Text("Puntos: \(game.score)")
                .font(.title3.monospaced())
            Text("Récord: \(game.best)   ·   Oleada \(game.wave)")
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
            Button {
                game.start()
            } label: {
                Text("OTRA VEZ")
                    .font(.title3.monospaced().bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(.cyan)
        }
        .padding(24)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 20))
        .padding(24)
    }
}

struct Joystick: View {
    let onChange: (SIMD2<Float>) -> Void
    @State private var knob: CGSize = .zero
    private let radius: CGFloat = 62

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.35))
                .overlay(Circle().stroke(Color.cyan.opacity(0.7), lineWidth: 2))
                .frame(width: radius * 2, height: radius * 2)
            Circle()
                .fill(Color.cyan.opacity(0.85))
                .frame(width: 54, height: 54)
                .offset(knob)
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    var t = g.translation
                    let len = sqrt(t.width * t.width + t.height * t.height)
                    if len > radius {
                        t.width *= radius / len
                        t.height *= radius / len
                    }
                    knob = t
                    onChange(SIMD2<Float>(Float(t.width / radius), Float(-t.height / radius)))
                }
                .onEnded { _ in
                    knob = .zero
                    onChange(SIMD2<Float>(0, 0))
                }
        )
    }
}

struct HoldButton: View {
    let systemImage: String
    var size: CGFloat = 60
    var tint: Color = .cyan
    let onChange: (Bool) -> Void
    @State private var pressed = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.38, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(tint.opacity(pressed ? 0.85 : 0.45)))
            .overlay(Circle().stroke(tint, lineWidth: 2))
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !pressed {
                            pressed = true
                            onChange(true)
                        }
                    }
                    .onEnded { _ in
                        pressed = false
                        onChange(false)
                    }
            )
    }
}

struct GameARView: UIViewRepresentable {
    let game: GameEngine

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        let game = self.game
        Task { @MainActor in game.attach(view) }
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {}
}

// MARK: - Game objects

final class Enemy {
    let entity: Entity
    var velocity: SIMD3<Float>
    var hp: Int
    var fireIn: Float
    let speed: Float
    var orbitSign: Float
    let phase: Float

    init(entity: Entity, velocity: SIMD3<Float>, hp: Int, fireIn: Float, speed: Float, orbitSign: Float) {
        self.entity = entity
        self.velocity = velocity
        self.hp = hp
        self.fireIn = fireIn
        self.speed = speed
        self.orbitSign = orbitSign
        self.phase = Float.random(in: 0...6.28)
    }
}

final class Projectile {
    let entity: Entity
    var velocity: SIMD3<Float>
    var life: Float

    init(entity: Entity, velocity: SIMD3<Float>, life: Float) {
        self.entity = entity
        self.velocity = velocity
        self.life = life
    }
}

final class Debris {
    let entity: Entity
    var velocity: SIMD3<Float>
    var life: Float
    let maxLife: Float
    let gravity: Float

    init(entity: Entity, velocity: SIMD3<Float>, life: Float, gravity: Float = 1.5) {
        self.entity = entity
        self.velocity = velocity
        self.life = life
        self.maxLife = life
        self.gravity = gravity
    }
}

// MARK: - Game logic

@MainActor
final class GameEngine: ObservableObject {
    enum Phase { case scanning, playing, gameOver }

    @Published private(set) var phase: Phase = .scanning
    @Published private(set) var score = 0
    @Published private(set) var best = UserDefaults.standard.integer(forKey: "bestScore")
    @Published private(set) var wave = 1
    @Published private(set) var shield: Double = 1
    @Published private(set) var banner: String?
    @Published private(set) var hitFlash: Double = 0
    @Published private(set) var invincible = false
    @Published private(set) var meshReady = false
    @Published private(set) var radarDots: [CGPoint] = []
    @Published private(set) var shipArrow: ScreenArrow?

    // Controls (set by the HUD)
    var firing = false
    var stick = SIMD2<Float>(0, 0)
    var climbUp = false
    var climbDown = false

    // Gamepad (Xbox, PlayStation, Backbone, Kishi…)
    @Published private(set) var padConnected = false
    private var padStick = SIMD2<Float>(0, 0)
    private var padClimb: Float = 0
    private var padFire = false
    private var lastRollButton = false
    private var lastStartButton = false

    private let hasLiDAR = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
    private weak var arView: ARView?
    private let root = AnchorEntity(world: .zero)
    private var updateSub: Cancellable?

    // Player ship
    private var ship: Entity?
    private var shadow: ModelEntity?
    private var shipPos = SIMD3<Float>(0, 0, 0)
    private var shipVel = SIMD3<Float>(0, 0, 0)
    private var shipYaw: Float = 0
    private var shipPitch: Float = 0
    private var shipBank: Float = 0
    private var rollTime: Float = 0
    private var rollCooldown: Float = 0
    private var trailTimer: Float = 0
    private let rollDuration: Float = 0.6

    /// Size of every ship. 1.0 = original size; 0.35 = 35 %.
    private let shipScale: Float = 0.35

    /// The battle stays inside this zone (in metres) around where you take off,
    /// so you can hold the phone still and see all the action.
    private let arenaRadius: Float = 0.8
    private let arenaHeight: Float = 0.4
    private var arenaCenter = SIMD3<Float>(0, 0, 0)

    private var enemies: [Enemy] = []
    private var lasers: [Projectile] = []
    private var bolts: [Projectile] = []
    private var debris: [Debris] = []

    private var clock: Float = 0
    private var scanTime: Float = 0
    private var checkTimer: Float = 0
    private var fireCooldown: Float = 0
    private var leftGun = false
    private var spawnTimer: Float = 0
    private var toSpawn = 0
    private var hudTimer: Float = 0
    private var bannerTimer: Float = 0
    private var invincibleTimer: Float = 0

    private let audio = GameAudio()
    private let tap = UIImpactFeedbackGenerator(style: .rigid)
    private let notify = UINotificationFeedbackGenerator()

    private lazy var laserMesh = MeshResource.generateBox(size: SIMD3<Float>(0.004, 0.004, 0.06))
    private lazy var laserMaterial = UnlitMaterial(color: UIColor(red: 0.3, green: 1, blue: 0.4, alpha: 1))
    private lazy var boltMesh = MeshResource.generateSphere(radius: 0.009)
    private lazy var boltMaterial = UnlitMaterial(color: UIColor(red: 1, green: 0.25, blue: 0.2, alpha: 1))
    private lazy var trailMesh = MeshResource.generateBox(size: 0.005)
    private lazy var trailMaterial = UnlitMaterial(color: UIColor(red: 0.4, green: 0.9, blue: 1, alpha: 1))

    // MARK: Setup

    func attach(_ view: ARView) {
        arView = view
        view.scene.addAnchor(root)

        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        config.environmentTexturing = .automatic
        if hasLiDAR {
            config.sceneReconstruction = .mesh
            view.environment.sceneUnderstanding.options.insert(.occlusion)
            view.environment.sceneUnderstanding.options.insert(.collision)
        }
        view.session.run(config)

        updateSub = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            self?.update(dt: Float(event.deltaTime))
        }
    }

    func start() {
        guard let view = arView else { return }
        clearAll()
        score = 0
        wave = 1
        shield = 1
        invincible = false
        invincibleTimer = 0
        rollTime = 0
        rollCooldown = 0

        // Put the ship 1.2 m in front of you, facing away.
        let cam = view.cameraTransform
        let f = horizontalForward(cam)
        shipPos = cam.translation + f * 1.3 + SIMD3<Float>(0, -0.3, 0)
        arenaCenter = shipPos
        shipVel = SIMD3<Float>(0, 0, 0)
        shipYaw = atan2(-f.x, -f.z)
        shipPitch = 0
        shipBank = 0
        if ship == nil {
            let s = makePlayerShip()
            root.addChild(s)
            ship = s
            var mat = UnlitMaterial(color: .cyan)
            mat.blending = .transparent(opacity: 0.35)
            let discSize = 0.22 * shipScale
            let disc = ModelEntity(mesh: .generatePlane(width: discSize, depth: discSize, cornerRadius: discSize / 2), materials: [mat])
            root.addChild(disc)
            shadow = disc
        }
        ship?.isEnabled = true
        ship?.position = shipPos

        phase = .playing
        tap.prepare()
        beginWave()
    }

    func barrelRoll() {
        guard phase == .playing, rollCooldown <= 0 else { return }
        rollTime = rollDuration
        rollCooldown = 1.6
        invincibleTimer = 0.9
        invincible = true
        audio.play(.warp)
        tap.impactOccurred(intensity: 0.9)
    }

    private func beginWave() {
        toSpawn = 3 + wave * 2
        spawnTimer = 1.5
        showBanner("OLEADA \(wave)")
        audio.play(.warp)
    }

    private func gameOver() {
        phase = .gameOver
        firing = false
        banner = nil
        shipArrow = nil
        spawnSparks(at: shipPos, color: .cyan, count: 24, speed: 0.8, size: 0.012)
        spawnSparks(at: shipPos, color: .white, count: 10, speed: 0.5, size: 0.016)
        ship?.isEnabled = false
        shadow?.isEnabled = false
        audio.play(.boom)
        if score > best {
            best = score
            UserDefaults.standard.set(score, forKey: "bestScore")
        }
        for b in bolts { b.entity.removeFromParent() }
        bolts.removeAll()
        notify.notificationOccurred(.error)
    }

    private func clearAll() {
        for e in enemies { e.entity.removeFromParent() }
        for l in lasers { l.entity.removeFromParent() }
        for b in bolts { b.entity.removeFromParent() }
        enemies.removeAll()
        lasers.removeAll()
        bolts.removeAll()
        radarDots = []
        firing = false
    }

    private func showBanner(_ text: String, seconds: Float = 1.8) {
        banner = text
        bannerTimer = seconds
    }

    // MARK: Frame update

    private func update(dt rawDt: Float) {
        let dt = min(rawDt, 0.05)
        clock += dt
        guard let view = arView else { return }
        let cam = view.cameraTransform

        if bannerTimer > 0 {
            bannerTimer -= dt
            if bannerTimer <= 0 { banner = nil }
        }
        if hitFlash > 0 { hitFlash = max(0, hitFlash - Double(dt) * 2.5) }
        updateDebris(dt)
        readGamepad()

        switch phase {
        case .scanning:
            checkScan(dt)
            return
        case .gameOver:
            return
        case .playing:
            break
        }

        if invincibleTimer > 0 {
            invincibleTimer -= dt
            if invincibleTimer <= 0 { invincible = false }
        }
        rollCooldown -= dt

        updateShip(dt, cam: cam)

        fireCooldown -= dt
        if (firing || padFire) && fireCooldown <= 0 {
            fireLaser()
            fireCooldown = 0.18
        }

        if toSpawn > 0 {
            spawnTimer -= dt
            if spawnTimer <= 0 && enemies.count < 5 {
                if spawnEnemy(cam: cam) { toSpawn -= 1 }
                spawnTimer = Float.random(in: 0.8...1.8)
            }
        } else if enemies.isEmpty {
            score += 250 * wave
            shield = min(1, shield + 0.15)
            wave += 1
            beginWave()
        }

        updateEnemies(dt)
        updateLasers(dt)
        updateBolts(dt)

        hudTimer -= dt
        if hudTimer <= 0 {
            hudTimer = 0.1
            updateRadar(cam: cam)
            updateShipArrow(cam: cam)
        }
    }

    /// Reads whichever game controller is connected. Works alongside the touch controls.
    private func readGamepad() {
        let pad = GCController.current?.extendedGamepad ?? GCController.controllers().first?.extendedGamepad
        let connected = pad != nil
        if connected != padConnected { padConnected = connected }
        guard let g = pad else {
            padStick = SIMD2<Float>(0, 0)
            padClimb = 0
            padFire = false
            return
        }

        var x = g.leftThumbstick.xAxis.value + g.dpad.xAxis.value
        var y = g.leftThumbstick.yAxis.value + g.dpad.yAxis.value
        x = max(-1, min(1, x))
        y = max(-1, min(1, y))
        padStick = simd_length(SIMD2<Float>(x, y)) > 0.12 ? SIMD2<Float>(x, y) : SIMD2<Float>(0, 0)

        var climb = g.rightThumbstick.yAxis.value
        if abs(climb) < 0.15 { climb = 0 }
        if g.rightShoulder.isPressed { climb += 1 }
        if g.leftShoulder.isPressed { climb -= 1 }
        padClimb = max(-1, min(1, climb))

        padFire = phase == .playing && (g.rightTrigger.isPressed || g.buttonA.isPressed)

        let roll = g.buttonB.isPressed || g.buttonX.isPressed || g.leftTrigger.isPressed
        if roll && !lastRollButton { barrelRoll() }
        lastRollButton = roll

        let startPressed = g.buttonA.isPressed || g.buttonMenu.isPressed
        if startPressed && !lastStartButton && phase != .playing && meshReady { start() }
        lastStartButton = startPressed
    }

    private func checkScan(_ dt: Float) {
        scanTime += dt
        checkTimer -= dt
        guard !meshReady, checkTimer <= 0 else { return }
        checkTimer = 0.5
        let meshes = arView?.session.currentFrame?.anchors.filter { $0 is ARMeshAnchor }.count ?? 0
        if meshes >= 3 || scanTime > 8 || (!hasLiDAR && scanTime > 2) {
            meshReady = true
        }
    }

    // MARK: Player ship

    private func horizontalForward(_ cam: Transform) -> SIMD3<Float> {
        var f = cam.rotation.act(SIMD3<Float>(0, 0, -1))
        f.y = 0
        let len = simd_length(f)
        return len > 0.01 ? f / len : SIMD3<Float>(0, 0, -1)
    }

    private func clampToArena(_ p: SIMD3<Float>) -> SIMD3<Float> {
        var off = p - arenaCenter
        let h = SIMD2<Float>(off.x, off.z)
        let hl = simd_length(h)
        if hl > arenaRadius {
            off.x *= arenaRadius / hl
            off.z *= arenaRadius / hl
        }
        off.y = max(-arenaHeight, min(arenaHeight, off.y))
        return arenaCenter + off
    }

    private var shipBaseRotation: simd_quatf {
        simd_quatf(angle: shipYaw, axis: SIMD3<Float>(0, 1, 0)) *
        simd_quatf(angle: shipPitch, axis: SIMD3<Float>(1, 0, 0))
    }

    private func shipForward() -> SIMD3<Float> {
        shipBaseRotation.act(SIMD3<Float>(0, 0, -1))
    }

    private func updateShip(_ dt: Float, cam: Transform) {
        guard let ship = ship else { return }

        // The joystick is relative to what you see: up = away from you, right = right.
        let f = horizontalForward(cam)
        let r = SIMD3<Float>(-f.z, 0, f.x)
        let touchClimb: Float = (climbUp ? 1 : 0) - (climbDown ? 1 : 0)
        let climb = max(-1, min(1, touchClimb + padClimb))
        let move2 = simd_length(stick) > 0.01 ? stick : padStick
        let desired = (r * move2.x + f * move2.y) * 0.7 + SIMD3<Float>(0, climb * 0.4, 0)
        shipVel += (desired - shipVel) * min(1, dt * 4)

        // Slide along real walls, furniture and the floor.
        var move = shipVel * dt
        for _ in 0..<2 {
            let len = simd_length(move)
            guard len > 0.00001,
                  let hit = arView?.scene.raycast(origin: shipPos, direction: move / len, length: len + 0.12 * shipScale,
                                                  query: .nearest, mask: .sceneUnderstanding).first
            else { break }
            let n = simd_dot(hit.normal, move) > 0 ? -hit.normal : hit.normal
            move -= n * simd_dot(move, n)
            let vn = simd_dot(shipVel, n)
            if vn < 0 { shipVel -= n * vn }
        }
        shipPos += move

        // Stay inside the arena so the action never leaves the screen for long.
        shipPos = clampToArena(shipPos)
        let toShip = shipPos - cam.translation
        let d = simd_length(toShip)
        if d < 0.35 && d > 0.001 { shipPos = cam.translation + toShip / d * 0.35 }

        // Face where it's flying, bank into turns, pitch when climbing.
        var targetBank: Float = 0
        let horizontalSpeed = simd_length(SIMD2<Float>(shipVel.x, shipVel.z))
        if horizontalSpeed > 0.08 {
            let targetYaw = atan2(-shipVel.x, -shipVel.z)
            var dy = targetYaw - shipYaw
            while dy > Float.pi { dy -= 2 * Float.pi }
            while dy < -Float.pi { dy += 2 * Float.pi }
            shipYaw += dy * min(1, dt * 6)
            targetBank = max(-0.8, min(0.8, dy * 1.2))
        }
        shipBank += (targetBank - shipBank) * min(1, dt * 5)
        let targetPitch = max(-0.5, min(0.5, shipVel.y * 0.8))
        shipPitch += (targetPitch - shipPitch) * min(1, dt * 5)

        var roll = shipBank
        if rollTime > 0 {
            rollTime -= dt
            roll += 2 * Float.pi * (1 - max(0, rollTime) / rollDuration)
        }
        let q = shipBaseRotation * simd_quatf(angle: roll, axis: SIMD3<Float>(0, 0, 1))
        ship.position = shipPos
        ship.orientation = q

        // Engine trail
        trailTimer -= dt
        if trailTimer <= 0 {
            trailTimer = 0.03
            let tail = shipPos + q.act(SIMD3<Float>(0, 0, 0.13 * shipScale))
            let e = ModelEntity(mesh: trailMesh, materials: [trailMaterial])
            e.position = tail
            root.addChild(e)
            debris.append(Debris(entity: e, velocity: SIMD3<Float>(0, 0, 0), life: 0.35, gravity: 0))
        }

        // Glowing disc on the floor under the ship helps you judge height.
        if let shadow = shadow {
            if let floor = arView?.scene.raycast(origin: shipPos, direction: SIMD3<Float>(0, -1, 0), length: 3,
                                                 query: .nearest, mask: .sceneUnderstanding).first {
                shadow.isEnabled = true
                shadow.position = floor.position + SIMD3<Float>(0, 0.01, 0)
                let s = max(0.4, 1 - floor.distance * 0.3)
                shadow.scale = SIMD3<Float>(repeating: s)
            } else {
                shadow.isEnabled = false
            }
        }
    }

    private func fireLaser() {
        let fwd = shipForward()
        var dir = fwd

        // Gentle auto-aim: lock onto the enemy closest to where the nose points.
        var bestCos: Float = cos(0.5)
        for en in enemies {
            let to = en.entity.position - shipPos
            let d = simd_length(to)
            guard d > 0.03, d < 2.5 else { continue }
            let c = simd_dot(to / d, fwd)
            if c > bestCos {
                bestCos = c
                dir = to / d
            }
        }

        leftGun.toggle()
        let right = simd_quatf(angle: shipYaw, axis: SIMD3<Float>(0, 1, 0)).act(SIMD3<Float>(1, 0, 0))
        let start = shipPos + (fwd * 0.12 + right * (leftGun ? -0.07 : 0.07)) * shipScale

        let laser = ModelEntity(mesh: laserMesh, materials: [laserMaterial])
        laser.position = start
        laser.look(at: start + dir, from: start, relativeTo: nil)
        root.addChild(laser)
        lasers.append(Projectile(entity: laser, velocity: dir * 3.5, life: 1.0))
        audio.play(.laser)
        tap.impactOccurred(intensity: 0.3)
    }

    private func playerHit() {
        if invincible {
            showBanner("¡ESQUIVADO!", seconds: 0.8)
            return
        }
        shield = max(0, shield - 0.2)
        hitFlash = 0.4
        spawnSparks(at: shipPos, color: .white, count: 6, speed: 0.8)
        audio.play(.hurt)
        notify.notificationOccurred(.warning)
        if shield <= 0.001 { gameOver() }
    }

    // MARK: Enemies

    private func spawnEnemy(cam: Transform) -> Bool {
        // Appear roughly beyond your ship, in the direction you're looking.
        let f = horizontalForward(cam)
        let angle = atan2(f.x, f.z) + Float.random(in: -1.4...1.4)
        let dir = simd_normalize(SIMD3<Float>(sin(angle), Float.random(in: -0.15...0.3), cos(angle)))
        var distance = Float.random(in: 0.5...0.9)

        // Don't spawn inside a wall.
        if let hit = arView?.scene.raycast(origin: shipPos, direction: dir, length: distance,
                                           query: .nearest, mask: .sceneUnderstanding).first {
            distance = hit.distance - 0.15
            if distance < 0.35 { return false }
        }

        let pos = clampToArena(shipPos + dir * distance)
        if simd_distance(pos, cam.translation) < 0.5 { return false }

        let ship = makeEnemyShip()
        ship.position = pos
        root.addChild(ship)

        let up = SIMD3<Float>(0, 1, 0)
        var tangent = simd_cross(up, pos - shipPos)
        tangent = simd_length(tangent) > 0.001 ? simd_normalize(tangent) : SIMD3<Float>(1, 0, 0)
        let speed = min(0.28 + Float(wave) * 0.05, 0.8)
        let sign: Float = Bool.random() ? 1 : -1
        enemies.append(Enemy(entity: ship,
                             velocity: tangent * speed * sign,
                             hp: 1 + wave / 3,
                             fireIn: Float.random(in: 1.5...3.5),
                             speed: speed,
                             orbitSign: sign))
        spawnSparks(at: pos, color: .systemPurple, count: 12, speed: 0.8)
        return true
    }

    private func updateEnemies(_ dt: Float) {
        let up = SIMD3<Float>(0, 1, 0)
        for en in enemies {
            let p = en.entity.position
            let toShip = shipPos - p
            let dist = max(simd_length(toShip), 0.001)
            let radial = toShip / dist

            // Circle your ship at about 1.1 m, bobbing up and down.
            var tangent = simd_cross(up, radial)
            tangent = simd_length(tangent) > 0.001 ? simd_normalize(tangent) * en.orbitSign : SIMD3<Float>(1, 0, 0)
            var desired = tangent + radial * ((dist - 0.6) * 1.2)
            desired.y += (shipPos.y + 0.05 - p.y) * 0.8 + sin(clock * 2 + en.phase) * 0.2
            desired = simd_normalize(desired) * en.speed
            en.velocity += (desired - en.velocity) * min(1, dt * 1.5)

            // Dodge real walls and furniture using the LiDAR mesh.
            let v = simd_length(en.velocity)
            if v > 0.01, let hit = arView?.scene.raycast(origin: p, direction: en.velocity / v, length: 0.25,
                                                         query: .nearest, mask: .sceneUnderstanding).first {
                en.velocity = simd_reflect(en.velocity, hit.normal) * 0.9 + hit.normal * 0.3
                if Float.random(in: 0...1) < 0.3 { en.orbitSign *= -1 }
            }

            let np = clampToArena(p + en.velocity * dt)
            en.entity.position = np
            if simd_length(en.velocity) > 0.01 {
                en.entity.look(at: np + en.velocity, from: np, relativeTo: nil)
            }

            en.fireIn -= dt
            if en.fireIn <= 0 {
                let minWait = max(1.2, 3.5 - Float(wave) * 0.2)
                en.fireIn = Float.random(in: minWait...4.5)
                if dist < 2 { fireBolt(from: np, at: shipPos + shipVel * 0.3) }
            }
        }
    }

    private func fireBolt(from: SIMD3<Float>, at target: SIMD3<Float>) {
        let dir = simd_normalize(target - from)
        let bolt = ModelEntity(mesh: boltMesh, materials: [boltMaterial])
        var glowMat = UnlitMaterial(color: UIColor(red: 1, green: 0.4, blue: 0.2, alpha: 1))
        glowMat.blending = .transparent(opacity: 0.3)
        let glow = ModelEntity(mesh: .generateSphere(radius: 0.02), materials: [glowMat])
        bolt.addChild(glow)
        bolt.position = from + dir * 0.1 * shipScale
        root.addChild(bolt)
        let speed = min(0.55 + Float(wave) * 0.04, 1.1)
        bolts.append(Projectile(entity: bolt, velocity: dir * speed, life: 5))
        audio.play(.enemyShot)
    }

    private func destroy(_ en: Enemy) {
        let p = en.entity.position
        en.entity.removeFromParent()
        spawnSparks(at: p, color: .orange, count: 18, speed: 0.7, size: 0.01)
        spawnSparks(at: p, color: .yellow, count: 8, speed: 0.4, size: 0.014)
        score += 100 * wave
        audio.play(.boom)
        notify.notificationOccurred(.success)
    }

    // MARK: Projectiles

    private func updateLasers(_ dt: Float) {
        for l in lasers {
            let p0 = l.entity.position
            let p1 = p0 + l.velocity * dt
            l.life -= dt
            var dead = l.life <= 0

            if !dead {
                for en in enemies where en.hp > 0 {
                    if distanceToSegment(en.entity.position, p0, p1) < 0.13 * shipScale + 0.02 {
                        en.hp -= 1
                        dead = true
                        if en.hp <= 0 {
                            destroy(en)
                        } else {
                            spawnSparks(at: en.entity.position, color: .white, count: 5, speed: 0.6)
                            audio.play(.hurt)
                        }
                        break
                    }
                }
            }
            if !dead, let hit = wallHit(from: p0, to: p1) {
                spawnSparks(at: hit.position, color: .green, count: 5, speed: 0.5)
                dead = true
            }

            if dead {
                l.entity.removeFromParent()
                l.life = -1
            } else {
                l.entity.position = p1
            }
        }
        lasers.removeAll { $0.life < 0 }
        enemies.removeAll { $0.hp <= 0 }
    }

    private func updateBolts(_ dt: Float) {
        for b in bolts {
            let p0 = b.entity.position
            let p1 = p0 + b.velocity * dt
            b.life -= dt
            var dead = b.life <= 0

            if !dead && distanceToSegment(shipPos, p0, p1) < 0.12 * shipScale + 0.01 {
                dead = true
                playerHit()
            }
            if !dead, let hit = wallHit(from: p0, to: p1) {
                spawnSparks(at: hit.position, color: .red, count: 4, speed: 0.5)
                dead = true
            }

            if dead {
                b.entity.removeFromParent()
                b.life = -1
            } else {
                b.entity.position = p1
            }
        }
        bolts.removeAll { $0.life < 0 }
    }

    private func wallHit(from a: SIMD3<Float>, to b: SIMD3<Float>) -> CollisionCastHit? {
        let d = b - a
        let len = simd_length(d)
        guard len > 0.0001, let view = arView else { return nil }
        return view.scene.raycast(origin: a, direction: d / len, length: len,
                                  query: .nearest, mask: .sceneUnderstanding).first
    }

    private func distanceToSegment(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let ab = b - a
        let len2 = simd_length_squared(ab)
        if len2 < 1e-8 { return simd_distance(p, a) }
        let t = max(0, min(1, simd_dot(p - a, ab) / len2))
        return simd_distance(p, a + ab * t)
    }

    // MARK: HUD helpers

    /// Radar centred on your ship, turned to match the way you're looking.
    private func updateRadar(cam: Transform) {
        let f3 = horizontalForward(cam)
        let f = SIMD2<Float>(f3.x, f3.z)
        let r = SIMD2<Float>(-f.y, f.x)
        radarDots = enemies.map { en in
            let d = en.entity.position - shipPos
            let v = SIMD2<Float>(d.x, d.z)
            let x = max(-1, min(1, simd_dot(v, r) / 1.2))
            let y = max(-1, min(1, simd_dot(v, f) / 1.2))
            return CGPoint(x: CGFloat(x), y: CGFloat(y))
        }
    }

    /// When your ship is off screen, an arrow at the edge points to it.
    private func updateShipArrow(cam: Transform) {
        guard let view = arView else { return }
        let local = cam.rotation.inverse.act(shipPos - cam.translation)
        let bounds = view.bounds
        if local.z < -0.05, let p = view.project(shipPos), bounds.insetBy(dx: 20, dy: 20).contains(p) {
            if shipArrow != nil { shipArrow = nil }
            return
        }
        var d = SIMD2<Float>(local.x, -local.y)
        if simd_length(d) < 0.001 { d = SIMD2<Float>(0, 1) }
        d = simd_normalize(d)
        let rx = bounds.width / 2 - 36
        let ry = bounds.height / 2 - (bounds.height > bounds.width ? 140 : 70)
        let scale = min(rx / CGFloat(abs(d.x) + 0.0001), ry / CGFloat(abs(d.y) + 0.0001))
        let point = CGPoint(x: bounds.midX + CGFloat(d.x) * scale,
                            y: bounds.midY + CGFloat(d.y) * scale)
        shipArrow = ScreenArrow(point: point, angle: CGFloat(atan2(d.x, -d.y)))
    }

    // MARK: Effects

    private func spawnSparks(at p: SIMD3<Float>, color: UIColor, count: Int,
                             speed: Float = 0.6, size: Float = 0.008) {
        let mat = UnlitMaterial(color: color)
        let mesh = MeshResource.generateBox(size: size)
        for _ in 0..<count {
            let e = ModelEntity(mesh: mesh, materials: [mat])
            e.position = p
            let r = SIMD3<Float>.random(in: -1...1) + SIMD3<Float>(0, 0.001, 0)
            let v = simd_normalize(r) * Float.random(in: 0.3...1) * speed
            root.addChild(e)
            debris.append(Debris(entity: e, velocity: v, life: Float.random(in: 0.35...0.8)))
        }
    }

    private func updateDebris(_ dt: Float) {
        for d in debris {
            d.life -= dt
            if d.life <= 0 {
                d.entity.removeFromParent()
                continue
            }
            d.velocity.y -= d.gravity * dt
            d.velocity *= 0.98
            d.entity.position += d.velocity * dt
            d.entity.scale = SIMD3<Float>(repeating: max(0.05, d.life / d.maxLife))
        }
        debris.removeAll { $0.life <= 0 }
    }

    // MARK: Ship models (nose points toward -Z)

    private func makePlayerShip() -> Entity {
        let container = Entity()
        let ship = Entity()
        ship.scale = SIMD3<Float>(repeating: shipScale)
        container.addChild(ship)
        let white = SimpleMaterial(color: .white, roughness: 0.25, isMetallic: true)
        let blue = SimpleMaterial(color: .systemBlue, roughness: 0.3, isMetallic: false)

        let hull = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.06, 0.035, 0.22), cornerRadius: 0.014),
                               materials: [white])
        let nose = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.03, 0.02, 0.08), cornerRadius: 0.008),
                               materials: [white])
        nose.position = SIMD3<Float>(0, -0.004, -0.13)
        let wings = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.3, 0.008, 0.08), cornerRadius: 0.003),
                                materials: [blue])
        wings.position = SIMD3<Float>(0, 0, 0.04)
        let gunL = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.01, 0.01, 0.1)), materials: [white])
        gunL.position = SIMD3<Float>(-0.07, -0.006, -0.02)
        let gunR = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.01, 0.01, 0.1)), materials: [white])
        gunR.position = SIMD3<Float>(0.07, -0.006, -0.02)
        let tail = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.008, 0.06, 0.05)), materials: [blue])
        tail.position = SIMD3<Float>(0, 0.035, 0.08)
        let cockpit = ModelEntity(mesh: .generateSphere(radius: 0.02),
                                  materials: [SimpleMaterial(color: .systemTeal, roughness: 0.05, isMetallic: false)])
        cockpit.position = SIMD3<Float>(0, 0.02, -0.03)
        let engine = ModelEntity(mesh: .generateSphere(radius: 0.022), materials: [UnlitMaterial(color: .cyan)])
        engine.position = SIMD3<Float>(0, 0, 0.11)

        for part in [hull, nose, wings, gunL, gunR, tail, cockpit, engine] {
            ship.addChild(part)
        }
        return container
    }

    private func makeEnemyShip() -> Entity {
        let container = Entity()
        let ship = Entity()
        ship.scale = SIMD3<Float>(repeating: shipScale)
        container.addChild(ship)
        let metal = SimpleMaterial(color: .darkGray, roughness: 0.3, isMetallic: true)
        let purple = SimpleMaterial(color: .systemPurple, roughness: 0.4, isMetallic: false)

        let hull = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.06, 0.03, 0.17), cornerRadius: 0.01),
                               materials: [metal])
        let wings = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.24, 0.007, 0.06), cornerRadius: 0.003),
                                materials: [purple])
        wings.position = SIMD3<Float>(0, 0, 0.025)
        let finL = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.007, 0.05, 0.045)), materials: [purple])
        finL.position = SIMD3<Float>(-0.12, 0.018, 0.035)
        let finR = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.007, 0.05, 0.045)), materials: [purple])
        finR.position = SIMD3<Float>(0.12, 0.018, 0.035)
        let cockpit = ModelEntity(mesh: .generateSphere(radius: 0.019),
                                  materials: [SimpleMaterial(color: .systemRed, roughness: 0.1, isMetallic: false)])
        cockpit.position = SIMD3<Float>(0, 0.018, -0.035)
        let engine = ModelEntity(mesh: .generateSphere(radius: 0.017), materials: [UnlitMaterial(color: .orange)])
        engine.position = SIMD3<Float>(0, 0, 0.085)

        for part in [hull, wings, finL, finR, cockpit, engine] {
            ship.addChild(part)
        }
        return container
    }
}

// MARK: - Sound effects (synthesised, no audio files needed)

@MainActor
final class GameAudio {
    enum Sound: CaseIterable { case laser, boom, hurt, enemyShot, warp }

    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var players: [AVAudioPlayerNode] = []
    private var buffers: [Sound: AVAudioPCMBuffer] = [:]
    private var next = 0
    private var started = false

    init() {
        for _ in 0..<8 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
        for s in Sound.allCases {
            buffers[s] = GameAudio.make(s, format: format)
        }
    }

    func play(_ sound: Sound) {
        if !started { start() }
        guard started, let buf = buffers[sound] else { return }
        let p = players[next]
        next = (next + 1) % players.count
        p.stop()
        p.scheduleBuffer(buf, at: nil, options: [])
        p.play()
    }

    private func start() {
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, options: [.mixWithOthers])
            try s.setActive(true)
            try engine.start()
            started = true
        } catch {
            print("Audio failed: \(error)")
        }
    }

    private static func make(_ sound: Sound, format: AVAudioFormat) -> AVAudioPCMBuffer {
        let sr = Float(format.sampleRate)
        let duration: Float
        switch sound {
        case .laser: duration = 0.14
        case .boom: duration = 0.7
        case .hurt: duration = 0.35
        case .enemyShot: duration = 0.18
        case .warp: duration = 0.5
        }
        let n = Int(duration * sr)
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        buf.frameLength = AVAudioFrameCount(n)
        let out = buf.floatChannelData![0]
        let twoPi = 2 * Float.pi
        var phase: Float = 0
        var lowpass: Float = 0

        for i in 0..<n {
            let t = Float(i) / Float(n)
            let fade = 1 - t
            var v: Float = 0
            switch sound {
            case .laser:
                let f: Float = 1900 - 1500 * t
                phase += twoPi * f / sr
                let square: Float = sin(phase) > 0 ? 1 : -1
                v = square * 0.22 * fade
            case .boom:
                let noise = Float.random(in: -1...1)
                lowpass += (noise - lowpass) * (0.25 * fade + 0.02)
                v = lowpass * 1.6 * fade * fade
            case .hurt:
                let f: Float = 120 - 60 * t
                phase += twoPi * f / sr
                v = (sin(phase) * 0.6 + Float.random(in: -1...1) * 0.25) * fade
            case .enemyShot:
                let f: Float = 500 + 500 * t
                phase += twoPi * f / sr
                v = sin(phase) * 0.25 * fade
            case .warp:
                let f: Float = 200 + 1200 * t * t
                phase += twoPi * f / sr
                v = sin(phase) * 0.2 * sin(Float.pi * t)
            }
            out[i] = v
        }
        return buf
    }
}
