import AppKit
import SwiftUI

@MainActor
final class DynamicIslandController {
    private var panel: NSPanel?
    private var hosting: NSHostingView<AnyView>?

    func sync(state: AppState) {
        guard !state.testing else { return }
        let showTeleprompter = state.teleprompter.isOnIsland
        let showPomodoro = state.pomodoro.isRunning && state.islandEnabled

        guard showTeleprompter || showPomodoro else {
            hide()
            return
        }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let notchHeight = screen?.safeAreaInsets.top ?? 0
        let hasNotch = notchHeight > 24

        let size: CGSize = if showTeleprompter {
            CGSize(width: 480, height: (hasNotch ? notchHeight : 28) + 132)
        } else if hasNotch {
            // Left + right wings flanking the physical MacBook notch
            CGSize(width: 390, height: notchHeight + 4)
        } else {
            CGSize(width: 290, height: 44)
        }

        let rootView = AnyView(
            DynamicIslandView(state: state, hasNotch: hasNotch, notchHeight: notchHeight)
                .hibiAppearance(state)
        )

        if panel == nil {
            let created = NSPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isFloatingPanel = true
            created.level = .statusBar
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            created.backgroundColor = .clear
            created.isOpaque = false
            created.hasShadow = false
            created.hidesOnDeactivate = false

            let host = NSHostingView(rootView: rootView)
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.clear.cgColor
            created.contentView = host
            panel = created
            hosting = host
        } else {
            hosting?.rootView = rootView
        }

        positionPanel(size: size, screen: screen, hasNotch: hasNotch)
        panel?.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func positionPanel(size: CGSize, screen: NSScreen?, hasNotch: Bool) {
        guard let panel, let screen else { return }
        let frame = screen.frame
        let x = frame.midX - size.width / 2
        let y = hasNotch ? (frame.maxY - size.height) : (frame.maxY - size.height - 8)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true, animate: false)
    }
}

private struct DynamicIslandView: View {
    @Bindable var state: AppState
    let hasNotch: Bool
    let notchHeight: CGFloat
    @State private var hovered = false

    var body: some View {
        Group {
            if state.teleprompter.isOnIsland {
                teleprompterIsland
            } else {
                pomodoroIsland
            }
        }
        .onHover { hovered = $0 }
    }

    private var pomodoroIsland: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: hasNotch ? 0 : 22,
            bottomLeadingRadius: 20,
            bottomTrailingRadius: 20,
            topTrailingRadius: hasNotch ? 0 : 22
        )

        return HStack(spacing: 10) {
            // Left wing (visible beside notch)
            HStack(spacing: 7) {
                Circle()
                    .fill(state.pomodoro.phase.tint)
                    .frame(width: 8, height: 8)
                Text(state.pomodoro.isFlowMode ? "Flow" : state.pomodoro.phase.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
            }
            .frame(maxWidth: hasNotch ? 100 : .infinity, alignment: .leading)

            if hasNotch {
                // Space occupied by the physical MacBook notch
                Spacer(minLength: 170)
            } else {
                Spacer(minLength: 8)
            }

            // Right wing (live timer + hover controls)
            HStack(spacing: 6) {
                if hovered {
                    Button {
                        state.pomodoro.toggle()
                    } label: {
                        Image(systemName: state.pomodoro.isRunning ? "pause.fill" : "play.fill")
                            .font(.caption2)
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(.white.opacity(0.18), in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        state.islandEnabled = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.8))
                            .frame(width: 20, height: 20)
                            .background(.white.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                Text(state.pomodoro.formattedRemaining)
                    .font(.system(.callout, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: hasNotch ? 105 : .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.06).opacity(0.95), in: shape)
        .overlay {
            shape.strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
        .clipShape(shape)
    }

    private var teleprompterIsland: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: hasNotch ? 0 : 20,
            bottomLeadingRadius: 24,
            bottomTrailingRadius: 24,
            topTrailingRadius: hasNotch ? 0 : 20
        )

        return VStack(spacing: 0) {
            // Top bar flanking the notch
            HStack(spacing: 8) {
                Label("Prompter", systemImage: "text.viewfinder")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.82))

                if state.pomodoro.isRunning {
                    Text("· \(state.pomodoro.formattedRemaining)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(state.pomodoro.phase.tint)
                }

                Spacer(minLength: hasNotch ? 160 : 12)

                HStack(spacing: 7) {
                    Button {
                        state.teleprompter.wordsPerMinute = max(60, state.teleprompter.wordsPerMinute - 15)
                    } label: {
                        Image(systemName: "minus").font(.caption2)
                    }
                    .buttonStyle(.plain)

                    Text("\(Int(state.teleprompter.wordsPerMinute))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))

                    Button {
                        state.teleprompter.wordsPerMinute = min(260, state.teleprompter.wordsPerMinute + 15)
                    } label: {
                        Image(systemName: "plus").font(.caption2)
                    }
                    .buttonStyle(.plain)

                    Button {
                        state.teleprompter.toggle()
                    } label: {
                        Image(systemName: state.teleprompter.isPlaying ? "pause.fill" : "play.fill")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)

                    Button {
                        state.teleprompter.reset()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)

                    Button {
                        state.teleprompter.pause()
                        state.teleprompter.isOnIsland = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(.white)
            }
            .padding(.horizontal, 16)
            .frame(height: hasNotch ? notchHeight : 32)

            Divider().overlay(.white.opacity(0.12))

            // Scrolling script directly below the camera/notch
            GeometryReader { geo in
                ScrollView(.vertical, showsIndicators: false) {
                    Text(state.teleprompter.script)
                        .font(.system(size: state.teleprompter.fontSize, weight: .medium))
                        .foregroundStyle(.white)
                        .lineSpacing(5)
                        .multilineTextAlignment(.center)
                        .scaleEffect(x: state.teleprompter.isMirrored ? -1 : 1, y: 1)
                        .frame(width: geo.size.width - 32)
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                        .padding(.bottom, 80)
                        .offset(y: -state.teleprompter.scrollOffset)
                }
                .disabled(true)
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.14),
                        .init(color: .black, location: 0.84),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.06).opacity(0.95), in: shape)
        .overlay {
            shape.strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
        .clipShape(shape)
    }
}
