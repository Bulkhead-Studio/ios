import Foundation
import WidgetKit

/// WidgetKit timeline entry wrapping a GramWidgetSnapshot loaded from GramSharedStore.
struct GramEntry: TimelineEntry {
    let date: Date
    let snapshot: GramWidgetSnapshot
}
