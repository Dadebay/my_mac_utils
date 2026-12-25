import SwiftUI

/// Ana pencerenin gezinme ve içerik alanı aynı renk ölçeğini kullanır.
enum AppShellPalette {
    static func sidebar(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.082, green: 0.087, blue: 0.105)
            : Color(red: 0.955, green: 0.960, blue: 0.972)
    }

    static func content(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.058, green: 0.062, blue: 0.077)
            : Color(red: 0.985, green: 0.987, blue: 0.993)
    }

    static func selected(_ scheme: ColorScheme) -> Color {
        Color.appAccent.opacity(scheme == .dark ? 0.19 : 0.12)
    }

    static func hairline(_ scheme: ColorScheme) -> Color {
        Color.primary.opacity(scheme == .dark ? 0.10 : 0.08)
    }
}
