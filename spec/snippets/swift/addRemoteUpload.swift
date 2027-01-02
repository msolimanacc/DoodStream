import DoodStreamSDK
import Foundation

guard let apiKey = ProcessInfo.processInfo.environment["DOODSTREAM_API_KEY"], !apiKey.isEmpty else {
    fatalError("DOODSTREAM_API_KEY must be set")
}

let client = try DoodStreamClient(apiKey: apiKey)
defer { client.shutdown() }

let added = try await client.remoteUpload.add(
    url: "https://example.org/video.mp4",
    folderId: "0",
    newTitle: "Sample Video"
)
print(added.fileCode)
