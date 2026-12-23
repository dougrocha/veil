#+build !windows
package uitest

import "core:sys/posix"
import "core:time"

thread_cpu :: proc() -> time.Duration {
	used: posix.timespec
	if posix.clock_gettime(.THREAD_CPUTIME_ID, &used) != .OK do return 0
	return time.Duration(used.tv_sec) * time.Second + time.Duration(used.tv_nsec)
}
