import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const ok = await client.files.rename("FILE_CODE", "New Video Title");
console.log(ok);
