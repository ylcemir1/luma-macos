import Foundation

/// Cleans hard-wrapped line breaks and hyphenation artifacts commonly produced
/// when copying text from PDF documents.
enum TextCleaner {
    private static let sentenceEndingPunctuation: Set<Character> = [".", "!", "?", ":", ";", "…"]
    private static let bulletCharacters: Set<Character> = ["-", "•", "*", "–", "—"]

    /// Returns `true` if `raw` appears to contain hard-wrapped PDF line breaks
    /// or hyphenated word breaks across lines.
    static func looksLikeHardWrappedPDF(_ raw: String) -> Bool {
        let normalized = normalizeLineEndings(raw)
        guard normalized.contains("\n") else { return false }

        if hasHyphenatedLineBreak(normalized) {
            return true
        }

        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
        var nonPunctuatedWrapCount = 0

        for index in 0..<(lines.count - 1) {
            let current = lines[index].trimmingCharacters(in: .whitespaces)
            let next = lines[index + 1].trimmingCharacters(in: .whitespaces)
            guard !current.isEmpty, !next.isEmpty else { continue }
            guard let lastChar = current.last, !sentenceEndingPunctuation.contains(lastChar) else { continue }
            guard !isListItem(next) else { continue }

            if let firstChar = next.first, firstChar.isLetter, firstChar.isLowercase {
                return true
            }

            nonPunctuatedWrapCount += 1
            if nonPunctuatedWrapCount >= 2 {
                return true
            }
        }

        return false
    }

    /// Rejoins hyphenated words and wrapped lines while preserving paragraphs,
    /// list items, and colon-terminated headings.
    static func cleanPDFText(_ raw: String) -> String {
        let normalized = normalizeLineEndings(raw)
        let rawLines = normalized.split(separator: "\n", omittingEmptySubsequences: false)

        var paragraphs: [String] = []
        var currentParagraphLines: [Substring] = []

        func flushParagraph() {
            guard !currentParagraphLines.isEmpty else { return }
            let paragraphRaw = currentParagraphLines.joined(separator: "\n")
            currentParagraphLines.removeAll(keepingCapacity: true)
            let cleaned = cleanParagraph(paragraphRaw)
            if !cleaned.isEmpty {
                paragraphs.append(cleaned)
            }
        }

        for line in rawLines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flushParagraph()
            } else {
                currentParagraphLines.append(line)
            }
        }
        flushParagraph()

        return paragraphs.joined(separator: "\n\n")
    }

    /// Cleans `raw` only when `enabled` is `true` and the input looks like
    /// hard-wrapped PDF text.
    static func normalizeIfNeeded(_ raw: String, enabled: Bool) -> (text: String, wasCleaned: Bool) {
        guard enabled, looksLikeHardWrappedPDF(raw) else {
            return (raw, false)
        }
        let cleaned = cleanPDFText(raw)
        return (cleaned, cleaned != raw)
    }

    // MARK: - Private Helpers

    private static func normalizeLineEndings(_ text: String) -> String {
        guard text.contains("\r") else { return text }
        return text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private static func isHorizontalSpace(_ char: Character) -> Bool {
        char == " " || char == "\t"
    }

    private static func hyphenatedBreakContinuationIndex(
        in text: String,
        hyphenIndex: String.Index,
        previousChar: Character
    ) -> String.Index? {
        let ch = text[hyphenIndex]
        guard (ch == "-" || ch == "\u{00AD}"), previousChar.isLetter else {
            return nil
        }
        var scan = text.index(after: hyphenIndex)
        while scan < text.endIndex, isHorizontalSpace(text[scan]) {
            scan = text.index(after: scan)
        }
        guard scan < text.endIndex, text[scan] == "\n" else {
            return nil
        }
        scan = text.index(after: scan)
        while scan < text.endIndex, isHorizontalSpace(text[scan]) {
            scan = text.index(after: scan)
        }
        guard scan < text.endIndex, text[scan].isLetter, text[scan].isLowercase else {
            return nil
        }
        return scan
    }

    private static func hasHyphenatedLineBreak(_ text: String) -> Bool {
        guard text.contains("-") || text.contains("\u{00AD}") else {
            return false
        }
        var index = text.startIndex
        while index < text.endIndex {
            if index > text.startIndex {
                let prevChar = text[text.index(before: index)]
                if hyphenatedBreakContinuationIndex(in: text, hyphenIndex: index, previousChar: prevChar) != nil {
                    return true
                }
            }
            index = text.index(after: index)
        }
        return false
    }

    private static func joinHyphenatedLineBreaks(_ text: String) -> String {
        guard text.contains("\n"), text.contains("-") || text.contains("\u{00AD}") else {
            return text
        }
        var result = ""
        result.reserveCapacity(text.count)

        var index = text.startIndex
        while index < text.endIndex {
            if let lastKept = result.last,
               let continuation = hyphenatedBreakContinuationIndex(
                   in: text,
                   hyphenIndex: index,
                   previousChar: lastKept
               )
            {
                index = continuation
                continue
            }
            result.append(text[index])
            index = text.index(after: index)
        }
        return result
    }

    private static func cleanParagraph(_ paragraph: String) -> String {
        let dehyphenated = joinHyphenatedLineBreaks(paragraph)
        let lines = dehyphenated
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard let firstLine = lines.first else { return "" }
        var joined = firstLine
        for index in 1..<lines.count {
            let previous = lines[index - 1]
            let current = lines[index]
            let separator = (isListItem(current) || previous.hasSuffix(":")) ? "\n" : " "
            joined.append(separator)
            joined.append(current)
        }

        return collapseHorizontalSpaces(joined).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isListItem(_ trimmedLine: String) -> Bool {
        guard let first = trimmedLine.first else { return false }
        if bulletCharacters.contains(first) {
            let afterBullet = trimmedLine.index(after: trimmedLine.startIndex)
            if afterBullet < trimmedLine.endIndex, isHorizontalSpace(trimmedLine[afterBullet]) {
                return true
            }
        }

        var index = trimmedLine.startIndex
        var digitCount = 0
        while index < trimmedLine.endIndex, trimmedLine[index].isASCII, trimmedLine[index].isNumber {
            digitCount += 1
            index = trimmedLine.index(after: index)
        }
        if digitCount > 0, index < trimmedLine.endIndex {
            let delimiter = trimmedLine[index]
            if delimiter == "." || delimiter == ")" {
                let afterDelimiter = trimmedLine.index(after: index)
                if afterDelimiter < trimmedLine.endIndex, isHorizontalSpace(trimmedLine[afterDelimiter]) {
                    return true
                }
            }
        }

        return false
    }

    private static func collapseHorizontalSpaces(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var spaceRunCount = 0
        var firstSpaceChar: Character = " "

        for ch in text {
            if isHorizontalSpace(ch) {
                if spaceRunCount == 0 {
                    firstSpaceChar = ch
                }
                spaceRunCount += 1
            } else {
                if spaceRunCount > 0 {
                    result.append(spaceRunCount >= 2 ? " " : firstSpaceChar)
                    spaceRunCount = 0
                }
                result.append(ch)
            }
        }
        if spaceRunCount > 0 {
            result.append(spaceRunCount >= 2 ? " " : firstSpaceChar)
        }
        return result
    }
}
