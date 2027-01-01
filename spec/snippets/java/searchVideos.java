import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;
import java.util.List;

public class SearchVideosExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            List<FileListItem> matches = client.files().search("sample");
            System.out.println(matches);
        }
    }
}
