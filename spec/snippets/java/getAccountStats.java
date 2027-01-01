import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;
import java.util.List;

public class GetAccountStatsExample {
    public static void main(String[] args) {
        try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
            List<AccountStat> stats = client.account().getStats(new AccountStatsOptions(7, null, null));
            System.out.println(stats);
        }
    }
}
