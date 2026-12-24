import SwiftUI

extension Text {
    /// A sentence with its number set large: "11 weeks in a row" with a big 11. The sentence stays one
    /// catalog string, so plural forms and word order stay right in every language.
    init(emphasizing number: String, in sentence: String, numberFont: Font, textFont: Font) {
        var attributed = AttributedString(sentence)
        attributed.font = textFont
        if let range = attributed.range(of: number) {
            attributed[range].font = numberFont
        }
        self.init(attributed)
    }
}
