import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main
struct ClientHarness {
    static func main() async throws {
        try await testGetCredits()
        try await testCreateSplit()
        try await testUploadAudio()
        try await testGetSplit()
        try await testWaitForSplit()
        try await testAPIErrors()
        print("Swift SDK harness passed")
    }

    private static func testGetCredits() async throws {
        var requests: [URLRequest] = []
        let client = makeClient { request in
            requests.append(request)
            try expect(request.url?.absoluteString == "https://api.aistemsplitter.org/v1/credits")
            try expect(request.httpMethod == "GET")
            try expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer ast_test_123")
            return jsonResponse([
                "success": true,
                "data": ["balance": 6200, "unit": "seconds"],
            ])
        }

        let credits = try await client.getCredits()

        try expect(requests.count == 1)
        try expect(credits.balance == 6200)
        try expect(credits.unit == "seconds")
    }

    private static func testCreateSplit() async throws {
        var capturedBody: [String: Any] = [:]
        let client = makeClient(baseURL: URL(string: "https://api.example.test/v1/")!) { request in
            try expect(request.url?.absoluteString == "https://api.example.test/v1/audio/splits")
            try expect(request.value(forHTTPHeaderField: "Idempotency-Key") == "retry-001")
            capturedBody = try decodeBody(request)
            return jsonResponse([
                "success": true,
                "data": [
                    "id": "split_123",
                    "status": "queued",
                    "creditsUsed": 214,
                    "createdAt": "2026-05-03T10:20:30.000Z",
                ],
            ])
        }

        let split = try await client.createSplit(
            CreateSplitRequest(
                input: .directURL("https://example.com/song.mp3"),
                stemModel: "6s"
            ),
            idempotencyKey: "retry-001"
        )

        try expect(split.id == "split_123")
        try expect(capturedBody["stemModel"] as? String == "6s")
        let input = try unwrap(capturedBody["input"] as? [String: Any])
        try expect(input["type"] as? String == "direct_url")
        try expect(input["url"] as? String == "https://example.com/song.mp3")
    }

    private static func testUploadAudio() async throws {
        var requestCount = 0
        let client = makeClient { request in
            requestCount += 1
            if request.url?.path == "/v1/audio/uploads" {
                let body = try decodeBody(request)
                try expect(body["filename"] as? String == "song.mp3")
                try expect(body["contentType"] as? String == "audio/mpeg")
                try expect(body["contentLength"] as? Int == 5)
                return jsonResponse([
                    "success": true,
                    "data": [
                        "uploadId": "upl_123",
                        "uploadUrl": "https://upload.example.com",
                        "uploadHeaders": [
                            "X-Upload-Token": "token_123",
                            "X-Folder": "audio/api/key_123/upl_123",
                        ],
                        "expiresAt": "2026-05-03T10:25:30.000Z",
                    ],
                ])
            }

            try expect(request.url?.absoluteString == "https://upload.example.com")
            try expect(request.httpMethod == "POST")
            try expect(request.value(forHTTPHeaderField: "X-Upload-Token") == "token_123")
            try expect(request.value(forHTTPHeaderField: "Content-Type") == "audio/mpeg")
            return jsonResponse([
                "success": true,
                "data": [
                    "url": "https://cdn.example.com/audio/api/key_123/upl_123/song.mp3",
                    "key": "audio/api/key_123/upl_123/song.mp3",
                ],
            ])
        }

        let upload = try await client.uploadAudio(
            Data([1, 2, 3, 4, 5]),
            filename: "song.mp3",
            contentType: "audio/mpeg"
        )

        try expect(requestCount == 2)
        try expect(upload.input.uploadId == "upl_123")
        try expect(upload.input.fileUrl == "https://cdn.example.com/audio/api/key_123/upl_123/song.mp3")
        try expect(upload.input.storageKey == "audio/api/key_123/upl_123/song.mp3")
    }

    private static func testGetSplit() async throws {
        let client = makeClient { request in
            try expect(request.url?.absoluteString == "https://api.aistemsplitter.org/v1/audio/splits/split_123")
            return jsonResponse([
                "success": true,
                "data": [
                    "id": "split_123",
                    "status": "succeeded",
                    "stemModel": "6s",
                    "filename": "song.mp3",
                    "durationSeconds": 214,
                    "creditsUsed": 214,
                    "createdAt": "2026-05-03T10:20:30.000Z",
                    "updatedAt": "2026-05-03T10:22:01.000Z",
                    "stems": ["vocals": "https://cdn.example.com/vocals.mp3"],
                    "error": nil,
                ],
            ])
        }

        let split = try await client.getSplit(id: "split_123")

        try expect(split.status == "succeeded")
        try expect(split.stems?["vocals"] == "https://cdn.example.com/vocals.mp3")
    }

    private static func testWaitForSplit() async throws {
        var attempts = 0
        let client = makeClient(sleep: { _ in }) { _ in
            attempts += 1
            return jsonResponse([
                "success": true,
                "data": [
                    "id": "split_123",
                    "status": attempts == 1 ? "processing" : "succeeded",
                    "stemModel": "6s",
                    "filename": "song.mp3",
                    "durationSeconds": 214,
                    "creditsUsed": 214,
                    "createdAt": "2026-05-03T10:20:30.000Z",
                    "updatedAt": "2026-05-03T10:22:01.000Z",
                    "error": nil,
                ],
            ])
        }

        let split = try await client.waitForSplit(id: "split_123", timeout: 1, interval: 0.001)

        try expect(attempts == 2)
        try expect(split.status == "succeeded")
    }

    private static func testAPIErrors() async throws {
        let client = makeClient { _ in
            jsonResponse([
                "success": false,
                "error": [
                    "code": "UNAUTHORIZED",
                    "message": "Missing or invalid API key",
                ],
            ], statusCode: 401)
        }

        do {
            _ = try await client.getCredits()
            throw TestError.failure("expected error")
        } catch let error as AIStemSplitterError {
            try expect(error.statusCode == 401)
            try expect(error.code == "UNAUTHORIZED")
        }
    }
}

private func makeClient(
    baseURL: URL = URL(string: "https://api.aistemsplitter.org/v1")!,
    sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { _ in },
    handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)
) -> AIStemSplitterClient {
    return AIStemSplitterClient(
        apiKey: "ast_test_123",
        baseURL: baseURL,
        transport: { request, _ in
            let (response, data) = try handler(request)
            return (data, response)
        },
        sleep: sleep
    )
}

private func jsonResponse(_ body: [String: Any?], statusCode: Int = 200) -> (HTTPURLResponse, Data) {
    let data = try! JSONSerialization.data(withJSONObject: body.compactMapValues { $0 })
    let response = HTTPURLResponse(
        url: URL(string: "https://api.aistemsplitter.org")!,
        statusCode: statusCode,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
    return (response, data)
}

private func decodeBody(_ request: URLRequest) throws -> [String: Any] {
    let data = try unwrap(request.httpBody)
    return try unwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func expect(_ condition: Bool, _ message: String = "expectation failed") throws {
    if !condition {
        throw TestError.failure(message)
    }
}

private func unwrap<T>(_ value: T?, _ message: String = "unexpected nil") throws -> T {
    guard let value else {
        throw TestError.failure(message)
    }
    return value
}

private enum TestError: Error {
    case failure(String)
}
