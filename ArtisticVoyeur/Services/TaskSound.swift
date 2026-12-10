import AppKit

/// "Play a sound when a task finishes" (Settings → General → Sounds). Tasks report begin/end; when the last
/// running task ends (and it took a moment), one sound plays: the chosen one, or Basso when it failed.
@MainActor
final class TaskSound {
    static let shared = TaskSound()

    /// macOS's own alert sounds (/System/Library/Sounds).
    static let choices = ["Glass", "Ping", "Pop", "Hero", "Submarine", "Funk", "Purr", "Blow", "Bottle", "Frog", "Morse", "Sosumi", "Tink"]
    static let failureSound = "Basso"
    /// Tasks quicker than this stay silent.
    static let minimumSeconds = 2.0

    private var running = 0
    private var firstStart: ContinuousClock.Instant?
    private var anyFailed = false

    private var defaults: UserDefaults { .standard }
    var isEnabled: Bool { defaults.bool(forKey: "taskSoundEnabled") }
    var soundName: String { defaults.string(forKey: "taskSoundName") ?? "Glass" }
    var onlyInBackground: Bool { defaults.object(forKey: "taskSoundBackgroundOnly") as? Bool ?? true }
    var failureEnabled: Bool { defaults.object(forKey: "taskSoundFailure") as? Bool ?? true }

    func begin() {
        if running == 0 { firstStart = .now; anyFailed = false }
        running += 1
    }

    /// `succeeded` false = it failed; nil = cancelled (no sound for that one).
    func end(succeeded: Bool?) {
        guard running > 0 else { return }
        running -= 1
        if succeeded == false { anyFailed = true }
        guard running == 0, let start = firstStart else { return }
        firstStart = nil
        let elapsed = start.duration(to: .now)
        guard isEnabled, succeeded != nil || anyFailed,
              elapsed >= .milliseconds(Int(Self.minimumSeconds * 1000)),
              !(onlyInBackground && NSApp.isActive)
        else { return }
        if anyFailed {
            if failureEnabled { Self.play(Self.failureSound) }
        } else {
            Self.play(soundName)
        }
    }

    /// Wraps an async task so it counts.
    func track<T>(_ work: () async throws -> T) async throws -> T {
        begin()
        do {
            let value = try await work()
            end(succeeded: true)
            return value
        } catch is CancellationError {
            end(succeeded: nil)
            throw CancellationError()
        } catch {
            end(succeeded: false)
            throw error
        }
    }

    static func play(_ name: String) {
        NSSound(named: NSSound.Name(name))?.play()
    }
}
