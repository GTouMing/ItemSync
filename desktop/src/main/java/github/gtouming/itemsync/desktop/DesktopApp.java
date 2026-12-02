package github.gtouming.itemsync.desktop;

import github.gtouming.itemsync.domain.identity.GroupId;
import github.gtouming.itemsync.domain.identity.TriggerId;
import github.gtouming.itemsync.domain.model.FileVersion;
import github.gtouming.itemsync.domain.model.SyncRoot;
import github.gtouming.itemsync.domain.model.SyncRun;
import github.gtouming.itemsync.domain.model.Trigger;
import github.gtouming.itemsync.domain.security.NodeUnlockKey;
import github.gtouming.itemsync.platform.desktop.DesktopConfig;
import github.gtouming.itemsync.platform.desktop.DesktopGroup;
import github.gtouming.itemsync.platform.desktop.DesktopSecurity;
import github.gtouming.itemsync.platform.desktop.PathSupport;
import github.gtouming.itemsync.platform.desktop.WindowsAutostart;
import github.gtouming.itemsync.store.metadata.GroupDataReset;
import github.gtouming.itemsync.store.metadata.jdbc.JdbcMetadataStore;
import github.gtouming.itemsync.sync.state.ConflictResolver;
import github.gtouming.itemsync.sync.state.VersionHistoryService;
import github.gtouming.itemsync.sync.trigger.AlarmSchedule;
import github.gtouming.itemsync.sync.trigger.TriggerConfig;
import github.gtouming.itemsync.sync.trigger.TriggerConfigCodec;
import github.gtouming.itemsync.sync.trust.PeerTrustCoordinator;
import github.gtouming.itemsync.sync.trust.RemoteTrust;
import github.gtouming.itemsync.sync.trust.RemoteTrustFailure;
import github.gtouming.itemsync.transport.discovery.PresenceTracker;
import github.gtouming.itemsync.transport.tls.TlsIdentity;
import javafx.application.Application;
import javafx.application.Platform;
import javafx.animation.Animation;
import javafx.animation.KeyFrame;
import javafx.animation.Timeline;
import javafx.event.ActionEvent;
import javafx.geometry.Insets;
import javafx.geometry.Pos;
import javafx.scene.Scene;
import javafx.scene.control.Alert;
import javafx.scene.control.Button;
import javafx.scene.control.ButtonBar;
import javafx.scene.control.ButtonType;
import javafx.scene.control.CheckBox;
import javafx.scene.control.Dialog;
import javafx.scene.control.Label;
import javafx.scene.control.ListCell;
import javafx.scene.control.ListView;
import javafx.scene.control.PasswordField;
import javafx.scene.control.ProgressIndicator;
import javafx.scene.control.ScrollPane;
import javafx.scene.control.TextField;
import javafx.scene.control.Toggle;
import javafx.scene.control.ToggleButton;
import javafx.scene.control.ToggleGroup;
import javafx.scene.control.Tooltip;
import javafx.scene.layout.BorderPane;
import javafx.scene.layout.GridPane;
import javafx.scene.layout.HBox;
import javafx.scene.layout.Priority;
import javafx.scene.layout.Region;
import javafx.scene.layout.VBox;
import javafx.stage.DirectoryChooser;
import javafx.stage.Stage;
import javafx.util.Duration;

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
import java.awt.event.MouseAdapter;
import java.awt.event.MouseEvent;
import java.awt.image.BufferedImage;
import javax.swing.BorderFactory;
import javax.swing.JMenuItem;
import javax.swing.JPopupMenu;
import javax.swing.JWindow;
import javax.swing.SwingUtilities;
import java.io.File;
import java.io.IOException;
import java.net.InetAddress;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.DayOfWeek;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.EnumSet;
import java.util.List;
import java.util.Locale;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

public final class DesktopApp extends Application {

    private static final System.Logger LOG = System.getLogger(DesktopApp.class.getName());
    private DesktopConfig config;
    private DesktopSecurity security;
    private DesktopService service;
    private DesktopInstance instance;
    private ManagementHttp management;
    private UserSessionListener sessionListener;
    private ScheduledExecutorService statusScheduler;
    private ExecutorService worker;
    private TrayIcon trayIcon;
    private volatile JWindow trayMenuOwner;
    private volatile boolean exiting;

    /** The group the window shows; null when this installation has no group yet. */
    private volatile GroupId selectedGroupId;
    private boolean updatingGroupSelector;

    private static final DateTimeFormatter RUN_TIME =
            DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm").withZone(ZoneId.systemDefault());

    private final Label nodeLabel = new Label();
    private final HBox groupTabs = new HBox();
    private final ToggleGroup groupToggleGroup = new ToggleGroup();
    private final Region statusDot = new Region();
    private final ProgressIndicator progress = new ProgressIndicator();
    private volatile boolean syncing;
    private final Label groupIdLabel = new Label();
    private final Label groupNameLabel = new Label();
    private final Label rootLabel = new Label();
    private final Label fingerprintLabel = new Label();
    private final Label lastRunLabel = new Label();
    private final Label conflictLabel = new Label();
    private final Label errorLabel = new Label();
    private Button syncButton;
    private Button syncAllButton;
    private Button conflictsButton;
    private Button historyButton;
    private Button peersButton;
    private Button rulesButton;
    private Button addGroupButton;
    private Button groupSettingsButton;

    @Override
    public void start(Stage stage) {
        Platform.setImplicitExit(false);
        List<String> args = getParameters().getRaw();
        boolean background = args.contains(AutostartCommand.BACKGROUND);
        Path dataDir = parseDataDir(args);
        if (dataDir == null) {
            showError("无法创建数据目录");
            Platform.exit();
            return;
        }
        try {
            instance = DesktopInstance.start(dataDir, !background);
            if (instance == null) {
                Platform.exit();
                return;
            }
            security = new DesktopSecurity(dataDir);
            config = Files.exists(dataDir.resolve(DesktopConfig.FILE_NAME))
                    ? DesktopConfig.load(dataDir)
                    : DesktopConfig.createEmpty(dataDir);
        } catch (Exception e) {
            showError("读取配置失败: " + e.getMessage());
            Platform.exit();
            return;
        }
        char[] secret;
        try {
            secret = identitySecret(dataDir);
        } catch (Exception e) {
            showError("解锁身份失败: " + e.getMessage());
            Platform.exit();
            return;
        }
        if (secret.length == 0) {
            showError("无法解锁本机身份，请检查 NUK 或清除本机数据");
            Platform.exit();
            return;
        }
        try {
            service = DesktopService.open(config, secret);
            startManagement(stage);
        } catch (Exception e) {
            showError("启动失败: " + e.getMessage());
            Platform.exit();
            return;
        } finally {
            Arrays.fill(secret, '\0');
        }
        startBackground();
        buildUi(stage);
        installTray(stage);
        refreshAsync();
        statusScheduler.scheduleWithFixedDelay(this::queryStatus, 2, 2, TimeUnit.SECONDS);
        statusScheduler.scheduleWithFixedDelay(this::reconcileTrustedPeers, 10, 10, TimeUnit.SECONDS);
        DesktopInstance running = instance;
        statusScheduler.scheduleWithFixedDelay(() -> pollActivation(running), 0, 500, TimeUnit.MILLISECONDS);
        if (!background) {
            openManagement();
        }
    }

    private void startManagement(Stage stage) throws IOException {
        if (!Desktop.isDesktopSupported() || !Desktop.getDesktop().isSupported(Desktop.Action.BROWSE)
                || !Desktop.getDesktop().isSupported(Desktop.Action.APP_EVENT_USER_SESSION)) {
            throw new IOException("当前 Windows 会话不支持浏览器管理或锁屏通知");
        }
        ManagementHttp endpoint = new ManagementHttp(security, service, () -> chooseManagementRoot(stage),
                ManagementAutostart.windows(service));
        management = endpoint;
        sessionListener = new UserSessionListener() {
            @Override public void userSessionDeactivated(UserSessionEvent event) {
                endpoint.desktopActive(false);
                Platform.runLater(stage::hide);
            }

            @Override public void userSessionActivated(UserSessionEvent event) {
                endpoint.desktopActive(true);
            }
        };
        Desktop.getDesktop().addAppEventListener(sessionListener);
    }

    private CompletableFuture<Path> chooseManagementRoot(Stage stage) {
        CompletableFuture<Path> result = new CompletableFuture<>();
        Platform.runLater(() -> {
            try {
                DirectoryChooser chooser = new DirectoryChooser();
                chooser.setTitle("选择本机同步目录");
                File selected = chooser.showDialog(stage.isShowing() ? stage : null);
                result.complete(selected == null ? null : selected.toPath());
            } catch (RuntimeException | LinkageError failure) {
                result.completeExceptionally(failure);
            }
        });
        return result;
    }

    private void pollActivation(DesktopInstance running) {
        try {
            if (running.takeOpenRequest()) {
                Platform.runLater(this::openManagement);
            }
        } catch (IOException failure) {
            if (!exiting) {
                LOG.log(System.Logger.Level.WARNING, "Cannot read desktop activation", failure);
            }
        }
    }

    private void openManagement() {
        if (management == null || exiting) {
            return;
        }
        try {
            Desktop.getDesktop().browse(management.origin());
        } catch (IOException | UnsupportedOperationException failure) {
            showError("无法打开默认浏览器，请检查 Windows 的默认浏览器设置。");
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

    private void startBackground() {
        worker = Executors.newSingleThreadExecutor(
                runnable -> daemon(runnable, "itemsync-desktop-worker"));
        statusScheduler = Executors.newSingleThreadScheduledExecutor(
                runnable -> daemon(runnable, "itemsync-desktop-status"));
    }

    private char[] identitySecret(Path dataDir) throws Exception {
        char[] nuk = security.loadNuk();
        if (nuk != null) {
            return nuk;
        }
        if (Files.isRegularFile(dataDir.resolve("identity.p12"))) {
            String legacy = migrationPassword();
            if (legacy == null || legacy.isEmpty()) {
                return new char[0];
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

    private String migrationPassword() {
        String fromEnvironment = System.getenv("ITEMS_SYNC_PASSWORD");
        if (fromEnvironment != null && !fromEnvironment.isEmpty()) {
            return fromEnvironment;
        }
        Dialog<String> dialog = DesktopTheme.dialog();
        dialog.setTitle("ItemSync");
        dialog.setHeaderText("迁移：输入现有身份密钥口令");
        Label fieldLabel = new Label("身份密钥口令");
        PasswordField field = new PasswordField();
        fieldLabel.setLabelFor(field);
        field.setAccessibleText("身份密钥口令");
        Label hint = new Label("只会要求这一次；之后由 Windows DPAPI 中的 NUK 静默解锁。");
        hint.setWrapText(true);
        VBox content = new VBox(8, fieldLabel, field, hint);
        content.setPadding(new Insets(10));
        DesktopTheme.fill(dialog, content);
        ButtonType ok = new ButtonType("继续", ButtonBar.ButtonData.OK_DONE);
        dialog.getDialogPane().getButtonTypes().addAll(ok, ButtonType.CANCEL);
        dialog.setResultConverter(button -> button == ok ? field.getText() : null);
        return dialog.showAndWait().orElse(null);
    }

    private void buildUi(Stage stage) {
        syncButton = new Button("立即同步");
        syncAllButton = new Button("全部同步");
        conflictsButton = new Button("处理冲突");
        historyButton = new Button("版本历史");
        peersButton = new Button("局域网设备");
        rulesButton = new Button("同步规则");
        addGroupButton = new Button("添加同步组");
        groupSettingsButton = new Button("组设置");
        Button refreshButton = new Button("刷新");
        Button openDataButton = new Button("打开数据目录");
        Button hideButton = new Button("隐藏到托盘");
        Button exitButton = new Button("退出");
        CheckBox autostart = new CheckBox("开机自启");

        Label brandTitle = new Label("ItemSync");
        brandTitle.getStyleClass().add("brand-title");
        Label brandSubtitle = new Label("局域网双向同步");
        brandSubtitle.getStyleClass().add("brand-subtitle");
        VBox brand = new VBox(1, brandTitle, brandSubtitle);

        Region barSpacer = new Region();
        HBox.setHgrow(barSpacer, Priority.ALWAYS);
        syncAllButton.getStyleClass().add("secondary-button");
        syncButton.getStyleClass().add("primary-button");
        HBox appBar = new HBox(12, brand, barSpacer, syncAllButton, syncButton);
        appBar.getStyleClass().add("app-bar");
        appBar.setAlignment(Pos.CENTER_LEFT);

        Label groupsLabel = new Label("同步组");
        groupsLabel.getStyleClass().add("section-label");
        groupTabs.getStyleClass().add("group-tabs");
        groupTabs.setSpacing(2);
        groupTabs.setAlignment(Pos.CENTER_LEFT);
        ScrollPane groupScroll = new ScrollPane(groupTabs);
        groupScroll.getStyleClass().add("group-scroll");
        groupScroll.setFitToHeight(true);
        groupScroll.setHbarPolicy(ScrollPane.ScrollBarPolicy.AS_NEEDED);
        groupScroll.setVbarPolicy(ScrollPane.ScrollBarPolicy.NEVER);
        groupScroll.setPrefViewportHeight(34);
        groupScroll.setMinHeight(34);
        groupScroll.setMaxHeight(48);
        HBox.setHgrow(groupScroll, Priority.ALWAYS);
        addGroupButton.getStyleClass().add("ghost-button");
        groupSettingsButton.getStyleClass().add("ghost-button");
        HBox groupStrip = new HBox(10, groupsLabel, groupScroll, addGroupButton,
                groupSettingsButton);
        groupStrip.getStyleClass().add("group-strip");
        groupStrip.setAlignment(Pos.CENTER_LEFT);

        Label statusEyebrow = new Label("当前同步组");
        statusEyebrow.getStyleClass().add("status-eyebrow");
        groupNameLabel.getStyleClass().add("status-headline");
        groupNameLabel.setWrapText(true);
        lastRunLabel.getStyleClass().add("status-detail");
        lastRunLabel.setWrapText(true);
        statusDot.getStyleClass().setAll("status-dot", "state-idle");
        statusDot.setMinSize(8, 8);
        statusDot.setPrefSize(8, 8);
        statusDot.setMaxSize(8, 8);
        statusDot.setMouseTransparent(true);
        progress.setPrefSize(14, 14);
        progress.setMinSize(14, 14);
        progress.setMaxSize(14, 14);
        progress.getStyleClass().add("sync-progress");
        progress.setAccessibleText("同步进行中");
        progress.setVisible(false);
        progress.setManaged(false);
        HBox statusLine = new HBox(8, statusDot, progress, lastRunLabel);
        statusLine.setAlignment(Pos.CENTER_LEFT);
        conflictLabel.getStyleClass().setAll("status-badge", "badge-neutral");
        errorLabel.getStyleClass().add("error-text");
        errorLabel.setWrapText(true);
        errorLabel.managedProperty().bind(errorLabel.textProperty().isNotEmpty());
        errorLabel.visibleProperty().bind(errorLabel.textProperty().isNotEmpty());
        HBox badges = new HBox(8, conflictLabel);
        VBox statusBand = new VBox(6, statusEyebrow, groupNameLabel, statusLine, badges,
                errorLabel);
        statusBand.getStyleClass().add("status-band");

        Label rootTitle = new Label("同步根");
        rootTitle.getStyleClass().add("section-title");
        GridPane rootGrid = new GridPane();
        rootGrid.getStyleClass().add("data-grid");
        rootGrid.setHgap(16);
        rootGrid.setVgap(8);
        rootLabel.setWrapText(true);
        addDataRow(rootGrid, 0, "目录", rootLabel);
        addDataRow(rootGrid, 1, "组 ID", groupIdLabel);
        addDataRow(rootGrid, 2, "节点", nodeLabel);
        groupIdLabel.getStyleClass().add("mono");
        nodeLabel.getStyleClass().add("mono");

        Label identityTitle = new Label("本机身份");
        identityTitle.getStyleClass().add("section-title");
        GridPane identityGrid = new GridPane();
        identityGrid.getStyleClass().add("data-grid");
        identityGrid.setHgap(16);
        identityGrid.setVgap(8);
        fingerprintLabel.setWrapText(true);
        addDataRow(identityGrid, 0, "证书指纹", fingerprintLabel);
        fingerprintLabel.getStyleClass().add("mono");

        VBox mainColumn = new VBox(20, statusBand, rootTitle, rootGrid, identityTitle,
                identityGrid);

        Label actionTitle = new Label("操作");
        actionTitle.getStyleClass().add("section-title");
        VBox actionList = new VBox(2, rulesButton, peersButton, conflictsButton, historyButton);
        Label maintenanceTitle = new Label("维护");
        maintenanceTitle.getStyleClass().add("section-title");
        VBox maintenanceList = new VBox(2, refreshButton, openDataButton);
        VBox sidePanel = new VBox(20, actionTitle, actionList, maintenanceTitle, maintenanceList,
                autostart);
        sidePanel.getStyleClass().add("side-panel");
        sidePanel.setPrefWidth(264);
        sidePanel.setMinWidth(232);
        styleSideActions(rulesButton, peersButton, conflictsButton, historyButton, refreshButton,
                openDataButton);
        autostart.getStyleClass().add("setting-check");

        HBox workspace = new HBox(20, mainColumn, sidePanel);
        workspace.getStyleClass().add("workspace");
        workspace.setAlignment(Pos.TOP_LEFT);
        HBox.setHgrow(mainColumn, Priority.ALWAYS);

        ScrollPane center = new ScrollPane(workspace);
        center.getStyleClass().add("workspace-scroll");
        center.setFitToWidth(true);
        center.setHbarPolicy(ScrollPane.ScrollBarPolicy.NEVER);

        Label footerNote = new Label("局域网直连 · 无中心服务器");
        footerNote.getStyleClass().add("footer-note");
        Region footerSpacer = new Region();
        HBox.setHgrow(footerSpacer, Priority.ALWAYS);
        hideButton.getStyleClass().add("ghost-button");
        exitButton.getStyleClass().add("ghost-button");
        HBox footer = new HBox(10, footerNote, footerSpacer, hideButton, exitButton);
        footer.getStyleClass().add("footer-bar");
        footer.setAlignment(Pos.CENTER_LEFT);

        BorderPane root = new BorderPane();
        root.getStyleClass().add("app-shell");
        root.setTop(new VBox(appBar, groupStrip));
        root.setCenter(center);
        root.setBottom(footer);

        stage.setScene(new Scene(root, 1020, 660));
        stage.setTitle("ItemSync");
        stage.setMinWidth(720);
        stage.setMinHeight(460);
        if (DesktopTheme.STYLESHEET != null) {
            root.getStylesheets().add(DesktopTheme.STYLESHEET);
        }
        stage.setOnCloseRequest(event -> {
            if (!exiting) {
                event.consume();
                stage.hide();
            }
        });

        groupToggleGroup.selectedToggleProperty().addListener(
                (observable, oldToggle, newToggle) -> {
                    if (updatingGroupSelector) {
                        return;
                    }
                    if (newToggle == null) {
                        if (oldToggle != null) {
                            updatingGroupSelector = true;
                            oldToggle.setSelected(true);
                            updatingGroupSelector = false;
                        }
                        return;
                    }
                    onGroupSelected((DesktopGroup) newToggle.getUserData());
                });
        syncButton.setOnAction(event -> syncAsync());
        syncAllButton.setOnAction(event -> syncAllAsync());
        conflictsButton.setOnAction(event -> showConflictsAsync());
        historyButton.setOnAction(event -> showHistoryAsync());
        peersButton.setOnAction(event -> showPeersAsync());
        rulesButton.setOnAction(event -> showRulesAsync(stage));
        addGroupButton.setOnAction(event -> addGroup(stage));
        groupSettingsButton.setOnAction(event -> groupSettings(stage));
        refreshButton.setOnAction(event -> refreshAsync());
        openDataButton.setOnAction(event -> openData());
        hideButton.setOnAction(event -> stage.hide());
        exitButton.setOnAction(event -> exit(stage));

        configureAutostart(autostart);
        reloadGroups(null);
    }

    private static void styleSideActions(Button... buttons) {
        for (Button button : buttons) {
            button.getStyleClass().add("side-action");
            button.setMaxWidth(Double.MAX_VALUE);
            button.setAlignment(Pos.CENTER_LEFT);
        }
    }

    private static void addDataRow(GridPane grid, int row, String key, Label value) {
        Label keyLabel = new Label(key);
        keyLabel.getStyleClass().add("data-key");
        value.getStyleClass().add("data-value");
        grid.add(keyLabel, 0, row);
        grid.add(value, 1, row);
    }

    private static String groupText(DesktopGroup group) {
        String name = group.name();
        String text = name.equals(group.id().value())
                ? group.id().value()
                : name + " (" + group.id().value() + ")";
        return group.enabled() ? text : text + "（已停用）";
    }

    /**
     * Rebuilds the group strip from the persisted group list. {@code preferred} selects
     * that group again after an add, rename or delete; null falls back to the first group.
     */
    private void reloadGroups(GroupId preferred) {
        if (service != null) {
            config = service.configuration();
        }
        List<DesktopGroup> groups = config.groups();
        DesktopGroup selection = preferred == null ? null : config.findGroup(preferred).orElse(null);
        if (selection == null && !groups.isEmpty()) {
            selection = groups.get(0);
        }
        updatingGroupSelector = true;
        try {
            for (Toggle toggle : new ArrayList<>(groupToggleGroup.getToggles())) {
                toggle.setToggleGroup(null);
            }
            groupTabs.getChildren().clear();
            for (DesktopGroup group : groups) {
                ToggleButton tab = new ToggleButton(groupTabText(group));
                tab.getStyleClass().add("group-tab");
                tab.setUserData(group);
                tab.setToggleGroup(groupToggleGroup);
                tab.setTooltip(new Tooltip(groupText(group)));
                tab.setMaxWidth(220);
                groupTabs.getChildren().add(tab);
            }
            if (groups.isEmpty()) {
                Label empty = new Label("还没有同步组");
                empty.getStyleClass().add("empty-note");
                groupTabs.getChildren().add(empty);
            }
            if (selection != null) {
                for (Toggle toggle : groupToggleGroup.getToggles()) {
                    DesktopGroup group = (DesktopGroup) toggle.getUserData();
                    if (group.id().equals(selection.id())) {
                        toggle.setSelected(true);
                        break;
                    }
                }
            }
        } finally {
            updatingGroupSelector = false;
        }
        selectedGroupId = selection == null ? null : selection.id();
        renderSelection(selection);
        updateActions();
        refreshAsync();
    }

    private static String groupTabText(DesktopGroup group) {
        return group.enabled() ? group.name() : group.name() + "（停用）";
    }

    private void onGroupSelected(DesktopGroup group) {
        selectedGroupId = group == null ? null : group.id();
        renderSelection(group);
        updateActions();
        refreshAsync();
    }

    private void updateActions() {
        GroupId groupId = selectedGroupId;
        boolean hasGroup = groupId != null;
        boolean served = hasGroup && serves(groupId);
        setDisabled(syncButton, !served || syncing);
        setDisabled(conflictsButton, !served);
        setDisabled(historyButton, !served);
        setDisabled(peersButton, !served);
        setDisabled(rulesButton, !served);
        setDisabled(groupSettingsButton, !hasGroup);
        setDisabled(addGroupButton, config.groups().size() >= DesktopConfig.MAX_GROUPS);
        setDisabled(syncAllButton, service == null || service.groupRuntimes().isEmpty() || syncing);
    }

    private boolean serves(GroupId groupId) {
        return service != null && groupId != null && service.groupRuntimes().containsKey(groupId);
    }

    private static void setDisabled(Button button, boolean disabled) {
        if (button != null) {
            button.setDisable(disabled);
        }
    }

    private void openWindow(Stage stage) {
        if (!security.hasLocalPassword()) {
            openManagement();
            return;
        }
        if (stage.isShowing()) {
            reloadGroups(selectedGroupId);
            stage.toFront();
            stage.requestFocus();
            return;
        }
        if (!LocalPasswordDialog.unlock(security, () -> {
            closeResources();
            try {
                // Every configured root is a user directory and survives the reset.
                DesktopReset.reset(config.dataDir(),
                        config.groups().stream().map(DesktopGroup::root).toList());
            } catch (Exception e) {
                throw new RuntimeException(e);
            }
        })) {
            return;
        }
        reloadGroups(selectedGroupId);
        stage.show();
        stage.toFront();
        refreshAsync();
    }

    @Override
    public void stop() {
        exiting = true;
        try {
            closeResources();
        } finally {
            releaseInstance();
        }
    }

    private void syncAsync() {
        GroupId groupId = selectedGroupId;
        if (syncing || groupId == null || !serves(groupId)) {
            return;
        }
        setSyncing(true);
        worker.submit(() -> {
            try {
                service.syncNow(groupId);
            } catch (IOException e) {
                Platform.runLater(() -> errorLabel.setText(
                        "同步失败: " + UserFacingErrors.describe(e)));
            } finally {
                Platform.runLater(() -> {
                    setSyncing(false);
                    refreshAsync();
                });
            }
        });
    }

    private void syncAllAsync() {
        if (syncing) {
            return;
        }
        setSyncing(true);
        worker.submit(() -> {
            try {
                service.syncAllNow();
            } catch (IOException e) {
                Platform.runLater(() -> errorLabel.setText(
                        "同步失败: " + UserFacingErrors.describe(e)));
            } finally {
                Platform.runLater(() -> {
                    setSyncing(false);
                    refreshAsync();
                });
            }
        });
    }

    private void setSyncing(boolean value) {
        syncing = value;
        if (progress != null) {
            progress.setVisible(value);
            progress.setManaged(value);
        }
        if (syncButton != null) {
            syncButton.setText(value ? "同步中…" : "立即同步");
        }
        if (syncAllButton != null) {
            syncAllButton.setText(value ? "同步中…" : "全部同步");
        }
        updateActions();
    }

    private void refreshAsync() {
        statusScheduler.execute(this::queryStatus);
    }

    private void queryStatus() {
        GroupId groupId = selectedGroupId;
        if (groupId != null && !serves(groupId)) {
            // A group persisted after startup has no runtime yet; do not ask the service for it.
            Platform.runLater(this::renderSelectionState);
            return;
        }
        try {
            DesktopService.Status status = groupId == null
                    ? service.status()
                    : service.status(groupId);
            Platform.runLater(() -> render(status));
        } catch (RuntimeException e) {
            Platform.runLater(() -> {
                if (Objects.equals(groupId, selectedGroupId)) {
                    errorLabel.setText("状态读取失败: " + e.getMessage());
                }
            });
        }
    }

    private void render(DesktopService.Status status) {
        nodeLabel.setText(status.nodeId().value() + "  端口 " + status.port());
        fingerprintLabel.setText(status.fingerprint());
        updateStatusIndicator(status.lastRun());
        if (status.groupId() == null) {
            if (selectedGroupId == null) {
                renderSelection(null);
            }
            return;
        }
        if (!status.groupId().equals(selectedGroupId)) {
            // A status for a group the window no longer shows; only the window wide values apply.
            return;
        }
        DesktopGroup group = config.findGroup(status.groupId()).orElse(null);
        groupIdLabel.setText(status.groupId().value());
        groupNameLabel.setText(group == null ? status.groupId().value() : group.name());
        rootLabel.setText(status.root() == null ? "—" : status.root().toString());
        if (status.lastRun() == null) {
            lastRunLabel.setText("最近运行: 尚未同步");
            lastRunLabel.setTooltip(null);
        } else {
            lastRunLabel.setText("最近运行: " + describeRun(status.lastRun()));
            String stats = status.lastRun().statsJson();
            lastRunLabel.setTooltip(stats == null || stats.isBlank() ? null : new Tooltip(stats));
        }
        conflictLabel.setText("未解决冲突: " + status.openConflicts());
        setConflictBadge(status.openConflicts());
        if (conflictsButton != null) {
            conflictsButton.setText(status.openConflicts() == 0
                    ? "处理冲突"
                    : "处理冲突 (" + status.openConflicts() + ")");
        }
        errorLabel.setText(status.trustWarning() != null
                ? "信任警告: " + status.trustWarning()
                : status.lastError() == null
                ? ""
                : "最近错误: " + UserFacingErrors.describe(status.lastError()));
    }

    private void renderSelectionState() {
        DesktopGroup group = selectedGroupId == null
                ? null
                : config.findGroup(selectedGroupId).orElse(null);
        renderSelection(group);
    }

    private void renderSelection(DesktopGroup group) {
        updateStatusIndicator(null);
        if (group == null) {
            groupIdLabel.setText("—");
            groupNameLabel.setText("未配置同步组");
            rootLabel.setText("—");
            lastRunLabel.setText("最近运行: 尚未同步");
            conflictLabel.setText("未解决冲突: —");
            setConflictBadge(0);
            errorLabel.setText("");
            if (conflictsButton != null) {
                conflictsButton.setText("处理冲突");
            }
            return;
        }
        groupIdLabel.setText(group.id().value());
        groupNameLabel.setText(group.name());
        rootLabel.setText(group.root().toString());
        if (!group.enabled()) {
            lastRunLabel.setText("该组已停用");
            conflictLabel.setText("未解决冲突: —");
            setConflictBadge(0);
            errorLabel.setText("该组已停用：在“组设置”中启用后重启 ItemSync。");
            if (conflictsButton != null) {
                conflictsButton.setText("处理冲突");
            }
            return;
        }
        if (!serves(group.id())) {
            lastRunLabel.setText("重启 ItemSync 后开始同步");
            conflictLabel.setText("未解决冲突: —");
            setConflictBadge(0);
            errorLabel.setText("该同步组尚未加载：请重启 ItemSync 使该组开始同步。");
            if (conflictsButton != null) {
                conflictsButton.setText("处理冲突");
            }
        } else {
            lastRunLabel.setText("读取中…");
            conflictLabel.setText("未解决冲突: —");
            setConflictBadge(0);
            errorLabel.setText("");
        }
    }

    private void updateStatusIndicator(SyncRun run) {
        String state = "state-idle";
        if (run != null) {
            state = switch (run.state()) {
                case COMPLETED -> "state-ok";
                case FAILED -> "state-error";
                case PENDING, QUEUED, SCANNING, PLANNING, TRANSFERRING, APPLYING, REVERSE_PUSH ->
                        "state-busy";
                case CANCELLED -> "state-idle";
            };
        }
        statusDot.getStyleClass().setAll("status-dot", state);
    }

    private void setConflictBadge(int count) {
        conflictLabel.getStyleClass().setAll("status-badge",
                count > 0 ? "badge-warning" : "badge-neutral");
    }

    private static String describeRun(SyncRun run) {
        String state = switch (run.state()) {
            case PENDING, QUEUED -> "排队中";
            case SCANNING -> "扫描中";
            case PLANNING -> "规划中";
            case TRANSFERRING -> "传输中";
            case APPLYING -> "应用中";
            case REVERSE_PUSH -> "回推中";
            case COMPLETED -> "已完成";
            case FAILED -> "失败";
            case CANCELLED -> "已取消";
        };
        var when = run.endedAt() != null ? run.endedAt() : run.startedAt();
        return when == null ? state : state + "  " + RUN_TIME.format(when);
    }

    private void showConflictsAsync() {
        GroupId groupId = selectedGroupId;
        if (groupId == null || !serves(groupId)) {
            return;
        }
        if (conflictsButton != null) {
            conflictsButton.setDisable(true);
        }
        worker.submit(() -> {
            try {
                List<ConflictResolver.ConflictView> views = service.openConflicts(groupId);
                Platform.runLater(() -> {
                    updateActions();
                    showConflicts(views, groupId);
                });
            } catch (Exception e) {
                Platform.runLater(() -> {
                    updateActions();
                    showError("读取冲突失败: " + e.getMessage());
                });
            }
        });
    }

    private void showConflicts(List<ConflictResolver.ConflictView> views, GroupId groupId) {
        String title = groupTitle(groupId);
        if (views.isEmpty()) {
            showInfo(title + "：没有未解决的冲突");
            return;
        }
        Dialog<Void> dialog = DesktopTheme.dialog();
        dialog.setTitle("ItemSync");
        dialog.setHeaderText("未解决冲突：" + title + "（" + views.size() + "）");

        ListView<ConflictResolver.ConflictView> list = new ListView<>();
        list.getItems().setAll(views);
        list.setPrefHeight(280);
        list.setCellFactory(view -> new ListCell<>() {
            @Override
            protected void updateItem(ConflictResolver.ConflictView item, boolean empty) {
                super.updateItem(item, empty);
                if (empty || item == null) {
                    setText(null);
                    return;
                }
                String localText;
                if (item.local() == null) {
                    localText = "本地已删除";
                } else if (item.copyPath() == null) {
                    localText = "无副本（本地文件在同步根原路径）";
                } else {
                    localText = item.copyPath().value();
                }
                setWrapText(true);
                setText(item.path().value()
                        + "\n本地副本: " + localText
                        + "\n远端版本: " + conflictSummary(item.remote())
                        + "\n冲突前本地版本: " + conflictSummary(item.local()));
            }
        });
        list.getSelectionModel().selectFirst();

        Label hint = new Label("恢复本地会把本地副本写回原路径；接受远端保留当前远端内容；"
                + "保留两者只标记冲突已解决，副本会保留。");
        hint.setWrapText(true);

        ButtonType keepRemote = new ButtonType("接受远端", ButtonBar.ButtonData.OTHER);
        ButtonType keepLocal = new ButtonType("恢复本地", ButtonBar.ButtonData.OTHER);
        ButtonType keepBoth = new ButtonType("保留两者", ButtonBar.ButtonData.OTHER);
        ButtonType close = new ButtonType("关闭", ButtonBar.ButtonData.CANCEL_CLOSE);
        dialog.getDialogPane().getButtonTypes().addAll(keepRemote, keepLocal, keepBoth, close);

        VBox content = new VBox(10, list, hint);
        content.setPadding(new Insets(10));
        DesktopTheme.fill(dialog, content);
        dialog.getDialogPane().setPrefWidth(760);

        Button remoteButton = (Button) dialog.getDialogPane().lookupButton(keepRemote);
        remoteButton.getStyleClass().add("danger-text");
        Button localButton = (Button) dialog.getDialogPane().lookupButton(keepLocal);
        Button bothButton = (Button) dialog.getDialogPane().lookupButton(keepBoth);
        Runnable updateButtons = () -> {
            ConflictResolver.ConflictView selected = list.getSelectionModel().getSelectedItem();
            remoteButton.setDisable(selected == null);
            localButton.setDisable(selected == null || selected.local() == null);
            bothButton.setDisable(selected == null || selected.copyPath() == null);
        };
        list.getSelectionModel().selectedItemProperty().addListener(
                (observable, oldValue, newValue) -> updateButtons.run());
        updateButtons.run();

        remoteButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            resolveSelected(dialog, list, ConflictResolver.Resolution.KEEP_REMOTE, groupId);
        });
        localButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            resolveSelected(dialog, list, ConflictResolver.Resolution.KEEP_LOCAL, groupId);
        });
        bothButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            resolveSelected(dialog, list, ConflictResolver.Resolution.KEEP_BOTH, groupId);
        });

        dialog.showAndWait();
    }

    private void resolveSelected(Dialog<Void> dialog,
                                 ListView<ConflictResolver.ConflictView> list,
                                 ConflictResolver.Resolution resolution,
                                 GroupId groupId) {
        ConflictResolver.ConflictView selected = list.getSelectionModel().getSelectedItem();
        if (selected == null) {
            return;
        }
        if (resolution == ConflictResolver.Resolution.KEEP_REMOTE) {
            String message = selected.remote() == null
                    ? "远端已删除该文件。接受远端会删除本地文件，且无法撤销。"
                    : "接受远端会用远端内容覆盖本地副本，且无法撤销。";
            ButtonType accept = new ButtonType("接受远端", ButtonBar.ButtonData.OTHER);
            Alert confirm = new Alert(Alert.AlertType.CONFIRMATION, message,
                    accept, ButtonType.CANCEL);
            DesktopTheme.apply(confirm);
            if (confirm.showAndWait().orElse(ButtonType.CANCEL) != accept) {
                return;
            }
        }
        worker.submit(() -> {
            try {
                service.resolveConflict(groupId, selected.id(), resolution);
                Platform.runLater(() -> {
                    dialog.close();
                    refreshAsync();
                });
            } catch (Exception e) {
                Platform.runLater(() -> showError("处理冲突失败: " + e.getMessage()));
            }
        });
    }

    private static String conflictSummary(FileVersion version) {
        if (version == null) {
            return "已删除";
        }
        String hash = version.blobHash().value();
        return hash.substring(0, Math.min(8, hash.length())) + "  "
                + version.size() + " B  " + version.mtime();
    }

    private void showHistoryAsync() {
        GroupId groupId = selectedGroupId;
        if (groupId == null || !serves(groupId)) {
            return;
        }
        if (historyButton != null) {
            historyButton.setDisable(true);
        }
        worker.submit(() -> {
            try {
                List<VersionHistoryService.ItemView> items = service.historyItems(groupId);
                Platform.runLater(() -> {
                    updateActions();
                    showHistory(items, groupId);
                });
            } catch (Exception e) {
                Platform.runLater(() -> {
                    updateActions();
                    showError("读取版本历史失败: " + e.getMessage());
                });
            }
        });
    }

    private void showHistory(List<VersionHistoryService.ItemView> items, GroupId groupId) {
        String title = groupTitle(groupId);
        if (items.isEmpty()) {
            showInfo(title + "：同步根中没有已记录的文件版本");
            return;
        }
        Dialog<Void> dialog = DesktopTheme.dialog();
        dialog.setTitle("ItemSync");
        dialog.setHeaderText("版本历史：" + title);

        ListView<VersionHistoryService.ItemView> files = new ListView<>();
        files.getItems().setAll(items);
        files.setPrefWidth(320);
        files.setPrefHeight(320);
        files.setCellFactory(view -> new ListCell<>() {
            @Override
            protected void updateItem(VersionHistoryService.ItemView item, boolean empty) {
                super.updateItem(item, empty);
                setText(empty || item == null ? null : item.path().value());
            }
        });

        ListView<FileVersion> versions = new ListView<>();
        versions.setPrefWidth(460);
        versions.setPrefHeight(320);
        versions.setCellFactory(view -> new ListCell<>() {
            @Override
            protected void updateItem(FileVersion version, boolean empty) {
                super.updateItem(version, empty);
                if (empty || version == null) {
                    setText(null);
                    return;
                }
                setWrapText(true);
                setText(versionSummary(version));
            }
        });

        Label hint = new Label("恢复某个版本会用该版本内容覆盖当前文件，并记录为一个新版本。");
        hint.setWrapText(true);

        ButtonType restore = new ButtonType("恢复此版本", ButtonBar.ButtonData.OK_DONE);
        ButtonType close = new ButtonType("关闭", ButtonBar.ButtonData.CANCEL_CLOSE);
        dialog.getDialogPane().getButtonTypes().addAll(restore, close);

        HBox lists = new HBox(10,
                new VBox(4, new Label("文件"), files),
                new VBox(4, new Label("版本"), versions));
        VBox content = new VBox(10, lists, hint);
        content.setPadding(new Insets(10));
        DesktopTheme.fill(dialog, content);
        dialog.getDialogPane().setPrefWidth(840);

        Button restoreButton = (Button) dialog.getDialogPane().lookupButton(restore);
        restoreButton.setDisable(true);
        long[] request = {0};
        files.getSelectionModel().selectedItemProperty().addListener((observable, oldItem, item) -> {
            versions.getItems().clear();
            restoreButton.setDisable(true);
            if (item == null) {
                return;
            }
            long current = ++request[0];
            worker.submit(() -> {
                try {
                    List<FileVersion> loaded = service.versions(groupId, item.id());
                    Platform.runLater(() -> {
                        if (request[0] == current
                                && files.getSelectionModel().getSelectedItem() == item) {
                            versions.getItems().setAll(loaded);
                            if (!loaded.isEmpty()) {
                                versions.getSelectionModel().selectFirst();
                            }
                        }
                    });
                } catch (Exception e) {
                    Platform.runLater(() -> showError("读取版本失败: " + e.getMessage()));
                }
            });
        });
        versions.getSelectionModel().selectedItemProperty().addListener(
                (observable, oldVersion, version) -> restoreButton.setDisable(version == null));
        files.getSelectionModel().selectFirst();

        restoreButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            VersionHistoryService.ItemView item = files.getSelectionModel().getSelectedItem();
            FileVersion version = versions.getSelectionModel().getSelectedItem();
            if (item == null || version == null) {
                return;
            }
            ButtonType restoreVersion = new ButtonType("恢复此版本",
                    ButtonBar.ButtonData.OTHER);
            ButtonType cancelRestore = new ButtonType("取消",
                    ButtonBar.ButtonData.CANCEL_CLOSE);
            Alert confirm = new Alert(Alert.AlertType.CONFIRMATION,
                    "用 " + version.mtime() + " 的版本覆盖当前文件？",
                    restoreVersion, cancelRestore);
            DesktopTheme.apply(confirm);
            if (confirm.showAndWait().orElse(cancelRestore) != restoreVersion) {
                return;
            }
            worker.submit(() -> {
                try {
                    service.restoreVersion(groupId, item.id(), version.id());
                    Platform.runLater(() -> {
                        dialog.close();
                        refreshAsync();
                    });
                } catch (Exception e) {
                    Platform.runLater(() -> showError("恢复版本失败: " + e.getMessage()));
                }
            });
        });

        dialog.showAndWait();
    }

    private static String versionSummary(FileVersion version) {
        String hash = version.blobHash().value();
        return version.mtime() + "  " + version.size() + " B\n"
                + hash.substring(0, Math.min(8, hash.length())) + "  "
                + version.sourceNodeId().value()
                + "  创建于 " + version.createdAt();
    }

    private void showPeersAsync() {
        GroupId groupId = selectedGroupId;
        if (groupId == null || !serves(groupId)) {
            return;
        }
        worker.submit(() -> {
            try {
                List<PeerTrustCoordinator.PeerView> peers = service.peerViews(groupId, true);
                Platform.runLater(() -> showPeers(peers, groupId));
            } catch (RuntimeException e) {
                Platform.runLater(() -> showError("读取在线设备失败: " + e.getMessage()));
            }
        });
    }

    private void showPeers(List<PeerTrustCoordinator.PeerView> peers, GroupId groupId) {
        String title = groupTitle(groupId);
        if (peers.isEmpty()) {
            showInfo(title + "：该组暂无已知设备");
            return;
        }
        Dialog<Void> dialog = DesktopTheme.dialog();
        dialog.setTitle("ItemSync");
        dialog.setHeaderText("组内设备：" + title + "（" + peers.size() + "）");
        ListView<PeerTrustCoordinator.PeerView> list = new ListView<>();
        list.getItems().setAll(peers);
        list.setPrefHeight(300);
        list.setCellFactory(view -> new ListCell<>() {
            @Override
            protected void updateItem(PeerTrustCoordinator.PeerView view, boolean empty) {
                super.updateItem(view, empty);
                if (empty || view == null) {
                    setText(null);
                    return;
                }
                PresenceTracker.Presence presence = view.presence();
                StringBuilder addresses = new StringBuilder();
                for (InetAddress address : presence.peer().addresses()) {
                    if (addresses.length() > 0) {
                        addresses.append(", ");
                    }
                    addresses.append(address.getHostAddress());
                }
                setWrapText(true);
                setText(presence.peer().deviceId().value()
                        + "\n地址: " + (addresses.length() == 0 ? "未知" : addresses)
                        + "  端口: " + presence.peer().port()
                        + "\n指纹: " + presence.peer().fingerprint()
                        + "\n最近在线: " + presence.lastSeen()
                        + "\n状态: " + trustState(view));
            }
        });
        list.getSelectionModel().selectFirst();

        Label hint = new Label("信任需要双方操作：两台设备都开启信任后才会同步；"
                + "首次开启信任会固定当前发现的证书指纹，无法防止首次中间人；请核对设备名。"
                + "组 ID 只决定能发现哪些设备；本窗口只显示并信任当前同步组的设备。");
        hint.setWrapText(true);
        Label deviceError = new Label();
        deviceError.getStyleClass().add("error-text");
        deviceError.setWrapText(true);

        ButtonType pair = new ButtonType("开启信任", ButtonBar.ButtonData.OTHER);
        ButtonType revoke = new ButtonType("撤销信任", ButtonBar.ButtonData.OTHER);
        ButtonType refreshButtonType = new ButtonType("刷新", ButtonBar.ButtonData.OTHER);
        ButtonType close = new ButtonType("关闭", ButtonBar.ButtonData.CANCEL_CLOSE);
        dialog.getDialogPane().getButtonTypes().addAll(pair, revoke, refreshButtonType, close);
        VBox content = new VBox(10, list, hint, deviceError);
        content.setPadding(new Insets(10));
        DesktopTheme.fill(dialog, content);
        dialog.getDialogPane().setPrefWidth(780);

        Button pairButton = (Button) dialog.getDialogPane().lookupButton(pair);
        Button revokeButton = (Button) dialog.getDialogPane().lookupButton(revoke);
        Button refreshButton = (Button) dialog.getDialogPane().lookupButton(refreshButtonType);
        AtomicBoolean busy = new AtomicBoolean();
        Runnable updateButtons = () -> {
            PeerTrustCoordinator.PeerView selected = list.getSelectionModel().getSelectedItem();
            boolean locked = busy.get();
            pairButton.setDisable(locked || selected == null
                    || selected.locallyTrusted()
                    || PeerTrustCoordinator.PeerView.isOffline(selected));
            revokeButton.setDisable(locked || selected == null || !selected.locallyTrusted());
        };
        list.getSelectionModel().selectedItemProperty().addListener(
                (observable, oldValue, newValue) -> updateButtons.run());
        updateButtons.run();

        AtomicReference<CoalescingRefresher<PeerTrustCoordinator.PeerView>> refresherRef =
                new AtomicReference<>();
        CoalescingRefresher<PeerTrustCoordinator.PeerView> refresher = new CoalescingRefresher<>(
                "itemsync-device-refresh",
                force -> service.peerViews(groupId, force),
                (generation, refreshed) -> Platform.runLater(() -> {
                    CoalescingRefresher<PeerTrustCoordinator.PeerView> current = refresherRef.get();
                    if (!dialog.isShowing() || current == null || !current.isCurrent(generation)) {
                        return;
                    }
                    applyPeerViews(list, refreshed);
                    deviceError.setText("");
                    updateButtons.run();
                }),
                failure -> Platform.runLater(() -> {
                    if (dialog.isShowing()) {
                        deviceError.setText("刷新在线设备失败: " + failure.getMessage());
                    }
                    updateButtons.run();
                }));
        refresherRef.set(refresher);

        pairButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            PeerTrustCoordinator.PeerView selected = list.getSelectionModel().getSelectedItem();
            if (selected == null) {
                return;
            }
            busy.set(true);
            updateButtons.run();
            refresher.submit(() -> {
                try {
                    service.trustPeer(groupId, selected.presence().peer());
                    Platform.runLater(() -> {
                        busy.set(false);
                        refresher.request(true);
                        updateButtons.run();
                        syncAsync();
                    });
                } catch (Exception e) {
                    Platform.runLater(() -> {
                        busy.set(false);
                        deviceError.setText("已记录本机信任，但连接失败；等待对方信任后重试: "
                                + e.getMessage());
                        refresher.request(true);
                        updateButtons.run();
                    });
                }
            });
        });
        revokeButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            PeerTrustCoordinator.PeerView selected = list.getSelectionModel().getSelectedItem();
            if (selected == null) {
                return;
            }
            busy.set(true);
            updateButtons.run();
            refresher.submit(() -> {
                try {
                    service.untrustPeer(groupId, selected.presence().peer());
                    Platform.runLater(() -> {
                        busy.set(false);
                        refresher.request(true);
                        updateButtons.run();
                    });
                } catch (Exception e) {
                    Platform.runLater(() -> {
                        busy.set(false);
                        deviceError.setText("撤销信任失败: " + e.getMessage());
                        updateButtons.run();
                    });
                }
            });
        });
        refreshButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            refresher.request(true);
        });

        AtomicReference<AutoCloseable> presenceRef = new AtomicReference<>();
        try {
            presenceRef.set(service.addPresenceListener(groupId,
                    () -> refresher.request(false)));
        } catch (RuntimeException e) {
            deviceError.setText("订阅设备变化失败: " + e.getMessage());
        }
        // Presence events refresh the list immediately; the slow pass still picks up remote
        // trust and connection changes that have no discovery event.
        Timeline autoRefresh = new Timeline(
                new KeyFrame(Duration.seconds(30), event -> refresher.request(false)));
        autoRefresh.setCycleCount(Animation.INDEFINITE);
        autoRefresh.play();
        dialog.setOnShown(event -> refresher.request(true));
        dialog.setOnHidden(event -> {
            autoRefresh.stop();
            AutoCloseable presence = presenceRef.getAndSet(null);
            if (presence != null) {
                try {
                    presence.close();
                } catch (Exception ignored) {
                    // the group runtime is already closed
                }
            }
            refresher.close();
        });

        dialog.showAndWait();
    }

    private static void applyPeerViews(ListView<PeerTrustCoordinator.PeerView> list,
                                       List<PeerTrustCoordinator.PeerView> refreshed) {
        PeerTrustCoordinator.PeerView selected = list.getSelectionModel().getSelectedItem();
        String keep = selected == null ? null : selected.presence().peer().deviceId().value();
        list.getItems().setAll(refreshed);
        if (keep != null) {
            for (PeerTrustCoordinator.PeerView view : refreshed) {
                if (view.presence().peer().deviceId().value().equals(keep)) {
                    list.getSelectionModel().select(view);
                    return;
                }
            }
        }
        if (list.getSelectionModel().getSelectedItem() == null && !refreshed.isEmpty()) {
            list.getSelectionModel().selectFirst();
        }
    }

    private static String trustState(PeerTrustCoordinator.PeerView view) {
        if (PeerTrustCoordinator.PeerView.isOffline(view)) {
            return view.locallyTrusted()
                    ? "本机已开启信任（设备离线）"
                    : "设备离线（未信任）";
        }
        if (!view.locallyTrusted()) {
            return switch (view.remoteTrust()) {
                case TRUSTED -> "对方已信任你，等待本机确认";
                case UNTRUSTED -> "未信任";
                case UNKNOWN -> view.connected()
                        ? "未信任（已连接，等待本机确认）"
                        : "未信任（" + trustFailureText(view) + "）";
            };
        }
        return switch (view.remoteTrust()) {
            case TRUSTED -> view.connected()
                    ? "双方已开启信任，已连接"
                    : "双方已开启信任";
            case UNTRUSTED -> view.connected()
                    ? "本机已开启信任，已连接（对方未信任）"
                    : "本机已开启信任（等待对方确认）";
            case UNKNOWN -> view.connected()
                    ? "本机已开启信任，已连接（" + trustFailureText(view) + "）"
                    : "本机已开启信任（" + trustFailureText(view) + "）";
        };
    }

    private static String trustFailureText(PeerTrustCoordinator.PeerView view) {
        RemoteTrustFailure failure = view.remoteTrustFailure();
        if (failure == null) {
            return "无法确认对方状态";
        }
        return switch (failure) {
            case NO_PAIRING_ENDPOINT -> "对端未提供配对端点";
            case QUERY_TIMEOUT -> "配对状态查询超时";
            case IDENTITY_MISMATCH -> "配对端点身份校验失败";
            case CONNECTION_FAILED -> "无法连接配对端点";
        };
    }

    private String groupTitle(GroupId groupId) {
        DesktopGroup group = config.findGroup(groupId).orElse(null);
        return group == null ? groupId.value() : groupText(group);
    }

    private void showRulesAsync(Stage stage) {
        GroupId groupId = selectedGroupId;
        if (groupId == null || !serves(groupId)) {
            return;
        }
        worker.submit(() -> {
            try {
                List<Trigger> triggers = service.triggers(groupId);
                Platform.runLater(() -> showRules(triggers, groupId, stage));
            } catch (RuntimeException e) {
                Platform.runLater(() -> showError("读取同步规则失败: " + e.getMessage()));
            }
        });
    }

    private void showRules(List<Trigger> triggers, GroupId groupId, Stage stage) {
        String title = groupTitle(groupId);
        Dialog<Void> dialog = DesktopTheme.dialog();
        dialog.setTitle("ItemSync");
        dialog.setHeaderText("同步规则：" + title);

        ListView<Trigger> list = new ListView<>();
        list.getItems().setAll(triggers);
        list.setPrefHeight(260);
        list.setCellFactory(view -> new ListCell<>() {
            @Override
            protected void updateItem(Trigger trigger, boolean empty) {
                super.updateItem(trigger, empty);
                if (empty || trigger == null) {
                    setText(null);
                    return;
                }
                setWrapText(true);
                setText(triggerText(trigger));
            }
        });
        list.getSelectionModel().selectFirst();

        Label hint = new Label("规则变更立即生效。闹钟规则使用本机时区；"
                + "目录变动规则监视该组的同步根。");
        hint.setWrapText(true);
        Label error = new Label();
        error.getStyleClass().add("error-text");
        error.setWrapText(true);

        ButtonType addAlarm = new ButtonType("添加闹钟规则", ButtonBar.ButtonData.OTHER);
        ButtonType addDirectory = new ButtonType("添加目录变动规则", ButtonBar.ButtonData.OTHER);
        ButtonType toggle = new ButtonType("启用/停用", ButtonBar.ButtonData.OTHER);
        ButtonType delete = new ButtonType("删除规则", ButtonBar.ButtonData.OTHER);
        ButtonType close = new ButtonType("关闭", ButtonBar.ButtonData.CANCEL_CLOSE);
        dialog.getDialogPane().getButtonTypes().addAll(addAlarm, addDirectory, toggle, delete,
                close);
        VBox content = new VBox(10, list, hint, error);
        content.setPadding(new Insets(10));
        DesktopTheme.fill(dialog, content);
        dialog.getDialogPane().setPrefWidth(760);

        Button addAlarmButton = (Button) dialog.getDialogPane().lookupButton(addAlarm);
        Button addDirectoryButton = (Button) dialog.getDialogPane().lookupButton(addDirectory);
        Button toggleButton = (Button) dialog.getDialogPane().lookupButton(toggle);
        Button deleteButton = (Button) dialog.getDialogPane().lookupButton(delete);
        AtomicBoolean busy = new AtomicBoolean();

        Runnable[] updateButtons = new Runnable[1];
        Runnable[] reload = new Runnable[1];
        updateButtons[0] = () -> {
            Trigger selected = list.getSelectionModel().getSelectedItem();
            boolean locked = busy.get();
            addAlarmButton.setDisable(locked);
            addDirectoryButton.setDisable(locked || hasDirectoryRule(list.getItems()));
            toggleButton.setDisable(locked || selected == null);
            toggleButton.setText(selected == null
                    ? "启用/停用规则"
                    : selected.enabled() ? "停用规则" : "启用规则");
            deleteButton.setDisable(locked || selected == null);
        };
        list.getSelectionModel().selectedItemProperty().addListener(
                (observable, oldValue, newValue) -> updateButtons[0].run());

        reload[0] = () -> {
            busy.set(true);
            updateButtons[0].run();
            worker.submit(() -> {
                try {
                    List<Trigger> refreshed = service.triggers(groupId);
                    Platform.runLater(() -> {
                        list.getItems().setAll(refreshed);
                        busy.set(false);
                        error.setText("");
                        updateButtons[0].run();
                    });
                } catch (RuntimeException e) {
                    Platform.runLater(() -> {
                        busy.set(false);
                        error.setText("读取规则失败: " + e.getMessage());
                        updateButtons[0].run();
                    });
                }
            });
        };

        addAlarmButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            TriggerConfig config = showAlarmRuleDialog(groupId);
            if (config == null) {
                return;
            }
            addRuleAsync(groupId, config, error, busy, reload[0], updateButtons[0]);
        });
        addDirectoryButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            if (hasDirectoryRule(list.getItems())) {
                showInfo("该组已有目录变动规则，不需要重复添加。");
                return;
            }
            addRuleAsync(groupId, new TriggerConfig.DirectoryChange(), error, busy,
                    reload[0], updateButtons[0]);
        });
        toggleButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            Trigger selected = list.getSelectionModel().getSelectedItem();
            if (selected == null) {
                return;
            }
            busy.set(true);
            updateButtons[0].run();
            worker.submit(() -> {
                try {
                    service.setTriggerEnabled(groupId, selected.id(), !selected.enabled());
                    Platform.runLater(() -> {
                        busy.set(false);
                        reload[0].run();
                    });
                } catch (Exception e) {
                    Platform.runLater(() -> {
                        busy.set(false);
                        error.setText("修改规则失败: " + e.getMessage());
                        updateButtons[0].run();
                    });
                }
            });
        });
        deleteButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            Trigger selected = list.getSelectionModel().getSelectedItem();
            if (selected == null || !confirmDeleteRule(selected)) {
                return;
            }
            busy.set(true);
            updateButtons[0].run();
            worker.submit(() -> {
                try {
                    service.deleteTrigger(groupId, selected.id());
                    Platform.runLater(() -> {
                        busy.set(false);
                        reload[0].run();
                    });
                } catch (Exception e) {
                    Platform.runLater(() -> {
                        busy.set(false);
                        error.setText("删除规则失败: " + e.getMessage());
                        updateButtons[0].run();
                    });
                }
            });
        });

        updateButtons[0].run();
        dialog.showAndWait();
    }

    private void addRuleAsync(GroupId groupId, TriggerConfig config, Label error,
                              AtomicBoolean busy, Runnable reload, Runnable updateButtons) {
        busy.set(true);
        updateButtons.run();
        worker.submit(() -> {
            try {
                service.addTrigger(groupId, config);
                Platform.runLater(() -> {
                    busy.set(false);
                    reload.run();
                });
            } catch (Exception e) {
                Platform.runLater(() -> {
                    busy.set(false);
                    error.setText("添加规则失败: " + e.getMessage());
                    updateButtons.run();
                });
            }
        });
    }

    private TriggerConfig showAlarmRuleDialog(GroupId groupId) {
        Dialog<TriggerConfig> dialog = DesktopTheme.dialog();
        dialog.setTitle("ItemSync");
        dialog.setHeaderText("添加闹钟规则：" + groupTitle(groupId));

        DayOfWeek[] order = {
                DayOfWeek.MONDAY, DayOfWeek.TUESDAY, DayOfWeek.WEDNESDAY,
                DayOfWeek.THURSDAY, DayOfWeek.FRIDAY, DayOfWeek.SATURDAY, DayOfWeek.SUNDAY
        };
        CheckBox[] boxes = new CheckBox[order.length];
        HBox days = new HBox(6);
        for (int index = 0; index < order.length; index++) {
            boxes[index] = new CheckBox(dayLabel(order[index]));
            boxes[index].setSelected(index < 5);
            days.getChildren().add(boxes[index]);
        }
        Label timeLabel = new Label("时间");
        TextField timeField = new TextField("23:00");
        timeLabel.setLabelFor(timeField);
        timeField.setAccessibleText("同步时间，格式 HH:mm");
        Label zone = new Label("时区: " + ZoneId.systemDefault().getId());
        Label hint = new Label("选择星期和时间；到点后触发一次同步。");
        hint.setWrapText(true);
        Label error = new Label();
        error.getStyleClass().add("error-text");
        error.setWrapText(true);

        VBox content = new VBox(10, days, new HBox(8, timeLabel, timeField), zone, hint, error);
        content.setPadding(new Insets(10));
        DesktopTheme.fill(dialog, content);
        dialog.getDialogPane().setPrefWidth(430);

        ButtonType add = new ButtonType("添加", ButtonBar.ButtonData.OK_DONE);
        dialog.getDialogPane().getButtonTypes().addAll(add, ButtonType.CANCEL);
        AtomicReference<TriggerConfig> result = new AtomicReference<>();
        Button addButton = (Button) dialog.getDialogPane().lookupButton(add);
        addButton.addEventFilter(ActionEvent.ACTION, event -> {
            try {
                Set<DayOfWeek> selected = EnumSet.noneOf(DayOfWeek.class);
                for (int index = 0; index < boxes.length; index++) {
                    if (boxes[index].isSelected()) {
                        selected.add(order[index]);
                    }
                }
                if (selected.isEmpty()) {
                    throw new IllegalArgumentException("至少选择一天");
                }
                LocalTime time;
                try {
                    time = LocalTime.parse(timeField.getText().trim(),
                            DateTimeFormatter.ofPattern("HH:mm"));
                } catch (DateTimeParseException e) {
                    throw new IllegalArgumentException("时间格式应为 HH:mm", e);
                }
                result.set(new TriggerConfig.Alarm(
                        new AlarmSchedule(selected, time, ZoneId.systemDefault())));
            } catch (RuntimeException e) {
                error.setText(e.getMessage() == null ? "规则无效" : e.getMessage());
                event.consume();
            }
        });
        dialog.setResultConverter(button -> button == add ? result.get() : null);
        return dialog.showAndWait().orElse(null);
    }

    private static boolean hasDirectoryRule(List<Trigger> triggers) {
        for (Trigger trigger : triggers) {
            try {
                if (TriggerConfigCodec.decode(trigger.configJson())
                        instanceof TriggerConfig.DirectoryChange) {
                    return true;
                }
            } catch (RuntimeException ignored) {
                // An unreadable rule is left for the user to delete; it is not a directory rule.
            }
        }
        return false;
    }

    private static String triggerText(Trigger trigger) {
        String state = trigger.enabled() ? "启用" : "停用";
        try {
            TriggerConfig config = TriggerConfigCodec.decode(trigger.configJson());
            if (config instanceof TriggerConfig.Alarm alarm) {
                return state + "  闹钟  " + daysText(alarm.schedule().days()) + "  "
                        + alarm.schedule().time() + "  " + alarm.schedule().zone().getId();
            }
            if (config instanceof TriggerConfig.DirectoryChange) {
                return state + "  目录变动（同步根）";
            }
            if (config instanceof TriggerConfig.ProcessEvent process) {
                return state + "  程序事件  " + String.join(", ", process.executables());
            }
        } catch (RuntimeException ignored) {
            // Fall through to the raw value so a corrupt rule is still visible and deletable.
        }
        return state + "  " + trigger.type() + "  " + trigger.configJson();
    }

    private static String daysText(Set<DayOfWeek> days) {
        if (days.size() == DayOfWeek.values().length) {
            return "每天";
        }
        if (days.equals(EnumSet.of(DayOfWeek.MONDAY, DayOfWeek.TUESDAY,
                DayOfWeek.WEDNESDAY, DayOfWeek.THURSDAY, DayOfWeek.FRIDAY))) {
            return "工作日";
        }
        List<String> labels = new ArrayList<>();
        for (DayOfWeek day : DayOfWeek.values()) {
            if (days.contains(day)) {
                labels.add(dayLabel(day));
            }
        }
        return String.join("、", labels);
    }

    private static String dayLabel(DayOfWeek day) {
        return switch (day) {
            case MONDAY -> "一";
            case TUESDAY -> "二";
            case WEDNESDAY -> "三";
            case THURSDAY -> "四";
            case FRIDAY -> "五";
            case SATURDAY -> "六";
            case SUNDAY -> "日";
        };
    }

    private boolean confirmDeleteRule(Trigger trigger) {
        ButtonType deleteRule = new ButtonType("删除规则", ButtonBar.ButtonData.OTHER);
        ButtonType cancelDelete = new ButtonType("取消", ButtonBar.ButtonData.CANCEL_CLOSE);
        Alert alert = new Alert(Alert.AlertType.CONFIRMATION,
                "删除规则“" + triggerText(trigger) + "”？\n删除后立即生效。",
                deleteRule, cancelDelete);
        alert.setTitle("ItemSync");
        alert.setHeaderText(null);
        DesktopTheme.apply(alert);
        return alert.showAndWait().orElse(cancelDelete) == deleteRule;
    }

    /**
     * Adds a group to the persisted list. The running backend is built at startup, so the new
     * group only starts syncing after a restart; the window says so instead of pretending.
     */
    private void addGroup(Stage stage) {
        if (config.groups().size() >= DesktopConfig.MAX_GROUPS) {
            showInfo("最多只能有 " + DesktopConfig.MAX_GROUPS + " 个同步组。");
            return;
        }
        Dialog<Boolean> dialog = DesktopTheme.dialog();
        dialog.setTitle("ItemSync");
        dialog.setHeaderText("添加同步组");
        dialog.setResizable(true);

        Label nameLabel = new Label("组名");
        TextField nameField = new TextField();
        nameLabel.setLabelFor(nameField);
        nameField.setAccessibleText("组名");
        nameField.setPromptText("例如 工作（留空则使用组 ID）");
        Label idLabel = new Label("组 ID");
        TextField idField = new TextField(GroupId.random().value());
        idLabel.setLabelFor(idField);
        idField.setAccessibleText("组 ID");
        idField.setPromptText("8 位 [0-9a-z]；加入已有组时填写对方的组 ID");
        Label rootFieldLabel = new Label("同步根");
        TextField rootField = new TextField(nextGroupRoot().toString());
        rootFieldLabel.setLabelFor(rootField);
        rootField.setAccessibleText("同步根");
        Button browse = new Button("浏览...");
        browse.setOnAction(event -> {
            DirectoryChooser chooser = new DirectoryChooser();
            chooser.setTitle("选择同步根");
            Path current = null;
            try {
                current = PathSupport.expandUser(rootField.getText()).toAbsolutePath();
            } catch (RuntimeException ignored) {
                // Keep the data directory as the starting point.
            }
            chooser.setInitialDirectory(current != null && Files.isDirectory(current)
                    ? current.toFile()
                    : config.dataDir().toFile());
            File selected = chooser.showDialog(dialog.getDialogPane().getScene().getWindow());
            if (selected != null) {
                rootField.setText(selected.getAbsolutePath());
            }
        });
        HBox rootBox = new HBox(8, rootField, browse);
        HBox.setHgrow(rootField, Priority.ALWAYS);

        Label hint = new Label("组 ID 是本机的发现键，添加后不可修改；加入已有组时输入同一个组 ID，"
                + "并选择本机自己的同步根。\n每组一个同步根，目录不能与其他组相同或嵌套；"
                + "组名只在本机显示，不会同步给其他设备。");
        hint.setWrapText(true);
        Label restartHint = new Label("新组在重启 ItemSync 后开始同步。");
        restartHint.setWrapText(true);
        Label error = new Label();
        error.getStyleClass().add("error-text");
        error.setWrapText(true);

        GridPane grid = new GridPane();
        grid.setHgap(12);
        grid.setVgap(8);
        grid.addRow(0, nameLabel, nameField);
        grid.addRow(1, idLabel, idField);
        grid.addRow(2, rootFieldLabel, rootBox);

        VBox content = new VBox(12, grid, hint, restartHint, error);
        content.setPadding(new Insets(10));
        DesktopTheme.fill(dialog, content);
        dialog.getDialogPane().setPrefWidth(620);

        ButtonType add = new ButtonType("添加", ButtonBar.ButtonData.OK_DONE);
        dialog.getDialogPane().getButtonTypes().addAll(add, ButtonType.CANCEL);
        dialog.setResultConverter(button -> button == add ? Boolean.TRUE : null);

        AtomicReference<GroupId> added = new AtomicReference<>();
        Button addButton = (Button) dialog.getDialogPane().lookupButton(add);
        addButton.addEventFilter(ActionEvent.ACTION, event -> {
            try {
                Path root = PathSupport.expandUser(rootField.getText()).toAbsolutePath().normalize();
                if (Files.exists(root) && !Files.isDirectory(root)) {
                    throw new IllegalArgumentException("同步根不是目录: " + root);
                }
                GroupId groupId = GroupId.parse(idField.getText());
                if (config.findGroup(groupId).isPresent()) {
                    throw new IllegalArgumentException("本机已有该组 ID，不能重复添加");
                }
                if (rootTaken(root)) {
                    throw new IllegalArgumentException(
                            "同步根与其他同步组重叠：每个目录只能属于一个同步组");
                }
                Files.createDirectories(root);
                config = service.changeConfig(current -> current.addGroup(
                        new DesktopGroup(groupId, nameField.getText(), root)));
                added.set(groupId);
            } catch (Exception e) {
                error.setText("添加失败: " + addGroupFailure(e));
                event.consume();
            }
        });

        if (dialog.showAndWait().orElse(false)) {
            reloadGroups(added.get());
            showRestartNotice("已添加，请重启 ItemSync 使该组开始同步", stage);
        }
    }

    private String addGroupFailure(Exception e) {
        String message = e.getMessage();
        if (message == null || message.isBlank()) {
            return e.getClass().getSimpleName();
        }
        if (message.contains("duplicate sync group")) {
            return "本机已有该组 ID，不能重复添加";
        }
        if (message.contains("overlap")) {
            return "同步根与其他同步组重叠：每个目录只能属于一个同步组";
        }
        if (message.contains("at most")) {
            return "最多只能有 " + DesktopConfig.MAX_GROUPS + " 个同步组";
        }
        return message;
    }

    private Path nextGroupRoot() {
        // The default must live outside the data directory: DesktopConfig rejects a sync
        // root that contains (or is contained by) the data directory.
        Path base = Path.of(System.getProperty("user.home", "."), "ItemSync")
                .toAbsolutePath().normalize();
        for (int index = 1; index <= DesktopConfig.MAX_GROUPS + 1; index++) {
            Path candidate = base.resolve("root-" + index);
            if (!rootTaken(candidate)) {
                return candidate;
            }
        }
        return base.resolve("root-new");
    }

    private boolean rootTaken(Path candidate) {
        Path normalized = candidate.toAbsolutePath().normalize();
        for (DesktopGroup group : config.groups()) {
            Path root = group.root().toAbsolutePath().normalize();
            if (normalized.startsWith(root) || root.startsWith(normalized)) {
                return true;
            }
        }
        return false;
    }

    /**
     * Renames the group, changes its sync root or deletes it. The group id is immutable.
     */
    private void groupSettings(Stage stage) {
        DesktopGroup group = selectedGroupId == null
                ? null
                : config.findGroup(selectedGroupId).orElse(null);
        if (group == null) {
            showInfo("本机还没有同步组。");
            return;
        }
        Dialog<Boolean> dialog = DesktopTheme.dialog();
        dialog.setTitle("ItemSync");
        dialog.setHeaderText("组设置：" + groupText(group));

        Label idLabel = new Label("组 ID");
        TextField idField = new TextField(group.id().value());
        idField.setEditable(false);
        idLabel.setLabelFor(idField);
        idField.setAccessibleText("组 ID");
        Label nameLabel = new Label("组名");
        TextField nameField = new TextField(group.name());
        nameLabel.setLabelFor(nameField);
        nameField.setAccessibleText("组名");
        Label rootFieldLabel = new Label("同步根");
        TextField rootField = new TextField(group.root().toString());
        rootField.setEditable(false);
        rootFieldLabel.setLabelFor(rootField);
        rootField.setAccessibleText("同步根");

        Label hint = new Label("组 ID 添加后不可修改；需要更换组 ID 请删除该组后重新添加。\n"
                + "更换同步根会清空该组的版本、冲突、同步游标与运行记录，"
                + "保留组 ID、信任、规则和设备列表；旧目录中的文件不会被删除。\n"
                + "组名只在本机显示，不会同步给其他设备。");
        hint.setWrapText(true);
        Label error = new Label();
        error.getStyleClass().add("error-text");
        error.setWrapText(true);

        GridPane grid = new GridPane();
        grid.setHgap(12);
        grid.setVgap(8);
        grid.addRow(0, idLabel, idField);
        grid.addRow(1, nameLabel, nameField);
        grid.addRow(2, rootFieldLabel, rootField);

        VBox content = new VBox(12, grid, hint, error);
        content.setPadding(new Insets(10));
        DesktopTheme.fill(dialog, content);
        dialog.getDialogPane().setPrefWidth(640);

        ButtonType save = new ButtonType("保存名称", ButtonBar.ButtonData.OK_DONE);
        ButtonType toggle = new ButtonType(group.enabled() ? "停用此组" : "启用此组",
                ButtonBar.ButtonData.OTHER);
        ButtonType changeRoot = new ButtonType("更换同步根", ButtonBar.ButtonData.OTHER);
        ButtonType delete = new ButtonType("删除此组", ButtonBar.ButtonData.OTHER);
        ButtonType close = new ButtonType("关闭", ButtonBar.ButtonData.CANCEL_CLOSE);
        dialog.getDialogPane().getButtonTypes().addAll(save, toggle, changeRoot, delete, close);
        dialog.setResultConverter(button -> button == save ? Boolean.TRUE : null);

        AtomicBoolean deleted = new AtomicBoolean();
        AtomicBoolean rootChanged = new AtomicBoolean();
        AtomicBoolean toggled = new AtomicBoolean();
        Button saveButton = (Button) dialog.getDialogPane().lookupButton(save);
        saveButton.addEventFilter(ActionEvent.ACTION, event -> {
            try {
                config = service.changeConfig(current -> current.renameGroup(group.id(), nameField.getText()));
            } catch (Exception e) {
                error.setText("保存失败: " + e.getMessage());
                event.consume();
            }
        });
        Button toggleButton = (Button) dialog.getDialogPane().lookupButton(toggle);
        toggleButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            try {
                config = service.changeConfig(current -> current.setGroupEnabled(group.id(), !group.enabled()));
                toggled.set(true);
                dialog.close();
            } catch (Exception e) {
                error.setText("切换失败: " + e.getMessage());
            }
        });
        Button changeRootButton = (Button) dialog.getDialogPane().lookupButton(changeRoot);
        changeRootButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            DirectoryChooser chooser = new DirectoryChooser();
            chooser.setTitle("选择新的同步根");
            chooser.setInitialDirectory(group.root().toFile());
            File selected = chooser.showDialog(dialog.getDialogPane().getScene().getWindow());
            if (selected == null) {
                return;
            }
            Path newRoot = selected.toPath().toAbsolutePath().normalize();
            if (newRoot.equals(group.root().toAbsolutePath().normalize())) {
                showInfo("同步根没有变化。");
                return;
            }
            if (!confirmChangeRoot(group, newRoot)) {
                return;
            }
            try {
                Files.createDirectories(newRoot);
                resetGroupRoot(group.id(), newRoot);
                config = config.changeRoot(group.id(), newRoot);
                rootChanged.set(true);
                dialog.close();
            } catch (Exception e) {
                error.setText("更换失败: " + e.getMessage());
            }
        });
        Button deleteButton = (Button) dialog.getDialogPane().lookupButton(delete);
        deleteButton.addEventFilter(ActionEvent.ACTION, event -> {
            event.consume();
            if (!confirmDeleteGroup(group)) {
                return;
            }
            try {
                deleteGroupData(group.id());
                config = config.removeGroup(group.id());
                deleted.set(true);
                dialog.close();
            } catch (Exception e) {
                error.setText("删除失败: " + e.getMessage());
            }
        });

        boolean saved = dialog.showAndWait().orElse(false);
        if (deleted.get()) {
            showRestartRequired("已删除同步组 " + groupText(group)
                    + "。\n为避免已删除的组继续同步，ItemSync 将立即退出；重启后该组不再运行。\n"
                    + "本地文件保留；该组的规则、设备列表、版本与同步元数据已清理。", stage);
        } else if (rootChanged.get()) {
            showRestartRequired("已更换同步组 " + groupText(group) + " 的同步根。\n"
                    + "旧目录中的文件保留；该组的版本、冲突、游标与运行记录已清空。\n"
                    + "重启 ItemSync 后从新目录重新扫描。", stage);
        } else if (toggled.get()) {
            boolean enabled = !group.enabled();
            showRestartRequired("已" + (enabled ? "启用" : "停用") + "同步组 "
                    + groupText(group) + "。\n"
                    + "重启 ItemSync 后" + (enabled ? "开始" : "停止")
                    + "该组的发现、同步与连接。", stage);
        } else if (saved) {
            reloadGroups(group.id());
            refreshAsync();
        }
    }

    private boolean confirmChangeRoot(DesktopGroup group, Path newRoot) {
        ButtonType change = new ButtonType("更换同步根", ButtonBar.ButtonData.OTHER);
        ButtonType cancelChange = new ButtonType("取消", ButtonBar.ButtonData.CANCEL_CLOSE);
        Alert alert = new Alert(Alert.AlertType.WARNING,
                "更换同步根会停止该组同步，并清空该组的版本、冲突、同步游标与运行记录。\n"
                        + "组 ID、信任、规则和设备列表保留；旧目录中的文件不会被删除。\n\n"
                        + "旧根: " + group.root() + "\n新根: " + newRoot,
                change, cancelChange);
        alert.setTitle("ItemSync");
        alert.setHeaderText("更换 " + groupText(group) + " 的同步根？");
        DesktopTheme.apply(alert);
        return alert.showAndWait().orElse(cancelChange) == change;
    }

    private boolean confirmDeleteGroup(DesktopGroup group) {
        Dialog<Boolean> dialog = DesktopTheme.dialog();
        dialog.setTitle("ItemSync");
        dialog.setHeaderText("删除同步组 " + groupText(group) + "？");
        Label warning = new Label("· 本地同步根中的文件会保留，不会被删除。\n"
                + "· 本机不再显示该组；重启 ItemSync 后停止该组的发现、同步与信任连接。\n"
                + "· 该组的规则、设备列表、版本与同步元数据会立即清理。\n"
                + "此操作不可撤销；需要恢复时请重新添加该组 ID 与同步根。");
        warning.setWrapText(true);
        VBox content = new VBox(10, warning);
        content.setPadding(new Insets(10));
        DesktopTheme.fill(dialog, content);
        ButtonType confirm = new ButtonType("确认删除", ButtonBar.ButtonData.OK_DONE);
        dialog.getDialogPane().getButtonTypes().addAll(confirm, ButtonType.CANCEL);
        dialog.setResultConverter(button -> button == confirm ? Boolean.TRUE : null);
        return dialog.showAndWait().orElse(false);
    }

    /**
     * Reports a configuration change that the running backend cannot pick up until a restart.
     */
    private void showRestartNotice(String message, Stage stage) {
        String executable = packagedExecutable();
        ButtonType restart = new ButtonType(executable == null ? "退出 ItemSync" : "立即重启",
                ButtonBar.ButtonData.OK_DONE);
        ButtonType later = new ButtonType("稍后", ButtonBar.ButtonData.CANCEL_CLOSE);
        Alert alert = new Alert(Alert.AlertType.INFORMATION,
                executable == null ? message + "\n\n请手动重新启动 ItemSync。" : message,
                restart, later);
        alert.setTitle("ItemSync");
        alert.setHeaderText(null);
        DesktopTheme.apply(alert);
        if (alert.showAndWait().orElse(later) == restart) {
            restart(stage, executable);
        }
    }

    /**
     * Stops the service before touching the database: its group runtime still writes the
     * metadata of the group being deleted. The caller must restart after this.
     */
    private void deleteGroupData(GroupId groupId) throws Exception {
        closeResources();
        try (JdbcMetadataStore store = openMetadataStore()) {
            GroupDataReset.delete(store, groupId);
        }
    }

    private void resetGroupRoot(GroupId groupId, Path newRoot) throws Exception {
        closeResources();
        try (JdbcMetadataStore store = openMetadataStore()) {
            GroupDataReset.reset(store, groupId,
                    new SyncRoot(newRoot.toString(), null, null));
        }
    }

    private JdbcMetadataStore openMetadataStore() throws Exception {
        Path dbDirectory = Files.createDirectories(config.dataDir().resolve("db"));
        return JdbcMetadataStore.open(
                "jdbc:sqlite:" + dbDirectory.resolve("itemsync.sqlite").toAbsolutePath());
    }

    /**
     * A group deletion cannot be undone in the running backend: it would keep serving the
     * group until the process exits. This notice therefore exits even if restarting fails.
     */
    private void showRestartRequired(String message, Stage stage) {
        String executable = packagedExecutable();
        ButtonType exit = new ButtonType(executable == null ? "退出 ItemSync" : "退出并重启",
                ButtonBar.ButtonData.OK_DONE);
        Alert alert = new Alert(Alert.AlertType.WARNING,
                executable == null ? message + "\n\n请手动重新启动 ItemSync。" : message, exit);
        alert.setTitle("ItemSync");
        alert.setHeaderText(null);
        DesktopTheme.apply(alert);
        alert.showAndWait();
        restart(stage, executable);
    }

    /**
     * Closes the service (and therefore its listening ports) before launching the replacement
     * process; launching first would race the old process for the sync port.
     */
    private void restart(Stage stage, String executable) {
        exiting = true;
        closeResources();
        releaseInstance();
        if (executable != null) {
            try {
                new ProcessBuilder(executable, "--data",
                        config.dataDir().toAbsolutePath().toString()).start();
            } catch (IOException e) {
                showError("无法重新启动: " + e.getMessage() + "\n请手动启动 ItemSync。");
            }
        }
        stage.close();
        Platform.exit();
        System.exit(0);
    }

    private String packagedExecutable() {
        String configured = config.launchCommand();
        if (isExecutable(configured)) {
            return configured.trim();
        }
        String current = AutostartCommand.currentExecutable();
        return isExecutable(current) ? current.trim() : null;
    }

    private static boolean isExecutable(String candidate) {
        return candidate != null && !candidate.isBlank()
                && candidate.trim().toLowerCase(Locale.ROOT).endsWith(".exe");
    }

    private void configureAutostart(CheckBox checkBox) {
        if (!WindowsAutostart.isSupported()) {
            checkBox.setDisable(true);
            checkBox.setTooltip(new Tooltip("仅 Windows 支持"));
            return;
        }
        try {
            checkBox.setSelected(WindowsAutostart.isEnabled());
        } catch (IOException ignored) {
            // the registry may be unreadable; leave the checkbox off
        }
        String command = AutostartCommand.resolve(config.launchCommand(),
                AutostartCommand.currentExecutable(), config.dataDir());
        checkBox.setDisable(command == null);
        if (command == null) {
            checkBox.setTooltip(new Tooltip(
                    "需要打包后的 ItemSync.exe，或在 desktop.properties 中配置 launch-command"));
            return;
        }
        checkBox.setTooltip(new Tooltip("登录后自动启动 ItemSync"));
        checkBox.setOnAction(event -> {
            try {
                if (checkBox.isSelected()) {
                    WindowsAutostart.enable(command);
                } else {
                    WindowsAutostart.disable();
                }
            } catch (Exception e) {
                checkBox.setSelected(!checkBox.isSelected());
                showError("设置开机自启失败: " + e.getMessage());
            }
        });
    }

    private void installTray(Stage stage) {
        if (!SystemTray.isSupported()) {
            return;
        }
        BufferedImage image = new BufferedImage(16, 16, BufferedImage.TYPE_INT_ARGB);
        Graphics2D graphics = image.createGraphics();
        graphics.setRenderingHint(RenderingHints.KEY_ANTIALIASING,
                RenderingHints.VALUE_ANTIALIAS_ON);
        graphics.setColor(new Color(0xF4F1EA));
        graphics.fillRoundRect(0, 0, 16, 16, 4, 4);
        graphics.setStroke(new BasicStroke(1.6f, BasicStroke.CAP_ROUND,
                BasicStroke.JOIN_ROUND));
        graphics.setColor(new Color(0x171B1E));
        graphics.drawLine(3, 6, 12, 6);
        graphics.drawLine(9, 4, 12, 6);
        graphics.drawLine(9, 8, 12, 6);
        graphics.setColor(new Color(0xB45309));
        graphics.drawLine(4, 10, 13, 10);
        graphics.drawLine(4, 10, 7, 8);
        graphics.drawLine(4, 10, 7, 12);
        graphics.dispose();

        trayIcon = new TrayIcon(image, "ItemSync");
        trayIcon.setImageAutoSize(true);
        trayIcon.addMouseListener(new MouseAdapter() {
            @Override
            public void mouseReleased(MouseEvent event) {
                if (event.isPopupTrigger()) {
                    showTrayMenu(stage, event);
                }
            }
        });
        trayIcon.addActionListener(event -> Platform.runLater(this::openManagement));
        try {
            SystemTray.getSystemTray().add(trayIcon);
        } catch (AWTException e) {
            trayIcon = null;
        }
    }

    private void showTrayMenu(Stage stage, MouseEvent event) {
        JPopupMenu popup = new JPopupMenu();
        popup.setLightWeightPopupEnabled(false);
        Font font = trayFont();
        popup.setFont(font);
        popup.setBackground(new Color(0xFBFAF6));
        popup.setBorder(BorderFactory.createLineBorder(new Color(0xD9D3C7)));
        JMenuItem open = trayItem("打开浏览器管理页", font);
        JMenuItem legacy = trayItem("打开旧版管理工具", font);
        JMenuItem sync = trayItem("全部同步", font);
        JMenuItem exitItem = trayItem("退出", font);
        open.addActionListener(action -> Platform.runLater(this::openManagement));
        legacy.addActionListener(action -> Platform.runLater(() -> openWindow(stage)));
        sync.addActionListener(action -> Platform.runLater(this::syncAllAsync));
        exitItem.addActionListener(action -> Platform.runLater(() -> exit(stage)));
        popup.add(open);
        popup.add(legacy);
        popup.add(sync);
        popup.addSeparator();
        popup.add(exitItem);
        popup.show(trayMenuOwner(), event.getXOnScreen(), event.getYOnScreen());
    }

    private static JMenuItem trayItem(String text, Font font) {
        JMenuItem item = new JMenuItem(text);
        item.setFont(font);
        item.setBackground(new Color(0xFBFAF6));
        item.setForeground(new Color(0x171B1E));
        item.setBorderPainted(false);
        return item;
    }

    private JWindow trayMenuOwner() {
        JWindow owner = trayMenuOwner;
        if (owner == null) {
            owner = new JWindow();
            owner.setAlwaysOnTop(true);
            owner.setFocusableWindowState(false);
            owner.setSize(1, 1);
            owner.setLocation(0, 0);
            try {
                owner.setOpacity(0f);
            } catch (RuntimeException ignored) {
                // translucency may be unsupported
            }
            owner.setVisible(true);
            trayMenuOwner = owner;
        }
        return owner;
    }

    private static Font trayFont() {
        String[] candidates = {"Microsoft YaHei UI", "Microsoft YaHei", "SimSun", "Noto Sans CJK SC"};
        for (String name : candidates) {
            Font font = new Font(name, Font.PLAIN, 12);
            if (font.canDisplay('中')) {
                return font;
            }
        }
        return new Font(Font.DIALOG, Font.PLAIN, 12);
    }

    private void openData() {
        try {
            Desktop.getDesktop().open(config.dataDir().toFile());
        } catch (Exception e) {
            showError("无法打开目录: " + e.getMessage());
        }
    }

    private void exit(Stage stage) {
        exiting = true;
        stop();
        stage.close();
        Platform.exit();
        System.exit(0);
    }

    private void closeResources() {
        if (sessionListener != null) {
            Desktop.getDesktop().removeAppEventListener(sessionListener);
            sessionListener = null;
        }
        if (management != null) {
            management.close();
            management = null;
        }
        if (statusScheduler != null) {
            statusScheduler.shutdownNow();
        }
        if (worker != null) {
            worker.shutdownNow();
        }
        if (service != null) {
            config = service.configuration();
            service.close();
            service = null;
        }
        if (trayIcon != null && SystemTray.isSupported()) {
            try {
                SystemTray.getSystemTray().remove(trayIcon);
            } catch (RuntimeException ignored) {
                // the tray may already be gone
            }
            trayIcon = null;
        }
        JWindow menuOwner = trayMenuOwner;
        trayMenuOwner = null;
        if (menuOwner != null) {
            SwingUtilities.invokeLater(menuOwner::dispose);
        }
    }

    private void releaseInstance() {
        if (instance != null) {
            try {
                instance.close();
            } catch (IOException failure) {
                LOG.log(System.Logger.Level.WARNING, "Cannot release desktop instance lock", failure);
            } finally {
                instance = null;
            }
        }
    }

    private void showInfo(String message) {
        ButtonType close = new ButtonType("关闭", ButtonBar.ButtonData.OK_DONE);
        Alert alert = new Alert(Alert.AlertType.INFORMATION, message, close);
        alert.setTitle("ItemSync");
        alert.setHeaderText(null);
        DesktopTheme.apply(alert);
        alert.showAndWait();
    }

    private void showError(String message) {
        ButtonType close = new ButtonType("关闭", ButtonBar.ButtonData.OK_DONE);
        Alert alert = new Alert(Alert.AlertType.ERROR, message, close);
        alert.setTitle("ItemSync");
        alert.setHeaderText(null);
        DesktopTheme.apply(alert);
        alert.showAndWait();
    }

    private static Path parseDataDir(List<String> args) {
        for (int i = 0; i < args.size(); i++) {
            if ("--data".equals(args.get(i)) && i + 1 < args.size()) {
                Path data = PathSupport.expandUser(args.get(i + 1)).toAbsolutePath();
                try {
                    Files.createDirectories(data);
                } catch (IOException e) {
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
        } catch (IOException e) {
            return null;
        }
        return data;
    }

    private static Thread daemon(Runnable runnable, String name) {
        Thread thread = new Thread(runnable, name);
        thread.setDaemon(true);
        return thread;
    }
}
