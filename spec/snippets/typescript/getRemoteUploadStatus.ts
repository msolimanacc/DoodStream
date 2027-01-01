import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const statuses = await client.remoteUpload.getStatus("FILE_CODE");
console.log(statuses);
