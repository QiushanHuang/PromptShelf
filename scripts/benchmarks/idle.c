// macOS host process only. Not a battery-life or whole-app estimate.
// Build with xcrun clang -O2 scripts/benchmarks/idle.c -o /tmp/idle
#include <libproc.h>
#include <mach/mach_time.h>
#include <sys/resource.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc != 4) {fprintf(stderr, "usage: idle pid sample_seconds repetitions\n");return 2;}
    int pid = atoi(argv[1]), seconds = atoi(argv[2]), count = atoi(argv[3]);
    if (pid <= 0 || seconds <= 0 || count <= 0) return 2;
    mach_timebase_info_data_t info;
    mach_timebase_info(&info);
    struct rusage_info_v6 previous, now;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&previous)) {perror("proc_pid_rusage");return 1;}
    printf("seconds,cpu_ms,interrupt_wakeups,package_wakeups,footprint_MiB,energy_nj,logical_writes\n");
    for (int i = 0; i < count; i++) {
        sleep(seconds);
        if (proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&now)) {perror("proc_pid_rusage");return 1;}
        if (previous.ri_proc_start_abstime != now.ri_proc_start_abstime) return 3;
        double cpu = (double)(now.ri_user_time - previous.ri_user_time + now.ri_system_time - previous.ri_system_time);
        printf("%d,%.3f,%llu,%llu,%.3f,%llu,%llu\n", seconds, cpu * info.numer / info.denom / 1e6,
            now.ri_interrupt_wkups-previous.ri_interrupt_wkups, now.ri_pkg_idle_wkups-previous.ri_pkg_idle_wkups,
            now.ri_phys_footprint/1048576., now.ri_energy_nj-previous.ri_energy_nj,
            now.ri_logical_writes-previous.ri_logical_writes);
        fflush(stdout);
        previous=now;
    }
    return 0;
}
