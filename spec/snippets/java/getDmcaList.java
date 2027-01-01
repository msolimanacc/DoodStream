import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;
import java.util.List;

public class GetDmcaListExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            List<DmcaItem> items = client.account().getDmcaList(new PaginationOptions(500, 1));
            System.out.println(items);
        }
    }
}
