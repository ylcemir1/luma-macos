import SwiftUI

struct QuickActionView: View {
    @ObservedObject var state: AppState
    let translate: () -> Void

    var body: some View {
        Button(action: translate) {
            HStack(spacing: 6) {
                Image(nsImage: Brand.logo)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)
                Text("Çevir")
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 11)
            .frame(height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Seçili metni Luma ile çevir")
        .accessibilityLabel("Seçili metni Luma ile çevir")
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.primary.opacity(0.12), lineWidth: 1))
        .padding(2)
        .preferredColorScheme(state.theme == "system" ? nil : state.theme == "dark" ? .dark : .light)
    }
}
