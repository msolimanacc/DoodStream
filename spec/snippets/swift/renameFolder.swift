import DoodStreamSDK
import Foundation

guard let apiKey = ProcessInfo.processInfo.environment["DOODSTREAM_API_KEY"], !apiKey.isEmpty else {
    fatalError("DOODSTREAM_API_KEY must be set")
}

let client = try DoodStreamClient(apiKey: apiKey)
defer { client.shutdown() }

let ok = try await client.folders.rename(folderId: "FOLDER_ID", name: "Renamed Folder")
print(ok)
