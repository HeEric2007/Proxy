import Foundation

/// Finds acronyms and product names in the setup so the speech model expects to hear them.
public enum Vocabulary {
    public static func terms(in setup: InterviewSetup, limit: Int = 100) -> [String] {
        let text = ([setup.role] + setup.questions + [setup.jobListing, setup.resume]).joined(separator: " ")
        var seen = Set<String>()
        var terms: [String] = []
        for word in text.components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "+#&")).inverted) {
            // A capital after the first letter marks words like WACC, EBITDA and PyTorch.
            guard word.count >= 2, word.count <= 20, word.dropFirst().contains(where: \.isUppercase),
                  seen.insert(word).inserted else { continue }
            terms.append(word)
            if terms.count == limit { break }
        }
        return terms
    }
}
