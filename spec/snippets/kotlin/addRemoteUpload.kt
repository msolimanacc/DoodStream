import io.github.msolimanacc.doodstream.DoodStreamClient

suspend fun main() {
    val apiKey = requireNotNull(System.getenv("DOODSTREAM_API_KEY")) {
        "DOODSTREAM_API_KEY must be set"
    }
    DoodStreamClient(apiKey = apiKey).use { client ->
        val added = client.remoteUpload.add(
            url = "https://example.org/video.mp4",
            folderId = "0",
            newTitle = "Sample Video",
        )
        println(added.fileCode)
    }
}
