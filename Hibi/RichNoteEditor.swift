import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class RichTextController {
    weak var textView: NSTextView?
    var typewriterMode = false {
        didSet { applyTypewriterDimming() }
    }

    func toggleBold() { toggleTrait(.boldFontMask) }
    func toggleItalic() { toggleTrait(.italicFontMask) }

    func toggleUnderline() {
        guard let tv = textView else { return }
        let range = tv.selectedRange()
        let attrs = currentAttributes(in: tv, range: range)
        let isOn = (attrs[.underlineStyle] as? Int ?? 0) != 0
        applyAttribute(.underlineStyle, value: isOn ? 0 : NSUnderlineStyle.single.rawValue, to: tv, range: range)
    }

    func toggleStrikethrough() {
        guard let tv = textView else { return }
        let range = tv.selectedRange()
        let attrs = currentAttributes(in: tv, range: range)
        let isOn = (attrs[.strikethroughStyle] as? Int ?? 0) != 0
        applyAttribute(.strikethroughStyle, value: isOn ? 0 : NSUnderlineStyle.single.rawValue, to: tv, range: range)
    }

    func applyHeading(level: Int) {
        guard let tv = textView else { return }
        let storage = tv.textStorage
        let lineRange = (tv.string as NSString).lineRange(for: tv.selectedRange())
        let font: NSFont = switch level {
        case 1: NSFont.systemFont(ofSize: 24, weight: .semibold)
        case 2: NSFont.systemFont(ofSize: 19, weight: .semibold)
        default: NSFont.systemFont(ofSize: 15, weight: .regular)
        }
        if lineRange.length > 0, let storage {
            storage.addAttribute(.font, value: font, range: lineRange)
            tv.didChangeText()
        } else {
            tv.typingAttributes[.font] = font
        }
    }

    func applyQuote() {
        guard let tv = textView else { return }
        let range = tv.selectedRange()
        let ns = tv.string as NSString
        let lineRange = ns.lineRange(for: range)
        let lineText = ns.substring(with: lineRange)
        if !lineText.hasPrefix("❝ ") {
            tv.insertText("❝ ", replacementRange: NSRange(location: lineRange.location, length: 0))
        }
        let updatedRange = ns.lineRange(for: NSRange(location: lineRange.location, length: 0))
        let italic = NSFontManager.shared.convert(NSFont.systemFont(ofSize: 15), toHaveTrait: .italicFontMask)
        tv.textStorage?.addAttributes([
            .font: italic,
            .foregroundColor: NSColor(Palette.secondary)
        ], range: updatedRange)
        tv.didChangeText()
    }

    func applyInlineCode() {
        guard let tv = textView else { return }
        let range = tv.selectedRange()
        let mono = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
        applyAttribute(.font, value: mono, to: tv, range: range)
        applyAttribute(.backgroundColor, value: NSColor(Palette.border).withAlphaComponent(0.5), to: tv, range: range)
    }

    func toggleHighlight(matcha: Bool = true) {
        guard let tv = textView else { return }
        let range = tv.selectedRange()
        let attrs = currentAttributes(in: tv, range: range)
        let hasBg = attrs[.backgroundColor] != nil
        if hasBg {
            if range.length > 0 {
                tv.textStorage?.removeAttribute(.backgroundColor, range: range)
                tv.didChangeText()
            } else {
                tv.typingAttributes.removeValue(forKey: .backgroundColor)
            }
        } else {
            let color = matcha
                ? NSColor(Palette.accent).withAlphaComponent(0.28)
                : NSColor(Palette.habit("ochre")).withAlphaComponent(0.28)
            applyAttribute(.backgroundColor, value: color, to: tv, range: range)
        }
    }

    func toggleBulletList() {
        insertLinePrefix("• ")
    }

    func toggleNumberedList() {
        insertLinePrefix("1. ")
    }

    func insertChecklistItem() {
        insertLinePrefix("☐ ")
    }

    func pasteFromClipboard() {
        textView?.paste(nil)
    }

    func pasteMatchingStyle() {
        textView?.pasteAsPlainText(nil)
    }

    func insertText(_ string: String) {
        guard let tv = textView else { return }
        tv.insertText(string, replacementRange: tv.selectedRange())
    }

    func applyTypewriterDimming() {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let fullRange = NSRange(location: 0, length: storage.length)
        guard fullRange.length > 0 else { return }
        let normalColor = NSColor(Palette.ink)
        if !typewriterMode {
            storage.addAttribute(.foregroundColor, value: normalColor, range: fullRange)
            return
        }
        let activeParagraph = (tv.string as NSString).paragraphRange(for: tv.selectedRange())
        storage.addAttribute(.foregroundColor, value: normalColor.withAlphaComponent(0.32), range: fullRange)
        storage.addAttribute(.foregroundColor, value: normalColor, range: activeParagraph)
    }

    private func insertLinePrefix(_ prefix: String) {
        guard let tv = textView else { return }
        let ns = tv.string as NSString
        let lineRange = ns.lineRange(for: tv.selectedRange())
        let line = ns.substring(with: lineRange)
        if line.hasPrefix(prefix) {
            tv.insertText("", replacementRange: NSRange(location: lineRange.location, length: prefix.count))
        } else {
            tv.insertText(prefix, replacementRange: NSRange(location: lineRange.location, length: 0))
        }
    }

    private func toggleTrait(_ trait: NSFontTraitMask) {
        guard let tv = textView else { return }
        let range = tv.selectedRange()
        let attrs = currentAttributes(in: tv, range: range)
        let currentFont = (attrs[.font] as? NSFont) ?? NSFont.systemFont(ofSize: 15)
        let manager = NSFontManager.shared
        let hasTrait = manager.traits(of: currentFont).contains(trait)
        let nextFont = hasTrait
            ? manager.convert(currentFont, toNotHaveTrait: trait)
            : manager.convert(currentFont, toHaveTrait: trait)
        applyAttribute(.font, value: nextFont, to: tv, range: range)
    }

    private func currentAttributes(in tv: NSTextView, range: NSRange) -> [NSAttributedString.Key: Any] {
        guard range.length > 0, let storage = tv.textStorage, range.location < storage.length else {
            return tv.typingAttributes
        }
        return storage.attributes(at: range.location, effectiveRange: nil)
    }

    private func applyAttribute(_ key: NSAttributedString.Key, value: Any, to tv: NSTextView, range: NSRange) {
        if range.length > 0, let storage = tv.textStorage {
            storage.addAttribute(key, value: value, range: range)
            tv.didChangeText()
        } else {
            tv.typingAttributes[key] = value
        }
    }
}

struct RichNoteEditor: NSViewRepresentable {
    let noteID: UUID
    @Binding var rtfData: Data
    @Binding var plainText: String
    let controller: RichTextController

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = NSTextView()
        textView.isRichText = true
        textView.importsGraphics = true
        textView.allowsImageEditing = true
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = true
        textView.isAutomaticDashSubstitutionEnabled = true
        textView.isAutomaticLinkDetectionEnabled = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 24, height: 20)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.4
        paragraph.paragraphSpacing = 6
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [
            .font: NSFont.systemFont(ofSize: 15),
            .foregroundColor: NSColor.textColor,
            .paragraphStyle: paragraph
        ]

        textView.delegate = context.coordinator
        scrollView.documentView = textView

        context.coordinator.loadedNoteID = noteID
        loadContent(into: textView)
        controller.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        controller.textView = textView
        if context.coordinator.loadedNoteID != noteID {
            context.coordinator.loadedNoteID = noteID
            context.coordinator.isProgrammaticUpdate = true
            loadContent(into: textView)
            context.coordinator.isProgrammaticUpdate = false
        }
    }

    private func loadContent(into textView: NSTextView) {
        if !rtfData.isEmpty,
           let attr = try? NSAttributedString(data: rtfData, options: [:], documentAttributes: nil) {
            let mutable = NSMutableAttributedString(attributedString: attr)
            let full = NSRange(location: 0, length: mutable.length)
            // Keep semantic textColor so Light/Dark switches never leave invisible text.
            mutable.addAttribute(.foregroundColor, value: NSColor.textColor, range: full)
            textView.textStorage?.setAttributedString(mutable)
        } else {
            let attr = NSAttributedString(
                string: plainText,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 15),
                    .foregroundColor: NSColor.textColor
                ]
            )
            textView.textStorage?.setAttributedString(attr)
        }
        controller.applyTypewriterDimming()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichNoteEditor
        var loadedNoteID: UUID?
        var isProgrammaticUpdate = false

        init(parent: RichNoteEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView = notification.object as? NSTextView else { return }
            let storage = textView.attributedString()
            parent.plainText = textView.string
            if let data = try? storage.data(
                from: NSRange(location: 0, length: storage.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd]
            ) {
                parent.rtfData = data
            }
            if parent.controller.typewriterMode {
                parent.controller.applyTypewriterDimming()
            }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            if parent.controller.typewriterMode {
                parent.controller.applyTypewriterDimming()
            }
        }
    }
}

enum NoteExporter {
    static func markdown(title: String, plainText: String, tags: [String]) -> Data {
        var lines: [String] = []
        lines.append("# \(title.isEmpty ? "Untitled Note" : title)")
        if !tags.isEmpty {
            lines.append("")
            lines.append("Tags: " + tags.map { "#\($0)" }.joined(separator: " "))
        }
        lines.append("")
        lines.append(plainText)
        return Data(lines.joined(separator: "\n").utf8)
    }

    @MainActor
    static func pdf(title: String, rtfData: Data, plainText: String) -> Data? {
        let attr: NSAttributedString
        if !rtfData.isEmpty,
           let loaded = try? NSAttributedString(data: rtfData, options: [:], documentAttributes: nil) {
            attr = loaded
        } else {
            attr = NSAttributedString(string: plainText, attributes: [.font: NSFont.systemFont(ofSize: 14)])
        }

        let header = NSAttributedString(
            string: "\(title.isEmpty ? "Untitled Note" : title)\n\n",
            attributes: [.font: NSFont.systemFont(ofSize: 22, weight: .semibold)]
        )
        let combined = NSMutableAttributedString(attributedString: header)
        combined.append(attr)

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 520, height: 700))
        textView.isVerticallyResizable = true
        textView.textStorage?.setAttributedString(combined)
        textView.sizeToFit()
        return textView.dataWithPDF(inside: textView.bounds)
    }
}
