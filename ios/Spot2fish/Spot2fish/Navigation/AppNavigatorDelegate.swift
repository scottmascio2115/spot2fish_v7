import HotwireNative
import UIKit

/// Shared navigator delegate for every tab.
///
/// Hotwire already presents a full-screen error view with a Retry button on a
/// failed visit; this reuses that machinery but rewrites the raw, developer-
/// facing text ("A network error occurred.") into angler-friendly copy for the
/// common offline/timeout cases. App Review exercises airplane mode, so this is
/// often the first screen a reviewer sees on a flaky network.
final class AppNavigatorDelegate: NavigatorDelegate {
    func visitableDidFailRequest(_ visitable: Visitable, error: Error, retryHandler: RetryBlock?) {
        guard let presenter = visitable as? ErrorPresenter else { return }
        presenter.presentError(FriendlyLoadError(underlying: error), retryHandler: retryHandler)
    }
}

/// Swaps Hotwire's `TurboError` copy for friendlier wording on the network
/// cases; every other error keeps its original localized description.
private struct FriendlyLoadError: LocalizedError {
    let underlying: Error

    var errorDescription: String? {
        if let turbo = underlying as? TurboError {
            switch turbo {
            case .networkFailure, .timeoutFailure:
                return "You're offline. Check your connection and tap Retry."
            default:
                break
            }
        }
        return underlying.localizedDescription
    }
}
