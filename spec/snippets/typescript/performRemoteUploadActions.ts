import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const result = await client.remoteUpload.performActions({ restartErrors: true });
console.log(result);
