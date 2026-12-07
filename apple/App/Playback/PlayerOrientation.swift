import CoreMotion
import UIKit
import AppleCore

/// A phone plays video in landscape, also while the system's rotation lock is
/// on. The player's button switches to portrait and back; tilting the phone only
/// picks which of the two landscape sides is up. A video filmed upright starts in
/// portrait. An iPad keeps the system's rotation.
@MainActor final class PlayerOrientation: ObservableObject {
    private static let system: UIInterfaceOrientationMask = UIDevice.current.userInterfaceIdiom == .phone ? .allButUpsideDown : .all
    /// For the whole app: AppDelegate answers UIKit with it.
    private(set) static var allowed = system
    static var offered: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    @Published private(set) var landscape = true
    /// The user pressed the button: their choice holds until they leave the player.
    private var chosen = false
    private var active = false, cameFromPortrait = false, releaseTask: Task<Void, Never>?
    private let motion = CMMotionManager()
    private var side = LandscapeSide()
    private let note: (String) -> Void
    init(note: @escaping (String) -> Void) { self.note = note }

    private var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
    var status: String { "\(scene.map { "\($0.effectiveGeometry.interfaceOrientation.rawValue)" } ?? "-") landscape=\(landscape) active=\(active) allowed=\(Self.allowed.rawValue) motion=\(motion.isAccelerometerActive)" }

    /// A video starts. The next episode keeps the way the last one was shown.
    func begin() {
        guard Self.offered else { return }
        releaseTask?.cancel(); releaseTask = nil
        if !active { active = true; landscape = true; chosen = false; cameFromPortrait = scene?.effectiveGeometry.interfaceOrientation.isPortrait ?? true }
        apply()
    }
    func toggle() {
        guard active else { return }
        chosen = true; landscape.toggle(); apply()
    }
    /// The file is open and the shape of its picture known.
    func fit(width: Double, height: Double, rotation: Double) {
        guard active, !chosen, width > 0, height > 0 else { return }
        let upright = Int(rotation) % 180 == 0 ? height > width : width > height
        if landscape == upright { landscape = !upright; apply() }
    }
    /// The video ended. The page may start the next one, so the phone turns
    /// back a little later; at once when the user left the player.
    func end(now: Bool = false) {
        guard active else { return }
        releaseTask?.cancel()
        releaseTask = Task { @MainActor [weak self] in
            do {
                if !now { try await Task.sleep(for: .seconds(1.5)) }
                // A window in the background cannot be turned.
                while UIApplication.shared.applicationState == .background { try await Task.sleep(for: .milliseconds(300)) }
                guard let self else { return }
                active = false; motion.stopAccelerometerUpdates()
                if cameFromPortrait { request(.portrait, allow: .portrait); try await Task.sleep(for: .milliseconds(800)) }
                allow(Self.system)
            } catch { return }
        }
    }

    private func apply() {
        request(landscape ? .landscape : .portrait, allow: landscape ? .landscape : .portrait)
        guard landscape else { motion.stopAccelerometerUpdates(); return }
        guard motion.isAccelerometerAvailable, !motion.isAccelerometerActive else { return }
        side = LandscapeSide()
        motion.accelerometerUpdateInterval = 0.1
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            MainActor.assumeIsolated { self?.tilted(x: data.acceleration.x, y: data.acceleration.y, time: data.timestamp) }
        }
    }
    /// The system turns the picture over by itself only while its rotation lock is off.
    private func tilted(x: Double, y: Double, time: Double) {
        guard let up = side.sample(x: x, y: y, time: time), active, landscape, UIApplication.shared.applicationState == .active else { return }
        let wanted: UIInterfaceOrientation = up == .left ? .landscapeLeft : .landscapeRight
        guard let current = scene?.effectiveGeometry.interfaceOrientation, current.isLandscape, current != wanted else { return }
        side = LandscapeSide() // Not again before this turn is done.
        request(up == .left ? .landscapeLeft : .landscapeRight, allow: .landscape)
    }
    private func allow(_ mask: UIInterfaceOrientationMask) {
        Self.allowed = mask
        for window in scene?.windows ?? [] { window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
    }
    private func request(_ orientation: UIInterfaceOrientationMask, allow mask: UIInterfaceOrientationMask) {
        allow(mask)
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: orientation)) { [note] error in note("Orientation request refused: \(error.localizedDescription)") }
    }
}
