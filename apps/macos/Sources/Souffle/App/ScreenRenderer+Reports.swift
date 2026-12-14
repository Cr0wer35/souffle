import Foundation
import SouffleCore
import SwiftUI

extension ScreenRenderer {
    /// La même réunion en court, puis à la façon de l'utilisateur, et le menu qui passe de l'un à l'autre.
    static func renderReportStyles(_ meetings: MeetingsModel, render: (MeetingsModel, String, CGSize) throws -> Void,
                                           to directory: URL) throws {
        guard let review = meetings.opened else { return }
        for style in ReportStyle.allCases {
            var record = review
            record.notes = ReportExample.notes(meetings.reportChoice.recipe(for: style))
            let styled = MeetingsModel.preview([record])
            styled.open(record.id)
            try render(styled, "home-meeting-report-\(style)", HomeView.minimumSize)
            let menu = MenuModel(groups: MeetingMenu.groups(for: record, in: styled)) {}
            try writePiece(MenuPanelView(model: menu, width: MeetingMenu.width), name: "meeting-menu-\(style)", to: directory)
        }
        let retention = MenuModel(groups: [RetentionPolicy.choices.map { policy in
            .row(MenuChoice(title: MeetingsSettings.label(policy), isSelected: policy.days == 90) {})
        }]) {}
        try writePiece(MenuPanelView(model: retention, width: 250), name: "select-menu", to: directory)
    }
}
