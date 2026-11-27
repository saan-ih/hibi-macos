import SwiftUI

struct TeleprompterView: View {
    @Bindable var state: AppState
    let repo: Repository

    var body: some View {
        @Bindable var teleprompter = state.teleprompter
        Page {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    teleprompterTitle
                    Spacer(minLength: 12)
                    islandToggleButton
                }
                VStack(alignment: .leading, spacing: 10) {
                    teleprompterTitle
                    islandToggleButton
                }
            }

            controlsCard
            scriptEditorCard
        }
        .navigationTitle("Teleprompter")
    }

    private var teleprompterTitle: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Camera-ready script scrolling")
                .font(.subheadline)
                .foregroundStyle(Palette.secondary)
            Text("Teleprompter")
                .font(.system(.largeTitle, design: .default).weight(.semibold))
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var islandToggleButton: some View {
        Button {
            state.teleprompter.isOnIsland.toggle()
        } label: {
            Label(
                state.teleprompter.isOnIsland ? "Hide Dynamic Island" : "Show on Dynamic Island",
                systemImage: "menubar.rectangle"
            )
        }
        .buttonStyle(.borderedProminent)
        .tint(Palette.accentText)
    }

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    playbackButtons
                    Spacer(minLength: 8)
                    journalLoader
                }
                VStack(alignment: .leading, spacing: 10) {
                    playbackButtons
                    journalLoader
                }
            }

            Divider().overlay(Palette.border)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) {
                    speedControl
                    fontControl
                }
                VStack(alignment: .leading, spacing: 12) {
                    speedControl
                    fontControl
                }
            }
        }
        .padding(16)
        .hibiGlass(cornerRadius: 16)
    }

    private var playbackButtons: some View {
        HStack(spacing: 10) {
            Button {
                state.teleprompter.toggle()
                if state.teleprompter.isPlaying && !state.teleprompter.isOnIsland {
                    state.teleprompter.isOnIsland = true
                }
            } label: {
                Label(state.teleprompter.isPlaying ? "Pause" : "Start", systemImage: state.teleprompter.isPlaying ? "pause.fill" : "play.fill")
                    .frame(minWidth: 92)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.accentText)

            Button {
                state.teleprompter.reset()
            } label: {
                Label("Reset", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(.bordered)

            Toggle("Mirror", isOn: Bindable(state.teleprompter).isMirrored)
                .toggleStyle(.button)
        }
    }

    @ViewBuilder
    private var journalLoader: some View {
        if !repo.notes.isEmpty {
            Menu {
                ForEach(repo.notes.prefix(10)) { note in
                    Button(note.title.isEmpty ? "Untitled Note" : note.title) {
                        state.teleprompter.loadNote(note)
                    }
                }
            } label: {
                Label("Load from Journal", systemImage: "book.closed")
            }
            .menuStyle(.borderedButton)
        }
    }

    private var speedControl: some View {
        HStack(spacing: 10) {
            Text("Speed: \(Int(state.teleprompter.wordsPerMinute)) WPM")
                .font(.callout.monospacedDigit())
                .frame(width: 128, alignment: .leading)
            Slider(value: Bindable(state.teleprompter).wordsPerMinute, in: 60...260, step: 5)
        }
    }

    private var fontControl: some View {
        HStack(spacing: 10) {
            Text("Text Size: \(Int(state.teleprompter.fontSize))pt")
                .font(.callout.monospacedDigit())
                .frame(width: 112, alignment: .leading)
            Slider(value: Bindable(state.teleprompter).fontSize, in: 12...24, step: 1)
        }
    }

    private var scriptEditorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Script")
                .font(.headline)
            TextEditor(text: Bindable(state.teleprompter).script)
                .font(.system(size: 15))
                .scrollContentBackground(.hidden)
                .frame(minHeight: 280)
                .padding(12)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.border)
                }
        }
        .padding(16)
        .hibiGlass(cornerRadius: 16)
    }
}
