package org.embertv.relay;

import java.util.Optional;

/** All the relay's TVs, by id. */
public interface TvControls {
    Optional<TvControl> get(String tvId);

    /** Connects in the background, waiting up to a minute for "Allow USB debugging" on the TV. */
    void prepare(String tvId);
}
