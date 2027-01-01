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
	transfers, err := client.RemoteUpload.List(ctx)
	if err != nil {
		log.Fatal(err)
	}
	fmt.Printf("%+v\n", transfers)
}
