import SwiftUI
import UIKit

/// The bear, round.
struct SignalAvatar: View {
    var size: CGFloat
    var body: some View {
        Image("SatoIcon").resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle)
            .accessibilityHidden(true)
    }
}

/// Lets a page with its own back link keep the edge swipe back.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { viewControllers.count > 1 }
}
