import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const items = await client.account.getDmcaList({ perPage: 500, page: 1 });
console.log(items);
