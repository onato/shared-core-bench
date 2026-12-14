#include <stdio.h>
#include <string.h>

#include "scb.h"

static int rockspec_version(const char *path, char version[64]) {
    char line[256];
    FILE *rockspec = fopen(path, "r");
    if (rockspec == NULL) {
        return 0;
    }
    int found = 0;
    while (!found && fgets(line, sizeof line, rockspec) != NULL) {
        found = sscanf(line, "version = \"%63[^\"]\"", version) == 1;
    }
    fclose(rockspec);
    return found;
}

int open_test_failures(const char *core_dir, const char *cores, const char *version);

int main(int argc, char **argv) {
    char expected[64];
    if (argc != 4 || !rockspec_version(argv[1], expected)) {
        fprintf(stderr, "usage: tests <rockspec with a version line> <core directory> <failing cores directory>\n");
        return 2;
    }
    int failures = open_test_failures(argv[2], argv[3], expected);
    if (strcmp(scb_version(), expected) != 0) {
        fprintf(stderr, "scb_version() returns \"%s\", the rockspec says \"%s\"\n", scb_version(), expected);
        failures++;
    }
    if (failures > 0) {
        fprintf(stderr, "%d failed\n", failures);
        return 1;
    }
    printf("all tests passed\n");
    return 0;
}
