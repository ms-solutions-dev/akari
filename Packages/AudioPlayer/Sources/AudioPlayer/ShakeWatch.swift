import Foundation

#if os(iOS)
    import AudioToolbox
    import CoreMotion
#endif

/// Notices a shake of the phone - also with the screen off, since the player keeps the app
/// running in the background.
///
/// **Why CoreMotion and not `motionEnded`:** UIKit only reports shakes to a window in front;
/// in bed the screen is off. The accelerometer runs only while a sleep timer is set, ten times
/// a second - and needs no permission.
@MainActor
final class ShakeWatch {
    /// From this much acceleration beyond gravity (in g) a movement counts as a shake.
    static let threshold = 1.6
    /// After a shake, the next one counts only after this pause - one shake, one extension.
    static let pause: TimeInterval = 2

    #if os(iOS)
        private let motion = CMMotionManager()
    #endif
    private var last = Date.distantPast

    func start(_ shaken: @escaping @MainActor () -> Void) {
        #if os(iOS)
            guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
            motion.deviceMotionUpdateInterval = 0.1
            motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
                guard let self, let a = data?.userAcceleration else { return }
                let strength = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
                MainActor.assumeIsolated {
                    guard strength > ShakeWatch.threshold,
                        Date().timeIntervalSince(self.last) > ShakeWatch.pause
                    else { return }
                    self.last = Date()
                    shaken()
                }
            }
        #endif
    }

    func stop() {
        #if os(iOS)
            if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
        #endif
    }

    /// A buzz: extended, without looking. The system vibration, because the feedback
    /// generators stay silent with the app in the background and the screen off.
    static func confirm() {
        #if os(iOS)
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        #endif
    }
}
