package github.gtouming.itemsync.desktop;

import github.gtouming.itemsync.domain.security.NodeUnlockKey;
import github.gtouming.itemsync.sync.engine.SyncRunResult;
import github.gtouming.itemsync.platform.desktop.DesktopConfig;
import github.gtouming.itemsync.platform.desktop.DesktopSecurity;
import github.gtouming.itemsync.transport.tls.TlsIdentity;
import java.awt.AWTException;
import java.awt.BasicStroke;
import java.awt.Color;
import java.awt.Desktop;
import java.awt.Font;
import java.awt.Graphics2D;
import java.awt.RenderingHints;
import java.awt.SystemTray;
import java.awt.TrayIcon;
import java.awt.desktop.UserSessionEvent;
import java.awt.desktop.UserSessionListener;
import java.awt.image.BufferedImage;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;

/**
 * The desktop process: it owns the sync device, the loopback management server and the tray
 * icon. It has no window of its own; every operation lives in the browser page served by
 * {@link ManagementHttp}.
 */
public final class DesktopRuntime implements AutoCloseable {

    private static final System.Logger LOG = System.getLogger(DesktopRuntime.class.getName());

    private final DesktopConfig config;
    private final DesktopSecurity security;
    private final DesktopService service;
    private final DesktopInstance instance;
    private final ManagementHttp management;
    private final UserSessionListener sessionListener;
    private final ScheduledExecutorService scheduler;
    private final ExecutorService worker;
    private TrayIcon trayIcon;
    private volatile boolean exiting;

    private DesktopRuntime(DesktopConfig config, DesktopSecurity security, DesktopService service,
                           DesktopInstance instance, ManagementHttp management,
                           UserSessionListener sessionListener,
                           ScheduledExecutorService scheduler, ExecutorService worker) {
        this.config = config;
        this.security = security;
        this.service = service;
        this.instance = instance;
        this.management = management;
        this.sessionListener = sessionListener;
        this.scheduler = scheduler;
        this.worker = worker;
    }

    /**
     * Opens the installation and starts the services this process owns. Returns null when
     * another launch already holds the single instance lock.
     */
    static DesktopRuntime start(Path dataDir, boolean background) throws Exception {
        DesktopInstance instance = DesktopInstance.start(dataDir, !background);
        if (instance == null) {
            return null;
        }
        DesktopSecurity security = new DesktopSecurity(dataDir);
        DesktopConfig config = Files.exists(dataDir.resolve(DesktopConfig.FILE_NAME))
                ? DesktopConfig.load(dataDir)
                : DesktopConfig.createEmpty(dataDir);
        char[] secret = identitySecret(security, dataDir);
        DesktopService service;
        try {
            service = DesktopService.open(config, secret);
        } finally {
            Arrays.fill(secret, '\0');
        }
        ScheduledExecutorService scheduler = Executors.newSingleThreadScheduledExecutor(
                runnable -> daemon(runnable, "itemsync-desktop-scheduler"));
        ExecutorService worker = Executors.newSingleThreadExecutor(
                runnable -> daemon(runnable, "itemsync-desktop-worker"));
        ManagementHttp management;
        UserSessionListener listener;
        try {
            DirectoryPicker picker = new DirectoryPicker();
            management = new ManagementHttp(security, service, picker::choose,
                    ManagementAutostart.windows(service));
            listener = new UserSessionListener() {
                @Override public void userSessionDeactivated(UserSessionEvent event) {
                    management.desktopActive(false);
                }

                @Override public void userSessionActivated(UserSessionEvent event) {
                    management.desktopActive(true);
                }
            };
            Desktop.getDesktop().addAppEventListener(listener);
        } catch (IOException | RuntimeException failure) {
            worker.shutdownNow();
            scheduler.shutdownNow();
            service.close();
            instance.close();
            throw failure;
        }
        DesktopRuntime runtime = new DesktopRuntime(config, security, service, instance, management,
                listener, scheduler, worker);
        runtime.startBackgroundWork();
        runtime.installTray();
        if (!background) {
            runtime.openManagement();
        }
        return runtime;
    }

    private void startBackgroundWork() {
        scheduler.scheduleWithFixedDelay(this::reconcileTrustedPeers, 10, 10, TimeUnit.SECONDS);
        scheduler.scheduleWithFixedDelay(this::pollActivation, 0, 500, TimeUnit.MILLISECONDS);
    }

    private void pollActivation() {
        try {
            if (instance.takeOpenRequest()) {
                openManagement();
            }
        } catch (IOException failure) {
            if (!exiting) {
                LOG.log(System.Logger.Level.WARNING, "Cannot read desktop activation", failure);
            }
        }
    }

    private void reconcileTrustedPeers() {
        try {
            service.reconcileTrustedPeers();
            service.refreshRemoteTrust();
        } catch (RuntimeException ignored) {
            // retry on the next background pass
        }
    }

    void openManagement() {
        if (exiting) {
            return;
        }
        try {
            Desktop.getDesktop().browse(management.origin());
        } catch (IOException | UnsupportedOperationException failure) {
            report("无法打开默认浏览器，请检查 Windows 的默认浏览器设置。", failure);
        }
    }

    /**
     * Tells the user something the page cannot: this runs when the page itself could not be
     * opened, or from the tray. Without it a failure is only a silent log line.
     */
    private void report(String message, Throwable failure) {
        LOG.log(System.Logger.Level.WARNING, message, failure);
        if (trayIcon != null) {
            trayIcon.displayMessage("ItemSync", message, TrayIcon.MessageType.WARNING);
            return;
        }
        javax.swing.SwingUtilities.invokeLater(() ->
                javax.swing.JOptionPane.showMessageDialog(null, message, "ItemSync",
                        javax.swing.JOptionPane.WARNING_MESSAGE));
    }

    /**
     * Runs one sync for the tray item. The page is the primary trigger; this only exists so a
     * user who has the page closed can still ask for a sync without reopening it.
     */
    void syncAll() {
        worker.execute(() -> {
            try {
                List<SyncRunResult> runs = service.syncAllNow();
                LOG.log(System.Logger.Level.INFO, "Tray sync finished: {0} run(s)", runs.size());
            } catch (IOException | RuntimeException failure) {
                report("同步未能完成：" + failure.getMessage(), failure);
            }
        });
    }

    private void installTray() {
        if (!SystemTray.isSupported()) {
            return;
        }
        TrayIcon icon = new TrayIcon(trayImage(), "ItemSync");
        icon.setImageAutoSize(true);
        icon.addActionListener(action -> openManagement());
        // The menu is built when it opens, so it reflects whether a sync is available now.
        // An AWT PopupMenu draws with a font that has no CJK coverage on Windows, which shows
        // the labels as boxes; a Swing menu lets the font be chosen explicitly.
        icon.addMouseListener(new java.awt.event.MouseAdapter() {
            @Override public void mouseReleased(java.awt.event.MouseEvent event) {
                if (event.isPopupTrigger()) showTrayMenu(icon, event);
            }
        });
        try {
            SystemTray.getSystemTray().add(icon);
            trayIcon = icon;
        } catch (AWTException failure) {
            LOG.log(System.Logger.Level.WARNING, "Cannot install the tray icon", failure);
        }
    }

    private void showTrayMenu(TrayIcon icon, java.awt.event.MouseEvent event) {
        Font font = trayFont();
        javax.swing.JPopupMenu menu = new javax.swing.JPopupMenu();
        menu.setLightWeightPopupEnabled(false);
        menu.setFont(font);
        menu.setBackground(new Color(0xFBFAF6));
        menu.setBorder(javax.swing.BorderFactory.createLineBorder(new Color(0xD9D3C7)));
        menu.add(trayItem("打开管理页", font, this::openManagement));
        menu.add(trayItem("全部同步", font, this::syncAll));
        menu.addSeparator();
        menu.add(trayItem("退出", font, () -> {
            exiting = true;
            close();
            System.exit(0);
        }));
        // The owner window exists only so the menu can dismiss on an outside click; it is
        // disposed once the menu closes, not while it is still showing.
        javax.swing.JFrame owner = new javax.swing.JFrame();
        owner.setUndecorated(true);
        owner.setType(java.awt.Window.Type.UTILITY);
        owner.setLocation(event.getXOnScreen(), event.getYOnScreen());
        owner.setVisible(true);
        menu.addPopupMenuListener(new javax.swing.event.PopupMenuListener() {
            @Override public void popupMenuWillBecomeVisible(javax.swing.event.PopupMenuEvent e) { }
            @Override public void popupMenuWillBecomeInvisible(javax.swing.event.PopupMenuEvent e) {
                javax.swing.SwingUtilities.invokeLater(owner::dispose);
            }
            @Override public void popupMenuCanceled(javax.swing.event.PopupMenuEvent e) {
                javax.swing.SwingUtilities.invokeLater(owner::dispose);
            }
        });
        menu.show(owner, 0, 0);
    }

    private static javax.swing.JMenuItem trayItem(String text, Font font, Runnable action) {
        javax.swing.JMenuItem item = new javax.swing.JMenuItem(text);
        item.setFont(font);
        item.setBackground(new Color(0xFBFAF6));
        item.setForeground(new Color(0x171B1E));
        item.setBorderPainted(false);
        item.addActionListener(clicked -> action.run());
        return item;
    }

    /** A font that can actually draw Chinese; the platform default may not. */
    private static Font trayFont() {
        String[] candidates = {"Microsoft YaHei UI", "Microsoft YaHei", "SimSun",
                "Noto Sans CJK SC"};
        for (String name : candidates) {
            Font font = new Font(name, Font.PLAIN, 12);
            if (font.canDisplay('中')) {
                return font;
            }
        }
        return new Font(Font.DIALOG, Font.PLAIN, 12);
    }

    /** The tray mark: a bidirectional arrow on the paper surface, drawn at 16px. */
    private static BufferedImage trayImage() {
        BufferedImage image = new BufferedImage(16, 16, BufferedImage.TYPE_INT_ARGB);
        Graphics2D graphics = image.createGraphics();
        graphics.setRenderingHint(RenderingHints.KEY_ANTIALIASING,
                RenderingHints.VALUE_ANTIALIAS_ON);
        graphics.setColor(new Color(0xF4F1EA));
        graphics.fillRoundRect(0, 0, 16, 16, 4, 4);
        graphics.setStroke(new BasicStroke(1.6f, BasicStroke.CAP_ROUND, BasicStroke.JOIN_ROUND));
        graphics.setColor(new Color(0x171B1E));
        graphics.drawLine(3, 6, 12, 6);
        graphics.drawLine(9, 4, 12, 6);
        graphics.drawLine(9, 8, 12, 6);
        graphics.setColor(new Color(0xB45309));
        graphics.drawLine(4, 10, 13, 10);
        graphics.drawLine(4, 10, 7, 8);
        graphics.drawLine(4, 10, 7, 12);
        graphics.dispose();
        return image;
    }

    /**
     * The identity secret: the DPAPI-backed NUK, a migrated legacy password, or a fresh one.
     * The legacy password may come from the environment so a headless migration needs no UI.
     */
    private static char[] identitySecret(DesktopSecurity security, Path dataDir) throws Exception {
        char[] nuk = security.loadNuk();
        if (nuk != null) {
            return nuk;
        }
        if (Files.isRegularFile(dataDir.resolve("identity.p12"))) {
            String legacy = System.getenv("ITEMS_SYNC_PASSWORD");
            if (legacy == null || legacy.isEmpty()) {
                legacy = promptLegacyPassword();
            }
            if (legacy == null || legacy.isEmpty()) {
                throw new IOException("未输入旧身份口令，无法解锁本机身份");
            }
            try {
                TlsIdentity.load(dataDir.resolve("identity.p12"), legacy.toCharArray());
            } catch (Exception e) {
                throw new IOException("旧身份口令不正确", e);
            }
            security.saveNuk(legacy.toCharArray());
            return legacy.toCharArray();
        }
        char[] generated = NodeUnlockKey.generate().keystorePassword();
        security.saveNuk(generated);
        return generated;
    }

    /**
     * Asks once for the password of a pre-NUK identity. This runs before any window exists, so
     * it is a plain modal prompt rather than part of the management page.
     */
    private static String promptLegacyPassword() {
        javax.swing.JPasswordField field = new javax.swing.JPasswordField(24);
        javax.swing.JLabel label = new javax.swing.JLabel("身份密钥口令（只会要求这一次）");
        label.setLabelFor(field);
        field.getAccessibleContext().setAccessibleName("身份密钥口令");
        javax.swing.JPanel panel = new javax.swing.JPanel(new java.awt.GridLayout(0, 1, 0, 6));
        panel.add(label);
        panel.add(field);
        int choice = javax.swing.JOptionPane.showConfirmDialog(null, panel, "ItemSync 迁移",
                javax.swing.JOptionPane.OK_CANCEL_OPTION, javax.swing.JOptionPane.PLAIN_MESSAGE);
        if (choice != javax.swing.JOptionPane.OK_OPTION) {
            return null;
        }
        char[] secret = field.getPassword();
        try {
            return new String(secret);
        } finally {
            Arrays.fill(secret, '\0');
        }
    }

    /** The origin of the loopback management page, for callers that need to open it. */
    ManagementHttp management() {
        return management;
    }

    Path dataDir() {
        return config.dataDir();
    }

    @Override
    public void close() {
        if (sessionListener != null) {
            try {
                Desktop.getDesktop().removeAppEventListener(sessionListener);
            } catch (RuntimeException ignored) {
                // the desktop session may already be gone
            }
        }
        management.close();
        scheduler.shutdownNow();
        worker.shutdownNow();
        service.close();
        if (trayIcon != null && SystemTray.isSupported()) {
            try {
                SystemTray.getSystemTray().remove(trayIcon);
            } catch (RuntimeException ignored) {
                // the tray may already be gone
            }
            trayIcon = null;
        }
        try {
            instance.close();
        } catch (IOException failure) {
            LOG.log(System.Logger.Level.WARNING, "Cannot release the desktop instance lock", failure);
        }
    }

    private static Thread daemon(Runnable runnable, String name) {
        Thread thread = new Thread(runnable, name);
        thread.setDaemon(true);
        return thread;
    }

    /** A Swing directory chooser presented as the asynchronous contract the routes expect. */
    static final class DirectoryPicker {

        CompletableFuture<Path> choose() {
            CompletableFuture<Path> result = new CompletableFuture<>();
            javax.swing.SwingUtilities.invokeLater(() -> {
                try {
                    javax.swing.JFileChooser chooser = new javax.swing.JFileChooser();
                    chooser.setDialogTitle("选择本机同步目录");
                    chooser.setFileSelectionMode(javax.swing.JFileChooser.DIRECTORIES_ONLY);
                    chooser.setAcceptAllFileFilterUsed(false);
                    int choice = chooser.showDialog(null, "选择");
                    result.complete(choice == javax.swing.JFileChooser.APPROVE_OPTION
                            ? chooser.getSelectedFile().toPath() : null);
                } catch (RuntimeException | LinkageError failure) {
                    result.completeExceptionally(failure);
                }
            });
            return result;
        }
    }
}
