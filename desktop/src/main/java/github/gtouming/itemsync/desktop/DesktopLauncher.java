package github.gtouming.itemsync.desktop;

import github.gtouming.itemsync.platform.desktop.PathSupport;
import java.awt.Desktop;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;

/**
 * The desktop entry point. It starts the sync device and the loopback management server and
 * then stays alive on the tray; there is no application window.
 */
public final class DesktopLauncher {

    private static final System.Logger LOG = System.getLogger(DesktopLauncher.class.getName());

    private DesktopLauncher() {
    }

    public static void main(String[] args) {
        List<String> arguments = List.of(args);
        boolean background = arguments.contains(AutostartCommand.BACKGROUND);
        Path dataDir = parseDataDir(arguments);
        if (dataDir == null) {
            fail("无法创建数据目录");
            return;
        }
        // Browsing and the lock screen notification are both required by the runtime.
        if (!Desktop.isDesktopSupported()
                || !Desktop.getDesktop().isSupported(Desktop.Action.BROWSE)
                || !Desktop.getDesktop().isSupported(Desktop.Action.APP_EVENT_USER_SESSION)) {
            fail("当前 Windows 会话不支持浏览器管理或锁屏通知");
            return;
        }
        DesktopRuntime runtime;
        try {
            runtime = DesktopRuntime.start(dataDir, background);
        } catch (Exception failure) {
            LOG.log(System.Logger.Level.ERROR, "ItemSync failed to start", failure);
            fail("启动失败: " + failure.getMessage());
            return;
        }
        if (runtime == null) {
            // Another launch already owns this installation; it will open the page itself.
            return;
        }
        Runtime.getRuntime().addShutdownHook(new Thread(runtime::close, "itemsync-shutdown"));
        // The scheduler and the tray keep the process alive; main must not return early.
        awaitForever();
    }

    private static void awaitForever() {
        try {
            Thread.currentThread().join();
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
        }
    }

    private static void fail(String message) {
        LOG.log(System.Logger.Level.ERROR, message);
        javax.swing.JOptionPane.showMessageDialog(null, message, "ItemSync",
                javax.swing.JOptionPane.ERROR_MESSAGE);
    }

    private static Path parseDataDir(List<String> args) {
        for (int i = 0; i < args.size(); i++) {
            if ("--data".equals(args.get(i)) && i + 1 < args.size()) {
                Path data = PathSupport.expandUser(args.get(i + 1)).toAbsolutePath();
                try {
                    Files.createDirectories(data);
                } catch (Exception e) {
                    return null;
                }
                return data;
            }
        }
        String localAppData = System.getenv("LOCALAPPDATA");
        Path base = localAppData == null || localAppData.isBlank()
                ? Path.of(System.getProperty("user.home"))
                : Path.of(localAppData);
        Path data = base.resolve("ItemSync").toAbsolutePath();
        try {
            Files.createDirectories(data);
        } catch (Exception e) {
            return null;
        }
        return data;
    }
}
