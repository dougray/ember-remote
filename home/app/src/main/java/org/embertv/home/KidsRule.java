package org.embertv.home;

/**
 * Whether this profile gets the locked-down kids screen. The owner decides
 * per profile ("kids" in its config). A config from before that switch
 * existed keeps the old rule: every profile but the main one is kids.
 */
final class KidsRule {
    private KidsRule() {}

    static boolean isKids(Boolean configKids, boolean systemUser) {
        return configKids == null ? !systemUser : configKids;
    }
}
