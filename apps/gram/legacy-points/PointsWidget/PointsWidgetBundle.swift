import WidgetKit
import SwiftUI

@main
struct PointsWidgetBundle: WidgetBundle {
    var body: some Widget {
        SmallPointsWidget()
        MediumPointsWidget()
        CircularLockScreenWidget()
        RectangularLockScreenWidget()
        InlineLockScreenWidget()
    }
}
