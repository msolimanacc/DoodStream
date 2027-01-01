import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const folder = await client.folders.create("My Folder", { parentId: "0" });
console.log(folder.folderId);
