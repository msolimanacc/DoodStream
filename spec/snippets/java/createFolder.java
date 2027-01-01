import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;

public class CreateFolderExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            CreatedFolder folder = client.folders().create("My Folder", "0");
            System.out.println(folder.folderId());
        }
    }
}
