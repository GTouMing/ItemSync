package github.gtouming.itemsync.desktop;

import github.gtouming.itemsync.platform.desktop.WindowsAutostart;

import java.io.IOException;
import java.util.function.Supplier;

final class ManagementAutostart {
    record State(boolean enabled, boolean canEnable) {}

    interface StartupEntry {
        boolean isEnabled() throws IOException;
        void enable(String command) throws IOException;
        void disable() throws IOException;
    }

    private final Supplier<String> command;
    private final StartupEntry entry;

    ManagementAutostart(Supplier<String> command, StartupEntry entry) {
        this.command = command;
        this.entry = entry;
    }

    static ManagementAutostart windows(DesktopService service) {
        if (!WindowsAutostart.isSupported()) return null;
        return new ManagementAutostart(() -> {
            var config = service.configuration();
            return AutostartCommand.resolve(config.launchCommand(), AutostartCommand.currentExecutable(), config.dataDir());
        }, new StartupEntry() {
            @Override public boolean isEnabled() throws IOException { return WindowsAutostart.isEnabled(); }
            @Override public void enable(String command) throws IOException { WindowsAutostart.enable(command); }
            @Override public void disable() throws IOException { WindowsAutostart.disable(); }
        });
    }

    State read() throws IOException {
        return new State(entry.isEnabled(), command.get() != null);
    }

    State update(boolean requested) throws IOException {
        String resolved = command.get();
        boolean enabled = entry.isEnabled();
        if (requested != enabled) {
            if (requested && resolved != null) {
                entry.enable(resolved);
                enabled = true;
            } else if (!requested) {
                entry.disable();
                enabled = false;
            }
        }
        return new State(enabled, resolved != null);
    }
}
