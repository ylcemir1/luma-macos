import AppKit
import Vision

@MainActor enum ScreenTextReader {
    static func read() async throws -> String? {
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            throw NSError(domain: "Ceviri", code: 1, userInfo: [NSLocalizedDescriptionKey: "Alan çevirisi için Sistem Ayarları → Gizlilik ve Güvenlik → Ekran Kaydı iznini etkinleştirin, sonra tekrar deneyin."])
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ceviri-\(UUID()).png")
        defer { try? FileManager.default.removeItem(at: url) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", "-s", url.path]
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { _ in continuation.resume() }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(url: url).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }
}
