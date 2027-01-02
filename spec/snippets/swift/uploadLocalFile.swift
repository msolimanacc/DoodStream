import DoodStreamSDK
import Foundation

guard let apiKey = ProcessInfo.processInfo.environment["DOODSTREAM_API_KEY"], !apiKey.isEmpty else {
    fatalError("DOODSTREAM_API_KEY must be set")
}

let client = try DoodStreamClient(apiKey: apiKey)
defer { client.shutdown() }

let uploaded = try await client.upload.uploadFile(
    at: URL(fileURLWithPath: "video.mp4"),
    folderId: "0"
)
print(uploaded.fileCode)
