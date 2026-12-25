#pragma once
#include <unistd.h>
namespace android::base {
class unique_fd {
  public:
    explicit unique_fd(int fd) : fd_(fd) {}
    ~unique_fd() { if (fd_ != -1) close(fd_); }
    unique_fd(const unique_fd&) = delete;
    operator int() const { return fd_; }
    int get() const { return fd_; }
  private:
    int fd_;
};
}  // namespace android::base
