#define _POSIX_C_SOURCE 200809L

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysinfo.h>
#include <sys/utsname.h>
#include <unistd.h>

#define FW_HELLO_VERSION "0.1.0"

static void print_os_pretty_name(void) {
    FILE *fp = fopen("/etc/os-release", "r");
    if (!fp) {
        printf("OS      : unknown\n");
        return;
    }

    char line[256];
    int found = 0;
    while (fgets(line, sizeof(line), fp)) {
        if (strncmp(line, "PRETTY_NAME=", 12) == 0) {
            char *val = line + 12;
            size_t len = strlen(val);
            while (len > 0 && (val[len - 1] == '\n' || val[len - 1] == '\r')) {
                val[--len] = '\0';
            }
            if (len >= 2 && val[0] == '"' && val[len - 1] == '"') {
                val[len - 1] = '\0';
                val++;
            }
            printf("OS      : %s\n", val);
            found = 1;
            break;
        }
    }
    fclose(fp);

    if (!found) {
        printf("OS      : unknown\n");
    }
}

static void print_boot_slot(void) {
    FILE *fp = fopen("/proc/cmdline", "r");
    if (!fp) {
        printf("Slot    : unknown\n");
        return;
    }

    char buf[1024];
    if (fgets(buf, sizeof(buf), fp)) {
        char *p = strstr(buf, "rauc.slot=");
        if (p) {
            p += 10;
            char *end = strpbrk(p, " \t\r\n");
            if (end) {
                *end = '\0';
            }
            printf("Slot    : %s\n", p);
            fclose(fp);
            return;
        }
    }
    fclose(fp);
    printf("Slot    : unknown (non-OTA boot)\n");
}

int main(void) {
    struct utsname uts;
    struct sysinfo si;
    char hostname[128] = "unknown";

    gethostname(hostname, sizeof(hostname) - 1);

    printf("========================================\n");
    printf(" fw-hello v%s (SoC Platform FW)\n", FW_HELLO_VERSION);
    printf("========================================\n");
    printf("Host    : %s\n", hostname);
    print_boot_slot();
    print_os_pretty_name();

    if (uname(&uts) == 0) {
        printf("Kernel  : %s %s (%s)\n", uts.sysname, uts.release, uts.machine);
    }

    if (sysinfo(&si) == 0) {
        unsigned long total_mb = (si.totalram * si.mem_unit) / (1024UL * 1024UL);
        unsigned long free_mb = (si.freeram * si.mem_unit) / (1024UL * 1024UL);
        printf("Memory  : %lu MiB total, %lu MiB free\n", total_mb, free_mb);
        printf("Uptime  : %ld s\n", si.uptime);
    }

    printf("========================================\n");
    return 0;
}
