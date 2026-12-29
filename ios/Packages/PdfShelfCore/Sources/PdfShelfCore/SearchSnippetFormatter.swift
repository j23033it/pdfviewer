import Foundation

public enum SearchSnippetFormatter {
    public static func hits(_ text: String, query: String, page: Int, context: Int = 32, limit: Int = 1000) -> [SearchHit] {
        // Preserve original UTF-16 offsets for PDFPage.selection(for:).
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        func clean(_ part: Substring) -> String {
            part.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        }
        var result = [SearchHit]()
        var joined = ""
        var offsets = [Int]()
        var offset = 0
        for character in text {
            let length = character.utf16.count
            if !character.isNewline {
                joined.append(character)
                offsets.append(contentsOf: offset..<(offset + length))
            }
            offset += length
        }
        var start = joined.startIndex
        while start < joined.endIndex, !Task.isCancelled, result.count < limit,
              let found = joined.range(of: term, options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                                       range: start..<joined.endIndex, locale: .current),
              found.upperBound > start {
            start = found.upperBound
            let span = NSRange(found, in: joined)
            guard span.length > 0 else { continue }
            let first = offsets[span.location]
            let original = NSRange(location: first, length: offsets[NSMaxRange(span) - 1] + 1 - first)
            guard let range = Range(original, in: text) else { continue }
            result.append(SearchHit(pageIndex: page, range: original,
                before: clean(text[..<range.lowerBound].suffix(max(0, context))),
                match: String(joined[found]), after: clean(text[range.upperBound...].prefix(max(0, context)))))
        }
        return result
    }
}
