import SwiftUI
import WidgetKit

// Rezo's widgets, in the order the gallery shows them.
@main
struct RezoWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        TrendingWidget()
        LyricWidget()
        NewReleaseWidget()
        JumpBackInWidget()
        ShuffleLikedWidget()
    }
}
