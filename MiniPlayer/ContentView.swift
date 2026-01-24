//
//  ContentView.swift
//  MiniPlayer
//
//  Created by Stefan Teunissen on 24/01/2026.
//

import SwiftUI

struct ContentView: View {
    @State private var dockHeight: CGFloat = 0
    @State private var isHoveringClose = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Main content
            VStack {
                HStack {
                    VStack {
                        Image(systemName: "globe")
                            .imageScale(.large)
                            .foregroundStyle(.tint)
                        Text("AAA, world!")
                    }
                    VStack {
                        Image(systemName: "globe")
                            .imageScale(.large)
                            .foregroundStyle(.tint)
                        Text("AAA,s world!")
                    }
                }
                .padding()

                Text("Dock height: \(Int(dockHeight))px")
                    .onAppear {
                        dockHeight = NSScreen.main?.visibleFrame.origin.y ?? 0
                    }
            }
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
            .padding(.top, 20)
            .onHover { hovering in
                isHoveringClose = hovering
            }
        }
    }
}

#Preview {
    ContentView()
}
