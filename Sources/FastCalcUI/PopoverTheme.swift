//
// Centralizes light and dark appearance colors for popovers.
//

import AppKit

enum PopoverThemeKind {
    case standard
    case functions
}

@MainActor
final class AppearanceAwarePopoverView: NSView {
    var onAppearanceChanged: (() -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChanged?()
    }
}

struct PopoverThemePalette {
    let contentBackground: NSColor
    let titleText: NSColor
    let bodyText: NSColor
    let secondaryText: NSColor
    let selectionFill: NSColor
    let buttonFill: NSColor
    let buttonBorder: NSColor
    let selectionBorder: NSColor
    let buttonText: NSColor
    let selectionText: NSColor
}

@MainActor
enum PopoverTheme {
    static func palette(for appearance: NSAppearance, kind: PopoverThemeKind) -> PopoverThemePalette {
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        switch kind {
        case .standard:
            if isDark {
                return PopoverThemePalette(
                    contentBackground: NSColor(calibratedRed: 80.0 / 255.0, green: 75.0 / 255.0, blue: 51.0 / 255.0, alpha: 1.0),
                    titleText: NSColor(calibratedWhite: 0.90, alpha: 1.0),
                    bodyText: NSColor(calibratedWhite: 0.92, alpha: 1.0),
                    secondaryText: NSColor(calibratedWhite: 0.88, alpha: 1.0),
                    selectionFill: NSColor(calibratedRed: 0.44, green: 0.39, blue: 0.25, alpha: 0.36),
                    buttonFill: NSColor(calibratedRed: 0.25, green: 0.24, blue: 0.22, alpha: 0.92),
                    buttonBorder: NSColor(calibratedRed: 0.40, green: 0.37, blue: 0.29, alpha: 0.70),
                    selectionBorder: NSColor(calibratedRed: 0.84, green: 0.74, blue: 0.44, alpha: 0.98),
                    buttonText: NSColor(calibratedWhite: 0.88, alpha: 1.0),
                    selectionText: NSColor(calibratedRed: 0.98, green: 0.92, blue: 0.72, alpha: 1.0)
                )
            }

            return PopoverThemePalette(
                contentBackground: NSColor(calibratedRed: 0.99, green: 0.98, blue: 0.94, alpha: 1.0),
                titleText: NSColor(calibratedRed: 0.25, green: 0.24, blue: 0.20, alpha: 1.0),
                bodyText: NSColor(calibratedRed: 0.27, green: 0.25, blue: 0.19, alpha: 1.0),
                secondaryText: NSColor(calibratedRed: 0.33, green: 0.31, blue: 0.25, alpha: 1.0),
                selectionFill: NSColor(calibratedRed: 0.78, green: 0.70, blue: 0.42, alpha: 0.34),
                buttonFill: NSColor(calibratedRed: 0.96, green: 0.94, blue: 0.88, alpha: 0.95),
                buttonBorder: NSColor(calibratedRed: 0.77, green: 0.70, blue: 0.52, alpha: 0.90),
                selectionBorder: NSColor(calibratedRed: 0.63, green: 0.51, blue: 0.18, alpha: 0.98),
                buttonText: NSColor(calibratedRed: 0.27, green: 0.25, blue: 0.19, alpha: 1.0),
                selectionText: NSColor(calibratedRed: 0.42, green: 0.31, blue: 0.07, alpha: 1.0)
            )

        case .functions:
            if isDark {
                return PopoverThemePalette(
                    contentBackground: NSColor(calibratedRed: 0.21, green: 0.20, blue: 0.18, alpha: 1.0),
                    titleText: NSColor(calibratedWhite: 0.88, alpha: 1.0),
                    bodyText: NSColor(calibratedWhite: 0.88, alpha: 1.0),
                    secondaryText: NSColor(calibratedWhite: 0.88, alpha: 1.0),
                    selectionFill: NSColor(calibratedRed: 0.44, green: 0.39, blue: 0.25, alpha: 0.36),
                    buttonFill: NSColor(calibratedRed: 0.25, green: 0.24, blue: 0.22, alpha: 0.92),
                    buttonBorder: NSColor(calibratedRed: 0.40, green: 0.37, blue: 0.29, alpha: 0.70),
                    selectionBorder: NSColor(calibratedRed: 0.84, green: 0.74, blue: 0.44, alpha: 0.98),
                    buttonText: NSColor(calibratedWhite: 0.88, alpha: 1.0),
                    selectionText: NSColor(calibratedRed: 0.98, green: 0.92, blue: 0.72, alpha: 1.0)
                )
            }

            return PopoverThemePalette(
                contentBackground: NSColor(calibratedRed: 0.99, green: 0.98, blue: 0.94, alpha: 1.0),
                titleText: NSColor(calibratedRed: 0.25, green: 0.24, blue: 0.20, alpha: 1.0),
                bodyText: NSColor(calibratedRed: 0.27, green: 0.25, blue: 0.19, alpha: 1.0),
                secondaryText: NSColor(calibratedRed: 0.27, green: 0.25, blue: 0.19, alpha: 1.0),
                selectionFill: NSColor(calibratedRed: 0.78, green: 0.70, blue: 0.42, alpha: 0.34),
                buttonFill: NSColor(calibratedRed: 0.96, green: 0.94, blue: 0.88, alpha: 0.95),
                buttonBorder: NSColor(calibratedRed: 0.77, green: 0.70, blue: 0.52, alpha: 0.90),
                selectionBorder: NSColor(calibratedRed: 0.63, green: 0.51, blue: 0.18, alpha: 0.98),
                buttonText: NSColor(calibratedRed: 0.27, green: 0.25, blue: 0.19, alpha: 1.0),
                selectionText: NSColor(calibratedRed: 0.42, green: 0.31, blue: 0.07, alpha: 1.0)
            )
        }
    }

    static func applyCommonColors(
        kind: PopoverThemeKind,
        rootView: NSView,
        titleLabel: NSTextField,
        bodyTextView: NSTextView? = nil,
        secondaryLabels: [NSTextField] = []
    ) -> PopoverThemePalette {
        let palette = palette(for: rootView.effectiveAppearance, kind: kind)
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = palette.contentBackground.cgColor
        titleLabel.textColor = palette.titleText
        bodyTextView?.textColor = palette.bodyText
        for label in secondaryLabels {
            label.textColor = palette.secondaryText
        }
        return palette
    }
}