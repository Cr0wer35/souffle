import SwiftUI

/// Un avertissement sous un réglage, en orange : ce que Souffle ne peut pas régler seul, et où le régler.
struct SettingWarning: View {
    let message: String
    var button: (title: String, action: () -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: 0xC26A00))
            Text(message)
                .font(AppFont.font(13)).foregroundStyle(Color(hex: 0x8A4B00))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let button { Button(button.title, action: button.action) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xFFF4E0)))
        .padding(.horizontal, 20).padding(.bottom, 14)
    }
}
