package basalt.note;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URI;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.Base64;
import java.util.HexFormat;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * Text notes for Cryptgeon (github.com/cupcakearmy/cryptgeon) that can be read once. The key is
 * made here and only becomes part of the link, after the "#". Browsers don't send that part to the
 * server.
 *
 * <p>Version 2 of the server and version 3 use different formats, both are supported.
 */
final class Cryptgeon {
    private static final int KEY_SIZE = 32;
    private static final int TIMEOUT = 20_000;
    private static final int LARGEST_ANSWER = 64 * 1024;
    private static final Pattern VERSION = Pattern.compile("\"version\"\\s*:\\s*\"(\\d+)\\.");
    private static final Pattern JSON_ID = Pattern.compile("\\{\\s*\"id\"\\s*:\\s*\"([0-9A-Za-z]+)\"\\s*\\}");
    private static final Pattern ID = Pattern.compile("[0-9A-Za-z]+");
    private static final SecureRandom RANDOM = new SecureRandom();

    private Cryptgeon() {
    }

    /** Returns the link to the note. */
    static String send(String server, String text) throws IOException, GeneralSecurityException {
        byte[] key = random(KEY_SIZE);
        String id = usesVersion3(server) ? send3(server, text, key) : send2(server, text, key);
        return server + "/note/" + id + "#" + HexFormat.of().formatHex(key);
    }

    private static boolean usesVersion3(String server) throws IOException {
        // Version 2 answers unknown addresses with its web page and 404.
        for (String path : new String[] {"/api/v3/status", "/api/status"}) {
            byte[] answer = request(server + path, null, null);
            if (answer != null) {
                Matcher version = VERSION.matcher(new String(answer, StandardCharsets.UTF_8));
                if (version.find()) {
                    switch (version.group(1)) {
                        case "2":
                            return false;
                        case "3":
                            return true;
                        default:
                            throw new IOException("unknown version");
                    }
                }
            }
        }
        throw new IOException("not a Cryptgeon server");
    }

    private static String send2(String server, String text, byte[] key)
            throws IOException, GeneralSecurityException {
        // Only Base64 and "-" in the contents, so nothing has to be escaped.
        String note = "{\"contents\":\"" + encrypt2(text, key, random(12))
                + "\",\"views\":1,\"meta\":\"{\\\"type\\\":\\\"text\\\"}\"}";
        byte[] answer = request(server + "/api/notes/", "application/json",
                note.getBytes(StandardCharsets.UTF_8));
        Matcher id = JSON_ID.matcher(
                answer == null ? "" : new String(answer, StandardCharsets.UTF_8).trim());
        if (!id.matches()) {
            throw new IOException("unexpected answer");
        }
        return id.group(1);
    }

    /** AES-GCM, name of the algorithm, nonce and ciphertext in Base64. */
    static String encrypt2(String text, byte[] key, byte[] nonce) throws GeneralSecurityException {
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, new SecretKeySpec(key, "AES"),
                new GCMParameterSpec(128, nonce));
        Base64.Encoder base64 = Base64.getEncoder();
        return base64.encodeToString("AES-GCM".getBytes(StandardCharsets.UTF_8))
                + "--" + base64.encodeToString(nonce)
                + "--" + base64.encodeToString(cipher.doFinal(text.getBytes(StandardCharsets.UTF_8)));
    }

    private static String send3(String server, String text, byte[] key)
            throws IOException, GeneralSecurityException {
        byte[] answer = request(server + "/api/v3/notes", "application/msgpack",
                note3(encrypt3(text, key, random(24))));
        // {"id": string} in MessagePack
        byte[] start = {(byte) 0x81, (byte) 0xa2, 'i', 'd'};
        if (answer == null || answer.length < start.length + 2
                || !Arrays.equals(start, Arrays.copyOf(answer, start.length))) {
            throw new IOException("unexpected answer");
        }
        int type = answer[4] & 0xff;
        int from = type == 0xd9 ? 6 : type == 0xda ? 7 : 5;
        int length = type == 0xd9 ? answer[5] & 0xff
                : type == 0xda ? (answer[5] & 0xff) << 8 | (answer[6] & 0xff)
                : type >= 0xa0 && type <= 0xbf ? type & 0x1f : -1;
        if (length != answer.length - from) {
            throw new IOException("unexpected answer");
        }
        String id = new String(answer, from, length, StandardCharsets.US_ASCII);
        if (!ID.matcher(id).matches()) {
            throw new IOException("unexpected answer");
        }
        return id;
    }

    /** {"meta": {"views": 1, "extra": no bytes}, "data": bytes} in MessagePack. */
    static byte[] note3(byte[] data) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.write(0x82);
        string(out, "meta");
        out.write(0x82);
        string(out, "views");
        out.write(1);
        string(out, "extra");
        out.write(0xc4);
        out.write(0);
        string(out, "data");
        out.write(0xc6);
        out.writeBytes(ByteBuffer.allocate(4).putInt(data.length).array());
        out.writeBytes(data);
        return out.toByteArray();
    }

    /** {"type": "text", "data": text} in MessagePack, LZ4 and XChaCha20-Poly1305. */
    static byte[] encrypt3(String text, byte[] key, byte[] nonce) throws GeneralSecurityException {
        ByteArrayOutputStream content = new ByteArrayOutputStream();
        content.write(0x82);
        string(content, "type");
        string(content, "text");
        string(content, "data");
        string(content, text);

        // XChaCha20 is ChaCha20 with a key made from the first 16 bytes of the nonce.
        byte[] shortNonce = new byte[12];
        System.arraycopy(nonce, 16, shortNonce, 4, 8);
        Cipher cipher = Cipher.getInstance("ChaCha20-Poly1305");
        cipher.init(Cipher.ENCRYPT_MODE,
                new SecretKeySpec(hchacha20(key, Arrays.copyOf(nonce, 16)), "ChaCha20"),
                new IvParameterSpec(shortNonce));
        byte[] encrypted = cipher.doFinal(lz4(content.toByteArray()));
        byte[] result = Arrays.copyOf(nonce, nonce.length + encrypted.length);
        System.arraycopy(encrypted, 0, result, nonce.length, encrypted.length);
        return result;
    }

    private static void string(ByteArrayOutputStream out, String value) {
        byte[] bytes = value.getBytes(StandardCharsets.UTF_8);
        if (bytes.length < 32) {
            out.write(0xa0 | bytes.length);
        } else {
            out.write(0xdb);
            out.writeBytes(ByteBuffer.allocate(4).putInt(bytes.length).array());
        }
        out.writeBytes(bytes);
    }

    /** An LZ4 frame with uncompressed blocks. A note is too short for compression to matter. */
    static byte[] lz4(byte[] data) {
        final int blockSize = 64 * 1024;
        ByteBuffer out = ByteBuffer.allocate(
                data.length + 11 + 4 * ((data.length + blockSize - 1) / blockSize))
                .order(ByteOrder.LITTLE_ENDIAN);
        out.putInt(0x184d2204);
        // Version 1 with independent blocks, at most 64 KiB each. The last byte is their checksum,
        // the second byte of the XXH32 of these two.
        out.put((byte) 0x60).put((byte) 0x40).put((byte) 0x82);
        for (int start = 0; start < data.length; start += blockSize) {
            int size = Math.min(blockSize, data.length - start);
            out.putInt(size | 0x80000000);
            out.put(data, start, size);
        }
        out.putInt(0);
        return out.array();
    }

    /** draft-irtf-cfrg-xchacha, section 2.2. */
    static byte[] hchacha20(byte[] key, byte[] nonce) {
        int[] s = new int[16];
        ByteBuffer.wrap("expand 32-byte k".getBytes(StandardCharsets.US_ASCII))
                .order(ByteOrder.LITTLE_ENDIAN).asIntBuffer().get(s, 0, 4);
        ByteBuffer.wrap(key).order(ByteOrder.LITTLE_ENDIAN).asIntBuffer().get(s, 4, 8);
        ByteBuffer.wrap(nonce).order(ByteOrder.LITTLE_ENDIAN).asIntBuffer().get(s, 12, 4);
        for (int i = 0; i < 10; i++) {
            for (int column = 0; column < 4; column++) {
                quarter(s, column, 4 + column, 8 + column, 12 + column);
            }
            for (int column = 0; column < 4; column++) {
                quarter(s, column, 4 + (column + 1) % 4, 8 + (column + 2) % 4, 12 + (column + 3) % 4);
            }
        }
        ByteBuffer out = ByteBuffer.allocate(32).order(ByteOrder.LITTLE_ENDIAN);
        for (int i : new int[] {0, 1, 2, 3, 12, 13, 14, 15}) {
            out.putInt(s[i]);
        }
        return out.array();
    }

    private static void quarter(int[] s, int a, int b, int c, int d) {
        s[a] += s[b];
        s[d] = Integer.rotateLeft(s[d] ^ s[a], 16);
        s[c] += s[d];
        s[b] = Integer.rotateLeft(s[b] ^ s[c], 12);
        s[a] += s[b];
        s[d] = Integer.rotateLeft(s[d] ^ s[a], 8);
        s[c] += s[d];
        s[b] = Integer.rotateLeft(s[b] ^ s[c], 7);
    }

    private static byte[] random(int size) {
        byte[] bytes = new byte[size];
        RANDOM.nextBytes(bytes);
        return bytes;
    }

    /** Returns the answer, or null when the server has no such address. Body null means GET. */
    private static byte[] request(String address, String type, byte[] body) throws IOException {
        HttpURLConnection connection =
                (HttpURLConnection) URI.create(address).toURL().openConnection();
        try {
            connection.setConnectTimeout(TIMEOUT);
            connection.setReadTimeout(TIMEOUT);
            connection.setInstanceFollowRedirects(false);
            connection.setUseCaches(false);
            // Android would send the model and the version of the system otherwise.
            connection.setRequestProperty("User-Agent", "Mozilla/5.0");
            if (body != null) {
                connection.setRequestMethod("POST");
                connection.setDoOutput(true);
                connection.setRequestProperty("Content-Type", type);
                connection.setFixedLengthStreamingMode(body.length);
                try (OutputStream out = connection.getOutputStream()) {
                    out.write(body);
                }
            }
            int status = connection.getResponseCode();
            if (status == HttpURLConnection.HTTP_NOT_FOUND) {
                return null;
            }
            if (status != HttpURLConnection.HTTP_OK) {
                throw new IOException("status " + status);
            }
            try (InputStream in = connection.getInputStream()) {
                byte[] answer = in.readNBytes(LARGEST_ANSWER + 1);
                if (answer.length > LARGEST_ANSWER) {
                    throw new IOException("answer too long");
                }
                return answer;
            }
        } finally {
            connection.disconnect();
        }
    }
}
