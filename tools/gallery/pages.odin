package gallery

import "veil:ui"

MAX_PAGES :: 32

Page :: struct {
	name:  string,
	build: proc(c: ^ui.Context),
}

pages: [MAX_PAGES]Page

page_count: int

page_add :: proc "contextless" (name: string, build: proc(c: ^ui.Context)) {
	assert_contextless(page_count < MAX_PAGES, "too many gallery pages")
	pages[page_count] = {name, build}
	page_count += 1
}
