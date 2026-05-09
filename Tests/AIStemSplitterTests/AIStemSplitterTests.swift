import XCTest
@testable import AIStemSplitter

final class AIStemSplitterTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.handler = nil
        super.tearDown()
    }

    func testGetCreditsSendsBearerAuthAndUnwrapsData() async throws {
        var requests: [URLRequest] = []
        let client = makeClient { request in
            requests.append(request)
            XCTAssertEqual(request.url?.absoluteString, "https://api.aistemsplitter.org/v1/credits")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer ast_test_123")
            return jsonResponse([
                "success": true,
                "data": ["balance": 6200, "unit": "seconds"],
            ])
        }

        let credits = try await client.getCredits()

        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(credits.balance, 6200)
        XCTAssertEqual(credits.unit, "seconds")
    }

    func testCreateSplitSendsBodyAndIdempotencyKey() async throws {
        var capturedBody: [String: Any] = [:]
        let client = makeClient(baseURL: URL(string: "https://api.example.test/v1/")!) { request in
            XCTAssertEqual(request.url?.absoluteString, "https://api.example.test/v1/audio/splits")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "retry-001")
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

        XCTAssertEqual(split.id, "split_123")
        XCTAssertEqual(capturedBody["stemModel"] as? String, "6s")
        let input = try XCTUnwrap(capturedBody["input"] as? [String: Any])
        XCTAssertEqual(input["type"] as? String, "direct_url")
        XCTAssertEqual(input["url"] as? String, "https://example.com/song.mp3")
    }

    func testUploadAudioCreatesReservationAndReturnsSplitInput() async throws {
        var requestCount = 0
        let client = makeClient { request in
            requestCount += 1
            if request.url?.path == "/v1/audio/uploads" {
                let body = try decodeBody(request)
                XCTAssertEqual(body["filename"] as? String, "song.mp3")
                XCTAssertEqual(body["contentType"] as? String, "audio/mpeg")
                XCTAssertEqual(body["contentLength"] as? Int, 5)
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

            XCTAssertEqual(request.url?.absoluteString, "https://upload.example.com")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Upload-Token"), "token_123")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "audio/mpeg")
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

        XCTAssertEqual(requestCount, 2)
        XCTAssertEqual(upload.input.uploadId, "upl_123")
        XCTAssertEqual(upload.input.fileUrl, "https://cdn.example.com/audio/api/key_123/upl_123/song.mp3")
        XCTAssertEqual(upload.input.storageKey, "audio/api/key_123/upl_123/song.mp3")
    }

    func testGetSplitFetchesSplitById() async throws {
        let client = makeClient { request in
            XCTAssertEqual(request.url?.absoluteString, "https://api.aistemsplitter.org/v1/audio/splits/split_123")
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

        XCTAssertEqual(split.status, "succeeded")
        XCTAssertEqual(split.stems?["vocals"], "https://cdn.example.com/vocals.mp3")
    }

    func testWaitForSplitPollsUntilTerminalStatus() async throws {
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

        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(split.status, "succeeded")
    }

    func testAPIErrorsThrowTypedError() async throws {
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
            XCTFail("expected error")
        } catch let error as AIStemSplitterError {
            XCTAssertEqual(error.statusCode, 401)
            XCTAssertEqual(error.code, "UNAUTHORIZED")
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
    let data = try XCTUnwrap(request.httpBody)
    return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
}
