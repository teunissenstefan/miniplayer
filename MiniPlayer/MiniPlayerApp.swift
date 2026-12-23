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


private typealias CoreDockGetRectFn = @convention(c) (UnsafeMutablePointer<CGRect>) -> Void

private let coreDockGetRect: CoreDockGetRectFn? = {
    guard let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
          let symbol = dlsym(handle, "CoreDockGetRect") else {
        return nil
    }
    return unsafeBitCast(symbol, to: CoreDockGetRectFn.self)
}()

private func currentDockRect() -> CGRect? {
    guard let fn = coreDockGetRect else { return nil }
    var rect = CGRect.zero
    fn(&rect)
    return rect.width > 0 ? rect : nil
}

struct WindowAccessor: NSViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator

        DispatchQueue.main.async {
            if let oldWindow = view.window, coordinator.window == nil {
                // Create a new borderless window
                let newWindow = BorderlessWindow(
                    contentRect: oldWindow.frame,
                    styleMask: [.borderless, .resizable],
                    backing: .buffered,
                    defer: false
                )

                // Move content to new window (wrapped in native Liquid Glass on macOS 26+)
                if #available(macOS 26.0, *) {
                    let glassView = NSGlassEffectView(frame: oldWindow.frame)
                    glassView.style = .clear
                    glassView.tintColor = NSColor.black.withAlphaComponent(0.16)
                    glassView.cornerRadius = 13.5
                    glassView.contentView = oldWindow.contentView
                    newWindow.contentView = glassView
                } else {
                    newWindow.contentView = oldWindow.contentView
                }

                // Configure window properties
                newWindow.isMovableByWindowBackground = true
                newWindow.level = .floating
                newWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                newWindow.isOpaque = false
                newWindow.backgroundColor = .clear
                newWindow.hasShadow = false

                coordinator.attach(to: newWindow)

                newWindow.makeKeyAndOrderFront(nil)
                oldWindow.close()
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Coordinator {
        weak var window: NSWindow?
        private var lastDockedFrame: NSRect?
        private var workspaceObservers: [NSObjectProtocol] = []
        private var defaultObservers: [NSObjectProtocol] = []
        private var pendingAdjustment: DispatchWorkItem?
        private var dockSyncTimer: Timer?

        deinit {
            pendingAdjustment?.cancel()
            dockSyncTimer?.invalidate()
            for observer in workspaceObservers {
                NSWorkspace.shared.notificationCenter.removeObserver(observer)
            }
            for observer in defaultObservers {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        func attach(to window: NSWindow) {
            self.window = window
            updateDockedFrame()

            let workspaceCenter = NSWorkspace.shared.notificationCenter
            for name in [
                NSWorkspace.didLaunchApplicationNotification,
                NSWorkspace.didTerminateApplicationNotification
            ] {
                let observer = workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.scheduleAdjustment()
                }
                workspaceObservers.append(observer)
            }

            let screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.updateDockedFrame()
            }
            defaultObservers.append(screenObserver)

            dockSyncTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
                self?.updateDockedFrame()
            }
        }

        private func scheduleAdjustment() {
            updateDockedFrame()
            pendingAdjustment?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.updateDockedFrame()
            }
            pendingAdjustment = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        }

        private func updateDockedFrame() {
            guard let window = window, let target = dockedFrame() else { return }

            // Preserve manual placement if the user moved or resized the window.
            if let last = lastDockedFrame {
                let movedOrResized =
                    abs(window.frame.origin.x - last.origin.x) > 2 ||
                    abs(window.frame.origin.y - last.origin.y) > 2 ||
                    abs(window.frame.size.width - last.size.width) > 2 ||
                    abs(window.frame.size.height - last.size.height) > 2
                if movedOrResized {
                    return
                }
            }

            let needsUpdate =
                abs(window.frame.origin.x - target.origin.x) > 0.5 ||
                abs(window.frame.origin.y - target.origin.y) > 0.5 ||
                abs(window.frame.size.width - target.size.width) > 0.5 ||
                abs(window.frame.size.height - target.size.height) > 0.5

            if needsUpdate {
                lastDockedFrame = target
                window.setFrame(target, display: true)
                window.invalidateShadow()
            } else if lastDockedFrame == nil {
                lastDockedFrame = target
            }
        }

        private func dockedFrame() -> NSRect? {
            // Find the screen with the dock
            let screenWithDock = NSScreen.screens.first { screen in
                screen.visibleFrame.origin.y > screen.frame.origin.y
            } ?? NSScreen.main

            guard let screen = screenWithDock else { return nil }

            let dockHeight = screen.visibleFrame.origin.y - screen.frame.origin.y
            guard dockHeight > 0 else { return nil }

            // Match the floating macOS Dock's outer spacing and vertical alignment.
            let edgeGap: CGFloat = 8
            let bottomInset: CGFloat = 5
            let topInset: CGFloat = 1
            let height = max(dockHeight - bottomInset - topInset, 44)
            let originX = screen.visibleFrame.origin.x + edgeGap
            let originY = screen.frame.origin.y + bottomInset
            var width = screen.frame.width * 0.3

            if let dockRect = currentDockRect(),
               dockRect.minX > originX,
               dockRect.minX < screen.frame.maxX {
                let availableWidth = dockRect.minX - originX - edgeGap
                if availableWidth >= 40 {
                    width = availableWidth
                }
            }

            return NSRect(x: originX, y: originY, width: width, height: height)
        }
    }
}
