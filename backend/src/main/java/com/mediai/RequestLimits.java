package com.mediai;

import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import org.springframework.stereotype.Component;

/** Process-local, bounded fixed windows. Rejections never extend a window. */
@Component
final class RequestLimits {
    private static final long MINUTE = TimeUnit.MINUTES.toNanos(1);
    private final Map<String, Window> windows = new HashMap<>();
    private record Window(long start, int used) {}

    static final class Limited extends RuntimeException {
        final long seconds;
        Limited(long seconds) { this.seconds = seconds; }
    }

    void check(String key, int limit) { check(key, limit, System.nanoTime()); }

    synchronized void check(String key, int limit, long now) {
        Window w = windows.get(key);
        if (w == null || now - w.start >= MINUTE) {
            if (windows.size() >= 10000) {
                windows.values().removeIf(v -> now - v.start >= MINUTE);
                if (windows.size() >= 10000) throw new Limited(60);
            }
            w = new Window(now, 0);
        }
        if (w.used >= limit) {
            throw new Limited(1 + TimeUnit.NANOSECONDS.toSeconds(MINUTE - (now - w.start) - 1));
        }
        windows.put(key, new Window(w.start, w.used + 1));
    }

    @org.springframework.scheduling.annotation.Scheduled(fixedDelay = 60000)
    synchronized void expire() {
        long now = System.nanoTime();
        windows.values().removeIf(w -> now - w.start >= MINUTE);
    }
}
