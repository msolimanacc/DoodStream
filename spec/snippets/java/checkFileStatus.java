import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;
import java.util.List;

public class CheckFileStatusExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            List<FileStatusItem> statuses = client.files().checkStatus("FILE_CODE");
            System.out.println(statuses);
        }
    }
}
