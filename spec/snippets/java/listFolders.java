import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;

public class ListFoldersExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            FolderContents contents = client.folders().list("0", false);
            System.out.println(contents);
        }
    }
}
