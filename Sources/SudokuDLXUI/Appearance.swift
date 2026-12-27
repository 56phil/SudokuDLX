import SwiftUI

/// How the app picks its appearance: the system setting, or a forced scheme.
/// Stored under one key so both apps remember the choice.
public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
  case system
  case light
  case dark

  public static let storageKey = "appearance"

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .system: "System"
    case .light: "Light"
    case .dark: "Dark"
    }
  }

  public var symbolName: String {
    switch self {
    case .system: "circle.lefthalf.filled"
    case .light: "sun.max"
    case .dark: "moon"
    }
  }

  /// `nil` leaves the environment alone, so the system setting wins.
  public var colorScheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

extension View {
  /// Applies a stored `AppearanceMode` to a window's content.
  public func preferredAppearance(_ mode: AppearanceMode) -> some View {
    preferredColorScheme(mode.colorScheme)
  }
}
