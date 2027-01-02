import AppKit

/// What's felt in the trackpad. macOS leaves it out if no finger is on it, such as with a mouse, or if it's turned off in the system's settings.
enum Trackpad {
    static func tap(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
