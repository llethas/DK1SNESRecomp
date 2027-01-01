/* Linux equivalents of the few Win32 calls the host, the updater and the menu
 * make: CreateProcess, GetModuleFileName, GetFileAttributes and curl.exe.
 * Include after defining _GNU_SOURCE. */
#ifndef DKC_LINUX_UTIL_H
#define DKC_LINUX_UTIL_H

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static inline bool LinuxExists(const char *p) { struct stat st; return stat(p, &st) == 0; }

/* The folder of the running executable, without a trailing slash. */
static inline bool LinuxExeDir(char *out, size_t cap) {
  ssize_t n = readlink("/proc/self/exe", out, cap - 1);
  if (n <= 0 || (size_t)n >= cap - 1) return false;
  out[n] = 0;
  char *slash = strrchr(out, '/');
  if (!slash) return false;
  *slash = 0;
  return true;
}

/* Starts argv[0] (searched on PATH) in cwd (NULL: this one). With out_fd >= 0
 * its stdout and stderr go there. Returns the pid, or -1 when it could not be
 * started, with errno set (an exec failure is reported, as CreateProcess does). */
static inline pid_t LinuxSpawn(char *const argv[], const char *cwd, int out_fd) {
  int err[2];
  if (pipe(err) != 0) return -1;
  fcntl(err[1], F_SETFD, FD_CLOEXEC);
  pid_t pid = fork();
  if (pid == 0) {
    close(err[0]);
    if (out_fd >= 0) { dup2(out_fd, 1); dup2(out_fd, 2); if (out_fd > 2) close(out_fd); }
    if (!cwd || chdir(cwd) == 0) execvp(argv[0], argv);
    int e = errno;
    if (write(err[1], &e, sizeof e) < 0) {}
    _exit(127);
  }
  close(err[1]);
  if (pid > 0) {
    int e = 0;
    if (read(err[0], &e, sizeof e) == (ssize_t)sizeof e) {
      waitpid(pid, NULL, 0);
      errno = e;
      pid = -1;
    }
  }
  close(err[0]);
  return pid;
}

/* Waits for pid; returns its exit code, or -1 when it did not exit normally. */
static inline int LinuxWait(pid_t pid) {
  int st = 0;
  while (waitpid(pid, &st, 0) < 0)
    if (errno != EINTR) return -1;
  return WIFEXITED(st) ? WEXITSTATUS(st) : -1;
}

/* Downloads url into the file out: curl, or wget where curl is not installed
 * (stock Ubuntu desktop). timeout_s bounds the whole transfer. */
static inline bool LinuxDownload(const char *url, const char *out, int timeout_s) {
  char t[16], wt[32];
  snprintf(t, sizeof t, "%d", timeout_s);
  snprintf(wt, sizeof wt, "--timeout=%d", timeout_s);
  char *curl[] = {"curl", "-s", "-L", "--fail", "--connect-timeout", "3", "--max-time", t,
                  "-H", "Accept: application/vnd.github+json", "-A", "DonkeyKongCountrySNESRecomp",
                  "-o", (char *)out, (char *)url, NULL};
  pid_t p = LinuxSpawn(curl, NULL, -1);
  if (p > 0) return LinuxWait(p) == 0;
  char *wget[] = {"wget", "-q", "--tries=1", wt, "-U", "DonkeyKongCountrySNESRecomp",
                  "-O", (char *)out, (char *)url, NULL};
  p = LinuxSpawn(wget, NULL, -1);
  return p > 0 && LinuxWait(p) == 0;
}

/* RL_SESSION is a Unix socket path (Recomp Achievements). The menu starts the
 * game after chdir into build/, so a relative path would miss the launcher.
 * tcp: is the Android form and is left alone. Call before any chdir. */
static inline void LinuxAbsolutizeSession(void) {
  const char *s = getenv("RL_SESSION");
  char buf[4096];
  if (!s || !s[0] || s[0] == '/' || strncmp(s, "tcp:", 4) == 0) return;
  if (realpath(s, buf)) {
    setenv("RL_SESSION", buf, 1);
    return;
  }
  char cwd[4096];
  if (!getcwd(cwd, sizeof cwd)) return;
  if (snprintf(buf, sizeof buf, "%s/%s", cwd, s) >= (int)sizeof buf) return;
  setenv("RL_SESSION", buf, 1);
}

#endif
