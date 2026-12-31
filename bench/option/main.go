// The same program as option.rb: ./go 1 4000, ./go 4 4000, or ./go web
package main

import (
	"fmt"
	"net/http"
	"os"
	"strconv"
	"sync"
)

const (
	start  = 100.0
	strike = 105.0
	days   = 252
	drift  = 0.0002
	risk   = 0.0126
	pieces = 16
	years  = 100
)

// float64() keeps Go from joining * and + in one step, which gives another last digit than Ruby and Rust.
func paths(seed int64, count int) float64 {
	total := 0.0

	for i := 0; i < count; i++ {
		price := start

		for day := 0; day < days; day++ {
			noise := -6.0

			for n := 0; n < 12; n++ {
				seed = seed * 16807 % 2147483647
				noise += float64(seed) / 2147483647.0
			}

			price += float64(price * (drift + float64(risk*noise)))
		}

		if price > strike {
			total += price - strike
		}
	}

	return total
}

func run(tasks, count int) string {
	totals := make([]float64, pieces)
	var group sync.WaitGroup

	for task := 0; task < tasks; task++ {
		group.Add(1)

		go func() {
			defer group.Done()

			for piece := task * pieces / tasks; piece < (task+1)*pieces/tasks; piece++ {
				totals[piece] = paths(int64(piece*7919+1), count)
			}
		}()
	}

	group.Wait()

	sum := 0.0

	for _, total := range totals {
		sum += total
	}

	return fmt.Sprintf("%.12f", sum/float64(pieces*count))
}

func web() {
	http.HandleFunc("/", func(w http.ResponseWriter, _ *http.Request) {
		fmt.Fprint(w, "ok")
	})

	http.HandleFunc("/price", func(w http.ResponseWriter, _ *http.Request) {
		fmt.Fprintf(w, "%.12f", paths(1, years)/years)
	})

	panic(http.ListenAndServe(":3000", nil))
}

func main() {
	if os.Args[1] == "web" {
		web()
	}

	tasks, _ := strconv.Atoi(os.Args[1])
	count, _ := strconv.Atoi(os.Args[2])

	fmt.Println(run(tasks, count))
}
