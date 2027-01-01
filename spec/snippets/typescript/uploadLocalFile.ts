import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";
import { uploadFileFromPath } from "@msolimanacc/doodstream-sdk/node";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const uploaded = await uploadFileFromPath(client, "video.mp4", { folderId: "0" });
console.log(uploaded[0]?.fileCode);
