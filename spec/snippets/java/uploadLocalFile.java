import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;
import java.nio.file.Path;
import java.util.List;

public class UploadLocalFileExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            List<UploadedFile> uploaded = client.upload().uploadFile(Path.of("video.mp4"), "0");
            System.out.println(uploaded.get(0).fileCode());
        }
    }
}
