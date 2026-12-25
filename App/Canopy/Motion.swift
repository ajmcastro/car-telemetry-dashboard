import CoreMotion
import UIKit

/// Acceleration of the car from the iPad's sensors. Assumes that the screen faces the back of the car, as in any mount.
@MainActor
final class Motion {
    private let manager = CMMotionManager()
    private(set) var forward = 0.0
    private(set) var right = 0.0

    /// - Parameter each: called with forward and right acceleration in g.
    func start(_ each: @escaping @MainActor (Double, Double) -> Void) {
        guard manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 0.05
        // Swift note: delivered on the main queue, which `assumeIsolated` states to the compiler.
        manager.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let m else { return }
            let a = SIMD3(m.userAcceleration.x, m.userAcceleration.y, m.userAcceleration.z), g = SIMD3(m.gravity.x, m.gravity.y, m.gravity.z)
            MainActor.assumeIsolated {
                guard let self else { return }
                let orientation = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.effectiveGeometry.interfaceOrientation ?? .landscapeRight
                let side: SIMD3<Double> = switch orientation {
                case .landscapeLeft: [0, 1, 0]
                case .portrait: [1, 0, 0]
                case .portraitUpsideDown: [-1, 0, 0]
                default: [0, -1, 0]
                }
                let up = -g
                // The part of the screen's right side that is level with the road.
                var r = side - up * (side * up).sum()
                let length = (r * r).sum().squareRoot()
                guard length > 0.3 else { return }
                r /= length
                let f = SIMD3(up.y * r.z - up.z * r.y, up.z * r.x - up.x * r.z, up.x * r.y - up.y * r.x)
                // Smoothed over about a quarter of a second, or it shows the road's surface.
                let k = 0.2
                self.forward += ((a * f).sum() - self.forward) * k
                self.right += ((a * r).sum() - self.right) * k
                each(self.forward, self.right)
            }
        }
    }
}
