package org.embertv.relay;

/** A TV the relay drives. The address is a LAN address; it lives only in relay.json. */
public record Tv(String id, String name, String address, String accent) {}
