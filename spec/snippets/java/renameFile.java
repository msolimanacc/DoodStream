import io.github.msolimanacc.doodstream.DoodStreamClient;

public class RenameFileExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            boolean ok = client.files().rename("FILE_CODE", "New Video Title");
            System.out.println(ok);
        }
    }
}
