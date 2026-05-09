import AIStemSplitter
import Foundation

@main
struct Smoke {
    static func main() async throws {
        guard let apiKey = ProcessInfo.processInfo.environment["AISTEMSPLITTER_API_KEY"],
              !apiKey.isEmpty else {
            print("Set AISTEMSPLITTER_API_KEY to run the AIStemSplitter smoke example.")
            return
        }

        let client = AIStemSplitterClient(apiKey: apiKey)
        let credits = try await client.getCredits()
        print("AIStemSplitter credits: \(credits.balance) \(credits.unit)")
    }
}
