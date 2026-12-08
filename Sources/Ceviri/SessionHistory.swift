import Foundation
import SwiftUI

/// A single translation entry stored strictly in memory for the current app session.
struct TranslationHistoryItem: Identifiable, Equatable, Sendable {
    let id: UUID
    let sourceText: String
    let translatedText: String
    let sourceLang: String
    let targetLang: String
    let engineName: String
    let timestamp: Date
}

/// Ephemeral, RAM-only store for recent translations within the active session.
@MainActor
final class SessionHistoryStore: ObservableObject {
    @Published private(set) var items: [TranslationHistoryItem] = []
    let capacity: Int

    init(capacity: Int = 20) {
        self.capacity = max(0, capacity)
    }

    /// Records a completed translation in memory, deduplicating identical source and language pairs.
    func record(
        sourceText: String,
        translatedText: String,
        sourceLang: String,
        targetLang: String,
        engineName: String
    ) {
        let cleanSource = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTranslated = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanSource.isEmpty, !cleanTranslated.isEmpty else { return }

        items.removeAll { item in
            item.sourceText == cleanSource &&
            item.sourceLang == sourceLang &&
            item.targetLang == targetLang
        }

        guard capacity > 0 else { return }

        let entry = TranslationHistoryItem(
            id: UUID(),
            sourceText: cleanSource,
            translatedText: cleanTranslated,
            sourceLang: sourceLang,
            targetLang: targetLang,
            engineName: engineName,
            timestamp: Date()
        )
        items.insert(entry, at: 0)

        if items.count > capacity {
            items = Array(items.prefix(capacity))
        }
    }

    /// Removes all session history entries from memory.
    func clear() {
        items.removeAll()
    }
}

/// Minimalist view displaying RAM-only translation history for the current session.
struct SessionHistoryView: View {
    @ObservedObject var store: SessionHistoryStore
    let onSelect: (TranslationHistoryItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            Text("Yalnızca bu oturumda bellekte tutulur; diske kaydedilmez.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if store.items.isEmpty {
                Text("Bu oturumda henüz çeviri yok.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(store.items) { item in
                        historyCard(for: item)
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("OTURUM GEÇMİŞİ")
                .tracking(1.4)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            Button("Temizle") {
                store.clear()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(store.items.isEmpty ? Color.secondary.opacity(0.45) : Color.secondary)
            .disabled(store.items.isEmpty)
        }
    }

    private func historyCard(for item: TranslationHistoryItem) -> some View {
        let languagePairLabel = "\(LanguageCatalog.shortLabel(for: item.sourceLang)) → \(LanguageCatalog.shortLabel(for: item.targetLang))"

        return Button {
            onSelect(item)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    badge(languagePairLabel)

                    if !item.engineName.isEmpty {
                        badge(item.engineName)
                    }

                    Spacer(minLength: 4)

                    Text(item.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Text(item.sourceText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(item.translatedText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(.primary.opacity(0.06))
            )
    }
}
