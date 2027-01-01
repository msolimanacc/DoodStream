import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const contents = await client.folders.list({ folderId: "0", onlyFolders: false });
console.log(contents);
