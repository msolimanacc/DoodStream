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
	statuses, err := client.RemoteUpload.GetStatus(ctx, "FILE_CODE")
	if err != nil {
		log.Fatal(err)
	}
	fmt.Printf("%+v\n", statuses)
}
