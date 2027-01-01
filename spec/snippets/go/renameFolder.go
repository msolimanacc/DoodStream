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
	ok, err := client.Folders.Rename(ctx, "FOLDER_ID", "Renamed Folder")
	if err != nil {
		log.Fatal(err)
	}
	fmt.Println(ok)
}
