//
//  ContentView.swift
//  MiniPlayer
//
//  Created by Stefan Teunissen on 24/01/2026.
//

import SwiftUI

struct ContentView: View {
    @State private var isHoveringClose = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Main content
            HStack(spacing: 16) {
                // Song info
                VStack(alignment: .leading, spacing: 2) {
                    Text("Song Title")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text("Artist Name")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(minWidth: 100, maxWidth: .infinity, alignment: .leading)

                // Media controls
                HStack(spacing: 12) {
                    Button(action: {}) {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 14))
                    }
                    .buttonStyle(.plain)

                    Button(action: {}) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 18))
                    }
                    .buttonStyle(.plain)

                    Button(action: {}) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 14))
                    }
                    .buttonStyle(.plain)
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
