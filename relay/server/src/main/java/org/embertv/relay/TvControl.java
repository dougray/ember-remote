package org.embertv.relay;

import java.util.List;

/** One TV, as the API sees it. */
public interface TvControl {
    void send(Command c, String pkg) throws UnreachableException;
    boolean reachable();
    List<App> apps();
}
