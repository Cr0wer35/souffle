import AppKit
import SwiftUI

/// Le premier clic agit tout de suite, même quand Souffle n'est pas l'app active.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
