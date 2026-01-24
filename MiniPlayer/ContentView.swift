//
//  ContentView.swift
//  MiniPlayer
//
//  Created by Stefan Teunissen on 24/01/2026.
//

import SwiftUI
import ApplicationServices

class SpotifyManager: ObservableObject {
    @Published var songTitle: String = "Not Playing"
    @Published var artistName: String = "-"
    @Published var isPlaying: Bool = false
    @Published var debugInfo: String = ""
    @Published var needsPermission: Bool = false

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
                        self.debugInfo = "Permission granted!"
                    } else {
                        self.debugInfo = "Try: tccutil reset AppleEvents"
                        self.openAutomationSettings()
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.debugInfo = "Error: \(error.localizedDescription)"
                }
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
            let script = """
                if application "Spotify" is running then
                    tell application "Spotify"
                        if player state is playing then
                            return "playing|" & name of current track & "|" & artist of current track
                        else if player state is paused then
                            return "paused|" & name of current track & "|" & artist of current track
                        else
                            return "stopped||"
                        end if
                    end tell
                else
                    return "closed||"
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
                            self.debugInfo = "Permission needed"
                        } else {
                            self.debugInfo = "Error: \(error)"
                        }
                    }
                    return
                }
                DispatchQueue.main.async {
                    self.needsPermission = false
                }
                if let output = result.stringValue {
                    let parts = output.components(separatedBy: "|")
                    DispatchQueue.main.async {
                        self.debugInfo = "Output: \(output)"
                        if parts.count >= 3 {
                            self.isPlaying = parts[0] == "playing"
                            self.songTitle = parts[1].isEmpty ? "Not Playing" : parts[1]
                            self.artistName = parts[2].isEmpty ? "-" : parts[2]
                        }
                    }
                } else {
                    DispatchQueue.main.async {
                        self.debugInfo = "No output from script"
                    }
                }
            } else {
                DispatchQueue.main.async {
                    self.debugInfo = "Failed to create script"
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

struct ContentView: View {
    @StateObject private var spotify = SpotifyManager()
    @State private var isHoveringClose = false

    var body: some View {
        ZStack(alignment: .topLeading) {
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
                    Text(spotify.debugInfo)
                        .font(.system(size: 9))
                        .foregroundColor(.red)
                        .lineLimit(10)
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

                        Button(action: { spotify.playPause() }) {
                            Image(systemName: spotify.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18))
                        }
                        .buttonStyle(.plain)

                        Button(action: { spotify.nextTrack() }) {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.leading, 16)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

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
