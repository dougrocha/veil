#+build windows
package gallery

import "veil:uitest"

tour_page: string

scenario_tour :: proc(p: ^uitest.Player) {
	show_page(p, tour_page)
	uitest.theme(p, true)
	uitest.wait(p)
	uitest.shot(p, "dark")
	uitest.rescale(p, 1.5)
	uitest.wait(p)
	uitest.shot(p, "dark-150")
	uitest.rescale(p, 2)
	uitest.wait(p)
	uitest.shot(p, "dark-200")
	uitest.theme(p, false)
	uitest.wait(p)
	uitest.shot(p, "light-200")
	uitest.rescale(p, 1.5)
	uitest.wait(p)
	uitest.shot(p, "light-150")
	uitest.rescale(p, 1)
	uitest.wait(p)
	uitest.shot(p, "light")
}

scenario_core :: proc(p: ^uitest.Player) {
	show_page(p, "Core")
	uitest.resize(p, 780, 560)
	uitest.theme(p, true)
	uitest.wait(p)

	uitest.click(p, {name = "Count"})
	uitest.click(p, {name = "Count"})
	uitest.expect(p, {name = "Total", text = "2"})
	uitest.click(p, {name = "Disabled"})
	uitest.expect(p, {name = "Disabled", off = {.Focused}})

	uitest.key(p, .Tab)
	uitest.expect(p, {name = "Menu", on = {.Focused}})
	uitest.key(p, .Enter)
	uitest.wait(p)
	uitest.key(p, .Down)
	uitest.expect(p, {role = "menu_item", name = "Rename", on = {.Focused}})
	uitest.key(p, .Down)
	uitest.expect(p, {name = "Delete", on = {.Focused}})
	uitest.key(p, .Enter)
	uitest.wait(p)
	uitest.expect_count(p, {role = "menu"}, 0)
	uitest.expect(p, {name = "Picked", text = "Delete"})
	uitest.expect(p, {name = "Menu", on = {.Focused}})

	uitest.click(p, {name = "Slide"})
	uitest.expect(p, {name = "Knob", text = "0%"})
	uitest.wait(p)
	uitest.expect(p, {name = "Knob", text = "100%"})
}

scenario_host :: proc(p: ^uitest.Player) {
	show_page(p, "Core")
	uitest.resize(p, 780, 560)
	uitest.wait(p)

	uitest.click(p, {name = "Caret"})
	uitest.wait(p)
	uitest.expect(p, {role = "text_field", on = {.Focused}})
	uitest.focus(p, false)

	uitest.click(p, {name = "Count"})
	uitest.click(p, {name = "Copy"})
	expect_clipboard(p, "count 1")
	set_clipboard(p, "from another app")
	uitest.click(p, {name = "Paste"})
	uitest.expect(p, {name = "Pasted", text = "from another app"})

	uitest.click(p, {name = "Spin"})
	uitest.wait(p)
	uitest.expect(p, {role = "progress", name = "Spinner"})
	uitest.click(p, {name = "Spin"})

	uitest.wheel(p, {role = "list"}, {0, -2})
	uitest.wait(p)
	uitest.expect(p, {role = "list", text = "200"})
	uitest.click(p, {name = "Row 10"})
	uitest.wait(p)

	uitest.click(p, {name = "Menu"})
	uitest.wait(p)
	uitest.key(p, .Escape)
	uitest.wait(p)
	uitest.expect_count(p, {role = "menu"}, 0)
	uitest.click(p, {name = "Menu"})
	uitest.wait(p)
	uitest.click(p, {name = "Count"})
	uitest.wait(p)
	uitest.expect_count(p, {role = "menu"}, 0)
	uitest.expect(p, {name = "Total", text = "1"})
	uitest.leave(p)
}

scenario_shell :: proc(p: ^uitest.Player) {
	show_shell(p, true)
	show_page(p, "Core")
	uitest.resize(p, 1100, 740)
	uitest.wait(p)
	uitest.expect(p, {role = "list_row", name = "Core", on = {.Selected}})
	uitest.expect(p, {name = "Theme Auto", on = {.Selected}})
	uitest.expect(p, {name = "Scale Auto", on = {.Selected}})

	uitest.theme(p, true)
	uitest.wait(p)
	uitest.click(p, {name = "Theme Light"})
	uitest.wait(p)
	uitest.expect(p, {name = "Theme Light", on = {.Selected}})
	uitest.click(p, {name = "Scale 150"})
	uitest.wait(p)
	uitest.expect(p, {name = "Scale 150", on = {.Selected}})
	uitest.click(p, {name = "Scale Auto"})
	uitest.wait(p)
	uitest.expect(p, {name = "Scale Auto", on = {.Selected}})

	uitest.click(p, {role = "list_row", name = "Core"})
	uitest.expect(p, {role = "list_row", name = "Core", on = {.Focused}})
	uitest.click(p, {name = "Menu"})
	uitest.wait(p)
	uitest.expect_count(p, {role = "menu"}, 1)
	uitest.click(p, {role = "list", name = "Pages"})
	uitest.wait(p)
	uitest.expect_count(p, {role = "menu"}, 0)
	uitest.leave(p)
}
