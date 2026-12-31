package basalt.note;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HexFormat;

/** Called by tests/test_note.py: known results, a file with samples, or a note on a server. */
public final class CryptgeonTest {
    private static final HexFormat HEX = HexFormat.of();

    public static void main(String[] args) throws Exception {
        if (args[0].equals("send")) {
            System.out.println(Cryptgeon.send(args[1], args[2]));
            return;
        }
        // draft-irtf-cfrg-xchacha-03, section 2.2.1
        String subkey = HEX.formatHex(Cryptgeon.hchacha20(range(32),
                HEX.parseHex("000000090000004a0000000031415927")));
        if (!subkey.equals("82413b4227b27bfed30e42508a877d73a0f9e4d58a74a853c12ec41326d3ecdc")) {
            throw new AssertionError(subkey);
        }
        // Per line: key, note of version 2, body of version 3. One line for each file.
        for (String file : args) {
            String text = Files.readString(Path.of(file));
            byte[] nonce = new byte[24];
            nonce[0] = 1;
            nonce[20] = 2;
            System.out.println(HEX.formatHex(range(32)) + " "
                    + Cryptgeon.encrypt2(text, range(32), new byte[12]) + " "
                    + HEX.formatHex(Cryptgeon.note3(Cryptgeon.encrypt3(text, range(32), nonce))));
        }
    }

    private static byte[] range(int size) {
        byte[] bytes = new byte[size];
        for (int i = 0; i < size; i++) {
            bytes[i] = (byte) i;
        }
        return bytes;
    }
}
