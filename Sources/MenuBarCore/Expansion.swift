import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public enum ExpansionLayout: String, CaseIterable, Sendable {
    case inline, bar, list
}

/// A single optional domain entry. Older versions and unknown layouts use Inline.
public struct ExpansionPreferences: Equatable, Sendable {
    private static let key = "Expansion"
    public var layout: ExpansionLayout = .inline
    public var closeOnBlur = true
    public var showTooltips = true
    public var showFilter = false

    public init() {}

    public init(defaults: UserDefaults) {
        guard let values = defaults.dictionary(forKey: Self.key),
              let name = values["layout"] as? String,
              let layout = ExpansionLayout(rawValue: name) else { return }
        self.layout = layout
        closeOnBlur = values["closeOnBlur"] as? Bool ?? true
        showTooltips = values["showTooltips"] as? Bool ?? true
        showFilter = values["showFilter"] as? Bool ?? false
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(["layout": layout.rawValue, "closeOnBlur": closeOnBlur,
                      "showTooltips": showTooltips, "showFilter": showFilter] as [String: Any],
                     forKey: Self.key)
    }
}

/// Indices always refer to the unfiltered snapshot. An app can own several items.
public struct ItemSelection: Sendable {
    private var names: [String]
    public private(set) var matches: [Int]
    public private(set) var selected: Int?

    public init(_ names: [String]) {
        self.names = names
        matches = Array(names.indices)
        selected = matches.first
    }

    public mutating func updateNames(_ names: [String], query: String) {
        self.names = names
        filter(query)
    }

    public mutating func filter(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        matches = names.indices.filter { query.isEmpty || names[$0].localizedStandardContains(query) }
        if let selected, matches.contains(selected) { return }
        selected = matches.first
    }

    public mutating func move(up: Bool) {
        guard let selected, let row = matches.firstIndex(of: selected) else { return }
        let next = row + (up ? -1 : 1)
        if matches.indices.contains(next) { self.selected = matches[next] }
    }
}

public enum PanelPlacement {
    public static let margin: CGFloat = 6
    public static let inset: CGFloat = 8
    public static let radius: CGFloat = 20
    public static let innerRadius = radius - inset
    public static let rowHeight: CGFloat = 30
    public static let filterHeight: CGFloat = 30 + inset

    public static func listSize(matches: Int, showFilter: Bool) -> CGSize {
        // The no-results label takes the place of a single row.
        let rows = CGFloat(max(1, min(10, matches)))
        return CGSize(width: 276, height: 2 * inset + (showFilter ? filterHeight : 0) + rows * rowHeight)
    }

    /// AppKit coordinates. The menu bar can auto-hide and the display can have
    /// a negative origin. Keep the entire panel below both the notch and the bar.
    public static func frame(size: CGSize, visible: CGRect, anchor: CGPoint) -> CGRect {
        let width = min(size.width, visible.width)
        let height = min(size.height, visible.height)
        return CGRect(x: min(max(visible.minX, anchor.x - width), visible.maxX - width),
                      y: max(visible.minY, min(visible.maxY, anchor.y) - height),
                      width: width, height: height)
    }
}
