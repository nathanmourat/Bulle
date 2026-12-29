import SwiftUI

// Petits éléments communs aux fenêtres d'énergie.

/// Nombre écrit à la française, lu avec une virgule ou un point : le pavé numérique donne l'un ou l'autre.
enum FrenchNumber {
    static func read(_ s: String) -> Double? { Double(fr: s.replacingOccurrences(of: "\u{2212}", with: "-")) }
    static func write(_ v: Double) -> String {
        v.formatted(.number.precision(.significantDigits(1...8)).grouping(.never).locale(Locale(identifier: "fr_FR"))).replacingOccurrences(
            of: "\u{2212}", with: "-")
    }
}

/// Un résultat : son nom, sa valeur, une précision.
struct FactTile: View {
    var name: String, value: String, note = ""
    var hue: Color?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tr(name)).font(.bulle(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.bulle(size: 18, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(
                hue ?? .primary)
            if !note.isEmpty { Text(note).font(.bulle(size: 10)).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).tile(12)
        .accessibilityElement(children: .combine)
    }
}

/// Champ chiffré avec son nom et son unité. La valeur suit la frappe ; hors des bornes, elle est ramenée dans les bornes.
struct NumberLine: View {
    private let name: String, unit: String, range: ClosedRange<Double>, help: String
    @Binding private var value: Double
    @StateObject private var text: Box<String>
    @FocusState private var typing: Bool

    init(name: String, value: Binding<Double>, unit: String = "", range: ClosedRange<Double> = 0...1e9, help: String = "") {
        (self.name, self.unit, self.range, self.help) = (name, unit, range, help)
        _value = value
        _text = StateObject(wrappedValue: Box(FrenchNumber.write(value.wrappedValue)))
    }
    private var typed: Double? { FrenchNumber.read(text.v).map { min(max($0, range.lowerBound), range.upperBound) } }
    /// Vrai si le texte dit déjà la valeur, aux chiffres affichés près.
    private var settled: Bool { typed.map { abs($0 - value) <= abs(value) * 1e-7 } ?? false }

    var body: some View {
        HStack(spacing: 6) {
            Text(tr(name)).font(.bulle(size: 12)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            TextField("", text: $text.v)
                .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 74).accessibilityLabel(tr(name)).focused($typing)
                .onChange(of: text.v) { if let v = typed, !settled { value = v } }
                .onChange(of: value) { if !settled { text.v = FrenchNumber.write(value) } }
                .onChange(of: typing) { if !typing { text.v = FrenchNumber.write(value) } }
                .onSubmit { text.v = FrenchNumber.write(value) }
            Text(tr(unit)).font(.bulle(size: 11)).foregroundStyle(.secondary).frame(width: 58, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
        }.help(tr(help.isEmpty ? name : help))
    }
}
