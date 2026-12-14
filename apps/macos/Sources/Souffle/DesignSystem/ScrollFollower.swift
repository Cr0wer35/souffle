import AppKit
import SwiftUI

/// Placé derrière le contenu d'une `ScrollView` : elle reste à la fin quand le contenu s'allonge, tant que
/// l'utilisateur n'est pas remonté. Seuls ses gestes comptent, jamais un défilement fait par le contenu.
struct ScrollFollower: NSViewRepresentable {
    @Binding var followsEnd: Bool

    func makeNSView(context: Context) -> Follower { Follower() }

    func updateNSView(_ view: Follower, context: Context) {
        let returns = followsEnd && !view.followsEnd
        view.followsEnd = followsEnd
        view.onChange = { followsEnd = $0 }
        if returns { view.scrollToEnd() }
    }

    final class Follower: NSView {
        var followsEnd = true
        var onChange: (Bool) -> Void = { _ in }
        private weak var scroll: NSScrollView?
        /// À moins que cela de la fin, on y est.
        private static let tolerance: CGFloat = 24

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard window != nil, let scroll = enclosingScrollView, let content = scroll.documentView else { return }
            self.scroll = scroll
            content.postsFrameChangedNotifications = true
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(contentGrew), name: NSView.frameDidChangeNotification, object: content)
            center.addObserver(self, selector: #selector(userScrolled), name: NSScrollView.didLiveScrollNotification, object: scroll)
            scrollToEnd()
        }

        func scrollToEnd() {
            guard let scroll, let content = scroll.documentView else { return }
            let end = max(0, content.frame.height - scroll.contentView.bounds.height)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: content.isFlipped ? end : 0))
            scroll.reflectScrolledClipView(scroll.contentView)
        }

        @objc private func contentGrew() {
            if followsEnd { scrollToEnd() }
        }

        @objc private func userScrolled() {
            guard let scroll, let content = scroll.documentView else { return }
            let visible = scroll.documentVisibleRect
            let follows = (content.isFlipped ? content.frame.height - visible.maxY : visible.minY) < Self.tolerance
            guard follows != followsEnd else { return }
            followsEnd = follows
            onChange(follows)
        }
    }
}
