package github.gtouming.itemsync.desktop;

import com.google.gson.Gson;
import com.google.gson.JsonParser;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import github.gtouming.itemsync.domain.identity.ConflictId;
import github.gtouming.itemsync.domain.identity.DeviceId;
import github.gtouming.itemsync.domain.identity.GroupId;
import github.gtouming.itemsync.domain.identity.ItemId;
import github.gtouming.itemsync.domain.identity.TriggerId;
import github.gtouming.itemsync.domain.identity.VersionId;
import github.gtouming.itemsync.domain.model.SyncRun;
import github.gtouming.itemsync.domain.model.Trigger;
import github.gtouming.itemsync.sync.state.ConflictResolver;
import github.gtouming.itemsync.sync.engine.SyncRunResult;
import github.gtouming.itemsync.sync.engine.group.GroupRuntime;
import github.gtouming.itemsync.sync.trigger.TriggerConfig;
import github.gtouming.itemsync.sync.trigger.TriggerConfigCodec;
import github.gtouming.itemsync.platform.desktop.DesktopConfig;
import github.gtouming.itemsync.platform.desktop.DesktopSecurity;
import github.gtouming.itemsync.platform.desktop.DesktopGroup;
import java.awt.Desktop;
import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Base64;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.function.Supplier;
import java.nio.file.Path;

/** Local browser management endpoint for one running desktop node. */
final class ManagementHttp implements AutoCloseable {
    private final HttpServer server;
    private final DesktopSecurity security;
    private final DesktopService service;
    private final ManagementAutostart autostart;
    private final Gson json = new Gson();
    private final SecureRandom random = new SecureRandom();
    private final Map<String, Long> sessions = new HashMap<>();
    private record Ticket(long sessionStart, long issued) {}
    private final Map<String, Ticket> tickets = new HashMap<>(); // guarded by sessions
    private static final long TICKET_LIMIT = TimeUnit.SECONDS.toNanos(10);
    private final URI origin;
    private final Supplier<CompletableFuture<Path>> chooseRoot;
    private final Map<String, CompletableFuture<Path>> roots = new HashMap<>(); // guarded by sessions
    private CompletableFuture<Path> openPicker;
    private long nextAttempt;
    private boolean desktopActive = true;
    private long lockGeneration;
    private static final long SESSION_LIMIT = TimeUnit.MINUTES.toNanos(15);

    ManagementHttp(DesktopSecurity security, DesktopService service) throws IOException {
        this(security, service, () -> CompletableFuture.failedFuture(new IllegalStateException("No directory chooser")));
    }

    ManagementHttp(DesktopSecurity security, DesktopService service, Supplier<CompletableFuture<Path>> chooseRoot) throws IOException {
        this(security, service, chooseRoot, null);
    }

    ManagementHttp(DesktopSecurity security, DesktopService service, Supplier<CompletableFuture<Path>> chooseRoot,
                   ManagementAutostart autostart) throws IOException {
        this.chooseRoot = chooseRoot;
        this.security = security;
        this.service = service;
        this.autostart = autostart;
        server = HttpServer.create(new InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0), 8);
        origin = URI.create("http://127.0.0.1:" + server.getAddress().getPort());
        server.createContext("/", this::handle);
        server.start();
    }

    URI origin() { return origin; }

    private void handle(HttpExchange ex) throws IOException {
        try (ex) {
            ex.getResponseHeaders().set("Cache-Control", "no-store");
            ex.getResponseHeaders().set("X-Content-Type-Options", "nosniff");
            ex.getResponseHeaders().set("Referrer-Policy", "no-referrer");
            ex.getResponseHeaders().set("Content-Security-Policy", "default-src 'none'; script-src 'self'; worker-src 'self'; style-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'");
            String path = ex.getRequestURI().getRawPath();
            if (!origin.getAuthority().equals(ex.getRequestHeaders().getFirst("Host"))
                    || ex.getRequestURI().getRawQuery() != null) { status(ex, 403); return; }
            if (path.equals("/") || path.equals("/live.js") || path.equals("/live.css") || path.equals("/navigation.js")) {
                if (!"GET".equals(ex.getRequestMethod())) { status(ex, 405); return; }
                String file = path.equals("/") ? "/live.html" : path;
                try (var in = getClass().getResourceAsStream("/management" + file)) {
                    if (in == null) { status(ex, 404); return; }
                    String mime = file.endsWith("js") ? "text/javascript" : file.endsWith("css") ? "text/css" : "text/html";
                    send(ex, mime, in.readAllBytes());
                }
                return;
            }
            if (!"POST".equals(ex.getRequestMethod())) { status(ex, 405); return; }
            if (!origin.toString().equals(ex.getRequestHeaders().getFirst("Origin"))) { status(ex, 403); return; }
            if (path.equals("/state")) {
                send(ex, "text/plain", (security.hasLocalPassword() ? "locked" : "setup").getBytes(StandardCharsets.US_ASCII));
                return;
            }
            if (path.equals("/unlock") || path.equals("/setup")) {
                try {
                    unlock(ex, path.equals("/setup"));
                } catch (IOException | RuntimeException | LinkageError failure) {
                    System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.ERROR,
                            "Management {0} failed: {1}", path, failure.getClass().getSimpleName());
                    if (ex.getResponseCode() == -1) status(ex, 500);
                }
                return;
            }
            String token = ex.getRequestHeaders().getFirst("X-ItemSync-Session");
            if (path.equals("/claim") || path.equals("/handoff")) {
                transfer(ex, token, path.equals("/claim")); return;
            }
            if (!valid(token)) { status(ex, 401); return; }
            Object result;
            if (path.equals("/root/pick") || path.equals("/root/result") || path.equals("/groups/create") || path.startsWith("/groups/join/")) {
                editGroup(ex, path, token); return;
            } else if (path.matches("/groups/[a-z0-9]{8}/rename")) {
                renameGroup(ex, GroupId.parse(path.substring(8, 16)), token); return;
            } else if (path.matches("/groups/[a-z0-9]{8}/root")) {
                changeGroupRoot(ex, GroupId.parse(path.substring(8, 16)), token); return;
            } else if (path.matches("/groups/[a-z0-9]{8}/enabled")) {
                setGroupEnabled(ex, GroupId.parse(path.substring(8, 16)), token); return;
            } else if (path.matches("/groups/[a-z0-9]{8}/removal")) {
                removal(ex, GroupId.parse(path.substring(8, 16)), token); return;
            } else if (path.matches("/groups/[a-z0-9]{8}/delete")) {
                deleteGroup(ex, GroupId.parse(path.substring(8, 16)), token); return;
            } else if (path.equals("/settings/autostart") || path.equals("/settings/autostart/update")) {
                manageAutostart(ex, token, path.endsWith("/update")); return;
            } else if (path.matches("/devices/[a-z0-9]{8}/[A-Za-z0-9-]{1,64}/trust")) {
                String[] parts = path.split("/");
                trustDevice(ex, GroupId.parse(parts[2]), parts[3], token); return;
            } else if (path.matches("/groups/[a-z0-9]{8}/sync")) {
                syncGroup(ex, GroupId.parse(path.substring(8, 16)), token); return;
            } else if (path.equals("/sync/all")) {
                syncAll(ex, token); return;
            } else if (path.equals("/groups")) {
                result = service.groups().stream().map(g -> Map.of("id", g.id().value(), "name", g.name(), "enabled", g.enabled())).toList();
            } else if (path.equals("/data-dir")) {
                result = Map.of("path", service.configuration().dataDir().toString());
            } else if (path.equals("/data-dir/open")) {
                // The page cannot open a folder itself; this is the host doing it, on an
                // origin-checked, session-gated request from a page served by this process.
                if (!Desktop.isDesktopSupported()
                        || !Desktop.getDesktop().isSupported(Desktop.Action.OPEN)) {
                    status(ex, 501); return;
                }
                try {
                    Desktop.getDesktop().open(service.configuration().dataDir().toFile());
                } catch (IOException | UnsupportedOperationException failure) {
                    status(ex, 500); return;
                }
                status(ex, 204); return;
            } else if (path.equals("/status")) {
                result = describeStatus(service.status(), !service.groupRuntimes().isEmpty());
            } else if (path.matches("/status/[a-z0-9]{8}")) {
                GroupId group = GroupId.parse(path.substring(8));
                if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
                boolean served = service.groupRuntimes().containsKey(group);
                try {
                    result = describeStatus(service.status(group), served);
                } catch (IllegalArgumentException notRunning) {
                    // A disabled group is configured but not served; report the config only.
                    var configured = service.groups().stream()
                            .filter(g -> g.id().equals(group)).findFirst().orElseThrow();
                    Map<String, Object> idle = new LinkedHashMap<>();
                    idle.put("group", group.value());
                    idle.put("name", configured.name());
                    idle.put("root", configured.root().toString());
                    idle.put("enabled", configured.enabled());
                    idle.put("running", false);
                    result = idle;
                }
            } else if (path.matches("/history/[a-z0-9]{8}")) {
                GroupId group = GroupId.parse(path.substring(9));
                if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
                result = Map.of("group", group.value(), "items",
                        service.historyItems(group).stream()
                                .map(item -> Map.of("id", item.id().value(),
                                        "path", item.path().value()))
                                .toList());
            } else if (path.matches("/versions/[a-z0-9]{8}/[^/]{1,64}")) {
                String[] parts = path.split("/");
                GroupId group = GroupId.parse(parts[2]);
                if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
                try {
                    result = Map.of("group", group.value(),
                            "versions", service.versions(group, new ItemId(parts[3])).stream()
                                    .map(version -> {
                                        Map<String, Object> row = new LinkedHashMap<>();
                                        row.put("id", version.id().value());
                                        row.put("size", version.size());
                                        row.put("mtime", version.mtime().toString());
                                        row.put("createdAt", version.createdAt().toString());
                                        return row;
                                    }).toList());
                } catch (IllegalArgumentException unknown) {
                    status(ex, 404); return;
                }
            } else if (path.matches("/versions/[a-z0-9]{8}/[^/]{1,64}/[^/]{1,64}/restore")) {
                String[] parts = path.split("/");
                restoreVersion(ex, GroupId.parse(parts[2]), parts[3], parts[4], token); return;
            } else if (path.matches("/rules/[a-z0-9]{8}")) {
                GroupId group = GroupId.parse(path.substring(7));
                if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
                result = Map.of("group", group.value(), "rules", rulesOf(group));
            } else if (path.matches("/rules/[a-z0-9]{8}/add")) {
                addRule(ex, GroupId.parse(path.split("/")[2]), token); return;
            } else if (path.matches("/rules/[a-z0-9]{8}/[^/]{1,64}/enabled")) {
                String[] parts = path.split("/");
                setRuleEnabled(ex, GroupId.parse(parts[2]), parts[3], token); return;
            } else if (path.matches("/rules/[a-z0-9]{8}/[^/]{1,64}/delete")) {
                deleteRule(ex, GroupId.parse(path.split("/")[2]), path.split("/")[3], token); return;
            } else if (path.matches("/conflicts/[a-z0-9]{8}")) {
                GroupId group = GroupId.parse(path.substring(11));
                if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
                result = Map.of("group", group.value(), "conflicts",
                        describeConflicts(service.openConflicts(group)));
            } else if (path.matches("/conflicts/[a-z0-9]{8}/[^/]{1,64}/resolve")) {
                resolveConflict(ex, GroupId.parse(path.split("/")[2]), path.split("/")[3], token);
                return;
            } else if (path.matches("/devices/[a-z0-9]{8}")) {
                GroupId group = GroupId.parse(path.substring(9));
                if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
                result = Map.of("group", group.value(), "devices", service.managementDevices(group));
            } else if (path.equals("/release")) {
                synchronized (sessions) { sessions.remove(token); roots.remove(token); }
                status(ex, 204); return;
            } else { status(ex, 404); return; }
            byte[] bytes = json.toJson(result).getBytes(StandardCharsets.UTF_8);
            if (!valid(token)) { status(ex, 401); return; }
            send(ex, "application/json", bytes);
        } catch (IOException | RuntimeException failure) {
            // A dropped connection tells the page nothing; a 500 at least names the failure.
            System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.ERROR,
                    "Management request failed: {0}", failure.getClass().getName());
            if (ex.getResponseCode() == -1) {
                try { status(ex, 500); } catch (IOException ignored) { /* connection is gone */ }
            }
        }
    }

    private boolean valid(String token) {
        synchronized (sessions) {
            Long start = sessions.get(token);
            return start != null && System.nanoTime() - start < SESSION_LIMIT;
        }
    }

    private void manageAutostart(HttpExchange ex, String token, boolean update) throws IOException {
        if (autostart == null) { status(ex, 404); return; }
        ManagementAutostart.State state;
        try {
            if (update) {
                if (!"text/plain;charset=UTF-8".equalsIgnoreCase(ex.getRequestHeaders().getFirst("Content-Type"))) {
                    status(ex, 415); return;
                }
                String body = new String(ex.getRequestBody().readNBytes(6), StandardCharsets.US_ASCII);
                if (!body.equals("true") && !body.equals("false")) { status(ex, 400); return; }
                boolean enabled = body.equals("true");
                synchronized (sessions) {
                    if (!valid(token)) { status(ex, 401); return; }
                    state = autostart.update(enabled);
                }
                if (state.enabled() != enabled) { status(ex, 409); return; }
            } else {
                state = autostart.read();
            }
        } catch (IOException failure) {
            System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.WARNING,
                    "Autostart registry operation failed: {0}", failure.getClass().getSimpleName());
            status(ex, 500); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        send(ex, "application/json", json.toJson(state).getBytes(StandardCharsets.UTF_8));
    }

    private static String readGroupName(HttpExchange ex) throws IOException {
        byte[] bytes = ex.getRequestBody().readNBytes(321);
        if (bytes.length > 320) return null;
        try {
            String name = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString().strip();
            return name.isEmpty() || name.length() > 80 || name.chars().anyMatch(Character::isISOControl) ? null : name;
        } catch (CharacterCodingException invalid) {
            return null;
        }
    }

    /**
     * Restores an older version of one file. The restore writes into the sync root, so it is
     * refused for a group that has a pending removal.
     */
    private void restoreVersion(HttpExchange ex, GroupId group, String item, String version,
                                String token) throws IOException {
        if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
        synchronized (sessions) {
            if (!valid(token)) { status(ex, 401); return; }
            if (service.removalStateOf(group) != GroupRuntime.RemovalState.NONE) {
                status(ex, 409); return;
            }
        }
        try {
            service.restoreVersion(group, new ItemId(item), new VersionId(version));
        } catch (IllegalArgumentException unknown) {
            status(ex, 404); return;
        } catch (IOException failure) {
            status(ex, 404); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        send(ex, "application/json", json.toJson(Map.of("group", group.value(),
                "versions", service.versions(group, new ItemId(item)).stream()
                        .map(v -> Map.of("id", v.id().value(), "size", v.size(),
                                "mtime", v.mtime().toString()))
                        .toList())).getBytes(StandardCharsets.UTF_8));
    }

    /** One group's status as plain values; the record holds a Path and a run record. */
    private static Map<String, Object> describeStatus(DesktopService.Status status,
                                                      boolean running) {
        Map<String, Object> row = new HashMap<>();
        row.put("running", running);
        row.put("group", status.groupId() == null ? null : status.groupId().value());
        row.put("nodeId", status.nodeId().value());
        row.put("fingerprint", status.fingerprint());
        row.put("port", status.port());
        row.put("root", status.root() == null ? null : status.root().toString());
        row.put("openConflicts", status.openConflicts());
        row.put("trustWarning", status.trustWarning());
        row.put("lastError", status.lastError() == null ? null
                : status.lastError().getClass().getSimpleName());
        SyncRun run = status.lastRun();
        if (run == null) {
            row.put("lastRun", null);
        } else {
            Map<String, Object> lastRun = new HashMap<>();
            lastRun.put("startedAt", run.startedAt().toString());
            lastRun.put("endedAt", run.endedAt() == null ? null : run.endedAt().toString());
            lastRun.put("state", run.state().name());
            lastRun.put("stats", run.statsJson());
            lastRun.put("errorCode", run.errorCode() == null ? null : run.errorCode().name());
            row.put("lastRun", lastRun);
        }
        return row;
    }

    /**
     * Moves a group to a new sync root through the same directory chooser the create and
     * join flow uses. The group's metadata is cleared first, because a moved root has no
     * shared history with the old one; its files are left where they are.
     */
    private void changeGroupRoot(HttpExchange ex, GroupId group, String token) throws IOException {
        if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
        // The page picks the directory through the same /root/pick flow create and join use.
        Path root;
        CompletableFuture<Path> chosen;
        synchronized (sessions) {
            if (!valid(token)) { status(ex, 401); return; }
            chosen = roots.get(token);
            if (chosen == null) { status(ex, 409); return; }
            if (!chosen.isDone()) { status(ex, 202); return; }
            try {
                root = chosen.join();
            } catch (CompletionException failed) {
                roots.remove(token); status(ex, 500); return;
            }
            roots.remove(token);
        }
        if (root == null) { status(ex, 204); return; }
        try {
            service.changeGroupRoot(group, root);
        } catch (IllegalArgumentException invalid) {
            status(ex, 400); return;
        } catch (IOException failure) {
            System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.WARNING,
                    "Changing a group root failed: {0}", failure.getClass().getSimpleName());
            status(ex, 500); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        send(ex, "application/json", json.toJson(Map.of("group", group.value(),
                "root", root.toString(), "appliesOnRestart", true))
                .getBytes(StandardCharsets.UTF_8));
    }

    /**
     * Enables or disables one group. The flag is persisted and takes effect on the next
     * start, matching how the group is mounted; the reply says so instead of implying the
     * change is live.
     */
    private void setGroupEnabled(HttpExchange ex, GroupId group, String token) throws IOException {
        if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
        if (!"text/plain;charset=UTF-8".equalsIgnoreCase(
                ex.getRequestHeaders().getFirst("Content-Type"))) { status(ex, 415); return; }
        String body = new String(ex.getRequestBody().readNBytes(6), StandardCharsets.US_ASCII);
        if (!body.equals("true") && !body.equals("false")) { status(ex, 400); return; }
        boolean enabled = body.equals("true");
        try {
            synchronized (sessions) {
                if (!valid(token)) { status(ex, 401); return; }
                service.changeConfig(current -> {
                    DesktopConfig changed = current.setGroupEnabled(group, enabled);
                    changed.save();
                    return changed;
                });
            }
        } catch (IllegalArgumentException unknown) {
            status(ex, 404); return;
        } catch (IOException failure) {
            System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.WARNING,
                    "Changing the enabled flag failed: {0}",
                    failure.getClass().getSimpleName());
            status(ex, 500); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("group", group.value());
        result.put("enabled", enabled);
        result.put("appliesOnRestart", true);
        send(ex, "application/json", json.toJson(result).getBytes(StandardCharsets.UTF_8));
    }

    /**
     * Freezes new runs of one group. The reply tells the page whether it may delete now,
     * must wait for the current run, or must not delete because that run failed.
     */
    private void removal(HttpExchange ex, GroupId group, String token) throws IOException {
        if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
        if (!"text/plain;charset=UTF-8".equalsIgnoreCase(
                ex.getRequestHeaders().getFirst("Content-Type"))) { status(ex, 415); return; }
        String body = new String(ex.getRequestBody().readNBytes(9), StandardCharsets.US_ASCII);
        if (!body.equals("request") && !body.equals("cancel")) { status(ex, 400); return; }
        GroupRuntime.RemovalState state;
        synchronized (sessions) {
            if (!valid(token)) { status(ex, 401); return; }
            if (body.equals("cancel")) {
                service.cancelManagementRemoval(group);
                state = GroupRuntime.RemovalState.NONE;
            } else {
                state = service.requestManagementRemoval(group);
            }
        }
        if (!valid(token)) { status(ex, 401); return; }
        send(ex, "application/json", json.toJson(Map.of("state", state.name()))
                .getBytes(StandardCharsets.UTF_8));
    }

    /**
     * Deletes one group. Refused unless the caller already saw {@code READY}, so a page that
     * never polled the removal state cannot destroy a group mid-run.
     */
    private void deleteGroup(HttpExchange ex, GroupId group, String token) throws IOException {
        if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
        try {
            synchronized (sessions) {
                if (!valid(token)) { status(ex, 401); return; }
                service.finishManagementRemoval(group);
            }
        } catch (IllegalArgumentException unknown) {
            status(ex, 404); return;
        } catch (IOException notReady) {
            status(ex, 409); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        status(ex, 204);
    }

    /**
     * Runs one group now. The run itself touches the metadata store and the network, so it
     * happens outside the session lock; only the authorization check is inside it.
     */
    private void syncGroup(HttpExchange ex, GroupId group, String token) throws IOException {
        if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
        synchronized (sessions) {
            if (!valid(token)) { status(ex, 401); return; }
            // A group with a pending removal must not run; the page has to finish or cancel it.
            if (service.removalStateOf(group) != GroupRuntime.RemovalState.NONE) {
                status(ex, 409); return;
            }
        }
        List<SyncRunResult> runs;
        try {
            runs = service.syncNow(group);
        } catch (IllegalArgumentException unknown) {
            status(ex, 404); return;
        } catch (IOException failure) {
            System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.WARNING,
                    "Manual sync failed: {0}", failure.getClass().getSimpleName());
            status(ex, 500); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        send(ex, "application/json", json.toJson(describe(runs)).getBytes(StandardCharsets.UTF_8));
    }

    private void syncAll(HttpExchange ex, String token) throws IOException {
        synchronized (sessions) {
            if (!valid(token)) { status(ex, 401); return; }
        }
        List<SyncRunResult> runs;
        try {
            runs = service.syncAllNow();
        } catch (IOException failure) {
            System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.WARNING,
                    "Manual sync of every group failed: {0}",
                    failure.getClass().getSimpleName());
            status(ex, 500); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        send(ex, "application/json", json.toJson(describe(runs)).getBytes(StandardCharsets.UTF_8));
    }

    private static List<Map<String, Integer>> describe(List<SyncRunResult> runs) {
        return runs.stream().map(run -> Map.of("pulled", run.pulled(), "deleted", run.deleted(),
                "conflicts", run.conflicts(), "pendingPush", run.pendingPush())).toList();
    }

    /**
     * The rules of one group, each with its decoded shape so the page does not have to parse
     * the stored JSON itself. A corrupt rule still appears, marked unreadable, so the page can
     * offer to delete it.
     */
    private List<Map<String, Object>> rulesOf(GroupId group) {
        List<Map<String, Object>> rules = new ArrayList<>();
        for (Trigger trigger : service.triggers(group)) {
            Map<String, Object> row = new LinkedHashMap<>();
            row.put("id", trigger.id().value());
            row.put("enabled", trigger.enabled());
            row.put("kind", trigger.type().name());
            try {
                row.put("config", describeConfig(TriggerConfigCodec.decode(trigger.configJson())));
                row.put("readable", true);
            } catch (RuntimeException unreadable) {
                row.put("config", null);
                row.put("readable", false);
            }
            rules.add(row);
        }
        return rules;
    }

    /**
     * A rule config as the codec's own JSON, parsed into plain values. Re-encoding keeps one
     * definition of the stored shape; the record types themselves hold {@code java.time}
     * objects that a generic serializer cannot reflect over.
     */
    private static Object describeConfig(TriggerConfig config) {
        return JsonParser.parseString(TriggerConfigCodec.encode(config));
    }

    /**
     * Adds one rule from the JSON body the codec already defines, so the browser and the
     * stored format cannot drift apart.
     */
    private void addRule(HttpExchange ex, GroupId group, String token) throws IOException {
        if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
        if (!"text/plain;charset=UTF-8".equalsIgnoreCase(
                ex.getRequestHeaders().getFirst("Content-Type"))) { status(ex, 415); return; }
        String body = new String(ex.getRequestBody().readNBytes(4097), StandardCharsets.UTF_8);
        if (body.length() > 4096) { status(ex, 413); return; }
        TriggerConfig config;
        try {
            config = TriggerConfigCodec.decode(body);
        } catch (RuntimeException invalid) {
            status(ex, 400); return;
        }
        synchronized (sessions) {
            if (!valid(token)) { status(ex, 401); return; }
        }
        try {
            service.addTrigger(group, config);
        } catch (IllegalArgumentException unknown) {
            status(ex, 404); return;
        } catch (IOException failure) {
            System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.WARNING,
                    "Adding a rule failed: {0}", failure.getClass().getSimpleName());
            status(ex, 500); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        send(ex, "application/json", json.toJson(Map.of("group", group.value(),
                "rules", rulesOf(group))).getBytes(StandardCharsets.UTF_8));
    }

    private void setRuleEnabled(HttpExchange ex, GroupId group, String rule, String token)
            throws IOException {
        if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
        if (!"text/plain;charset=UTF-8".equalsIgnoreCase(
                ex.getRequestHeaders().getFirst("Content-Type"))) { status(ex, 415); return; }
        String body = new String(ex.getRequestBody().readNBytes(6), StandardCharsets.US_ASCII);
        if (!body.equals("true") && !body.equals("false")) { status(ex, 400); return; }
        boolean enabled = body.equals("true");
        synchronized (sessions) {
            if (!valid(token)) { status(ex, 401); return; }
        }
        try {
            service.setTriggerEnabled(group, new TriggerId(rule), enabled);
        } catch (IllegalArgumentException unknown) {
            status(ex, 404); return;
        } catch (IOException missing) {
            status(ex, 404); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        send(ex, "application/json", json.toJson(Map.of("group", group.value(),
                "rules", rulesOf(group))).getBytes(StandardCharsets.UTF_8));
    }

    private void deleteRule(HttpExchange ex, GroupId group, String rule, String token)
            throws IOException {
        if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
        synchronized (sessions) {
            if (!valid(token)) { status(ex, 401); return; }
        }
        try {
            service.deleteTrigger(group, new TriggerId(rule));
        } catch (IllegalArgumentException unknown) {
            status(ex, 404); return;
        } catch (IOException missing) {
            status(ex, 404); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        send(ex, "application/json", json.toJson(Map.of("group", group.value(),
                "rules", rulesOf(group))).getBytes(StandardCharsets.UTF_8));
    }

    /**
     * Applies one conflict decision. The body names the resolution so the page never has to
     * guess what a bare POST means.
     */
    private void resolveConflict(HttpExchange ex, GroupId group, String conflict, String token)
            throws IOException {
        if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
        if (!"text/plain;charset=UTF-8".equalsIgnoreCase(
                ex.getRequestHeaders().getFirst("Content-Type"))) { status(ex, 415); return; }
        String body = new String(ex.getRequestBody().readNBytes(16), StandardCharsets.US_ASCII);
        ConflictResolver.Resolution resolution;
        switch (body) {
            case "keep-local" -> resolution = ConflictResolver.Resolution.KEEP_LOCAL;
            case "keep-remote" -> resolution = ConflictResolver.Resolution.KEEP_REMOTE;
            case "keep-both" -> resolution = ConflictResolver.Resolution.KEEP_BOTH;
            default -> { status(ex, 400); return; }
        }
        synchronized (sessions) {
            if (!valid(token)) { status(ex, 401); return; }
        }
        ConflictId id = new ConflictId(conflict);
        // The resolver reports a conflict of another group or a missing one as IOException.
        // Ask first so a caller learns "not found" instead of "server error".
        if (service.openConflicts(group).stream().noneMatch(view -> view.id().equals(id))) {
            status(ex, 404); return;
        }
        try {
            service.resolveConflict(group, id, resolution);
        } catch (IllegalArgumentException unknown) {
            status(ex, 404); return;
        } catch (IOException failure) {
            System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.WARNING,
                    "Conflict resolution failed: {0}", failure.getClass().getSimpleName());
            status(ex, 500); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        send(ex, "application/json", json.toJson(Map.of("group", group.value(),
                "conflicts", describeConflicts(service.openConflicts(group))))
                .getBytes(StandardCharsets.UTF_8));
    }

    /** Conflict rows as plain values; their records hold paths, versions and instants. */
    private static List<Map<String, Object>> describeConflicts(
            List<ConflictResolver.ConflictView> conflicts) {
        List<Map<String, Object>> rows = new ArrayList<>(conflicts.size());
        for (ConflictResolver.ConflictView conflict : conflicts) {
            // HashMap, not Map.of: a conflict legitimately has no copy path or no local side.
            Map<String, Object> row = new HashMap<>();
            row.put("id", conflict.id().value());
            row.put("path", conflict.path().value());
            row.put("detectedAt", conflict.detectedAt().toString());
            row.put("copyPath", conflict.copyPath() == null ? null : conflict.copyPath().value());
            row.put("localVersion", conflict.local() == null ? null : conflict.local().id().value());
            row.put("remoteVersion", conflict.remote() == null ? null : conflict.remote().id().value());
            rows.add(row);
        }
        return rows;
    }

    private void trustDevice(HttpExchange ex, GroupId group, String device, String token)
            throws IOException {
        if (!"text/plain;charset=UTF-8".equalsIgnoreCase(ex.getRequestHeaders().getFirst("Content-Type"))) {
            status(ex, 415); return;
        }
        String body = new String(ex.getRequestBody().readNBytes(6), StandardCharsets.US_ASCII);
        if (!body.equals("true") && !body.equals("false")) { status(ex, 400); return; }
        boolean trusted = body.equals("true");
        if (service.groups().stream().noneMatch(g -> g.id().equals(group))) { status(ex, 404); return; }
        try {
            synchronized (sessions) {
                if (!valid(token)) { status(ex, 401); return; }
                service.setManagementTrust(group, DeviceId.of(device), trusted);
            }
        } catch (IllegalArgumentException unknown) {
            status(ex, 404); return;
        } catch (IOException failure) {
            System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.WARNING,
                    "Trust change failed: {0}", failure.getClass().getSimpleName());
            status(ex, 500); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        // Read the refreshed list outside the session lock: it may query remote trust.
        Map<String, Object> result = Map.of("group", group.value(),
                "devices", service.managementDevices(group));
        if (!valid(token)) { status(ex, 401); return; }
        send(ex, "application/json", json.toJson(result).getBytes(StandardCharsets.UTF_8));
    }

    private void renameGroup(HttpExchange ex, GroupId id, String token) throws IOException {
        if (!"text/plain;charset=UTF-8".equalsIgnoreCase(ex.getRequestHeaders().getFirst("Content-Type"))) {
            status(ex, 415); return;
        }
        String name = readGroupName(ex);
        if (name == null) { status(ex, 400); return; }
        DesktopGroup renamed;
        try {
            synchronized (sessions) {
                if (!valid(token)) { status(ex, 401); return; }
                renamed = service.changeConfig(current -> current.groups().stream().anyMatch(g -> g.id().equals(id))
                                ? current.renameGroup(id, name) : current)
                        .groups().stream().filter(g -> g.id().equals(id)).findFirst().orElse(null);
            }
        } catch (IOException failure) {
            System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.WARNING,
                    "Group rename failed: {0}", failure.getClass().getSimpleName());
            status(ex, 500); return;
        }
        if (!valid(token)) { status(ex, 401); return; }
        if (renamed == null) { status(ex, 404); return; }
        send(ex, "text/plain", renamed.name().getBytes(StandardCharsets.UTF_8));
    }

    private void editGroup(HttpExchange ex, String path, String token) throws IOException {
        boolean save = path.startsWith("/groups/");
        String name = null;
        if (save) {
            name = readGroupName(ex);
            if (name == null
                    || (!path.equals("/groups/create") && !path.matches("/groups/join/[a-z0-9]{8}"))) { status(ex, 400); return; }
        }
        GroupId id;
        Path root;
        CompletableFuture<Path> chosen;
        synchronized (sessions) {
            if (!valid(token)) { status(ex, 401); return; }
            if (path.equals("/root/pick")) {
                if (openPicker != null && !openPicker.isDone()) { status(ex, 409); return; }
                roots.keySet().removeIf(key -> !valid(key));
                openPicker = chooseRoot.get(); roots.put(token, openPicker);
                status(ex, 202); return;
            }
            chosen = roots.get(token);
            if (chosen == null) { status(ex, 409); return; }
            if (!chosen.isDone()) { status(ex, save ? 409 : 202); return; }
            try { root = chosen.join(); }
            catch (CompletionException failed) { roots.remove(token); status(ex, 500); return; }
            if (root == null) { roots.remove(token); status(ex, 204); return; }
            if (!save) { send(ex, "text/plain", root.toString().getBytes(StandardCharsets.UTF_8)); return; }
            id = path.equals("/groups/create") ? GroupId.random() : GroupId.parse(path.substring("/groups/join/".length()));
            if (service.groups().stream().anyMatch(g -> g.id().equals(id))) { status(ex, 409); return; }
            if (service.groups().size() >= github.gtouming.itemsync.platform.desktop.DesktopConfig.MAX_GROUPS) { status(ex, 422); return; }
            roots.remove(token);
        }
        // Starting the group scans its root. Screen lock must not wait for that scan.
        try {
            service.addManagementGroup(id, name, root);
        } catch (IOException | RuntimeException failure) {
            synchronized (sessions) {
                if (!valid(token)) { status(ex, 401); return; }
                roots.putIfAbsent(token, chosen);
            }
            if (failure instanceof IllegalArgumentException) { status(ex, 400); return; }
            System.getLogger(ManagementHttp.class.getName()).log(System.Logger.Level.WARNING,
                    "Group activation failed: {0}", failure.getClass().getSimpleName());
            status(ex, 500); return;
        }
        synchronized (sessions) {
            if (!valid(token)) { status(ex, 401); return; }
            send(ex, "text/plain", id.value().getBytes(StandardCharsets.US_ASCII));
        }
    }

    private void unlock(HttpExchange ex, boolean setup) throws IOException {
        long generation;
        synchronized (sessions) {
            if (!desktopActive) { status(ex, 423); return; }
            generation = lockGeneration;
        }
        if (setup && security.hasLocalPassword()) { status(ex, 409); return; }
        if (!"text/plain;charset=UTF-8".equalsIgnoreCase(ex.getRequestHeaders().getFirst("Content-Type"))) { status(ex, 415); return; }
        long now = System.nanoTime();
        if (nextAttempt != 0 && now - nextAttempt < 0) { status(ex, 429); return; }
        byte[] bytes = ex.getRequestBody().readNBytes(4097);
        if (bytes.length > 4096) { Arrays.fill(bytes, (byte) 0); status(ex, 413); return; }
        var chars = StandardCharsets.UTF_8.decode(ByteBuffer.wrap(bytes));
        char[] password = new char[chars.remaining()];
        chars.get(password);
        Arrays.fill(chars.array(), '\0'); Arrays.fill(bytes, (byte) 0);
        boolean authorized;
        try {
            if (setup && password.length != 0) { security.setLocalPassword(password); authorized = true; }
            else { authorized = password.length != 0 && security.verifyLocalPassword(password); }
        }
        finally { Arrays.fill(password, '\0'); }
        if (!authorized) { nextAttempt = System.nanoTime() + TimeUnit.SECONDS.toNanos(1); status(ex, 401); return; }
        String token = secret();
        synchronized (sessions) {
            if (!desktopActive || generation != lockGeneration) { status(ex, 423); return; }
            sessions.values().removeIf(start -> now - start >= SESSION_LIMIT);
            if (sessions.size() >= 64) { status(ex, 429); return; }
            sessions.put(token, now);
        }
        send(ex, "text/plain", token.getBytes(StandardCharsets.US_ASCII));
    }

    private String secret() {
        byte[] bytes = new byte[32]; random.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    private void transfer(HttpExchange ex, String presented, boolean claim) throws IOException {
        String issued = null;
        int failure = 401;
        synchronized (sessions) {
            long now = System.nanoTime();
            tickets.values().removeIf(t -> now - t.issued >= TICKET_LIMIT || now - t.sessionStart >= SESSION_LIMIT);
            sessions.values().removeIf(start -> now - start >= SESSION_LIMIT);
            if (claim) {
                var ticket = tickets.remove(presented);
                if (ticket != null) {
                    if (sessions.size() >= 64) failure = 429;
                    else { issued = secret(); sessions.put(issued, ticket.sessionStart); }
                }
            } else if (sessions.containsKey(presented)) {
                if (tickets.size() >= 64) failure = 429;
                else { issued = secret(); tickets.put(issued, new Ticket(sessions.get(presented), now)); }
            }
        }
        if (issued == null) status(ex, failure);
        else send(ex, "text/plain", issued.getBytes(StandardCharsets.US_ASCII));
    }

    private static void status(HttpExchange ex, int code) throws IOException { ex.sendResponseHeaders(code, -1); }
    private static void send(HttpExchange ex, String mime, byte[] data) throws IOException {
        ex.getResponseHeaders().set("Content-Type", mime + "; charset=utf-8");
        ex.sendResponseHeaders(200, data.length);
        ex.getResponseBody().write(data);
    }
    void desktopActive(boolean active) {
        synchronized (sessions) {
            desktopActive = active;
            if (!active) revokeAll();
        }
    }
    void revokeAll() { synchronized (sessions) { lockGeneration++; sessions.clear(); tickets.clear(); roots.clear(); } }
    @Override public void close() { server.stop(0); revokeAll(); }
}
