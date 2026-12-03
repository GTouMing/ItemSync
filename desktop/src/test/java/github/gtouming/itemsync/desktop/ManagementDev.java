package github.gtouming.itemsync.desktop;

import github.gtouming.itemsync.domain.identity.DeviceId;
import github.gtouming.itemsync.domain.identity.GroupId;
import github.gtouming.itemsync.domain.model.GroupDevice;
import github.gtouming.itemsync.domain.security.NodeUnlockKey;
import github.gtouming.itemsync.platform.desktop.DesktopConfig;
import github.gtouming.itemsync.platform.desktop.DesktopGroup;
import github.gtouming.itemsync.platform.desktop.DesktopSecurity;
import github.gtouming.itemsync.store.metadata.jdbc.JdbcMetadataStore;
import java.awt.Desktop;
import java.awt.desktop.UserSessionEvent;
import java.awt.desktop.UserSessionListener;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.Arrays;
import java.util.Comparator;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import javax.swing.JFileChooser;
import javax.swing.SwingUtilities;

/** Interactive test fixture. Does not accept a user data directory or start LAN discovery. */
public final class ManagementDev {
    private ManagementDev() {}

    public static void main(String[] args) throws Exception {
        Desktop desktop = Desktop.getDesktop();
        if (!desktop.isSupported(Desktop.Action.APP_EVENT_USER_SESSION)) {
            throw new IllegalStateException("Windows user session notifications unavailable");
        }
        Path root = Files.createTempDirectory("itemsync-management-").toRealPath();
        Path data = root.resolve("data");
        GroupId id = GroupId.parse("test0001");
        boolean empty = List.of(args).contains("--empty");
        boolean existingAutostartWithoutCommand = List.of(args).contains("--existing-autostart-without-command");
        DesktopConfig config = DesktopConfig.create(data, empty ? List.of() : List.of(new DesktopGroup(id,
                "联调归档组", root.resolve("sync"), false)), 47800, "", Duration.ofSeconds(30));
        Path database = Files.createDirectories(data.resolve("db")).resolve("itemsync.sqlite");
        try (var store = JdbcMetadataStore.open("jdbc:sqlite:" + database)) {
            if (!empty) store.devices().upsert(new GroupDevice(id, DeviceId.of("fixture-peer"), "联调设备",
                    "fixture-fingerprint", Instant.EPOCH, Instant.EPOCH));
        }
        var key = NodeUnlockKey.generate().keystorePassword();
        DesktopService service;
        try { service = DesktopService.open(config, key); }
        finally { Arrays.fill(key, '\0'); }
        var simulatedEntry = new ManagementAutostart.StartupEntry() {
            private boolean enabled = existingAutostartWithoutCommand;

            @Override public boolean isEnabled() { return enabled; }
            @Override public void enable(String command) { enabled = true; }
            @Override public void disable() { enabled = false; }
        };
        ManagementHttp http = new ManagementHttp(new DesktopSecurity(data), service, () -> {
            var choice = new CompletableFuture<Path>();
            SwingUtilities.invokeLater(() -> {
                try {
                    JFileChooser dialog = new JFileChooser();
                    dialog.setDialogTitle("选择本机同步目录");
                    dialog.setFileSelectionMode(JFileChooser.DIRECTORIES_ONLY);
                    dialog.setAcceptAllFileFilterUsed(false);
                    var approved = dialog.showDialog(null, "选择") == JFileChooser.APPROVE_OPTION;
                    choice.complete(approved ? dialog.getSelectedFile().toPath() : null);
                } catch (RuntimeException | LinkageError failure) { choice.completeExceptionally(failure); }
            });
            return choice;
        }, new ManagementAutostart(() -> existingAutostartWithoutCommand ? null : "ItemSync.exe --background", simulatedEntry));
        var listener = new UserSessionListener() {
            @Override public void userSessionDeactivated(UserSessionEvent event) {
                http.desktopActive(false);
                System.out.println("Management sessions revoked: " + event.getReason());
            }
            @Override public void userSessionActivated(UserSessionEvent event) { http.desktopActive(true); }
        };
        desktop.addAppEventListener(listener);
        Runtime.getRuntime().addShutdownHook(new Thread(() -> {
            desktop.removeAppEventListener(listener);
            http.close(); service.close();
            try (var entries = Files.walk(root)) {
                for (Path path : entries.sorted(Comparator.reverseOrder()).toList()) Files.delete(path);
            } catch (java.io.IOException ex) { System.err.println("Cannot clean temporary management fixture: " + ex.getMessage()); }
        }));
        System.out.println("ItemSync management fixture: " + http.origin());
    }
}
