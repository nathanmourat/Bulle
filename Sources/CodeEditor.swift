import AppKit
import SwiftUI

/// Zone de saisie pour du code : macOS n'y change ni les guillemets, ni les tirets, ni l'orthographe.
/// TextEditor remplace "a" par « a », ce qui casse un JSON ou une expression régulière.
struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    let label: String

    final class Watch: NSObject, NSTextViewDelegate {
        var put: (String) -> Void = { _ in }
        func textDidChange(_ n: Notification) { if let t = n.object as? NSTextView { put(t.string) } }
    }
    func makeCoordinator() -> Watch { Watch() }
    func makeNSView(context: Context) -> NSScrollView {
        let s = NSTextView.scrollableTextView()
        s.drawsBackground = false
        s.borderType = .noBorder
        guard let t = s.documentView as? NSTextView else { return s }
        t.delegate = context.coordinator
        t.drawsBackground = false
        t.isRichText = false
        t.allowsUndo = true
        t.isAutomaticQuoteSubstitutionEnabled = false
        t.isAutomaticDashSubstitutionEnabled = false
        t.isAutomaticTextReplacementEnabled = false
        t.isAutomaticSpellingCorrectionEnabled = false
        t.isAutomaticLinkDetectionEnabled = false
        t.isAutomaticDataDetectionEnabled = false
        t.isContinuousSpellCheckingEnabled = false
        t.isGrammarCheckingEnabled = false
        t.smartInsertDeleteEnabled = false
        t.setAccessibilityLabel(label)
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        context.coordinator.put = { text = $0 }
        guard let t = s.documentView as? NSTextView else { return }
        t.font = .monospacedSystemFont(ofSize: 12 * Access.scale, weight: .regular)
        t.textColor = Look.light ? .black : .white
        t.insertionPointColor = t.textColor ?? .white
        if t.string != text { t.string = text }
    }
}
