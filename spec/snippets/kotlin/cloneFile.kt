import io.github.msolimanacc.doodstream.DoodStreamClient

suspend fun main() {
    val apiKey = requireNotNull(System.getenv("DOODSTREAM_API_KEY")) {
        "DOODSTREAM_API_KEY must be set"
    }
    DoodStreamClient(apiKey = apiKey).use { client ->
        val cloned = client.upload.cloneFile(fileCode = "FILE_CODE", folderId = "0")
        println(cloned.fileCode)
    }
}
