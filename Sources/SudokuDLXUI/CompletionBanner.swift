import SwiftUI

/// The moment a puzzle is finished by hand: confirmation, and the way straight
/// into the next one instead of a trip through the menus.
public struct CompletionBanner: View {
  private let nextPuzzle: () -> Void

  public init(nextPuzzle: @escaping () -> Void) {
    self.nextPuzzle = nextPuzzle
  }

  public var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "checkmark.seal.fill")
        .font(.title2)
        .foregroundStyle(.green)
      VStack(alignment: .leading, spacing: 2) {
        Text("Solved")
          .font(.headline)
        Text("Ready for another?")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      Spacer()
      Button("Next puzzle", action: nextPuzzle)
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("next-puzzle")
    }
    .padding(12)
    .background(.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
  }
}
