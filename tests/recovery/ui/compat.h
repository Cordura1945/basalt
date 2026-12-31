#pragma once
#include <stdint.h>
#include <strings.h>
#include <sys/types.h>
#include <sys/ioctl.h>
#ifndef __unused
#define __unused __attribute__((unused))
#endif
#ifndef __printflike
#define __printflike(a,b) __attribute__((format(printf,a,b)))
#endif
#ifndef TEMP_FAILURE_RETRY
#define TEMP_FAILURE_RETRY(e) ({ long r_; do r_=(long)(e); while(r_==-1&&errno==EINTR); r_; })
#endif
#include <errno.h>
