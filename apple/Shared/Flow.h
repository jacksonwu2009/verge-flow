// SPDX-License-Identifier: GPL-3.0-only
#include <stdlib.h>
char *VFCall(char *request, int size, char *body, int length, int fd);
int VFPush(unsigned char *packet, int size);
int VFPull(unsigned char *packet, int capacity, int block);
