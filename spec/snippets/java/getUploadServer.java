import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;

public class GetUploadServerExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            UploadServer server = client.upload().getUploadServer();
            System.out.println(server.url());
        }
    }
}
