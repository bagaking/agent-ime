import Foundation

struct CompositionState {
    private(set) var text = ""
    private(set) var cursorOffset = 0

    var hasText: Bool {
        text.isEmpty == false
    }

    var cursorUTF16Offset: Int {
        let cursor = stringIndex(at: cursorOffset)
        return text[..<cursor].utf16.count
    }

    mutating func reset() {
        text = ""
        cursorOffset = 0
    }

    mutating func insert(_ value: String) {
        guard value.isEmpty == false else {
            return
        }

        let cursor = stringIndex(at: cursorOffset)
        text.insert(contentsOf: value, at: cursor)
        cursorOffset = clampedOffset(cursorOffset + value.count)
    }

    mutating func deleteBackward() -> Bool {
        guard cursorOffset > 0 else {
            return false
        }

        let end = stringIndex(at: cursorOffset)
        let start = text.index(before: end)
        text.removeSubrange(start..<end)
        cursorOffset = clampedOffset(cursorOffset - 1)
        return true
    }

    mutating func deleteForward() -> Bool {
        guard cursorOffset < text.count else {
            return false
        }

        let start = stringIndex(at: cursorOffset)
        let end = text.index(after: start)
        text.removeSubrange(start..<end)
        cursorOffset = clampedOffset(cursorOffset)
        return true
    }

    mutating func moveCursor(delta: Int) -> Bool {
        let next = clampedOffset(cursorOffset + delta)
        guard next != cursorOffset else {
            return false
        }

        cursorOffset = next
        return true
    }

    private func stringIndex(at offset: Int) -> String.Index {
        text.index(text.startIndex, offsetBy: clampedOffset(offset))
    }

    private func clampedOffset(_ offset: Int) -> Int {
        min(max(offset, 0), text.count)
    }
}
