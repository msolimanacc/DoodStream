import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const statuses = await client.files.checkStatus("FILE_CODE");
console.log(statuses);
