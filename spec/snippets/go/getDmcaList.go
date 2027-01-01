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
	perPage, page := 500, 1
	items, err := client.Account.ListDmca(ctx, &doodstream.DmcaListOptions{
		PerPage: &perPage,
		Page:    &page,
	})
	if err != nil {
		log.Fatal(err)
	}
	fmt.Printf("%+v\n", items)
}
