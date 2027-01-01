import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;

public class AddRemoteUploadExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            RemoteUploadAdded added = client.remoteUpload().add(
                    "https://example.org/video.mp4",
                    new AddRemoteUploadOptions("0", "Sample Video")
            );
            System.out.println(added.fileCode());
        }
    }
}
