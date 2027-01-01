import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const cloned = await client.upload.cloneFile("FILE_CODE", { folderId: "0" });
console.log(cloned.fileCode);
