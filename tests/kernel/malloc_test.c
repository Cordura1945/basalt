/* Heap errors that hardened_malloc has to detect. */
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
	void *volatile keep[4096];
	char *volatile p;

	if (!strcmp(argv[1], "ok")) {
		for (int round = 0; round < 3; round++) {
			for (int i = 0; i < 4096; i++) {
				keep[i] = malloc((i * 37) % 70000);
				if (!keep[i])
					return 1;
				memset(keep[i], 0xa5, (i * 37) % 70000);
			}
			for (int i = 0; i < 4096; i++)
				free(keep[i]);
		}
		return 0;
	}
	p = malloc(24);
	if (!strcmp(argv[1], "double_free")) {
		free(p);
		free(p);
	} else if (!strcmp(argv[1], "write_after_free")) {
		free(p);
		p[0] = 1;
		/* found when the slot is allocated again */
		for (int i = 0; i < 1000000; i++)
			free(malloc(24));
	} else if (!strcmp(argv[1], "overflow")) {
		/* 24 bytes plus the 8 byte canary fill the 32 byte size class */
		memset(p, 0xff, 32);
		free(p);
	}
	return 2;
}
