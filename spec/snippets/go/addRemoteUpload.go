package main

import (
	"context"
	"fmt"
	"log"
	"os"

	doodstream "github.com/msolimanacc/DoodStream/sdks/go"
)

func main() {
	client, err := doodstream.NewClient(os.Getenv("DOODSTREAM_API_KEY"))
	if err != nil {
		log.Fatal(err)
	}
	defer client.Close()

	ctx := context.Background()
	added, err := client.RemoteUpload.Add(ctx, "https://example.org/video.mp4", &doodstream.AddRemoteUploadOptions{
		FolderID: "0",
		NewTitle: "Sample Video",
	})
	if err != nil {
		log.Fatal(err)
	}
	fmt.Printf("%+v\n", added)
}
