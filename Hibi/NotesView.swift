import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum NoteFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case pinned = "Pinned"
    case today = "Today"
    var id: Self { self }
}

private enum NoteTemplate: String, CaseIterable, Identifiable {
    case morning = "Morning Pages"
    case evening = "Evening Reflection"
    case book = "Book Notes"
    case weekly = "Weekly Reset"

    var id: Self { self }

    var body: String {
        switch self {
        case .morning:
            "What is on my mind this morning?\n\nOne thing that would make today feel complete:\n• \n\nGratitude:\n• "
        case .evening:
            "What went well today?\n• \n\nWhat felt heavy or unfinished?\n• \n\nOne quiet lesson to carry forward:\n"
        case .book:
            "Author:\nKey idea:\n\nFavorite passages:\n❝ \n\nHow this applies to my daily practice:\n• "
        case .weekly:
            "Wins from this week:\n• \n\nHabits that felt effortless vs. forced:\n• \n\nFocus for next week:\n☐ "
        }
    }
}

struct NotesView: View {
    @Bindable var state: AppState
    let repo: Repository

    @State private var selectedID: UUID?
    @State private var searchText = ""
    @State private var filter: NoteFilter = .all
    @State private var selectedTag: String?
    @State private var draft: NoteRecord?
    @State private var controller = RichTextController()
    @State private var newTagText = ""
    @State private var showTagPopover = false
    @State private var deletingNote: NoteRecord?
    @State private var compactShowingEditor = false
    @State private var saveTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            let isCompact = geo.size.width < 560
            let sidebarWidth = min(260, max(195, geo.size.width * 0.34))

            HStack(spacing: 0) {
                if isCompact {
                    if compactShowingEditor && draft != nil {
                        editorPane(isCompact: true)
                    } else {
                        noteSidebar(width: geo.size.width)
                    }
                } else {
                    if !state.zenMode {
                        noteSidebar(width: sidebarWidth)
                        Divider().overlay(Palette.border)
                    }
                    editorPane(isCompact: false)
                }
            }
        }
        .background(Palette.canvas)
        .navigationTitle("Journal")
        .onAppear {
            if selectedID == nil, let first = filteredNotes.first {
                select(first)
            }
        }
        .onChange(of: repo.notes.count) {
            if draft == nil, let first = filteredNotes.first {
                select(first)
            }
        }
        .onDisappear { flushPendingSave() }
        .confirmationDialog(
            "Delete Note?",
            isPresented: Binding(
                get: { deletingNote != nil },
                set: { if !$0 { deletingNote = nil } }
            ),
            titleVisibility: .visible,
            presenting: deletingNote
        ) { note in
            Button("Delete Note", role: .destructive) {
                state.perform {
                    try repo.deleteNote(note.id)
                    if selectedID == note.id {
                        selectedID = repo.notes.first?.id
                        if let next = repo.notes.first { select(next) } else { draft = nil }
                    }
                }
            }
        } message: { note in
            Text("“\(note.title.isEmpty ? "Untitled Note" : note.title)” will be permanently deleted.")
        }
    }

    private func noteSidebar(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Journal")
                    .font(.title2.weight(.semibold))
                Spacer()
                Menu {
                    Button("Blank Note") { createNote(title: "", body: "") }
                    Divider()
                    ForEach(NoteTemplate.allCases) { template in
                        Button(template.rawValue) {
                            createNote(title: "\(template.rawValue) — \(repo.today)", body: template.body, tags: ["journal"])
                        }
                    }
                } label: {
                    Image(systemName: "square.and.pencil")
                } primaryAction: {
                    createNote(title: "", body: "")
                }
                .menuStyle(.borderlessButton)
                .help("New Note or Template")
                .accessibilityIdentifier("notes.add")
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Palette.secondary)
                TextField("Search notes…", text: $searchText)
                    .textFieldStyle(.plain)
            }
            .padding(8)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border) }

            Picker("Filter", selection: $filter) {
                ForEach(NoteFilter.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)

            if !allTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(allTags, id: \.self) { tag in
                            Button("#\(tag)") {
                                selectedTag = selectedTag == tag ? nil : tag
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .tint(selectedTag == tag ? Palette.accentText : Palette.secondary)
                        }
                    }
                }
            }

            if filteredNotes.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Text("No matching notes")
                        .font(.callout.weight(.medium))
                    Button("Create Note") { createNote(title: "", body: "") }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredNotes) { note in
                            noteRow(note)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: width)
        .background(Palette.canvas)
    }

    private func noteRow(_ note: NoteRecord) -> some View {
        let isSelected = selectedID == note.id
        let title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let snippet = note.plainText
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return Button {
            select(note)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    if note.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(Palette.accentText)
                    }
                    Text(title.isEmpty ? "Untitled Note" : title)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Spacer()
                }
                Text(snippet.isEmpty ? "No additional text" : snippet)
                    .font(.caption)
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(2)
                HStack {
                    Text(note.dayKey)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Palette.secondary)
                    if let firstTag = note.tags.first {
                        Text("#\(firstTag)")
                            .font(.caption2)
                            .foregroundStyle(Palette.accentText)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Palette.surface : .clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isSelected ? Palette.accentText : .clear, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func editorPane(isCompact: Bool) -> some View {
        if let active = draft {
            VStack(spacing: 0) {
                editorHeader(active, isCompact: isCompact)
                Divider().overlay(Palette.border)
                formattingToolbar
                Divider().overlay(Palette.border)

                TextField("Note title…", text: Binding(
                    get: { draft?.title ?? "" },
                    set: {
                        draft?.title = $0
                        persistDraft()
                    }
                ))
                .font(.system(size: 26, weight: .semibold))
                .textFieldStyle(.plain)
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 6)
                .background(Palette.surface)

                RichNoteEditor(
                    noteID: active.id,
                    rtfData: Binding(
                        get: { draft?.rtfData ?? Data() },
                        set: {
                            draft?.rtfData = $0
                            persistDraft()
                        }
                    ),
                    plainText: Binding(
                        get: { draft?.plainText ?? "" },
                        set: {
                            draft?.plainText = $0
                            persistDraft()
                        }
                    ),
                    controller: controller
                )
                .background(Palette.surface)

                Divider().overlay(Palette.border)
                editorFooter(active)
            }
            .background(Palette.surface)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "book.closed")
                    .font(.system(size: 36))
                    .foregroundStyle(Palette.secondary)
                Text("A quiet place for your thoughts")
                    .font(.title2.weight(.semibold))
                Text("Create a blank note, paste from your clipboard, or start with a journal template.")
                    .font(.callout)
                    .foregroundStyle(Palette.secondary)
                HStack(spacing: 10) {
                    Button("New Note") { createNote(title: "", body: "") }
                        .buttonStyle(.borderedProminent)
                    Button("Today’s Entry") {
                        createNote(title: "Journal — \(repo.days.label(repo.today))", body: NoteTemplate.morning.body, tags: ["journal"])
                    }
                    .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.canvas)
        }
    }

    private func editorHeader(_ note: NoteRecord, isCompact: Bool) -> some View {
        HStack(spacing: 10) {
            if isCompact {
                Button {
                    compactShowingEditor = false
                } label: {
                    Label("Notes", systemImage: "chevron.left")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            Button {
                draft?.isPinned.toggle()
                persistDraft()
            } label: {
                Image(systemName: note.isPinned ? "pin.fill" : "pin")
            }
            .buttonStyle(.borderless)
            .help(note.isPinned ? "Unpin Note" : "Pin Note")

            Button {
                showTagPopover.toggle()
            } label: {
                Label(note.tags.isEmpty ? "Add Tag" : note.tags.map { "#\($0)" }.joined(separator: " "), systemImage: "tag")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $showTagPopover) {
                tagPopover(note)
            }

            Menu {
                if !repo.notes.filter({ $0.id != note.id }).isEmpty {
                    SwiftUI.Section("Link Note") {
                        ForEach(repo.notes.filter { $0.id != note.id }.prefix(8)) { other in
                            let label = other.title.isEmpty ? "Untitled Note" : other.title
                            Button(label) { controller.insertText("[[\(label)]]") }
                        }
                    }
                }
                if !repo.active.isEmpty {
                    SwiftUI.Section("Link Habit") {
                        ForEach(repo.active.prefix(8)) { habit in
                            Button(habit.name) { controller.insertText("[[\(habit.name)]]") }
                        }
                    }
                }
            } label: {
                Label("Link", systemImage: "link")
                    .font(.caption)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()

            Toggle(isOn: $controller.typewriterMode) {
                Label("Typewriter", systemImage: "text.alignleft")
                    .font(.caption)
            }
            .toggleStyle(.button)
            .controlSize(.small)
            .help("Dim surrounding paragraphs while writing")

            Button {
                state.zenMode.toggle()
            } label: {
                Image(systemName: state.zenMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.borderless)
            .help(state.zenMode ? "Exit Zen Mode (⌘⇧F)" : "Zen Mode (⌘⇧F)")

            Menu {
                Button("Send to Teleprompter") {
                    state.teleprompter.loadNote(note)
                    state.teleprompter.isOnIsland = true
                    state.section = .teleprompter
                }
                Divider()
                Button("Export Markdown (.md)…") { exportMarkdown(note) }
                Button("Export PDF…") { exportPDF(note) }
                Divider()
                Button("Delete Note", role: .destructive) { deletingNote = note }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Palette.canvas)
    }

    private var formattingToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                formatButton("bold", help: "Bold") { controller.toggleBold() }
                formatButton("italic", help: "Italic") { controller.toggleItalic() }
                formatButton("underline", help: "Underline") { controller.toggleUnderline() }
                formatButton("strikethrough", help: "Strikethrough") { controller.toggleStrikethrough() }

                Divider().frame(height: 16).padding(.horizontal, 4)

                Button("H1") { controller.applyHeading(level: 1) }.buttonStyle(.borderless).font(.caption.weight(.bold))
                Button("H2") { controller.applyHeading(level: 2) }.buttonStyle(.borderless).font(.caption.weight(.semibold))
                Button("Body") { controller.applyHeading(level: 0) }.buttonStyle(.borderless).font(.caption)

                Divider().frame(height: 16).padding(.horizontal, 4)

                formatButton("list.bullet", help: "Bullet List") { controller.toggleBulletList() }
                formatButton("list.number", help: "Numbered List") { controller.toggleNumberedList() }
                formatButton("checklist", help: "Checklist") { controller.insertChecklistItem() }
                formatButton("text.quote", help: "Quote") { controller.applyQuote() }
                formatButton("chevron.left.forwardslash.chevron.right", help: "Inline Code") { controller.applyInlineCode() }
                formatButton("highlighter", help: "Matcha Highlight") { controller.toggleHighlight(matcha: true) }

                Divider().frame(height: 16).padding(.horizontal, 4)

                Button {
                    controller.pasteFromClipboard()
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Paste keeping formatting or images (⌘V)")

                Button {
                    controller.pasteMatchingStyle()
                } label: {
                    Label("Paste Plain", systemImage: "doc.plaintext")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Paste and match style (⌘⇧V)")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Palette.canvas)
    }

    private func formatButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless)
        .help(help)
    }

    private func editorFooter(_ note: NoteRecord) -> some View {
        let words = note.plainText.split { $0.isWhitespace || $0.isNewline }.count
        let chars = note.plainText.count
        let readMinutes = max(1, Int(ceil(Double(words) / 200.0)))
        return HStack {
            Text("\(words) \(words == 1 ? "word" : "words") · \(chars) chars · ~\(readMinutes) min read")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Palette.secondary)
            Spacer()
            Text("Updated \(note.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(Palette.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Palette.canvas)
    }

    private func tagPopover(_ note: NoteRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tags")
                .font(.headline)
            HStack {
                TextField("e.g. journal", text: $newTagText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addTag() }
                Button("Add", action: addTag)
            }
            if !note.tags.isEmpty {
                FlowTags(tags: note.tags) { tag in
                    draft?.tags.removeAll { $0 == tag }
                    persistDraft()
                }
            }
        }
        .padding(14)
        .frame(width: 240)
    }

    private func addTag() {
        let cleaned = newTagText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
            .lowercased()
        guard !cleaned.isEmpty, draft?.tags.contains(cleaned) == false else { return }
        draft?.tags.append(cleaned)
        newTagText = ""
        persistDraft()
    }

    private func createNote(title: String, body: String, tags: [String] = []) {
        let note = repo.draftNote(title: title, plainText: body, tags: tags)
        state.perform {
            try repo.saveNote(note)
            select(note)
        }
    }

    private func select(_ note: NoteRecord) {
        flushPendingSave()
        selectedID = note.id
        draft = note
        compactShowingEditor = true
    }

    private func persistDraft() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            flushPendingSave()
        }
    }

    private func flushPendingSave() {
        saveTask?.cancel()
        saveTask = nil
        guard let draft else { return }
        state.perform { try repo.saveNote(draft) }
    }

    private var allTags: [String] {
        Array(Set(repo.notes.flatMap(\.tags))).sorted()
    }

    private var filteredNotes: [NoteRecord] {
        repo.notes.filter { note in
            switch filter {
            case .all: break
            case .pinned: guard note.isPinned else { return false }
            case .today: guard note.dayKey == repo.today else { return false }
            }
            if let selectedTag, !note.tags.contains(selectedTag) { return false }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if query.isEmpty { return true }
            return note.title.lowercased().contains(query)
                || note.plainText.lowercased().contains(query)
                || note.tags.contains(where: { $0.contains(query) })
        }
    }

    private func exportMarkdown(_ note: NoteRecord) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(note.title.isEmpty ? "Hibi-Note" : note.title).md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        state.perform {
            let data = NoteExporter.markdown(title: note.title, plainText: note.plainText, tags: note.tags)
            try data.write(to: url, options: .atomic)
        }
    }

    private func exportPDF(_ note: NoteRecord) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "\(note.title.isEmpty ? "Hibi-Note" : note.title).pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        state.perform {
            guard let data = NoteExporter.pdf(title: note.title, rtfData: note.rtfData, plainText: note.plainText) else {
                throw HibiError("Could not generate PDF for this note.")
            }
            try data.write(to: url, options: .atomic)
        }
    }
}

private struct FlowTags: View {
    let tags: [String]
    let remove: (String) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(tags, id: \.self) { tag in
                HStack(spacing: 4) {
                    Text("#\(tag)").font(.caption)
                    Button { remove(tag) } label: {
                        Image(systemName: "xmark").font(.caption2)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Palette.canvas, in: Capsule())
                .overlay { Capsule().strokeBorder(Palette.border) }
            }
        }
    }
}
