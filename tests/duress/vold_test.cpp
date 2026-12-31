// Runs the key storage code of vold on a mounted ext4 image. See run_vold_test.sh.
#include <fcntl.h>
#include <openssl/evp.h>
#include <openssl/hmac.h>
#include <openssl/rand.h>
#include <sys/stat.h>
#include <sys/wait.h>

#include <filesystem>
#include <fstream>

#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/unique_fd.h>

#include "KeyStorage.h"
#include "Keystore.h"
#include "RandUtils.h"
#include "Utils.h"

namespace fs = std::filesystem;
using namespace android::vold;

static std::string secdiscard_bin;

namespace android::base {
bool ReadFileToString(const std::string& path, std::string* content) {
    std::ifstream f(path, std::ios::binary);
    if (!f) return false;
    content->assign(std::istreambuf_iterator<char>(f), {});
    return true;
}
bool WriteStringToFd(const std::string& content, int fd) {
    const char* p = content.data();
    size_t left = content.size();
    while (left > 0) {
        ssize_t n = TEMP_FAILURE_RETRY(write(fd, p, left));
        if (n == -1) return false;
        p += n;
        left -= n;
    }
    return true;
}
}  // namespace android::base

namespace android::vold {
bool pathExists(const std::string& path) { return access(path.c_str(), F_OK) == 0; }
bool IsSameFile(const std::string& a, const std::string& b) { return fs::equivalent(a, b); }
bool FsyncDirectory(const std::string& dir) {
    base::unique_fd fd(open(dir.c_str(), O_RDONLY | O_DIRECTORY));
    return fd != -1 && fsync(fd) == 0;
}
bool FsyncParentDirectory(const std::string& path) {
    return FsyncDirectory(fs::path(path).parent_path());
}
bool writeStringToFile(const std::string& payload, const std::string& filename) {
    base::unique_fd fd(open(filename.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0600));
    return fd != -1 && base::WriteStringToFd(payload, fd) && fsync(fd) == 0;
}
status_t ForkExecvp(const std::vector<std::string>& args) {
    std::vector<const char*> argv;
    for (auto& a : args) argv.push_back(a.c_str());
    argv.push_back(nullptr);
    std::string bin = args[0] == "/system/bin/secdiscard" ? secdiscard_bin : "/bin/rm";
    pid_t pid = fork();
    if (pid == 0) {
        execv(bin.c_str(), const_cast<char**>(argv.data()));
        _exit(127);
    }
    int status;
    waitpid(pid, &status, 0);
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}
status_t ReadRandomBytes(size_t bytes, std::string& out) {
    out.resize(bytes);
    return RAND_bytes(reinterpret_cast<uint8_t*>(out.data()), bytes) == 1 ? 0 : -1;
}

static std::string derive(const std::string& blob, const std::string& app_id) {
    uint8_t out[32];
    unsigned len;
    HMAC(EVP_sha256(), blob.data(), blob.size(), reinterpret_cast<const uint8_t*>(app_id.data()),
         app_id.size(), out, &len);
    return std::string(reinterpret_cast<char*>(out), len);
}
bool Keystore::generateKey(const km::AuthorizationSet&, std::string* blob) {
    return ReadRandomBytes(256, *blob) == 0;
}
KeystoreOperation Keystore::begin(const std::string& blob, const km::AuthorizationSet& in,
                                  km::AuthorizationSet* out) {
    KeystoreOperation op;
    op.key = derive(blob, in.GetTagValue(km::TAG_APPLICATION_ID)->data);
    op.encrypt = in.GetTagValue(km::TAG_PURPOSE)->data == "e";
    if (op.encrypt) {
        ReadRandomBytes(12, op.nonce);
        out->params.emplace_back(km::TAG_NONCE, op.nonce);
    } else {
        op.nonce = in.GetTagValue(km::TAG_NONCE)->data;
    }
    op.valid = true;
    return op;
}
bool KeystoreOperation::crypt(const std::string& in, std::string* out) {
    auto u8 = [](const std::string& s) { return reinterpret_cast<const uint8_t*>(s.data()); };
    std::unique_ptr<EVP_CIPHER_CTX, decltype(&EVP_CIPHER_CTX_free)> c(EVP_CIPHER_CTX_new(),
                                                                      EVP_CIPHER_CTX_free);
    EVP_CipherInit_ex(c.get(), EVP_aes_256_gcm(), nullptr, u8(key), u8(nonce), encrypt);
    if (!encrypt && in.size() < 16) return valid = false;
    std::string body = encrypt ? in : in.substr(0, in.size() - 16);
    out->resize(body.size());
    int len;
    uint8_t tail[16];
    EVP_CipherUpdate(c.get(), reinterpret_cast<uint8_t*>(out->data()), &len, u8(body), body.size());
    if (!encrypt) {
        std::string tag = in.substr(in.size() - 16);
        EVP_CIPHER_CTX_ctrl(c.get(), EVP_CTRL_GCM_SET_TAG, 16, tag.data());
    }
    if (EVP_CipherFinal_ex(c.get(), tail, &len) != 1) return valid = false;
    if (encrypt) {
        mac.resize(16);
        EVP_CIPHER_CTX_ctrl(c.get(), EVP_CTRL_GCM_GET_TAG, 16, mac.data());
    }
    return true;
}
}  // namespace android::vold

static int failed = 0;
static void check(bool ok, const std::string& what) {
    std::cout << (ok ? "ok    " : "FAIL  ") << what << std::endl;
    failed += !ok;
}

static std::string read(const std::string& path) {
    std::string s;
    if (!android::base::ReadFileToString(path, &s)) std::cerr << "can't read " << path << "\n";
    return s;
}

// Reads the block device without the page cache, like someone with a copy of the flash would.
static bool onDevice(const std::string& device, const std::string& data) {
    sync();
    android::base::unique_fd fd(open(device.c_str(), O_RDONLY | O_DIRECT));
    if (fd == -1) {
        perror(device.c_str());
        exit(2);
    }
    constexpr size_t kChunk = 1 << 20;
    std::unique_ptr<char, decltype(&free)> buf(static_cast<char*>(aligned_alloc(4096, kChunk)), free);
    std::string all;
    ssize_t n;
    while ((n = read(fd, buf.get(), kChunk)) > 0) all.append(buf.get(), n);
    return all.find(data) != std::string::npos;
}

// One 4 KiB block of random data identifies a file, the filesystem may split it between blocks.
static std::vector<std::string> pieces(const std::string& data) {
    std::vector<std::string> v;
    for (size_t i = 0; i < data.size(); i += 4096) v.push_back(data.substr(i, 4096));
    return v;
}
static size_t countOnDevice(const std::string& device, const std::string& data) {
    size_t n = 0;
    for (auto& p : pieces(data)) n += onDevice(device, p);
    return n;
}

int main(int argc, char** argv) {
    if (argc != 4) return 2;
    const std::string device = argv[1], mnt = argv[2];
    secdiscard_bin = argv[3];
    const std::string dir = mnt + "/vold/metadata_encryption";
    fs::create_directories(dir);

    KeyBuffer secret(64, 'k');
    KeyBuffer out;
    const std::string key = dir + "/key";
    check(storeKeyAtomically(key, dir + "/tmp", kEmptyAuthentication, secret), "store a key");
    check(retrieveKey(key, kEmptyAuthentication, &out) && out == secret, "read it back");

    const auto encrypted = read(key + "/encrypted_key");
    const auto secdiscardable = read(key + "/secdiscardable");
    const auto blob = read(key + "/keymaster_key_blob");
    check(countOnDevice(device, encrypted) == 1 && countOnDevice(device, secdiscardable) == 4,
          "control: both files are found on the block device");
    const std::string backup = mnt + "/../backup";
    fs::remove_all(backup);
    fs::copy(key, backup, fs::copy_options::recursive);

    check(overwriteKey(key), "overwriteKey reports success");
    check(Keystore::delete_calls == 0, "overwriteKey doesn't call Keystore");
    check(countOnDevice(device, encrypted) == 0, "encrypted_key is gone from the block device");
    check(countOnDevice(device, secdiscardable) == 0, "secdiscardable is gone from the block device");
    check(read(key + "/keymaster_key_blob") == blob, "Keystore blob is kept for destroyKey");
    check(!retrieveKey(key, kEmptyAuthentication, &out), "key can't be read anymore");

    // Each of the two files is enough on its own, even with a Keymaster that never deletes.
    auto restore = [&](const char* f) {
        fs::copy_file(backup + "/" + f, key + "/" + f, fs::copy_options::overwrite_existing);
    };
    const auto zeros = read(key + "/secdiscardable");
    restore("encrypted_key");
    check(!retrieveKey(key, kEmptyAuthentication, &out), "still unreadable with only encrypted_key restored");
    check(overwriteKey(key), "overwrite again");
    restore("secdiscardable");
    check(!retrieveKey(key, kEmptyAuthentication, &out), "still unreadable with only secdiscardable restored");
    restore("encrypted_key");
    check(retrieveKey(key, kEmptyAuthentication, &out) && out == secret,
          "known limit: a copy of both files made earlier still works with this Keymaster");

    check(overwriteKey(key), "overwrite again");
    check(destroyKey(key) && !pathExists(key), "destroyKey still works afterwards");
    check(Keystore::delete_calls == 1, "destroyKey still asks Keystore to delete the key");

    // Failures must be reported, the caller decides on them.
    check(!overwriteKey(key), "missing key is reported");
    check(storeKeyAtomically(key, dir + "/tmp", kEmptyAuthentication, secret), "store another key");
    const auto good = secdiscard_bin;
    const auto encrypted2 = read(key + "/encrypted_key");
    const auto secdiscardable2 = read(key + "/secdiscardable");
    secdiscard_bin = "/bin/false";
    check(overwriteKey(key) && countOnDevice(device, encrypted2) == 0 &&
                  countOnDevice(device, secdiscardable2) == 0,
          "works without secdiscard");
    secdiscard_bin = good;
    check(destroyKey(key), "clean up");
    fs::remove_all(backup);

    std::cout << (failed ? "FAILED" : "passed") << std::endl;
    return failed != 0;
}
