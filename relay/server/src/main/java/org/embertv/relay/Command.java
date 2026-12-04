package org.embertv.relay;

import java.util.Locale;
import java.util.Optional;

/** What a watch can ask a TV to do. Wire names are lower snake case: play_pause, open_app. */
public enum Command {
    PLAY_PAUSE, VOLUME_UP, VOLUME_DOWN, UP, DOWN, LEFT, RIGHT, OK, BACK, HOME, POWER, OPEN_APP;

    public static Optional<Command> parse(String wire) {
        if (wire == null || !wire.matches("[a-z_]+")) return Optional.empty();
        try {
            return Optional.of(valueOf(wire.toUpperCase(Locale.ROOT)));
        } catch (IllegalArgumentException e) {
            return Optional.empty();
        }
    }
}
