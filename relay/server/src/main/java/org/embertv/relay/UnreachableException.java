package org.embertv.relay;

/** The TV didn't answer: off, asleep without network, or not allowed yet. */
public final class UnreachableException extends Exception {
    public UnreachableException(String message, Throwable cause) { super(message, cause); }
}
