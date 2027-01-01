/*
 * Init process of the kernel test in QEMU, see run_qemu.sh.
 *
 * Prints one "PASS"/"FAIL" line for each check. The policy file is the compiled
 * SELinux policy of the ROM.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/bpf.h>
#include <linux/capability.h>
#include <linux/dm-ioctl.h>
#include <net/if.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/ptrace.h>
#include <sys/prctl.h>
#include <sys/reboot.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <sys/xattr.h>
#include <signal.h>
#include <dirent.h>
#include <unistd.h>

#include "binder.h"
#include "dm-user.h"

#define APP "u:r:untrusted_app:s0:c12,c256,c512,c768"
#define DENY_EXECMEM 0x1
#define DENY_PTRACE 0x100

static FILE *out;
static int failures;

static void check(const char *name, int ok)
{
	fprintf(out, "%s %s\n", ok ? "PASS" : "FAIL", name);
	fflush(out);
	failures += !ok;
}

static int read_file(const char *path, char *buf, size_t size)
{
	int fd = open(path, O_RDONLY | O_CLOEXEC);
	ssize_t n = fd < 0 ? -1 : read(fd, buf, size - 1);

	if (fd >= 0)
		close(fd);
	buf[n < 0 ? 0 : n] = 0;
	if (n > 0 && buf[n - 1] == '\n')
		buf[n - 1] = 0;
	return n;
}

static int write_file(const char *path, const void *data, size_t size)
{
	int fd = open(path, O_WRONLY | O_CLOEXEC);
	ssize_t n = fd < 0 ? -1 : write(fd, data, size);
	int saved = errno;

	if (fd >= 0)
		close(fd);
	errno = saved;
	return n == (ssize_t)size ? 0 : -1;
}

static int write_str(const char *path, const char *s)
{
	return write_file(path, s, strlen(s) + 1);
}

static void check_value(const char *path, const char *want)
{
	char buf[256], name[512];

	read_file(path, buf, sizeof(buf));
	snprintf(name, sizeof(name), "%s = %s (wanted %s)", path, buf, want);
	check(name, !strcmp(buf, want));
}

static void check_config(void)
{
	check_value("/proc/sys/kernel/randomize_va_space", "2");
	check_value("/proc/sys/dev/tty/ldisc_autoload", "0");
	check_value("/proc/sys/net/core/bpf_jit_harden", "2");
	check_value("/proc/sys/vm/mmap_rnd_bits", "33");
	check_value("/proc/sys/kernel/deny_new_usb2", "0");
}

static void check_address_space(void)
{
	void *high = (void *)(1UL << 46);
	void *p = mmap(high, 4096, PROT_READ | PROT_WRITE,
		       MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	size_t size = 64UL << 40;
	void *q = mmap(NULL, size, PROT_NONE,
		       MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);

	check("48-bit address space: mapping at 2^46", p == high);
	check("48-bit address space: 64 TiB reservation", q != MAP_FAILED);
	if (q != MAP_FAILED)
		munmap(q, size);
}

/* hardened_malloc aborts the process when the kernel doesn't know MADV_DONTNEED_LOCKED. */
static void check_madvise(void)
{
	char *p = mmap(NULL, 65536, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);

	memset(p, 1, 65536);
	check("madvise: MADV_DONTNEED_LOCKED clears pages",
	      !madvise(p, 65536, 24) && !p[0] && !p[65535]);
	memset(p, 1, 65536);
	mlock(p, 65536);
	check("madvise: MADV_DONTNEED still refuses locked pages", madvise(p, 65536, MADV_DONTNEED) && p[0]);
	check("madvise: MADV_DONTNEED_LOCKED clears locked pages",
	      !madvise(p, 65536, 24) && !p[0] && !p[65535]);
	munmap(p, 65536);
}

static void check_hardened_malloc(void)
{
	pid_t pid = fork();
	int status;

	if (!pid) {
		setenv("LD_PRELOAD", "/lib/libhardened_malloc.so", 1);
		execl("/malloc_test", "malloc_test", "ok", NULL);
		_exit(99);
	}
	waitpid(pid, &status, 0);
	check("hardened_malloc with the GrapheneOS configuration runs", status == 0);

	static const char *bad[] = { "double_free", "write_after_free", "overflow" };

	for (int i = 0; i < 3; i++) {
		char name[80];

		pid = fork();
		if (!pid) {
			setenv("LD_PRELOAD", "/lib/libhardened_malloc.so", 1);
			execl("/malloc_test", "malloc_test", bad[i], NULL);
			_exit(99);
		}
		waitpid(pid, &status, 0);
		snprintf(name, sizeof(name), "hardened_malloc aborts on %s", bad[i]);
		check(name, WIFSIGNALED(status) && WTERMSIG(status) == SIGABRT);
	}
}

/* dm-user: serve a 1 MiB device from this process and read it back */
static void serve_dm_user(void)
{
	size_t size = sizeof(struct dm_user_message) + (2 << 20);
	struct dm_user_message *m = malloc(size);
	int fd = open("/dev/dm-user/ctl", O_RDWR);

	if (fd < 0)
		_exit(1);
	for (;;) {
		ssize_t n = read(fd, m, size);
		size_t len;

		if (n < (ssize_t)sizeof(*m))
			_exit(2);
		len = m->type == DM_USER_REQ_MAP_READ ? m->len : 0;
		for (size_t i = 0; i < len / 8; i++)
			((uint64_t *)m->buf)[i] = m->sector * 512 + i * 8;
		m->type = m->type == DM_USER_REQ_MAP_READ ?
			DM_USER_RESP_SUCCESS : DM_USER_RESP_UNSUPPORTED;
		if (write(fd, m, sizeof(*m) + len) < 0)
			_exit(3);
	}
}

static void dm_header(struct dm_ioctl *io, size_t size)
{
	memset(io, 0, size);
	io->version[0] = DM_VERSION_MAJOR;
	io->data_size = size;
	io->data_start = sizeof(*io);
	strcpy(io->name, "test");
}

static void check_dm_user(void)
{
	static union { struct dm_ioctl io; char raw[16384]; } u;
	static uint64_t data[1 << 17];
	struct dm_target_spec *spec = (void *)(u.raw + sizeof(u.io));
	int control = open("/dev/device-mapper", O_RDWR);
	int ok, fd = -1;
	pid_t pid;

	if (control < 0)
		control = open("/dev/mapper/control", O_RDWR);
	dm_header(&u.io, sizeof(u));
	ok = !ioctl(control, DM_DEV_CREATE, &u.io);
	dm_header(&u.io, sizeof(u));
	u.io.target_count = 1;
	spec->length = sizeof(data) / 512;
	strcpy(spec->target_type, "user");
	sprintf((char *)(spec + 1), "0 %zu ctl", sizeof(data) / 512);
	ok = ok && !ioctl(control, DM_TABLE_LOAD, &u.io);
	check("dm-user: table with the user target", ok);
	if (!ok)
		return;

	pid = fork();
	if (!pid)
		serve_dm_user();
	dm_header(&u.io, sizeof(u));
	ok = !ioctl(control, DM_DEV_SUSPEND, &u.io); /* without the flag: resume */
	for (int i = 0; ok && fd < 0 && i < 50; i++) {
		fd = open("/dev/dm-0", O_RDONLY);
		usleep(20000);
	}
	ok = ok && fd >= 0;
	for (size_t done = 0; ok && done < sizeof(data);) {
		ssize_t n = read(fd, (char *)data + done, sizeof(data) - done);

		ok = n > 0;
		done += n > 0 ? n : 0;
	}
	for (size_t i = 0; ok && i < sizeof(data) / 8; i++)
		ok = data[i] == i * 8;
	check("dm-user: 1 MiB served by userspace is read back correctly", ok);
	close(fd);
	kill(pid, SIGKILL);
	waitpid(pid, NULL, 0);
}

static int usb_devices(void)
{
	DIR *d = opendir("/sys/bus/usb/devices");
	struct dirent *e;
	int n = 0;

	while (d && (e = readdir(d)))
		n += e->d_name[0] >= '0' && e->d_name[0] <= '9' && !strchr(e->d_name, ':');
	if (d)
		closedir(d);
	return n;
}

/* The host connects a USB keyboard after each "USB-PLUG" line and removes it afterwards. */
static int usb_plug(void)
{
	int before = usb_devices(), result = 0;

	fprintf(out, "USB-PLUG\n");
	fflush(out);
	for (int i = 0; i < 30 && !result; i++) {
		usleep(100000);
		result = usb_devices() > before;
	}
	fprintf(out, "USB-UNPLUG\n");
	fflush(out);
	sleep(2);
	return result;
}

static void check_usb(void)
{
	check("USB: new device is accepted when deny_new_usb2 is 0", usb_plug());
	write_file("/proc/sys/kernel/deny_new_usb2", "1", 1);
	check("USB: new device is rejected when deny_new_usb2 is 1", !usb_plug());
	write_file("/proc/sys/kernel/deny_new_usb2", "0", 1);
	check("USB: new device is accepted again", usb_plug());
}

struct shared {
	volatile int enforcing;
	volatile int target_ready;
	volatile int target_pid;
	volatile int stop;
};

/* Exit codes: 0 allowed, 1 denied with EACCES or EPERM, everything else is a setup problem */
static int as_zygote(struct shared *s, const char *flags, int (*test)(struct shared *))
{
	if (write_str("/proc/self/attr/current", "u:r:zygote:s0"))
		return 10;
	while (!s->enforcing)
		usleep(1000);
	if (flags && write_str("/proc/self/attr/grapheneos_flags", flags))
		return errno == EINVAL ? 11 : 12;
	if (write_str("/proc/self/attr/current", APP))
		return 13;
	return test(s);
}

static int test_execmem(struct shared *s)
{
	void *p = mmap(NULL, 4096, PROT_READ | PROT_WRITE | PROT_EXEC,
		       MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);

	return p != MAP_FAILED ? 0 : errno == EACCES ? 1 : 20;
}

static int test_app_sets_flags(struct shared *s)
{
	return !write_str("/proc/self/attr/grapheneos_flags", "0") ? 0 :
		errno == EPERM || errno == EACCES ? 1 : 21;
}

static int test_ptrace(struct shared *s)
{
	pid_t child = fork();
	int status;

	if (!child) {
		pause();
		_exit(0);
	}
	if (ptrace(PTRACE_ATTACH, child, 0, 0)) {
		status = errno;
		kill(child, SIGKILL);
		return status == EACCES || status == EPERM ? 1 : 22;
	}
	waitpid(child, &status, 0);
	kill(child, SIGKILL);
	return 0;
}

static void check_selinux(void)
{
	static const struct {
		const char *name, *flags;
		int (*test)(struct shared *);
		int want;
	} tests[] = {
		{ "SELinux: app without flags may map writable code", NULL, test_execmem, 0 },
		{ "SELinux: DENY_EXECMEM flag blocks it", "1", test_execmem, 1 },
		{ "SELinux: app can't change its own flags", "1", test_app_sets_flags, 1 },
		{ "SELinux: app without flags may debug itself", NULL, test_ptrace, 0 },
		{ "SELinux: DENY_PROCESS_PTRACE flag blocks it", "100", test_ptrace, 1 },
		{ "SELinux: unknown flags are rejected", "80000000", test_execmem, 11 },
	};
	const int count = sizeof(tests) / sizeof(tests[0]);
	struct shared *s = mmap(NULL, 4096, PROT_READ | PROT_WRITE,
				MAP_SHARED | MAP_ANONYMOUS, -1, 0);
	pid_t pids[count];
	struct stat st;
	void *policy;
	int fd = open("/sepolicy", O_RDONLY), ok;

	fstat(fd, &st);
	policy = malloc(st.st_size);
	ok = read(fd, policy, st.st_size) == st.st_size &&
		!write_file("/sys/fs/selinux/load", policy, st.st_size);
	check("SELinux: the ROM policy loads", ok);
	if (!ok)
		return;

	for (int i = 0; i < count; i++) {
		pids[i] = fork();
		if (!pids[i])
			_exit(as_zygote(s, tests[i].flags, tests[i].test));
	}
	usleep(500000);

	/* init is allowed to log to kmsg, the console is not accessible in enforcing mode */
	ok = !setxattr("/dev/kmsg", "security.selinux", "u:object_r:kmsg_device:s0", 26, 0);
	ok = !write_str("/proc/self/attr/current", "u:r:init:s0") && ok;
	check("SELinux: switch to the init domain", ok);
	fflush(out);
	out = fopen("/dev/kmsg", "we");
	ok = !write_file("/sys/fs/selinux/enforce", "1", 1);
	check("SELinux: enforcing mode", ok);
	s->enforcing = 1;

	for (int i = 0; i < count; i++) {
		char name[160];
		int status;

		waitpid(pids[i], &status, 0);
		status = WIFEXITED(status) ? WEXITSTATUS(status) : -WTERMSIG(status);
		snprintf(name, sizeof(name), "%s (result %d)", tests[i].name, status);
		check(name, status == tests[i].want);
	}
}

static int bpf_load(int type, int attach, const struct bpf_insn *insns, int count)
{
	static char log[65536];
	union bpf_attr attr = {
		.prog_type = type,
		.expected_attach_type = attach,
		.insns = (uintptr_t)insns,
		.insn_cnt = count,
		.license = (uintptr_t)"GPL",
		.log_buf = (uintptr_t)log,
		.log_size = sizeof(log),
		.log_level = 1,
	};
	int fd = syscall(__NR_bpf, BPF_PROG_LOAD, &attr, sizeof(attr));

	if (fd < 0)
		fprintf(out, "program type %d: %s, %s\n", type, strerror(errno), log);
	return fd;
}

/* Binds port 80 without capabilities, returns 0 or the error. */
static int bind_port_80(int family)
{
	int status, pid = fork();

	if (!pid) {
		struct sockaddr_in6 a6 = { .sin6_family = AF_INET6, .sin6_port = htons(80) };
		struct sockaddr_in a4 = { .sin_family = AF_INET, .sin_port = htons(80) };
		int fd = socket(family, SOCK_STREAM, 0), on = 1;

		setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));
		if (setuid(10000))
			_exit(255);
		if (family == AF_INET ? bind(fd, (void *)&a4, sizeof(a4)) : bind(fd, (void *)&a6, sizeof(a6)))
			_exit(errno);
		_exit(0);
	}
	waitpid(pid, &status, 0);
	return WIFEXITED(status) ? WEXITSTATUS(status) : 255;
}

struct binder {
	int fd;
	size_t size;
	char out[256], in[256];
};

static void binder_put(struct binder *b, uint32_t cmd, const void *data, size_t size)
{
	memcpy(b->out + b->size, &cmd, sizeof(cmd));
	if (size)
		memcpy(b->out + b->size + sizeof(cmd), data, size);
	b->size += sizeof(cmd) + size;
}

/* Sends the collected commands. Returns the data of the next answer of type cmd, waits at most 2 s. */
static void *binder_wait(struct binder *b, uint32_t cmd)
{
	for (int i = 0; i < 40; i++) {
		struct binder_write_read bwr = {
			.write_size = b->size, .write_buffer = (uintptr_t)b->out,
			.read_size = cmd ? sizeof(b->in) : 0, .read_buffer = (uintptr_t)b->in,
		};
		uint32_t got;

		if (ioctl(b->fd, BINDER_WRITE_READ, &bwr) && errno != EAGAIN) {
			int saved = errno;

			fprintf(out, "binder: %s\n", strerror(saved));
			errno = saved;
			return NULL;
		}
		b->size = 0;
		for (size_t at = 0; at + sizeof(got) <= bwr.read_consumed; at += sizeof(got) + _IOC_SIZE(got)) {
			memcpy(&got, b->in + at, sizeof(got));
			if (got == cmd)
				return b->in + at + sizeof(got);
		}
		if (!cmd)
			return b->in;
		usleep(50000);
	}
	return NULL;
}

static int binder_open(struct binder *b)
{
	memset(b, 0, sizeof(*b));
	b->fd = open("/binder/binder", O_RDWR | O_CLOEXEC | O_NONBLOCK);
	binder_put(b, BC_ENTER_LOOPER, NULL, 0);
	return b->fd < 0 || mmap(NULL, 65536, PROT_READ, MAP_PRIVATE, b->fd, 0) == MAP_FAILED;
}

/* Process with the service, exits when it is killed */
static int start_service(void)
{
	struct binder b;
	int ready[2], pid;
	char c = 1;

	if (pipe(ready))
		return -1;
	pid = fork();
	if (!pid) {
		close(ready[0]);
		if (!binder_open(&b) && !ioctl(b.fd, BINDER_SET_CONTEXT_MGR, 0))
			c = 0;
		if (write(ready[1], &c, 1) != 1)
			_exit(1);
		for (;;)
			pause();
	}
	close(ready[1]);
	if (read(ready[0], &c, 1) != 1 || c)
		pid = -1;
	close(ready[0]);
	return pid;
}

static int set_frozen(int fd, int pid, int enable)
{
	struct binder_freeze_info info = { .pid = pid, .enable = enable, .timeout_ms = 100 };

	return ioctl(fd, BINDER_FREEZE, &info);
}

/* Whether the next notification reports this state. Confirms it. */
static int next_state(struct binder *b, uint64_t cookie, uint32_t want)
{
	struct binder_frozen_state_info info, *got = binder_wait(b, BR_FROZEN_BINDER);

	if (!got)
		return 0;
	memcpy(&info, got, sizeof(info));
	binder_put(b, BC_FREEZE_NOTIFICATION_DONE, &info.cookie, sizeof(info.cookie));
	binder_wait(b, 0);
	return info.cookie == cookie && info.is_frozen == want;
}

static void check_binder_freeze(void)
{
	struct binder_handle_cookie request = { .handle = 0, .cookie = 0x1234 };
	struct binder b, admin;
	uint32_t handle = 0;
	uint64_t cookie = 0;
	char buf[8];
	void *p;
	int pid, ok;

	mkdir("/binder", 0755);
	mount("binder", "/binder", "binder", 0, "stats=global");
	read_file("/binder/features/freeze_notification", buf, sizeof(buf));
	check("binder reports the feature freeze_notification", !strcmp(buf, "1"));

	pid = start_service();
	if (pid < 0 || binder_open(&b) || binder_open(&admin)) {
		check("binder opens", 0);
		return;
	}
	binder_put(&b, BC_ACQUIRE, &handle, sizeof(handle));
	binder_put(&b, BC_REQUEST_FREEZE_NOTIFICATION, &request, sizeof(request));
	check("binder: first freeze notification reports a running process", next_state(&b, 0x1234, 0));
	ok = !set_frozen(admin.fd, pid, 1) && next_state(&b, 0x1234, 1);
	check("binder: notification when the process is frozen", ok);
	ok = !set_frozen(admin.fd, pid, 0) && next_state(&b, 0x1234, 0);
	check("binder: notification when the process continues", ok);

	binder_put(&b, BC_REQUEST_FREEZE_NOTIFICATION, &request, sizeof(request));
	fprintf(out, "The next request must be refused:\n");
	check("binder refuses a second request", !binder_wait(&b, 0) && errno == EINVAL);
	b.size = 0;

	binder_put(&b, BC_CLEAR_FREEZE_NOTIFICATION, &request, sizeof(request));
	p = binder_wait(&b, BR_CLEAR_FREEZE_NOTIFICATION_DONE);
	if (p)
		memcpy(&cookie, p, sizeof(cookie));
	check("binder: notification can be cancelled", cookie == 0x1234);
	set_frozen(admin.fd, pid, 1);
	set_frozen(admin.fd, pid, 0);
	check("binder: no notification after that", !binder_wait(&b, BR_FROZEN_BINDER));

	/* Everything that can be open when a process ends */
	ok = 1;
	for (int i = 0; i < 300; i++) {
		struct binder c;
		int status, child;

		child = fork();
		if (!child) {
			ok = !binder_open(&c);
			binder_put(&c, BC_ACQUIRE, &handle, sizeof(handle));
			binder_put(&c, BC_REQUEST_FREEZE_NOTIFICATION, &request, sizeof(request));
			binder_wait(&c, i % 3 ? BR_FROZEN_BINDER : 0);
			if (i % 3 == 2) {
				/* not confirmed, so that cancelling has to wait */
				binder_put(&c, BC_CLEAR_FREEZE_NOTIFICATION, &request, sizeof(request));
				binder_wait(&c, 0);
			}
			_exit(!ok);
		}
		set_frozen(admin.fd, pid, i & 1);
		waitpid(child, &status, 0);
		ok &= WIFEXITED(status) && !WEXITSTATUS(status);
	}
	set_frozen(admin.fd, pid, 0);
	check("binder: 300 processes end with open notifications", ok);
	binder_put(&b, BC_REQUEST_FREEZE_NOTIFICATION, &request, sizeof(request));
	ok = next_state(&b, 0x1234, 0);
	kill(pid, SIGKILL);
	waitpid(pid, NULL, 0);
	close(admin.fd);
	binder_put(&b, BC_CLEAR_FREEZE_NOTIFICATION, &request, sizeof(request));
	check("binder: notification can be cancelled after the service has died",
	      ok && binder_wait(&b, BR_CLEAR_FREEZE_NOTIFICATION_DONE));
	close(b.fd);
}

/* What Android 17 needs to start and Linux 4.14 doesn't have. */
static void check_android17(void)
{
	static const struct {
		int prog, attach, family;
		const char *name;
	} cookie[] = {
		{ BPF_PROG_TYPE_SOCK_OPS, 0, 0, "sock_ops" },
		{ BPF_PROG_TYPE_CGROUP_SOCKOPT, BPF_CGROUP_SETSOCKOPT, 0, "setsockopt" },
		{ BPF_PROG_TYPE_CGROUP_SOCKOPT, BPF_CGROUP_GETSOCKOPT, 0, "getsockopt" },
	}, bind[] = {
		{ BPF_PROG_TYPE_CGROUP_SOCK_ADDR, BPF_CGROUP_INET4_BIND, AF_INET, "IPv4" },
		{ BPF_PROG_TYPE_CGROUP_SOCK_ADDR, BPF_CGROUP_INET6_BIND, AF_INET6, "IPv6" },
	};
	/* r1 is the context; call bpf_get_netns_cookie; return 1 */
	static const struct bpf_insn get_cookie[] = {
		{ .code = BPF_JMP | BPF_CALL, .imm = 122 },
		{ .code = BPF_ALU64 | BPF_MOV | BPF_K, .dst_reg = 0, .imm = 1 },
		{ .code = BPF_JMP | BPF_EXIT },
	};
	struct bpf_insn ret[] = {
		{ .code = BPF_ALU64 | BPF_MOV | BPF_K, .dst_reg = 0 },
		{ .code = BPF_JMP | BPF_EXIT },
	};
	char name[128], flags[] = "nsdelegate,memory_recursiveprot";
	int cgroup;

	mkdir("/cgroup2", 0755);
	check("cgroup2 mounts with memory_recursiveprot",
	      !mount("cgroup2", "/cgroup2", "cgroup2", MS_NODEV | MS_NOEXEC | MS_NOSUID, flags));
	check("cgroup2 still refuses unknown options",
	      mount("cgroup2", "/tmp", "cgroup2", 0, "no_such_option") && errno == EINVAL);

	for (size_t i = 0; i < sizeof(cookie) / sizeof(cookie[0]); i++) {
		snprintf(name, sizeof(name), "BPF: %s program can use bpf_get_netns_cookie", cookie[i].name);
		check(name, bpf_load(cookie[i].prog, cookie[i].attach, get_cookie, 3) >= 0);
	}

	cgroup = open("/cgroup2", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
	for (size_t i = 0; i < sizeof(bind) / sizeof(bind[0]); i++) {
		/* return value of the program, expected result of bind */
		static const int want[][2] = { { 1, EACCES }, { 3, 0 }, { 0, EPERM }, { 2, EPERM } };
		int ok = bind_port_80(bind[i].family) == EACCES;

		for (size_t j = 0; j < sizeof(want) / sizeof(want[0]); j++) {
			union bpf_attr attr = { .target_fd = cgroup, .attach_type = bind[i].attach };
			int got;

			ret[0].imm = want[j][0];
			attr.attach_bpf_fd = bpf_load(bind[i].prog, bind[i].attach, ret, 2);
			if (syscall(__NR_bpf, BPF_PROG_ATTACH, &attr, sizeof(attr))) {
				fprintf(out, "attach: %s\n", strerror(errno));
				ok = 0;
				break;
			}
			got = bind_port_80(bind[i].family);
			if (got != want[j][1]) {
				fprintf(out, "%s, program returns %d: bind gives %d\n", bind[i].name, want[j][0], got);
				ok = 0;
			}
			syscall(__NR_bpf, BPF_PROG_DETACH, &attr, sizeof(attr));
		}
		snprintf(name, sizeof(name), "BPF: %s bind program allows ports below 1024 only with 3", bind[i].name);
		check(name, ok && bind_port_80(bind[i].family) == EACCES);
	}
	ret[0].imm = 4;
	fprintf(out, "The next program must be refused:\n");
	check("BPF: bind program can't return 4",
	      bpf_load(BPF_PROG_TYPE_CGROUP_SOCK_ADDR, BPF_CGROUP_INET4_BIND, ret, 2) < 0);
}

int main(void)
{
	struct utsname u;

	mkdir("/proc", 0755);
	mkdir("/sys", 0755);
	mkdir("/dev", 0755);
	mkdir("/tmp", 01777);
	mount("proc", "/proc", "proc", 0, NULL);
	mount("sysfs", "/sys", "sysfs", 0, NULL);
	mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
	mount("selinuxfs", "/sys/fs/selinux", "selinuxfs", 0, NULL);
	out = fopen("/dev/console", "we");
	if (!out)
		out = stdout;
	uname(&u);
	fprintf(out, "Kernel %s %s\n", u.release, u.machine);

	check_android17();
	check_binder_freeze();
	/* "only=android17" on the kernel command line skips what needs more files */
	if (!getenv("only")) {
		check_config();
		check_address_space();
		check_madvise();
		check_hardened_malloc();
		check_dm_user();
		check_usb();
		check_selinux();
	}

	fprintf(out, "RESULT %d failed\n", failures);
	fflush(out);
	sync();
	sleep(1);
	reboot(RB_POWER_OFF);
	for (;;)
		pause();
}
