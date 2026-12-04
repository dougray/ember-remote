package org.embertv.receiver;

import java.nio.charset.StandardCharsets;

/** The hello message: who this TV is and the largest picture it decodes. */
final class Capabilities {
    private Capabilities() {}

    /** Keys sorted, no spaces: byte-identical to the Mac's Hello encoding. */
    static byte[] helloJson(String name, boolean has4kAvc, boolean hevc) {
        int w = has4kAvc ? 3840 : 1920, h = has4kAvc ? 2160 : 1080;
        String json = "{\"hevc\":" + hevc + ",\"maxHeight\":" + h + ",\"maxWidth\":" + w
                + ",\"name\":\"" + escape(name) + "\",\"version\":" + Wire.VERSION + "}";
        return json.getBytes(StandardCharsets.UTF_8);
    }

    static String escape(String s) {
        StringBuilder b = new StringBuilder();
        for (char c : s.toCharArray()) {
            if (c == '"' || c == '\\') b.append('\\').append(c);
            else if (c < 0x20) b.append(String.format("\\u%04x", (int) c));
            else b.append(c);
        }
        return b.toString();
    }
}
