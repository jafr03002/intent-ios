import IntentCore
import SwiftUI

extension View {
    /// Applies an `InputRule` to a text field's binding as the user types or
    /// pastes (SEC-4): the field never holds text the API would reject outright.
    func inputRule(_ text: Binding<String>, _ rule: InputRule) -> some View {
        onChange(of: text.wrappedValue, initial: true) { _, value in
            let cleaned = rule.clean(value)
            if cleaned != value { text.wrappedValue = cleaned }
        }
    }
}
