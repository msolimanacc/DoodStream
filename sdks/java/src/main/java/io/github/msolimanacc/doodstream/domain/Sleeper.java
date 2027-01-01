package io.github.msolimanacc.doodstream.domain;

import java.time.Duration;

/**
 * Injectable sleep hook used by the retry transport so tests can avoid real delays.
 */
@FunctionalInterface
public interface Sleeper {
    void sleep(Duration duration) throws InterruptedException;
}
