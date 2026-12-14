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

int main(int argc, char **argv) {
    char expected[64];
    if (argc != 2 || !rockspec_version(argv[1], expected)) {
        fprintf(stderr, "usage: tests <rockspec with a version line>\n");
        return 2;
    }
    if (strcmp(scb_version(), expected) != 0) {
        fprintf(stderr, "scb_version() returns \"%s\", the rockspec says \"%s\"\n", scb_version(), expected);
        return 1;
    }
    printf("1 test passed\n");
    return 0;
}
