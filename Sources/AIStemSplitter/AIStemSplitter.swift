import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public typealias AIStemSplitterTransport = (URLRequest, Data?) async throws -> (Data, HTTPURLResponse)

public final class AIStemSplitterClient {
    public static let defaultBaseURL = URL(string: "https://api.aistemsplitter.org/v1")!

    private let apiKey: String
    private let baseURL: URL
    private let urlSession: URLSession
    private let transport: AIStemSplitterTransport?
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(
        apiKey: String,
        baseURL: URL = AIStemSplitterClient.defaultBaseURL,
        urlSession: URLSession = .shared,
        transport: AIStemSplitterTransport? = nil,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { seconds in
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    ) {
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.urlSession = urlSession
        self.transport = transport
        self.sleep = sleep
        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
    }

    public func getCredits() async throws -> Credits {
        try await request("GET", "/credits")
    }

    public func createUpload(_ request: CreateUploadRequest) async throws -> AudioUpload {
        try await self.request("POST", "/audio/uploads", body: request)
    }

    public func uploadAudio(
        _ data: Data,
        filename: String,
        contentType: String
    ) async throws -> UploadedAudio {
        let reservation = try await createUpload(
            CreateUploadRequest(
                filename: filename,
                contentType: contentType,
                contentLength: data.count
            )
        )

        var uploadRequest = URLRequest(url: reservation.uploadUrl)
        uploadRequest.httpMethod = "POST"
        for (key, value) in reservation.uploadHeaders {
            uploadRequest.setValue(value, forHTTPHeaderField: key)
        }
        uploadRequest.setValue(contentType, forHTTPHeaderField: "Content-Type")

        let (responseData, response): (Data, URLResponse)
        if let transport {
            let transported = try await transport(uploadRequest, data)
            responseData = transported.0
            response = transported.1
        } else {
            (responseData, response) = try await urlSession.upload(for: uploadRequest, from: data)
        }
        let workerUpload = try decodeWorkerUpload(data: responseData, response: response)
        let input = SplitInput.uploadedFile(
            uploadId: reservation.uploadId,
            fileUrl: workerUpload.url,
            storageKey: workerUpload.key
        )

        return UploadedAudio(
            uploadId: reservation.uploadId,
            fileUrl: workerUpload.url,
            storageKey: workerUpload.key,
            expiresAt: reservation.expiresAt,
            input: input
        )
    }

    public func createSplit(
        _ request: CreateSplitRequest,
        idempotencyKey: String? = nil
    ) async throws -> CreatedSplit {
        var headers: [String: String] = [:]
        if let idempotencyKey {
            headers["Idempotency-Key"] = idempotencyKey
        }
        return try await self.request("POST", "/audio/splits", body: request, headers: headers)
    }

    public func getSplit(id: String) async throws -> AudioSplit {
        try await request("GET", "/audio/splits/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)")
    }

    public func waitForSplit(
        id: String,
        timeout: TimeInterval = 300,
        interval: TimeInterval = 2
    ) async throws -> AudioSplit {
        let deadline = Date().addingTimeInterval(timeout)

        while true {
            let split = try await getSplit(id: id)
            if split.status == "succeeded" || split.status == "failed" {
                return split
            }

            if Date() >= deadline {
                throw AIStemSplitterError(
                    statusCode: 0,
                    code: "TIMEOUT",
                    message: "Timed out waiting for split \(id)"
                )
            }

            try await sleep(min(interval, max(0, deadline.timeIntervalSinceNow)))
        }
    }

    private func request<ResponseBody: Decodable>(
        _ method: String,
        _ path: String,
        body: (some Encodable)? = Optional<EmptyBody>.none,
        headers extraHeaders: [String: String] = [:]
    ) async throws -> ResponseBody {
        var urlRequest = URLRequest(url: endpoint(path))
        urlRequest.httpMethod = method
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        for (key, value) in extraHeaders {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }

        if let body {
            urlRequest.httpBody = try encoder.encode(AnyEncodable(body))
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response): (Data, URLResponse)
        if let transport {
            let transported = try await transport(urlRequest, nil)
            data = transported.0
            response = transported.1
        } else {
            (data, response) = try await urlSession.data(for: urlRequest)
        }
        return try decodeAPIResponse(data: data, response: response)
    }

    private func endpoint(_ path: String) -> URL {
        URL(string: baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path)!
    }

    private func decodeAPIResponse<ResponseBody: Decodable>(
        data: Data,
        response: URLResponse
    ) throws -> ResponseBody {
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

        if let success = try? decoder.decode(SuccessEnvelope<ResponseBody>.self, from: data),
           success.success {
            return success.data
        }

        if let failure = try? decoder.decode(FailureEnvelope.self, from: data),
           !failure.success {
            throw AIStemSplitterError(
                statusCode: statusCode,
                code: failure.error.code,
                message: failure.error.message
            )
        }

        throw AIStemSplitterError(
            statusCode: statusCode,
            code: "HTTP_ERROR",
            message: "AIStemSplitter API request failed with status \(statusCode)"
        )
    }

    private func decodeWorkerUpload(data: Data, response: URLResponse) throws -> WorkerUpload {
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

        if let envelope = try? decoder.decode(WorkerUploadEnvelope.self, from: data),
           envelope.success,
           let workerUpload = envelope.data {
            return workerUpload
        }

        if let failure = try? decoder.decode(WorkerUploadFailure.self, from: data) {
            throw AIStemSplitterError(
                statusCode: statusCode,
                code: failure.error ?? "UPLOAD_ERROR",
                message: failure.message ?? failure.error ?? "Upload failed"
            )
        }

        throw AIStemSplitterError(
            statusCode: statusCode,
            code: "UPLOAD_ERROR",
            message: "Upload failed"
        )
    }
}

public struct Credits: Codable, Equatable {
    public let balance: Int
    public let unit: String
}

public struct CreateUploadRequest: Codable, Equatable {
    public let filename: String
    public let contentType: String
    public let contentLength: Int

    public init(filename: String, contentType: String, contentLength: Int) {
        self.filename = filename
        self.contentType = contentType
        self.contentLength = contentLength
    }
}

public struct AudioUpload: Codable, Equatable {
    public let uploadId: String
    public let uploadUrl: URL
    public let uploadHeaders: [String: String]
    public let expiresAt: String
}

public struct SplitInput: Codable, Equatable {
    public let type: String
    public let url: String?
    public let uploadId: String?
    public let fileUrl: String?
    public let storageKey: String?

    private init(
        type: String,
        url: String? = nil,
        uploadId: String? = nil,
        fileUrl: String? = nil,
        storageKey: String? = nil
    ) {
        self.type = type
        self.url = url
        self.uploadId = uploadId
        self.fileUrl = fileUrl
        self.storageKey = storageKey
    }

    public static func directURL(_ url: String) -> SplitInput {
        SplitInput(type: "direct_url", url: url)
    }

    public static func uploadedFile(uploadId: String, fileUrl: String, storageKey: String) -> SplitInput {
        SplitInput(
            type: "uploaded_file",
            uploadId: uploadId,
            fileUrl: fileUrl,
            storageKey: storageKey
        )
    }
}

public struct CreateSplitRequest: Codable, Equatable {
    public let input: SplitInput
    public let stemModel: String?
    public let outputFormat: String?
    public let webhookUrl: String?

    public init(
        input: SplitInput,
        stemModel: String? = nil,
        outputFormat: String? = nil,
        webhookUrl: String? = nil
    ) {
        self.input = input
        self.stemModel = stemModel
        self.outputFormat = outputFormat
        self.webhookUrl = webhookUrl
    }
}

public struct CreatedSplit: Codable, Equatable {
    public let id: String
    public let status: String
    public let creditsUsed: Int
    public let createdAt: String
}

public struct UploadedAudio: Equatable {
    public let uploadId: String
    public let fileUrl: String
    public let storageKey: String
    public let expiresAt: String
    public let input: SplitInput
}

public struct AudioSplit: Codable, Equatable {
    public let id: String
    public let status: String
    public let stemModel: String
    public let filename: String
    public let durationSeconds: Int
    public let creditsUsed: Int
    public let createdAt: String
    public let updatedAt: String
    public let stems: [String: String]?
    public let error: SplitFailure?
}

public struct SplitFailure: Codable, Equatable {
    public let code: String
    public let message: String
}

public final class AIStemSplitterError: Error, CustomStringConvertible, Equatable {
    public let statusCode: Int
    public let code: String
    public let message: String

    public init(statusCode: Int, code: String, message: String) {
        self.statusCode = statusCode
        self.code = code
        self.message = message
    }

    public var description: String {
        "\(code): \(message)"
    }

    public static func == (lhs: AIStemSplitterError, rhs: AIStemSplitterError) -> Bool {
        lhs.statusCode == rhs.statusCode && lhs.code == rhs.code && lhs.message == rhs.message
    }
}

private struct EmptyBody: Encodable {}

private struct AnyEncodable: Encodable {
    private let encodeBody: (Encoder) throws -> Void

    init(_ value: some Encodable) {
        self.encodeBody = value.encode
    }

    func encode(to encoder: Encoder) throws {
        try encodeBody(encoder)
    }
}

private struct SuccessEnvelope<ResponseBody: Decodable>: Decodable {
    let success: Bool
    let data: ResponseBody
}

private struct FailureEnvelope: Decodable {
    let success: Bool
    let error: APIErrorPayload
}

private struct APIErrorPayload: Decodable {
    let code: String
    let message: String
}

private struct WorkerUploadEnvelope: Decodable {
    let success: Bool
    let data: WorkerUpload?
}

private struct WorkerUpload: Decodable {
    let url: String
    let key: String
}

private struct WorkerUploadFailure: Decodable {
    let error: String?
    let message: String?
}
