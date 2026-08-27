//
//  ContentView.swift
//  MiniPlayer
//
//  Created by Stefan Teunissen on 24/01/2026.
//

import SwiftUI

class SpotifyManager: ObservableObject {
    @Published var songTitle: String = "Not Playing"
    @Published var artistName: String = "-"
    @Published var isPlaying: Bool = false
    @Published var needsPermission: Bool = false

    /// Length of the current track, in seconds. Zero when nothing is loaded.
    @Published var duration: Double = 0

    // Spotify is only polled once a second, which is far too coarse to animate a
    // progress bar with. Instead of showing the polled value directly, remember
    // where the playhead was at the last poll and extrapolate from the clock.
    private var positionAtSync: Double = 0
    private var syncedAt: Date = .distantPast

    /// Playhead position in seconds, interpolated between polls.
    var position: Double {
        guard duration > 0 else { return 0 }
        let elapsed = isPlaying ? Date().timeIntervalSince(syncedAt) : 0
        return min(positionAtSync + elapsed, duration)
    }

    /// Playhead position as a 0...1 fraction of the track.
    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    private var timer: Timer?

    init() {
        startPolling()
    }

    func requestPermission() {
        // Try running osascript directly - this can trigger the permission prompt
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", "tell application \"Spotify\" to name"]

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            do {
                try process.run()
                process.waitUntilExit()

                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8) ?? ""

                DispatchQueue.main.async {
                    if process.terminationStatus == 0 {
                        self.needsPermission = false
                    } else {
                        self.openAutomationSettings()
                    }
                }
            } catch {
                // Permission request failed
            }
        }
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    func startPolling() {
        updateNowPlaying()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            self.updateNowPlaying()
        }
    }

    func updateNowPlaying() {
        DispatchQueue.global(qos: .background).async {
            // Fields are separated by U+0001 rather than a printable character so
            // that a track or artist name can never split a field.
            // `player position` is in seconds (a real), `duration` is in
            // milliseconds. The position is sent as an integer count of
            // milliseconds because AppleScript renders reals with the system
            // decimal separator, which is not always a dot.
            let script = """
                set d to character id 1
                if application "Spotify" is running then
                    tell application "Spotify"
                        if player state is stopped then return "stopped"
                        set s to "paused"
                        if player state is playing then set s to "playing"
                        return s & d & (name of current track) & d & (artist of current track) & d & (((player position) * 1000) as integer as text) & d & ((duration of current track) as text)
                    end tell
                else
                    return "closed"
                end if
            """

            var error: NSDictionary?
            if let appleScript = NSAppleScript(source: script) {
                let result = appleScript.executeAndReturnError(&error)
                if let error = error {
                    let errorNumber = error[NSAppleScript.errorNumber] as? Int ?? 0
                    DispatchQueue.main.async {
                        // -1743 = errAEEventNotPermitted (not authorized)
                        if errorNumber == -1743 {
                            self.needsPermission = true
                        }
                    }
                    return
                }
                DispatchQueue.main.async {
                    self.needsPermission = false
                }
                if let output = result.stringValue {
                    let parts = output.components(separatedBy: "\u{01}")
                    DispatchQueue.main.async {
                        guard parts.count >= 5 else {
                            // "closed" or "stopped" - nothing is loaded.
                            self.isPlaying = false
                            self.songTitle = "Not Playing"
                            self.artistName = "-"
                            self.duration = 0
                            self.positionAtSync = 0
                            return
                        }
                        self.isPlaying = parts[0] == "playing"
                        self.songTitle = parts[1].isEmpty ? "Not Playing" : parts[1]
                        self.artistName = parts[2].isEmpty ? "-" : parts[2]
                        self.duration = (Double(parts[4]) ?? 0) / 1000
                        self.positionAtSync = (Double(parts[3]) ?? 0) / 1000
                        self.syncedAt = Date()
                    }
                }
            }
        }
    }

    func playPause() {
        runSpotifyCommand("playpause")
    }

    func nextTrack() {
        runSpotifyCommand("next track")
    }

    func previousTrack() {
        runSpotifyCommand("previous track")
    }

    /// Jumps to a 0...1 fraction of the current track.
    func seek(toFraction fraction: Double) {
        guard duration > 0 else { return }
        let target = min(max(fraction, 0), 1) * duration

        // Move the playhead locally right away so the bar tracks the click
        // instead of waiting for the next poll to catch up.
        positionAtSync = target
        syncedAt = Date()
        objectWillChange.send()

        // String(format:) is not localized, so this always uses a dot.
        runSpotifyCommand("set player position to \(String(format: "%.3f", target))")
    }

    private func runSpotifyCommand(_ command: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            let script = """
                if application "Spotify" is running then
                    tell application "Spotify" to \(command)
                end if
            """
            var error: NSDictionary?
            if let appleScript = NSAppleScript(source: script) {
                appleScript.executeAndReturnError(&error)
            }
        }
    }
}

/// A hairline progress bar pinned to the bottom edge of the window. Click
/// anywhere along it to seek.
struct ProgressBar: View {
    @ObservedObject var spotify: SpotifyManager
    @State private var isHovering = false

    private let idleHeight: CGFloat = 2
    private let hoverHeight: CGFloat = 4
    /// The bar is only a couple of points tall, so it gets a taller invisible
    /// strip above it to be clickable.
    private let hitHeight: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            // Redraw often enough to look continuous while playing, and drop to
            // a slow tick when there is nothing to animate.
            TimelineView(.periodic(from: .now, by: spotify.isPlaying ? 1.0 / 20.0 : 1.0)) { _ in
                let height = isHovering ? hoverHeight : idleHeight

                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.white.opacity(0.12))
                    Rectangle()
                        .fill(Color.white.opacity(isHovering ? 0.9 : 0.55))
                        .frame(width: geo.size.width * spotify.progress)
                }
                .frame(height: height)
                .frame(height: hitHeight, alignment: .bottom)
                .animation(.easeOut(duration: 0.12), value: isHovering)
            }
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovering = hovering
                if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .gesture(
                // minimumDistance 0 makes this fire on a plain click, and takes
                // priority over the window's drag-to-move behaviour.
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        guard geo.size.width > 0 else { return }
                        spotify.seek(toFraction: value.location.x / geo.size.width)
                    }
            )
        }
        .frame(height: hitHeight)
        .opacity(spotify.duration > 0 ? 1 : 0)
    }
}

struct ContentView: View {
    @StateObject private var spotify = SpotifyManager()
    @State private var isHoveringClose = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()

            // Main content
            HStack(spacing: 16) {
                // Song info
                VStack(alignment: .leading, spacing: 2) {
                    Text(spotify.songTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(spotify.artistName)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(minWidth: 100, maxWidth: .infinity, alignment: .leading)

                // Media controls or permission button
                if spotify.needsPermission {
                    Button(action: {
                        spotify.requestPermission()
                    }) {
                        Text("Grant Permission")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                } else {
                    HStack(spacing: 12) {
                        Button(action: { spotify.previousTrack() }) {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 14))
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                        }

                        Button(action: { spotify.playPause() }) {
                            Image(systemName: spotify.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18))
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                        }

                        Button(action: { spotify.nextTrack() }) {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 14))
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                        }
                    }
                }
            }
            .padding(.leading, 16)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Track progress along the bottom edge
            if !spotify.needsPermission {
                ProgressBar(spotify: spotify)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }

            // Custom close button
            Button(action: {
                NSApplication.shared.terminate(nil)
            }) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 12, height: 12)
                    .overlay(
                        Image(systemName: "xmark")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundColor(isHoveringClose ? .black.opacity(0.6) : .clear)
                    )
            }
            .buttonStyle(.plain)
            .padding(.leading, 8)
            .padding(.top, 10)
            .onHover { hovering in
                isHoveringClose = hovering
            }
        }
    }
}

#Preview {
    ContentView()
}
