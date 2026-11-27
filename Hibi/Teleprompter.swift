import Foundation
import Observation
import SwiftUI

@MainActor @Observable
final class TeleprompterState {
    var script = """
    Welcome to Hibi.
    Speak calmly, pause between thoughts, and keep your eyes near the camera.

    You can paste any script here or load a note directly from your Journal, then launch it onto the Dynamic Island right below your MacBook camera.
    """
    var isPlaying = false
    var isOnIsland = false
    var scrollOffset: CGFloat = 0
    var wordsPerMinute: Double = 135
    var fontSize: CGFloat = 15
    var isMirrored = false

    private var timer: Timer?

    var pointsPerSecond: CGFloat {
        // Approximate smooth reading speed mapped from WPM
        CGFloat(wordsPerMinute / 60.0) * (fontSize * 0.85)
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard !isPlaying else { return }
        isPlaying = true
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isPlaying else { return }
                let maxOffset = max(240, CGFloat(self.script.count) * (self.fontSize * 0.48))
                self.scrollOffset += self.pointsPerSecond / 30.0
                if self.scrollOffset >= maxOffset {
                    self.pause()
                }
            }
        }
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }

    func pause() {
        isPlaying = false
        timer?.invalidate()
        timer = nil
    }

    func reset() {
        pause()
        scrollOffset = 0
    }

    func loadNote(_ note: NoteRecord) {
        let title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = note.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        script = [title, body].filter { !$0.isEmpty }.joined(separator: "\n\n")
        scrollOffset = 0
    }
}
