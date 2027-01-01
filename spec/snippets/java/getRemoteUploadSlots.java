import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;

public class GetRemoteUploadSlotsExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            RemoteUploadSlots slots = client.remoteUpload().getSlots();
            System.out.println(slots);
        }
    }
}
