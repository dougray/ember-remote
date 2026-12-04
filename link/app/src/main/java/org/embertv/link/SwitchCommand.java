package org.embertv.link;

/** The one shell command Ember Link runs on Ember Home's behalf. */
final class SwitchCommand {
    /** Android profile ids are small; anything else is a bad request. */
    static final int MAX_USER = 100_000;

    private SwitchCommand() {}

    static String forUser(int user) {
        return user < 0 || user > MAX_USER ? null : "am switch-user " + user;
    }

    static Integer parse(String s) {
        if (s == null || !s.matches("[0-9]{1,6}")) return null;
        int v = Integer.parseInt(s);
        return v > MAX_USER ? null : v;
    }
}
