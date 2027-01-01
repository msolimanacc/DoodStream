import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;

public class CloneFileExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            ClonedFile cloned = client.upload().cloneFile("FILE_CODE", "0");
            System.out.println(cloned.fileCode());
        }
    }
}
