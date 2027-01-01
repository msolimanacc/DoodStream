import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;

public class PerformRemoteUploadActionsExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            RemoteUploadActionResult result = client.remoteUpload().performActions(
                    new RemoteUploadActionOptions(true, false, false, null)
            );
            System.out.println(result);
        }
    }
}
