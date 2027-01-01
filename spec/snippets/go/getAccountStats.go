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
	last := 7
	stats, err := client.Account.GetStats(ctx, &doodstream.AccountStatsOptions{
		Last: &last,
	})
	if err != nil {
		log.Fatal(err)
	}
	fmt.Printf("%+v\n", stats)
}
