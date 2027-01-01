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
	result, err := client.RemoteUpload.PerformActions(ctx, doodstream.RemoteUploadActionOptions{
		RestartErrors: true,
	})
	if err != nil {
		log.Fatal(err)
	}
	fmt.Printf("%+v\n", result)
}
