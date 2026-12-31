// Stands in for keystore2 and the Keymaster of the tablet. It behaves like the worst case for the
// duress PIN: a request to delete a key is ignored, so an old key blob keeps working. Like the real
// one it only uses a key when it gets the same APPLICATION_ID as at generation.
#pragma once
#include <functional>
#include <iterator>
#include <map>
#include <memory>
#include <optional>
#include <string>
#include <vector>
#include "KeyBuffer.h"

namespace android::vold {

constexpr size_t AES_KEY_BYTES = 32;

namespace km {
enum Tag { TAG_APPLICATION_ID, TAG_NONCE, TAG_PURPOSE, TAG_NO_AUTH_REQUIRED, TAG_ROLLBACK_RESISTANCE };
enum class KeyPurpose { ENCRYPT, DECRYPT };
struct BlobView {
    std::string data;
    const std::string& get() const { return data; }
};
struct AuthorizationSet {
    std::vector<std::pair<Tag, std::string>> params;
    using It = std::vector<std::pair<Tag, std::string>>::const_iterator;
    It begin() const { return params.begin(); }
    It end() const { return params.end(); }
    void append(It b, It e) { params.insert(params.end(), b, e); }
    std::optional<BlobView> GetTagValue(Tag tag) const {
        for (auto& [t, v] : params)
            if (t == tag) return BlobView{v};
        return std::nullopt;
    }
};
struct AuthorizationSetBuilder : AuthorizationSet {
    AuthorizationSetBuilder& AesEncryptionKey(int) { return *this; }
    AuthorizationSetBuilder& GcmModeMinMacLen(int) { return *this; }
    AuthorizationSetBuilder& GcmModeMacLen(int) { return *this; }
    AuthorizationSetBuilder& Authorization(Tag t, const std::string& v = "") {
        params.emplace_back(t, v);
        return *this;
    }
    AuthorizationSetBuilder& Authorization(Tag t, KeyPurpose p) {
        return Authorization(t, p == KeyPurpose::ENCRYPT ? "e" : "d");
    }
};
}  // namespace km

class KeystoreOperation {
  public:
    explicit operator bool() const { return valid; }
    std::optional<std::string> getUpgradedBlob() const { return std::nullopt; }
    template <class TI, class TO>
    bool updateCompletely(TI& input, TO* output) {
        std::string in(input.data(), input.size()), out;
        if (!crypt(in, &out)) return false;
        output->assign(out.begin(), out.end());
        return true;
    }
    bool finish(std::string* output) {
        if (output) *output = mac;
        return valid;
    }

    bool valid = false, encrypt = false;
    std::string key, nonce, mac;

  private:
    bool crypt(const std::string& in, std::string* out);
};

class Keystore {
  public:
    explicit operator bool() { return true; }
    bool generateKey(const km::AuthorizationSet& params, std::string* blob);
    bool deleteKey(const std::string&) {
        delete_calls++;
        return true;
    }
    KeystoreOperation begin(const std::string& blob, const km::AuthorizationSet& in,
                            km::AuthorizationSet* out);
    static inline int delete_calls = 0;
};

}  // namespace android::vold
