import WidgetKit
import SwiftUI

/// The watchOS complication extension entry point: every NOOP complication the watch face can place, and
/// the Smart Stack card. The watch app lives in a separate target; this extension only draws the face.
@main
struct NOOPWatchComplicationBundle: WidgetBundle {
    var body: some Widget {
        NOOPChargeComplication()
        NOOPGoalComplication()
        NOOPRestComplication()
        NOOPEffortComplication()
        NOOPHRVComplication()
        NOOPWaterComplication()
        NOOPNextSessionComplication()
        NOOPStressComplication()
        NOOPHeartRateComplication()
        NOOPMetricComplication()
        NOOPLauncherComplication()
        NOOPSmartStackWidget()
        #if os(watchOS)
        if #available(watchOS 26.0, *) {
            NOOPWorkoutControl()
            NOOPBreatheControl()
            NOOPLogControl()
        }
        #endif
    }
}
