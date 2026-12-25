import SwiftUI
import UIKit

extension View {
    /// Runs when the calendar day may have changed under an open screen: at midnight, on
    /// return to an app left open overnight, or after a change of time zone. A page that
    /// writes to "today" has to notice, or this morning's weight is saved on yesterday.
    func onNewDay(_ action: @escaping () async -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            Task { await action() }
        }
    }
}
