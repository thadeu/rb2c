package main

import (
	"fmt"
	"math"
	"os"
	"strconv"
	"time"
)

const limit, pieces, side = 800_000, 16, 512

func prime(number int64) bool {
	if number < 2 {
		return false
	}
	for divisor := int64(2); divisor*divisor <= number; divisor++ {
		if number%divisor == 0 {
			return false
		}
	}
	return true
}

func primes(piece int64) (count int64) {
	size := int64(limit / pieces)
	for n := piece * size; n < piece*size+size; n++ {
		if prime(n) {
			count++
		}
	}
	return
}

func steps(cr, ci float64) (count int64) {
	zr, zi := 0.0, 0.0
	for count < 100 && zr*zr+zi*zi <= 4.0 {
		zr, zi = zr*zr-zi*zi+cr, 2.0*zr*zi+ci
		count++
	}
	return
}

func mandel(piece int64) (total int64) {
	rows := int64(side / pieces)
	for row := piece * rows; row < (piece+1)*rows; row++ {
		ci := float64(row)*2.0/side - 1.0
		for column := int64(0); column < side; column++ {
			total += steps(float64(column)*3.0/side-2.0, ci)
		}
	}
	return
}

func fib(n int64) int64 {
	if n < 2 {
		return n
	}
	return fib(n-1) + fib(n-2)
}

func loudness(s []float64) float64 {
	sum := 0.0
	for _, x := range s {
		sum += x * x
	}
	return math.Sqrt(sum / float64(len(s)))
}

func makeTable() (table [256]uint32) {
	for i := range table {
		v := uint32(i)
		for k := 0; k < 8; k++ {
			if v&1 == 1 {
				v = 0xedb88320 ^ (v >> 1)
			} else {
				v >>= 1
			}
		}
		table[i] = v
	}
	return
}

func mask(text []byte) []byte {
	key := []byte("key!")
	result := make([]byte, len(text))
	for i, b := range text {
		result[i] = b ^ key[i%4]
	}
	return result
}

func crc(text []byte, table *[256]uint32) uint32 {
	crc := uint32(0xffffffff)
	for _, b := range text {
		crc = table[(crc^uint32(b))&0xff] ^ (crc >> 8)
	}
	return crc ^ 0xffffffff
}

func all(work func(int64) int64) (total int64) {
	for piece := int64(0); piece < pieces; piece++ {
		total += work(piece)
	}
	return
}

func main() {
	if len(os.Args) < 2 {
		fmt.Println("ok")
		return
	}
	sound := make([]float64, 1_000_000)
	for i := range sound {
		sound[i] = math.Sin(float64(i) / 9.0)
	}
	text := make([]byte, 1_000_000)
	for i := range text {
		text[i] = byte(i * i)
	}
	table := makeTable()
	rounds, _ := strconv.Atoi(os.Args[2])
	for range rounds {
		start := time.Now()
		var answer any
		switch os.Args[1] {
		case "primes", "pretty":
			answer = all(primes)
		case "mandel":
			answer = all(mandel)
		case "fib":
			answer = fib(30)
		case "bytes":
			answer = crc(mask(text), &table)
		default:
			answer = fmt.Sprintf("%.9f", loudness(sound))
		}
		fmt.Println(float64(time.Since(start).Nanoseconds())/1e6, answer)
	}
}
