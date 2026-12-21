#+build !windows
package uitest

import "core:c/libc"
import "core:time"

thread_cpu :: proc() -> time.Duration {
	return time.Duration(f64(libc.clock()) / f64(libc.CLOCKS_PER_SEC) * f64(time.Second))
}
