#include "otautil/sysutil.h"
#include <stdlib.h>
#include <stdio.h>
void Reboot(std::string_view t){printf("REBOOT %.*s\n",int(t.size()),t.data());fflush(stdout);_exit(77);}
