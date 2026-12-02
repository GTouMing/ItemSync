package github.gtouming.itemsync.desktop;

import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

class DesktopInstanceTest {
    @TempDir Path dataDir;

    @Test
    void coalescesForegroundLaunchesWithoutActivatingForBackgroundLaunch() throws Exception {
        try (DesktopInstance primary = DesktopInstance.start(dataDir, false)) {
            assertNotNull(primary);
            assertNull(DesktopInstance.start(dataDir, false));
            assertFalse(primary.takeOpenRequest());
            assertNull(DesktopInstance.start(dataDir, true));
            assertNull(DesktopInstance.start(dataDir, true));
            assertTrue(primary.takeOpenRequest());
            assertFalse(primary.takeOpenRequest());
        }
    }

    @Test
    void replacementDoesNotReplayOldActivation() throws Exception {
        try (DesktopInstance primary = DesktopInstance.start(dataDir, true)) {
            assertNotNull(primary);
            assertNull(DesktopInstance.start(dataDir, true));
        }
        try (DesktopInstance replacement = DesktopInstance.start(dataDir, false)) {
            assertNotNull(replacement);
            assertFalse(replacement.takeOpenRequest());
        }
    }
}
