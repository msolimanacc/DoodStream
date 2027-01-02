import io.github.msolimanacc.doodstream.DoodStreamClient

suspend fun main() {
    val apiKey = requireNotNull(System.getenv("DOODSTREAM_API_KEY")) {
        "DOODSTREAM_API_KEY must be set"
    }
    DoodStreamClient(apiKey = apiKey).use { client ->
        val ok = client.folders.rename(folderId = "FOLDER_ID", name = "Renamed Folder")
        println(ok)
    }
}
