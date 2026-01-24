//
//  MiniPlayerApp.swift
//  MiniPlayer
//
//  Created by Stefan Teunissen on 24/01/2026.
//

import SwiftUI

@main
struct MiniPlayerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .background(WindowAccessor())
        }
        .windowStyle(.hiddenTitleBar)
    }
}

class BorderlessWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // Return the frame unchanged to allow positioning anywhere
        return frameRect
    }
}


struct WindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let oldWindow = view.window {
                // Create a new borderless window
                let newWindow = BorderlessWindow(
                    contentRect: oldWindow.frame,
                    styleMask: [.borderless, .resizable],
                    backing: .buffered,
                    defer: false
                )

                // Move content to new window
                newWindow.contentView = oldWindow.contentView

                // Configure window properties
                newWindow.isMovableByWindowBackground = true
                newWindow.level = .floating
                newWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                newWindow.backgroundColor = .windowBackgroundColor

                // Find the screen with the dock
                let screenWithDock = NSScreen.screens.first { screen in
                    screen.visibleFrame.origin.y > screen.frame.origin.y
                } ?? NSScreen.main

                if let screen = screenWithDock {
                    let dockHeight = screen.visibleFrame.origin.y - screen.frame.origin.y

                    var frame = newWindow.frame
                    frame.size.height = dockHeight
                    frame.size.width = screen.frame.width * 0.3
                    frame.origin.x = screen.visibleFrame.origin.x
                    frame.origin.y = screen.frame.origin.y
                    newWindow.setFrame(frame, display: true)
                }

                newWindow.makeKeyAndOrderFront(nil)
                oldWindow.close()
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
