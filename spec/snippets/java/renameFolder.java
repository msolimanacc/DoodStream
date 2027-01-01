import io.github.msolimanacc.doodstream.DoodStreamClient;

public class RenameFolderExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            boolean ok = client.folders().rename("FOLDER_ID", "Renamed Folder");
            System.out.println(ok);
        }
    }
}
