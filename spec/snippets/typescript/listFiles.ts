import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const page = await client.files.list({ page: 1, perPage: 100, folderId: "0" });
console.log(page);
