import SwiftUI
import UIKit

extension View {
    /// Tapping a field with a number in it picks the whole number, so typing replaces it instead of adding digits to it.
    /// Once per window's root covers its sheets too: UIKit announces every field that starts editing.
    func selectsNumbers() -> some View {
        onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard let field = note.object as? UITextField, field.keyboardType == .decimalPad || field.keyboardType == .numberPad,
                  field.textContentType != .oneTimeCode, field.text?.isEmpty == false else { return }
            // After the tap has put the caret where the finger was.
            DispatchQueue.main.async { field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument) }
        }
    }
}
