import SwiftUI
import RealityKit
import ARKit
import UIKit
import AVFoundation
import simd

// MARK: - ===== GhostDetectorApp =====

@main
struct GhostDetectorApp: App {
    var body: some SwiftUI.Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .statusBarHidden()
        }
    }
}

// MARK: - ===== ContentView =====

struct ContentView: View {
    @StateObject private var engine = GhostEngine()

    var body: some View {
        ZStack {
            ARViewContainer(engine: engine,
                            anomalies: engine.anomalies,
                            spiritVision: engine.spiritVision)
                .ignoresSafeArea()

            // Night-vision tint + vignette
            Color.green.opacity(0.10)
                .blendMode(.plusLighter)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            RadialGradient(colors: [.clear, .black.opacity(0.75)],
                           center: .center, startRadius: 150, endRadius: 520)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 14) {
                header
                Spacer()
                if engine.mode == .calibrating {
                    ProgressView(value: engine.calibrationProgress)
                        .tint(.green)
                }
                meter
                controls
            }
            .padding()
        }
    }

    // MARK: - Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("GHOST DETECTOR")
                    .font(.system(.headline, design: .monospaced).weight(.bold))
                Spacer()
                if engine.mode == .scanning {
                    HStack(spacing: 6) {
                        Circle().fill(.red).frame(width: 9, height: 9)
                        Text("SCAN").font(.system(.caption, design: .monospaced))
                    }
                }
            }
            Text(engine.status)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.green)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
    }

    private var meter: some View {
        let lit = Int((engine.intensity * 5 + 0.15).rounded(.down))
        let colors: [Color] = [.green, .green, .yellow, .orange, .red]
        return VStack(alignment: .leading, spacing: 6) {
            Text("PRESENCE")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(i < lit ? colors[i] : Color.white.opacity(0.12))
                        .frame(height: 22)
                        .shadow(color: i < lit ? colors[i] : .clear, radius: 6)
                }
            }
        }
        .padding(12)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
        .animation(.easeOut(duration: 0.15), value: lit)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button {
                engine.calibrate()
            } label: {
                Text(calibrateLabel)
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .disabled(engine.mode == .calibrating || !engine.hasLiDAR)

            toggle(on: engine.spiritVision, icon: "eye.fill", offIcon: "eye.slash") {
                engine.spiritVision.toggle()
            }
            toggle(on: engine.soundOn, icon: "speaker.wave.2.fill", offIcon: "speaker.slash.fill") {
                engine.soundOn.toggle()
            }
        }
    }

    private var calibrateLabel: String {
        switch engine.mode {
        case .idle: return "Calibrate"
        case .calibrating: return "Learning…"
        case .scanning: return "Recalibrate"
        }
    }

    private func toggle(on: Bool, icon: String, offIcon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: on ? icon : offIcon)
                .font(.title3)
                .frame(width: 52, height: 52)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(on ? .green : .secondary)
        }
    }
}

// MARK: - AR view with glowing orbs at each anomaly

struct ARViewContainer: UIViewRepresentable {
    let engine: GhostEngine
    let anomalies: [Anomaly]
    let spiritVision: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        view.scene.addAnchor(context.coordinator.root)
        let engine = self.engine
        Task { @MainActor in engine.attach(view.session) }
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        // "Spirit Vision" shows the live LiDAR mesh of the room.
        if spiritVision {
            view.debugOptions.insert(.showSceneUnderstanding)
        } else {
            view.debugOptions.remove(.showSceneUnderstanding)
        }
        context.coordinator.sync(anomalies)
    }

    @MainActor
    final class Coordinator {
        let root = AnchorEntity(world: .zero)
        private var orbs: [SIMD3<Int32>: Entity] = [:]

        func sync(_ anomalies: [Anomaly]) {
            let live = Set(anomalies.map(\.id))
            for (id, orb) in orbs where !live.contains(id) {
                orb.removeFromParent()
                orbs[id] = nil
            }
            for a in anomalies {
                let orb: Entity
                if let existing = orbs[a.id] {
                    orb = existing
                } else {
                    orb = makeOrb()
                    orb.position = a.position
                    root.addChild(orb)
                    orbs[a.id] = orb
                }
                var t = orb.transform
                t.translation = a.position
                t.scale = SIMD3<Float>(repeating: 0.6 + a.strength * 0.9)
                orb.move(to: t, relativeTo: root, duration: 0.25)
            }
        }

        private func makeOrb() -> Entity {
            var core = UnlitMaterial(color: UIColor(red: 0.8, green: 1.0, blue: 0.95, alpha: 1))
            core.blending = .transparent(opacity: 0.85)
            var halo = UnlitMaterial(color: UIColor(red: 0.3, green: 1.0, blue: 0.7, alpha: 1))
            halo.blending = .transparent(opacity: 0.22)

            let orb = ModelEntity(mesh: .generateSphere(radius: 0.05), materials: [core])
            let glow = ModelEntity(mesh: .generateSphere(radius: 0.13), materials: [halo])
            orb.addChild(glow)
            return orb
        }
    }
}

// MARK: - ===== GhostEngine =====

struct Anomaly: Identifiable {
    let id: SIMD3<Int32>
    let position: SIMD3<Float>
    let strength: Float
}

@MainActor
final class GhostEngine: ObservableObject {
    enum Mode: Equatable { case idle, calibrating, scanning }

    @Published private(set) var mode: Mode = .idle
    @Published private(set) var calibrationProgress: Double = 0
    @Published private(set) var anomalies: [Anomaly] = []
    @Published private(set) var intensity: Float = 0
    @Published private(set) var status = "Stand in an empty room and tap Calibrate"
    @Published var spiritVision = false
    @Published var soundOn = true {
        didSet { audio.setEnabled(soundOn) }
    }

    let hasLiDAR = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)

    private weak var session: ARSession?
    private let map = VoxelMap()
    private let audio = GhostAudio()
    private let haptics = UIImpactFeedbackGenerator(style: .heavy)
    private var loop: Task<Void, Never>?
    private var calibrationStart = Date()
    private var lastAnomalyCount = 0

    private let calibrationSeconds: Double = 12
    private let minRange: Float = 0.3
    private let maxRange: Float = 5.0

    // MARK: - Session

    func attach(_ session: ARSession) {
        self.session = session
        guard hasLiDAR else {
            status = "No LiDAR here — needs an iPhone 12 Pro or newer Pro, or an iPad Pro"
            return
        }
        let config = ARWorldTrackingConfiguration()
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
            config.frameSemantics.insert(.smoothedSceneDepth)
        } else {
            config.frameSemantics.insert(.sceneDepth)
        }
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh   // used by Spirit Vision
        }
        session.run(config, options: [.resetTracking, .removeExistingAnchors])
        startLoop()
    }

    // MARK: - Controls

    func calibrate() {
        mode = .idle
        anomalies = []
        intensity = 0
        audio.silence()
        Task {
            await map.reset()
            calibrationStart = Date()
            calibrationProgress = 0
            lastAnomalyCount = 0
            mode = .calibrating
            status = "Sweep slowly over the whole room… stay out of view"
        }
    }

    private func beginScanning() {
        mode = .scanning
        calibrationProgress = 1
        status = "Baseline locked. Scanning…"
        haptics.prepare()
        audio.level = 0
    }

    // MARK: - Loop (~15 Hz; each pass waits for the previous one)

    private func startLoop() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(nanoseconds: 60_000_000)
            }
        }
    }

    private func tick() async {
        switch mode {
        case .idle:
            return

        case .calibrating:
            guard let s = sample(step: 6, minConfidence: .medium) else {
                status = "Hold on — finding your bearings…"
                return
            }
            let count = await map.learn(origin: s.origin, points: s.points)
            guard mode == .calibrating else { return }
            let elapsed = Date().timeIntervalSince(calibrationStart)
            calibrationProgress = min(1, elapsed / calibrationSeconds)
            status = "Learning the room… \(count.formatted()) voxels"
            if elapsed >= calibrationSeconds { beginScanning() }

        case .scanning:
            guard let s = sample(step: 4, minConfidence: .high) else { return }
            let found = await map.detect(points: s.points)
            guard mode == .scanning else { return }
            apply(found)
        }
    }

    private func apply(_ found: [(SIMD3<Int32>, SIMD3<Float>, Float)]) {
        anomalies = found.map { Anomaly(id: $0.0, position: $0.1, strength: $0.2) }
        let peak = found.map { $0.2 }.max() ?? 0
        intensity = intensity * 0.6 + peak * 0.4
        audio.level = intensity

        if anomalies.count > lastAnomalyCount {
            haptics.impactOccurred(intensity: CGFloat(max(0.5, peak)))
        }
        lastAnomalyCount = anomalies.count

        switch anomalies.count {
        case 0: status = "Scanning… all quiet"
        case 1: status = "⚠︎ Something is here that wasn't before"
        default: status = "⚠︎ \(anomalies.count) presences detected"
        }
    }

    // MARK: - LiDAR → world-space points

    /// Samples the LiDAR depth map on a grid and converts each pixel to a
    /// 3D point in world coordinates.
    private func sample(step: Int, minConfidence: ARConfidenceLevel)
        -> (origin: SIMD3<Float>, points: [SIMD3<Float>])? {
        guard let frame = session?.currentFrame else { return nil }
        guard case .normal = frame.camera.trackingState else { return nil }
        guard let depth = frame.smoothedSceneDepth ?? frame.sceneDepth else { return nil }

        let depthMap = depth.depthMap
        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthMap, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(depthMap) else { return nil }
        let width = CVPixelBufferGetWidth(depthMap)
        let height = CVPixelBufferGetHeight(depthMap)
        let rowBytes = CVPixelBufferGetBytesPerRow(depthMap)

        let confMap = depth.confidenceMap
        if let confMap { CVPixelBufferLockBaseAddress(confMap, .readOnly) }
        defer { if let confMap { CVPixelBufferUnlockBaseAddress(confMap, .readOnly) } }
        let confBase = confMap.flatMap { CVPixelBufferGetBaseAddress($0) }
        let confRowBytes = confMap.map { CVPixelBufferGetBytesPerRow($0) } ?? 0
        let minConf = UInt8(minConfidence.rawValue)

        // Camera intrinsics are given for the colour image; scale them to the depth map.
        let camera = frame.camera
        let sx = Float(width) / Float(camera.imageResolution.width)
        let sy = Float(height) / Float(camera.imageResolution.height)
        let K = camera.intrinsics
        let fx = K[0][0] * sx
        let fy = K[1][1] * sy
        let cx = K[2][0] * sx
        let cy = K[2][1] * sy
        let T = camera.transform
        let origin = SIMD3<Float>(T.columns.3.x, T.columns.3.y, T.columns.3.z)

        var points: [SIMD3<Float>] = []
        points.reserveCapacity((width / step) * (height / step))

        for v in stride(from: step / 2, to: height, by: step) {
            let row = base.advanced(by: v * rowBytes).assumingMemoryBound(to: Float32.self)
            let confRow = confBase?.advanced(by: v * confRowBytes).assumingMemoryBound(to: UInt8.self)
            for u in stride(from: step / 2, to: width, by: step) {
                if let confRow, confRow[u] < minConf { continue }
                let d = row[u]
                guard d.isFinite, d > minRange, d < maxRange else { continue }
                // ARKit camera space: +x right, +y up, looking down -z.
                let x = (Float(u) - cx) * d / fx
                let y = -(Float(v) - cy) * d / fy
                let w = T * SIMD4<Float>(x, y, -d, 1)
                points.append(SIMD3<Float>(w.x, w.y, w.z))
            }
        }
        return (origin, points)
    }
}

// MARK: - ===== VoxelMap =====

/// Remembers what the room looked like while it was empty, then reports
/// anything that later appears inside space that used to be empty air.
actor VoxelMap {
    // Tunables
    private let voxelSize: Float = 0.08      // 8 cm cubes
    private let clusterSize: Float = 0.30    // anomalies are grouped into 30 cm cells
    private let minPointsPerCluster = 8      // ignore specks of sensor noise
    private let showThreshold: Float = 3     // frames of persistence before an orb appears

    /// x = times seen empty, y = times seen solid
    private var baseline: [SIMD3<Int32>: SIMD2<UInt16>] = [:]
    private var heat: [SIMD3<Int32>: Float] = [:]
    private var centroids: [SIMD3<Int32>: SIMD3<Float>] = [:]

    func reset() {
        baseline.removeAll(keepingCapacity: true)
        heat.removeAll()
        centroids.removeAll()
    }

    /// Calibration: carve free space along each ray, mark the hit as solid.
    func learn(origin: SIMD3<Float>, points: [SIMD3<Float>]) -> Int {
        let step = voxelSize * 0.7
        for p in points {
            let delta = p - origin
            let dist = simd_length(delta)
            guard dist > 0.25 else { continue }
            let dir = delta / dist
            let stop = dist - voxelSize * 2   // stay clear of the surface itself
            var t: Float = 0.2
            while t < stop {
                let k = key(origin + dir * t, voxelSize)
                var v = baseline[k] ?? SIMD2<UInt16>(0, 0)
                if v.x < UInt16.max { v.x += 1 }
                baseline[k] = v
                t += step
            }
            let k = key(p, voxelSize)
            var v = baseline[k] ?? SIMD2<UInt16>(0, 0)
            if v.y < UInt16.max { v.y += 1 }
            baseline[k] = v
        }
        return baseline.count
    }

    /// Scanning: returns (cluster id, world position, strength 0...1) for each
    /// presence that has persisted for a few frames.
    func detect(points: [SIMD3<Float>]) -> [(SIMD3<Int32>, SIMD3<Float>, Float)] {
        var hits: [SIMD3<Int32>: (sum: SIMD3<Float>, count: Int)] = [:]
        for p in points {
            guard isAnomalous(key(p, voxelSize)) else { continue }
            let c = key(p, clusterSize)
            let e = hits[c] ?? (SIMD3<Float>(repeating: 0), 0)
            hits[c] = (e.sum + p, e.count + 1)
        }

        // Everything fades unless it keeps being seen.
        heat = heat.mapValues { $0 * 0.8 }
        for (c, e) in hits where e.count >= minPointsPerCluster {
            heat[c] = (heat[c] ?? 0) + 1.5
            let centroid = e.sum / Float(e.count)
            if let old = centroids[c] {
                centroids[c] = old * 0.6 + centroid * 0.4
            } else {
                centroids[c] = centroid
            }
        }
        heat = heat.filter { $0.value > 0.2 }
        centroids = centroids.filter { heat[$0.key] != nil }

        var result: [(SIMD3<Int32>, SIMD3<Float>, Float)] = []
        for (c, h) in heat where h >= showThreshold {
            if let p = centroids[c] {
                result.append((c, p, min(1, h / 7.5)))
            }
        }
        return result
    }

    private func isAnomalous(_ k: SIMD3<Int32>) -> Bool {
        // Must have been seen as empty air more than once, and never as solid.
        guard let v = baseline[k], v.x >= 2, v.y == 0 else { return false }
        // No solid neighbours either — this absorbs tracking drift and depth noise.
        for dx: Int32 in -1...1 {
            for dy: Int32 in -1...1 {
                for dz: Int32 in -1...1 {
                    if dx == 0 && dy == 0 && dz == 0 { continue }
                    if let n = baseline[k &+ SIMD3<Int32>(dx, dy, dz)], n.y > 0 {
                        return false
                    }
                }
            }
        }
        return true
    }

    private func key(_ p: SIMD3<Float>, _ size: Float) -> SIMD3<Int32> {
        let q = (p / size).rounded(.down)
        return SIMD3<Int32>(Int32(q.x), Int32(q.y), Int32(q.z))
    }
}

// MARK: - ===== GhostAudio =====

/// A looping drone (root + tritone + octave, with slow tremolo) whose volume
/// and pitch rise as the anomaly gets stronger.
@MainActor
final class GhostAudio {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let varispeed = AVAudioUnitVarispeed()
    private let buffer: AVAudioPCMBuffer
    private var started = false
    private var enabled = true

    var level: Float = 0 {
        didSet { update() }
    }

    init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        buffer = GhostAudio.makeDrone(format: format)
        engine.attach(player)
        engine.attach(varispeed)
        engine.connect(player, to: varispeed, format: format)
        engine.connect(varispeed, to: engine.mainMixerNode, format: format)
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        update()
    }

    func silence() {
        player.volume = 0
    }

    private func update() {
        guard enabled else {
            player.volume = 0
            return
        }
        if !started { start() }
        player.volume = 0.04 + min(1, level) * 0.96
        varispeed.rate = 0.75 + min(1, level) * 1.0
    }

    private func start() {
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, options: [.mixWithOthers])
            try s.setActive(true)
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            player.play()
            started = true
        } catch {
            print("Ghost audio failed to start: \(error)")
        }
    }

    /// 4-second seamless loop: every frequency completes a whole number of cycles.
    private static func makeDrone(format: AVAudioFormat) -> AVAudioPCMBuffer {
        let frames = AVAudioFrameCount(format.sampleRate * 4)
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buf.frameLength = frames
        let data = buf.floatChannelData![0]
        let sr = Float(format.sampleRate)
        let twoPi = 2 * Float.pi

        for i in 0..<Int(frames) {
            let t = Float(i) / sr
            let root = sin(twoPi * 110.0 * t) * 0.5
            let tritone = sin(twoPi * 155.5 * t) * 0.35
            let octave = sin(twoPi * 220.25 * t) * 0.15
            let tremolo = 0.6 + 0.4 * sin(twoPi * 0.5 * t)
            let hiss = Float.random(in: -1...1) * 0.08
            data[i] = ((root + tritone + octave) * tremolo + hiss) * 0.4
        }
        return buf
    }
}
