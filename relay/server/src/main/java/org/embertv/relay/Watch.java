package org.embertv.relay;

import java.util.List;

/** A paired watch. Only the token's hash is kept. */
public record Watch(String id, String name, String tokenHash, List<String> tvIds, long pairedAt) {}
