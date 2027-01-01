import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const ok = await client.folders.rename("FOLDER_ID", "Renamed Folder");
console.log(ok);
