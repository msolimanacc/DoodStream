import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const added = await client.remoteUpload.add("https://example.org/video.mp4", {
  folderId: "0",
  newTitle: "Sample Video",
});
console.log(added.fileCode);
