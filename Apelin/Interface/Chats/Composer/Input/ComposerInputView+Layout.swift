// Lakr233's Inhouse Code, from FlowDown.
// I CAN DO WHAT THE FUCK I WANT.

import UIKit

extension ComposerInputView {
    func textLayoutHeight(_ input: CGFloat) -> CGFloat {
        var finalHeight = input
        finalHeight = max(font.lineHeight, finalHeight)
        finalHeight = min(finalHeight, maxTextEditorHeight)
        return ceil(finalHeight)
    }

    func switchToRequiredStatus() {
        assert(Thread.isMainThread)
        // avoid flickering animation if set twice
        NSObject.cancelPreviousPerformRequests(
            withTarget: self,
            selector: #selector(switchToRequiredStatusEx),
            object: nil,
        )
        perform(#selector(switchToRequiredStatusEx), with: nil, afterDelay: 0.1)
    }

    @objc private func switchToRequiredStatusEx() {
        doWithAnimation { [self] in
            cameraButton.transform = .identity
            moreButton.transform = .identity
            sendButton.transform = .identity
            // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)
            // A box with a step to undo or redo keeps the editing layout, so
            // the two icons stay reachable even once the text is empty again.
            let hasHistory = canUndo || canRedo
            if textView.isFirstResponder {
                if textView.text.isEmpty, !hasAttachments, !hasHistory {
                    layoutStatus = .preFocusText
                } else {
                    layoutStatus = .editingText
                }
            } else {
                if textView.text.isEmpty, !hasAttachments, !hasHistory {
                    layoutStatus = .standard
                } else {
                    layoutStatus = .editingText
                }
            }
        }
    }

    func layoutAsEditingText() {
        // textField | undo redo | sendButton
        sendButton.frame = CGRect(
            x: bounds.width - inset.right - iconSize.width,
            y: bounds.height - iconSize.height - inset.bottom,
            width: iconSize.width,
            height: iconSize.height,
        )
        sendButton.alpha = 1
        moreButton.frame = CGRect(
            x: bounds.width - inset.right - iconSize.width,
            y: bounds.height - iconSize.height - inset.bottom,
            width: iconSize.width,
            height: iconSize.height,
        )
        defer { moreButton.transform = CGAffineTransform(scaleX: 0.5, y: 0.5) }
        moreButton.alpha = 0

        // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)
        let textTrailing = layoutHistoryButtons(sendX: sendButton.frame.minX)
        let textLayoutHeight = textLayoutHeight(textHeight.value)
        textView.frame = CGRect(
            x: inset.left,
            y: (bounds.height - textLayoutHeight) / 2,
            width: textTrailing - inset.left - iconSpacing,
            height: textLayoutHeight,
        )
        placeholderLabel.frame = textView.frame

        // invisible element
        cameraButton.frame = CGRect(
            x: 0 - inset.left - iconSize.width,
            y: inset.top,
            width: iconSize.width,
            height: iconSize.height,
        )
        cameraButton.alpha = 0
    }

    func layoutAsPreEditingText() {
        defer { cameraButton.transform = CGAffineTransform(scaleX: 0.5, y: 0.5) }
        defer { sendButton.transform = CGAffineTransform(scaleX: 0.5, y: 0.5) }
        // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)
        hideHistoryButtons()

        // invisible elements
        cameraButton.frame = CGRect(
            x: 0 - inset.left - iconSize.width,
            y: inset.top,
            width: iconSize.width,
            height: iconSize.height,
        )
        cameraButton.alpha = 0

        moreButton.frame = CGRect(
            x: bounds.width - inset.right - iconSize.width,
            y: inset.top,
            width: iconSize.width,
            height: iconSize.height,
        )
        moreButton.alpha = 1
        // reset textField width to fill the space
        let textLayoutHeight = textLayoutHeight(textHeight.value)
        textView.frame = CGRect(
            x: inset.left,
            y: (bounds.height - textLayoutHeight) / 2,
            width: moreButton.frame.minX - inset.left - iconSpacing,
            height: textLayoutHeight,
        )
        textView.alpha = 1
        placeholderLabel.frame = textView.frame

        // invisible element
        sendButton.frame = CGRect(
            x: bounds.width + iconSpacing + inset.right,
            y: bounds.height - iconSize.height - inset.bottom,
            width: iconSize.width,
            height: iconSize.height,
        )
        sendButton.alpha = 0
    }

    func layoutAsStandard() {
        defer { sendButton.transform = CGAffineTransform(scaleX: 0.5, y: 0.5) }
        // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)
        hideHistoryButtons()

        // captureButton | textField | moreButton
        cameraButton.frame = CGRect(
            x: inset.left,
            y: inset.top,
            width: iconSize.width,
            height: iconSize.height,
        )
        cameraButton.alpha = 1
        moreButton.frame = CGRect(
            x: bounds.width - inset.right - iconSize.width,
            y: inset.top,
            width: iconSize.width,
            height: iconSize.height,
        )
        moreButton.alpha = 1
        moreButton.transform = .identity
        // reset textField width to fill the space
        let textLayoutHeight = textLayoutHeight(textHeight.value)
        textView.frame = CGRect(
            x: cameraButton.frame.maxX + iconSpacing,
            y: (bounds.height - textLayoutHeight) / 2,
            width: moreButton.frame.minX - cameraButton.frame.maxX - iconSpacing * 2,
            height: textLayoutHeight,
        )
        textView.alpha = 1
        placeholderLabel.frame = textView.frame

        // invisible element
        sendButton.frame = CGRect(
            x: bounds.width + inset.right,
            y: inset.top,
            width: iconSize.width,
            height: iconSize.height,
        )
        sendButton.alpha = 0
    }

    // FORK-PERSONALISATION: hoàn tác/làm lại ô soạn tin (owner, 2026-12-10)

    /// Undo and redo, sitting between the text and Send, each shown only
    /// while it can do something. Answers the x the text may run to.
    func layoutHistoryButtons(sendX: CGFloat) -> CGFloat {
        let y = bounds.height - iconSize.height - inset.bottom
        var trailing = placeHistoryIcon(redoButton, before: sendX, shown: canRedo, y: y)
        trailing = placeHistoryIcon(undoButton, before: trailing, shown: canUndo, y: y)
        return trailing
    }

    /// Keeps the two icons out of the way in the layouts that have no room
    /// for them — the ones a box with nothing to undo or redo sits in.
    func hideHistoryButtons() {
        let y = inset.top
        for button in [undoButton, redoButton] {
            hideHistoryIcon(button, y: y)
        }
    }

    private func placeHistoryIcon(_ button: ComposerIconButton, before x: CGFloat, shown: Bool, y: CGFloat) -> CGFloat {
        guard shown else {
            hideHistoryIcon(button, y: y)
            return x
        }
        let frame = CGRect(
            x: x - iconSpacing - iconSize.width,
            y: y,
            width: iconSize.width,
            height: iconSize.height,
        )
        button.transform = .identity
        button.frame = frame
        button.alpha = 1
        button.isAccessibilityElement = true
        return frame.minX
    }

    private func hideHistoryIcon(_ button: ComposerIconButton, y: CGFloat) {
        button.alpha = 0
        button.isAccessibilityElement = false
        button.frame = CGRect(
            x: bounds.width + iconSpacing,
            y: y,
            width: iconSize.width,
            height: iconSize.height,
        )
    }
}
