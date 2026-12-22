import Foundation

/// The order of the app's tabs (iPhone and iPad) or sidebar sections (Mac), as the person
/// arranged them. Saved on this device only, as the tabs' raw values joined by commas.
enum TabOrder {
    /// UserDefaults keys. Each device keeps its own order.
    static let iOSKey = "tabOrder"
    static let macKey = "macSidebarOrder"

    /// The saved order. Tabs the saved order doesn't know (added in a later version) come
    /// after the saved ones, in their usual order; saved names that are no longer tabs are
    /// skipped. An empty string, or screenshot mode, gives the usual order.
    static func ordered<T>(_ stored: String, as type: T.Type = T.self) -> [T]
    where T: CaseIterable & RawRepresentable, T.RawValue == String, T: Equatable {
        let all = Array(T.allCases)
        guard !stored.isEmpty, !ScreenshotMode.isActive else { return all }
        var result: [T] = []
        for name in stored.split(separator: ",") {
            if let item = T(rawValue: String(name)), !result.contains(item) { result.append(item) }
        }
        result += all.filter { !result.contains($0) }
        return result
    }

    static func encode<T>(_ items: [T]) -> String where T: RawRepresentable, T.RawValue == String {
        items.map(\.rawValue).joined(separator: ",")
    }

    /// Moves tabs within the ones on screen (`visible`, in their current order), the way
    /// List's onMove reports it, and gives back the whole order. Tabs that aren't on screen
    /// (a feature that's off) keep their places, so they come back where they were.
    static func move<T: Equatable>(_ order: [T], visible: [T], fromOffsets source: IndexSet, toOffset destination: Int) -> [T] {
        var moved = visible
        moved.moveItems(fromOffsets: source, toOffset: destination)
        var next = moved.makeIterator()
        return order.map { visible.contains($0) ? (next.next() ?? $0) : $0 }
    }
}

private extension Array {
    // Same as SwiftUI's MutableCollection.move, without SwiftUI, so this file builds in
    // every target that includes Shared.
    mutating func moveItems(fromOffsets source: IndexSet, toOffset destination: Int) {
        let items = source.map { self[$0] }
        let before = source.filter { $0 < destination }.count
        for index in source.reversed() { remove(at: index) }
        insert(contentsOf: items, at: Swift.max(0, Swift.min(count, destination - before)))
    }
}
