# AIStemSplitter Swift SDK

Official Swift SDK for the AIStemSplitter public API.

- Homepage: https://aistemsplitter.org
- API docs: https://aistemsplitter.org/developers/api
- API base: `https://api.aistemsplitter.org/v1`
- OpenAPI: https://api.aistemsplitter.org/openapi.yaml

## Installation

### Swift Package Manager

Add this repository to Package.swift:

```swift
.package(url: "https://github.com/aistemsplitter/aistemsplitter-swift.git", from: "0.1.0")
```

Then add the product:

```swift
.product(name: "AIStemSplitter", package: "aistemsplitter-swift")
```

### CocoaPods

```ruby
pod 'AIStemSplitter', '~> 0.1'
```

## Usage

```swift
import AIStemSplitter

let client = AIStemSplitterClient(
    apiKey: ProcessInfo.processInfo.environment["AISTEMSPLITTER_API_KEY"]!
)

let split = try await client.createSplit(
    CreateSplitRequest(
        input: .directURL("https://example.com/song.mp3"),
        stemModel: "6s"
    )
)

print(split.id)
```

## Uploading local audio

```swift
let audioData = try Data(contentsOf: URL(fileURLWithPath: "song.mp3"))
let upload = try await client.uploadAudio(
    audioData,
    filename: "song.mp3",
    contentType: "audio/mpeg"
)

let split = try await client.createSplit(
    CreateSplitRequest(input: upload.input, stemModel: "6s")
)
let result = try await client.waitForSplit(id: split.id)
```

## Development

The package includes mocked HTTP coverage for:

- `GET /credits`
- `POST /audio/uploads`
- upload worker handoff
- `POST /audio/splits`
- `GET /audio/splits/{splitId}`
- polling and typed API errors

Run tests with Swift Package Manager in a full Xcode toolchain:

```sh
swift test
```

On minimal macOS CommandLineTools installs where XCTest is unavailable, the
standalone harness can be compiled with `swiftc` against a compatible SDK.

## Publishing status

This SDK is ready as source code, but registry publication is blocked until the
GitHub repository and CocoaPods trunk ownership are available.
