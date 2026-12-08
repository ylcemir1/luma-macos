import SwiftUI
import AppKit
import Translation

enum TranslationSurface: Equatable {
    case full
    case compact
}

struct CompactResultView: View {
    @ObservedObject var state: AppState
    let expand: () -> Void
    let close: () -> Void
    let onResize: () -> Void

    @State private var copied = false
    @State private var copyTask: Task<Void, Never>?

    private static let cardWidth: CGFloat = 420
    private static let horizontalPadding: CGFloat = 16
    private static let maxScrollHeight: CGFloat = 420

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Divider()
            bodyContent
            dictionarySection
        }
        .padding(Self.horizontalPadding)
        .frame(width: Self.cardWidth)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.primary.opacity(0.1), lineWidth: 1)
        )
        .preferredColorScheme(state.theme == "system" ? nil : state.theme == "dark" ? .dark : .light)
        .translationTask(state.configuration) { session in
            guard state.activeTranslationSurface == .compact else { return }
            await state.translate(using: session)
        }
        .onAppear { scheduleResize() }
        .onChange(of: state.result) { scheduleResize() }
        .onChange(of: state.busy) { scheduleResize() }
        .onChange(of: state.dictionaryDefinition) { scheduleResize() }
        .onChange(of: state.message) { scheduleResize() }
        .onChange(of: state.fontSize) { scheduleResize() }
        .onExitCommand(perform: close)
        .onDisappear { copyTask?.cancel() }
    }

    private func scheduleResize() {
        DispatchQueue.main.async {
            onResize()
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(nsImage: Brand.logo)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 16, height: 16)

            Button {
                state.swapActiveLanguagesAndRetranslate()
            } label: {
                HStack(spacing: 4) {
                    if state.detectedLanguage != nil {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 5, height: 5)
                    }
                    Text("\(LanguageCatalog.shortLabel(for: state.activeSource)) → \(LanguageCatalog.shortLabel(for: state.activeTarget))")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                    if state.detectedLanguage != nil {
                        Text("(Otomatik)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(.primary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .help("Dilleri değiştir ve yeniden çevir")

            Spacer(minLength: 4)

            if !state.result.isEmpty, let speakResult = state.speakResult {
                headerIconButton(
                    systemName: state.isSpeaking ? "stop.circle" : "speaker.wave.2",
                    helpText: state.isSpeaking ? "Okumayı durdur" : "Sesli oku",
                    action: speakResult
                )
            }

            headerIconButton(
                systemName: copied ? "checkmark" : "doc.on.doc",
                tint: copied ? .accentColor : nil,
                helpText: "Çeviriyi kopyala",
                action: copyResult
            )
            .disabled(state.result.isEmpty)

            headerIconButton(
                systemName: "arrow.up.left.and.arrow.down.right",
                helpText: "Tam pencerede aç",
                action: expand
            )

            headerIconButton(
                systemName: "xmark",
                helpText: "Kapat · Esc",
                action: close
            )
        }
    }

    @ViewBuilder
    private var bodyContent: some View {
        if state.busy {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(state.message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if !state.result.isEmpty {
            let fontSize = max(14, CGFloat(state.fontSize))
            let textWidth = Self.cardWidth - (Self.horizontalPadding * 2)
            let neededHeight = Self.estimatedTextHeight(state.result, fontSize: fontSize, width: textWidth)

            if neededHeight <= Self.maxScrollHeight {
                Text(state.result)
                    .font(.system(size: fontSize))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    Text(state.result)
                        .font(.system(size: fontSize))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(height: Self.maxScrollHeight)
            }
        } else {
            Text(state.message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var dictionarySection: some View {
        if !state.dictionaryDefinition.isEmpty {
            Divider()
                .opacity(0.6)
            VStack(alignment: .leading, spacing: 4) {
                Text("SÖZLÜK")
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.tertiary)
                Text(state.dictionaryDefinition)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private static func estimatedTextHeight(_ text: String, fontSize: CGFloat, width: CGFloat) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4
        let rect = (text as NSString).boundingRect(
            with: CGSize(width: max(100, width), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [
                .font: NSFont.systemFont(ofSize: fontSize),
                .paragraphStyle: style
            ]
        )
        return ceil(rect.height) + 4
    }

    private func headerIconButton(
        systemName: String,
        tint: Color? = nil,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(helpText)
    }

    private func copyResult() {
        guard !state.result.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(state.result, forType: .string)
        copied = true
        copyTask?.cancel()
        copyTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}
