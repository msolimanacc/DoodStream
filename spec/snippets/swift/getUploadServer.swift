import DoodStreamSDK
import Foundation

guard let apiKey = ProcessInfo.processInfo.environment["DOODSTREAM_API_KEY"], !apiKey.isEmpty else {
    fatalError("DOODSTREAM_API_KEY must be set")
}

let client = try DoodStreamClient(apiKey: apiKey)
defer { client.shutdown() }

let server = try await client.upload.getUploadServer()
print(server.url)
