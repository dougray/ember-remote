package org.embertv.home;

/**
 * Whether the rows must be rebuilt. Home opens often (every Home press,
 * every exit from an app), so rows are rebuilt only when the Mac sent new
 * rows (the file changed) or an app was installed, updated or removed.
 */
final class Freshness {
    private long configStamp = Long.MIN_VALUE;
    private boolean packagesDirty = true;

    synchronized void packagesChanged() { packagesDirty = true; }

    synchronized boolean needsRebuild(long configModified) {
        boolean rebuild = packagesDirty || configModified != configStamp;
        configStamp = configModified;
        packagesDirty = false;
        return rebuild;
    }
}
