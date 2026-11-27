import AppKit
import SwiftUI

@MainActor
final class QuickCaptureController {
    private var panel: NSPanel?
    private var hosting: NSHostingView<AnyView>?

    func toggle(state: AppState) {
        if let panel, panel.isVisible {
            panel.orderOut(nil)
            return
        }
        show(state: state)
    }

    func show(state: AppState) {
        guard !state.testing else { return }
        let rootView = AnyView(
            QuickCaptureView(state: state, close: { [weak self] in self?.hide() })
                .hibiAppearance(state)
        )
        if panel == nil {
            let created = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 400, height: 196),
                styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.titleVisibility = .hidden
            created.titlebarAppearsTransparent = true
            created.isFloatingPanel = true
            created.level = .floating
            created.isMovableByWindowBackground = true
            created.backgroundColor = .clear
            created.isOpaque = false
            let host = NSHostingView(rootView: rootView)
            created.contentView = host
            created.center()
            panel = created
            hosting = host
        } else {
            hosting?.rootView = rootView
        }
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hide() {
        panel?.orderOut(nil)
    }
}

private struct QuickCaptureView: View {
    let state: AppState
    let close: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Quick Capture", systemImage: "square.and.pencil")
                    .font(.headline)
                Spacer()
                Button("Esc") { close() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }

            TextEditor(text: $text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .padding(8)
                .background(Palette.surface.opacity(0.8), in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.border)
                }

            HStack {
                Spacer()
                Button("Save to Journal") {
                    saveNote()
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.accentText)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 400, height: 196)
        .hibiGlass(cornerRadius: 18)
        .onAppear { focused = true }
    }

    private func saveNote() {
        if state.saveQuickNote(text) { close() }
    }
}
