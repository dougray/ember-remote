package org.embertv.relay;

/** One tile on a TV's Ember Home, as the watch shows it. */
public record App(String label, @com.google.gson.annotations.SerializedName("package") String pkg) {}
