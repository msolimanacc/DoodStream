import io.github.msolimanacc.doodstream.DoodStreamClient;

public class MoveFileExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            boolean ok = client.files().move("FILE_CODE", "0");
            System.out.println(ok);
        }
    }
}
