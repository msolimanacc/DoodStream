import io.github.msolimanacc.doodstream.DoodStreamClient

suspend fun main() {
    val apiKey = requireNotNull(System.getenv("DOODSTREAM_API_KEY")) {
        "DOODSTREAM_API_KEY must be set"
    }
    DoodStreamClient(apiKey = apiKey).use { client ->
        val folder = client.folders.create(name = "My Folder", parentId = "0")
        println(folder.folderId)
    }
}
