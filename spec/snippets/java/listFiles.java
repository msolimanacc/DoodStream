import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;

public class ListFilesExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            FileListPage page = client.files().list(new ListFilesOptions(1, 100, "0", null));
            System.out.println(page);
        }
    }
}
