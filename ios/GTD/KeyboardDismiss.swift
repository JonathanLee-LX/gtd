import SwiftUI
import UIKit

enum Keyboard {
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

extension View {
    /// 键盘上保留「完成」，拖动列表或点输入框以外的空白处也可以收起。
    func dismissesKeyboard() -> some View {
        scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { Keyboard.dismiss() }
                }
            }
            .background(KeyboardDismissHost())
    }
}

private struct KeyboardDismissHost: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async {
            guard let window = uiView.window else { return }
            KeyboardDismissTap.shared.install(on: window)
        }
    }
}

@MainActor
private final class KeyboardDismissTap: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismissTap()
    private weak var window: UIWindow?
    private var keyboardVisible = false
    private var observingKeyboard = false

    func install(on window: UIWindow) {
        observeKeyboardIfNeeded()
        guard self.window !== window else { return }
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        window.addGestureRecognizer(tap)
        self.window = window
    }

    @objc private func handleTap() {
        // 键盘收起时再 resign，会打断按钮和系统选择器的点击。
        guard keyboardVisible else { return }
        Keyboard.dismiss()
    }

    @objc private func keyboardWillShow() {
        keyboardVisible = true
    }

    @objc private func keyboardWillHide() {
        keyboardVisible = false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let current = view {
            if current is UIControl || current is UITextField || current is UITextView { return false }
            let name = String(describing: type(of: current))
            if name.contains("TextField")
                || name.contains("TextEditor")
                || name.contains("TextInput")
                || name.contains("Button")
                || name.contains("Picker")
                || name.contains("Menu")
                || name.contains("Switch")
                || name.contains("Toggle")
                || name.contains("Slider") {
                return false
            }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    private func observeKeyboardIfNeeded() {
        guard !observingKeyboard else { return }
        observingKeyboard = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillShow),
            name: UIResponder.keyboardWillShowNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillHide),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
    }
}
