package github.gtouming.itemsync.desktop;

import com.google.gson.JsonParser;
import github.gtouming.itemsync.domain.identity.GroupId;
import github.gtouming.itemsync.domain.identity.NodeId;
import github.gtouming.itemsync.domain.security.NodeUnlockKey;
import github.gtouming.itemsync.platform.desktop.DesktopConfig;
import github.gtouming.itemsync.platform.desktop.DesktopGroup;
import github.gtouming.itemsync.platform.desktop.DesktopSecurity;
import github.gtouming.itemsync.sync.engine.transport.TlsRemotePeer;
import github.gtouming.itemsync.transport.tls.TlsIdentity;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Path;
import java.time.Duration;
import java.util.List;
import java.util.UUID;
import static org.junit.jupiter.api.Assertions.*;

class ManagementHttpTest {
    @TempDir Path temp;
    private final HttpClient client = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build();

    /**
     * A port that was free a moment ago. Tests must not share one fixed port: they run in the
     * same JVM, so a service from an earlier test can still hold it and every later group
     * fails to bind.
     */
    private static int freePort() throws Exception {
        try (var socket = new java.net.ServerSocket(0)) {
            return socket.getLocalPort();
        }
    }

    private HttpResponse<String> post(ManagementHttp http, String path, String body, String session) throws Exception {
        var request = HttpRequest.newBuilder(http.origin().resolve(path)).timeout(Duration.ofSeconds(10))
                .header("Origin", http.origin().toString()).header("Content-Type", "text/plain;charset=UTF-8")
                .POST(HttpRequest.BodyPublishers.ofString(body));
        if (session != null) request.header("X-ItemSync-Session", session);
        return client.send(request.build(), HttpResponse.BodyHandlers.ofString());
    }

    @Test void authorizesGroupScopedReadsAndRevokesSessions() throws Exception {
        var config = DesktopConfig.create(temp.resolve("data"), List.of(new DesktopGroup(GroupId.parse("test0001"),
                "Archive", temp.resolve("root"), false)), freePort(), "", Duration.ofSeconds(30));
        var security = new DesktopSecurity(config.dataDir());
        String password = UUID.randomUUID().toString();
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(security, service)) {
            assertEquals(401, post(http, "/groups", "", null).statusCode());
            assertEquals("setup", post(http, "/state", "", null).body());
            assertEquals(200, post(http, "/setup", password, null).statusCode());
            assertEquals(409, post(http, "/setup", password, null).statusCode());
            var unlocked = post(http, "/unlock", password, null);
            assertEquals(200, unlocked.statusCode());
            var groups = post(http, "/groups", "", unlocked.body());
            assertEquals(200, groups.statusCode());
            var group = JsonParser.parseString(groups.body()).getAsJsonArray().get(0).getAsJsonObject();
            assertEquals(java.util.Set.of("id", "name", "enabled"), group.keySet());
            assertFalse(group.get("enabled").getAsBoolean());
            assertEquals("[]", JsonParser.parseString(post(http, "/devices/test0001", "", unlocked.body()).body())
                    .getAsJsonObject().get("devices").toString());
            assertEquals(404, post(http, "/devices/test0002", "", unlocked.body()).statusCode());
            assertEquals(204, post(http, "/release", "", unlocked.body()).statusCode());
            assertEquals(401, post(http, "/groups", "", unlocked.body()).statusCode());
            var other = post(http, "/unlock", password, null); http.revokeAll();
            assertEquals(401, post(http, "/groups", "", other.body()).statusCode());
            assertEquals(401, post(http, "/unlock", "incorrect", null).statusCode());
        }
    }

    @Test void renamesOnlyTheAuthorizedLocalGroupAndPersistsTheName() throws Exception {
        var original = new DesktopGroup(GroupId.parse("test0001"), "Archive", temp.resolve("archive"), false);
        var other = new DesktopGroup(GroupId.parse("test0002"), "Work", temp.resolve("work"), false);
        var config = DesktopConfig.create(temp.resolve("data"), List.of(original, other), freePort(), "", Duration.ofSeconds(30));
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(config.dataDir()), service)) {
            String rename = "/groups/test0001/rename";
            assertEquals(401, post(http, rename, "Renamed", null).statusCode());
            var setup = post(http, "/setup", UUID.randomUUID().toString(), null);
            assertEquals(200, setup.statusCode());
            String session = setup.body();
            assertEquals(404, post(http, "/groups/missing1/rename", "Renamed", session).statusCode());
            for (String invalid : List.of("  ", "bad\nname", "a".repeat(81), "\u5f52".repeat(107))) {
                assertEquals(400, post(http, rename, invalid, session).statusCode());
            }
            assertEquals(List.of(original, other), DesktopConfig.load(config.dataDir()).groups());
            var renamed = new DesktopGroup(original.id(), "\u5f52\u6863\u7ec4", original.root(), original.enabled());
            var saved = post(http, rename, "  \u5f52\u6863\u7ec4  ", session);
            assertEquals(200, saved.statusCode());
            assertEquals(renamed.name(), saved.body());
            assertEquals(List.of(renamed, other), DesktopConfig.load(config.dataDir()).groups());
            var groups = JsonParser.parseString(post(http, "/groups", "", session).body()).getAsJsonArray();
            assertEquals(renamed.name(), groups.get(0).getAsJsonObject().get("name").getAsString());
            assertTrue(service.groupRuntimes().isEmpty());
            http.desktopActive(false);
            assertEquals(401, post(http, rename, "Locked", session).statusCode());
            assertEquals(List.of(renamed, other), DesktopConfig.load(config.dataDir()).groups());
        }
    }

    @Test void navigationTicketCanOnlyAdmitOneIndependentPage() throws Exception {
        var config = DesktopConfig.create(temp.resolve("data"), List.of(), freePort(), "", Duration.ofSeconds(30));
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(config.dataDir()), service)) {
            var first = post(http, "/setup", UUID.randomUUID().toString(), null).body();
            var ticket = post(http, "/handoff", "", first);
            assertEquals(200, ticket.statusCode());
            assertEquals(401, post(http, "/groups", "", ticket.body()).statusCode());
            assertEquals(204, post(http, "/release", "", first).statusCode());
            var next = post(http, "/claim", "", ticket.body());
            assertEquals(200, next.statusCode());
            assertEquals(401, post(http, "/claim", "", ticket.body()).statusCode());
            assertEquals(200, post(http, "/groups", "", next.body()).statusCode());
            var pending = post(http, "/handoff", "", next.body());
            http.revokeAll();
            assertEquals(401, post(http, "/claim", "", pending.body()).statusCode());
            assertEquals(401, post(http, "/groups", "", next.body()).statusCode());
        }
    }

    @Test void onlyAnAuthorizedPageCanRemoveAnExistingEntryWithoutALaunchCommand() throws Exception {
        var config = DesktopConfig.create(temp.resolve("data"), List.of(), freePort(), "", Duration.ofSeconds(30));
        var entry = new StartupEntry(true);
        var autostart = new ManagementAutostart(() -> null, entry);
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(config.dataDir()), service,
                     () -> java.util.concurrent.CompletableFuture.completedFuture(null), autostart)) {
            assertEquals(401, post(http, "/settings/autostart", "", null).statusCode());
            assertEquals(401, post(http, "/settings/autostart/update", "false", null).statusCode());
            assertTrue(entry.isEnabled());

            String token = post(http, "/setup", UUID.randomUUID().toString(), null).body();
            var initial = post(http, "/settings/autostart", "", token);
            assertEquals(200, initial.statusCode());
            assertEquals(JsonParser.parseString("{\"enabled\":true,\"canEnable\":false}"), JsonParser.parseString(initial.body()));
            assertEquals(400, post(http, "/settings/autostart/update", "false!", token).statusCode());
            assertTrue(entry.isEnabled());
            var removed = post(http, "/settings/autostart/update", "false", token);
            assertEquals(200, removed.statusCode());
            assertEquals(JsonParser.parseString("{\"enabled\":false,\"canEnable\":false}"), JsonParser.parseString(removed.body()));
            assertEquals(200, post(http, "/groups", "", token).statusCode());
            assertEquals(409, post(http, "/settings/autostart/update", "true", token).statusCode());
            assertFalse(entry.isEnabled());
            http.revokeAll();
            assertEquals(401, post(http, "/settings/autostart/update", "false", token).statusCode());
        }
    }

    @Test void writesTheLocalLaunchCommandAndAllowsReadingAfterAFailedRemoval() throws Exception {
        var config = DesktopConfig.create(temp.resolve("data"), List.of(), freePort(), "", Duration.ofSeconds(30));
        var entry = new StartupEntry(false);
        String localCommand = "ItemSync.exe --background";
        var autostart = new ManagementAutostart(() -> localCommand, entry);
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(config.dataDir()), service,
                     () -> java.util.concurrent.CompletableFuture.completedFuture(null), autostart)) {
            String token = post(http, "/setup", UUID.randomUUID().toString(), null).body();
            var enabled = post(http, "/settings/autostart/update", "true", token);
            assertEquals(200, enabled.statusCode());
            assertEquals(localCommand, entry.command);
            assertEquals(JsonParser.parseString("{\"enabled\":true,\"canEnable\":true}"), JsonParser.parseString(enabled.body()));
            entry.failRemoval = true;
            assertEquals(500, post(http, "/settings/autostart/update", "false", token).statusCode());
            assertEquals(JsonParser.parseString(enabled.body()),
                    JsonParser.parseString(post(http, "/settings/autostart", "", token).body()));
        }
    }

    private static final class StartupEntry implements ManagementAutostart.StartupEntry {
        private volatile boolean enabled;
        private volatile String command;
        private volatile boolean failRemoval;

        private StartupEntry(boolean enabled) { this.enabled = enabled; }
        @Override public boolean isEnabled() { return enabled; }
        @Override public void enable(String command) { this.command = command; enabled = true; }
        @Override public void disable() throws java.io.IOException {
            if (failRemoval) throw new java.io.IOException("Registry write failed");
            enabled = false;
        }
    }

    @Test void desktopReactivationDoesNotRestorePagesOrPendingTickets() throws Exception {
        var config = DesktopConfig.create(temp.resolve("data"), List.of(), freePort(), "", Duration.ofSeconds(30));
        String password = UUID.randomUUID().toString();
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(config.dataDir()), service)) {
            var first = post(http, "/setup", password, null).body();
            var second = post(http, "/unlock", password, null).body();
            var ticket = post(http, "/handoff", "", first).body();
            assertEquals(200, post(http, "/groups", "", second).statusCode());
            http.desktopActive(false);
            assertEquals(423, post(http, "/unlock", password, null).statusCode());
            http.desktopActive(true);
            assertEquals(401, post(http, "/groups", "", first).statusCode());
            assertEquals(401, post(http, "/groups", "", second).statusCode());
            assertEquals(401, post(http, "/claim", "", ticket).statusCode());
            assertEquals(200, post(http, "/unlock", password, null).statusCode());
        }
    }

    @Test void createAndJoinPersistOnlyTheDirectoryChosenByTheAuthorizedPage() throws Exception {
        int port;
        try (var socket = new java.net.ServerSocket(0)) { port = socket.getLocalPort(); }
        var config = DesktopConfig.create(temp.resolve("data"), List.of(), port, "", Duration.ofSeconds(30));
        var choice = new java.util.concurrent.atomic.AtomicReference<Path>();
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(config.dataDir()), service,
                     () -> java.util.concurrent.CompletableFuture.completedFuture(choice.get()))) {
            String password = UUID.randomUUID().toString();
            String first = post(http, "/setup", password, null).body();
            String other = post(http, "/unlock", password, null).body();
            assertEquals(401, post(http, "/root/pick", "", null).statusCode());
            assertEquals(202, post(http, "/root/pick", "", first).statusCode());
            assertEquals(204, post(http, "/root/result", "", first).statusCode());
            assertEquals("[]", post(http, "/groups", "", first).body());
            choice.set(java.nio.file.Files.createDirectory(temp.resolve("a")));
            assertEquals(202, post(http, "/root/pick", "", first).statusCode());
            assertEquals(choice.get().toString(), post(http, "/root/result", "", first).body());
            assertEquals(409, post(http, "/groups/create", "Other", other).statusCode());
            var created = post(http, "/groups/create", "Archive", first);
            assertEquals(200, created.statusCode());
            assertTrue(created.body().matches("[a-z0-9]{8}"));
            GroupId archive = GroupId.parse(created.body());
            var runningArchive = service.groupRuntimes().get(archive);
            assertNotNull(runningArchive, "creating the first group must start it without restarting the node");
            assertEquals(choice.get().toRealPath(), service.status(archive).root());
            service.syncNow(archive);
            assertEquals(200, post(http, "/devices/" + created.body(), "", first).statusCode());
            assertEquals(409, post(http, "/groups/create", "Replay", first).statusCode());
            post(http, "/root/pick", "", first);
            assertEquals(400, post(http, "/groups/join/work0002", "Work", first).statusCode());
            choice.set(java.nio.file.Files.createDirectory(temp.resolve("b")));
            post(http, "/root/pick", "", first);
            assertEquals(409, post(http, "/groups/join/" + created.body(), "Duplicate", first).statusCode());
            var peer = TlsIdentity.generate("archive-peer");
            runningArchive.allowClient(peer.fingerprint());
            try (var connection = TlsRemotePeer.connect("127.0.0.1", port, peer,
                    service.status(archive).fingerprint(), archive, NodeId.of("archive-peer"), temp.resolve("downloads"))) {
                connection.manifest(archive, 0L);
                assertEquals("work0002", post(http, "/groups/join/work0002", "Work", first).body());
                connection.manifest(archive, 0L);
            }
            var saved = DesktopConfig.load(config.dataDir()).groups();
            assertEquals(List.of("Archive", "Work"), saved.stream().map(DesktopGroup::name).toList());
            assertEquals(choice.get().toRealPath(), saved.get(1).root());
            post(http, "/root/pick", "", first);
            http.desktopActive(false);
            assertEquals(401, post(http, "/groups/create", "Locked", first).statusCode());
            assertEquals(saved, DesktopConfig.load(config.dataDir()).groups());
            assertSame(runningArchive, service.groupRuntimes().get(archive));
            assertEquals(choice.get().toRealPath(), service.status(GroupId.parse("work0002")).root());
            service.syncNow(GroupId.parse("work0002"));
        }
    }

    @Test void failedFirstActivationLeavesNoGroupAndAllowsRetryOnTheSameNode() throws Exception {
        var occupied = new java.net.ServerSocket(0);
        try {
            var config = DesktopConfig.create(temp.resolve("data"), List.of(), occupied.getLocalPort(),
                    "", Duration.ofSeconds(30));
            var root = java.nio.file.Files.createDirectory(temp.resolve("root"));
            var original = java.nio.file.Files.writeString(root.resolve("original.txt"), "keep");
            try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
                 var http = new ManagementHttp(new DesktopSecurity(config.dataDir()), service,
                         () -> java.util.concurrent.CompletableFuture.completedFuture(root))) {
                String page = post(http, "/setup", UUID.randomUUID().toString(), null).body();
                post(http, "/root/pick", "", page);
                assertEquals(500, post(http, "/groups/join/work0002", "Work", page).statusCode());
                assertTrue(service.groupRuntimes().isEmpty());
                assertTrue(DesktopConfig.load(config.dataDir()).groups().isEmpty());
                assertEquals("keep", java.nio.file.Files.readString(original));
                occupied.close();
                assertEquals(200, post(http, "/groups/join/work0002", "Work", page).statusCode());
                assertEquals(root.toRealPath(), service.status(GroupId.parse("work0002")).root());
            }
        } finally {
            occupied.close();
        }
    }

    @Test void reopeningNodeKeepsGroupsAndPasswordButNotPageAuthorization() throws Exception {
        int port;
        try (var socket = new java.net.ServerSocket(0)) { port = socket.getLocalPort(); }
        Path data = temp.resolve("data");
        var config = DesktopConfig.create(data, List.of(), port, "", Duration.ofSeconds(30));
        var createRoot = java.nio.file.Files.createDirectory(temp.resolve("archive")).toRealPath();
        var joinRoot = java.nio.file.Files.createDirectory(temp.resolve("work")).toRealPath();
        var choice = new java.util.concurrent.atomic.AtomicReference<>(createRoot);
        String password = UUID.randomUUID().toString();
        char[] key = NodeUnlockKey.generate().keystorePassword();
        String created, oldPage, ticket;
        GroupId joined = GroupId.random();
        try {
            try (var service = DesktopService.open(config, key);
                 var http = new ManagementHttp(new DesktopSecurity(data), service,
                         () -> java.util.concurrent.CompletableFuture.completedFuture(choice.get()))) {
                var setup = post(http, "/setup", password, null);
                assertEquals(200, setup.statusCode());
                oldPage = setup.body();
                assertEquals(202, post(http, "/root/pick", "", oldPage).statusCode());
                var create = post(http, "/groups/create", "Archive", oldPage);
                assertEquals(200, create.statusCode());
                created = create.body();
                choice.set(joinRoot);
                assertEquals(202, post(http, "/root/pick", "", oldPage).statusCode());
                assertEquals(200, post(http, "/groups/join/" + joined.value(), "Work", oldPage).statusCode());
                var handoff = post(http, "/handoff", "", oldPage);
                assertEquals(200, handoff.statusCode());
                ticket = handoff.body();
            }
            try (var service = DesktopService.open(DesktopConfig.load(data), key);
                 var http = new ManagementHttp(new DesktopSecurity(data), service)) {
                assertEquals("locked", post(http, "/state", "", null).body());
                assertEquals(401, post(http, "/groups", "", oldPage).statusCode());
                assertEquals(401, post(http, "/devices/" + created, "", oldPage).statusCode());
                assertEquals(401, post(http, "/claim", "", ticket).statusCode());
                var unlocked = post(http, "/unlock", password, null);
                assertEquals(200, unlocked.statusCode());
                var groups = JsonParser.parseString(post(http, "/groups", "", unlocked.body()).body()).getAsJsonArray();
                assertEquals(2, groups.size());
                var expected = java.util.Map.of(created, "Archive", joined.value(), "Work");
                for (var entry : groups) {
                    var group = entry.getAsJsonObject();
                    String id = group.get("id").getAsString();
                    assertEquals(expected.get(id), group.get("name").getAsString());
                    assertTrue(group.get("enabled").getAsBoolean());
                    assertEquals(200, post(http, "/devices/" + id, "", unlocked.body()).statusCode());
                }
                assertEquals(createRoot, service.groupRuntimes().get(GroupId.parse(created)).root());
                assertEquals(joinRoot, service.groupRuntimes().get(joined).root());
            }
        } finally { java.util.Arrays.fill(key, '\0'); }
    }

    @Test void dataDirectoryRouteNamesTheDirectoryAndGuardsTheOpenAction() throws Exception {
        Path data = temp.resolve("data");
        var config = DesktopConfig.create(data, List.of(), freePort(), "", Duration.ofSeconds(30));
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(data), service)) {
            assertEquals(401, post(http, "/data-dir", "", null).statusCode());
            var setup = post(http, "/setup", UUID.randomUUID().toString(), null);
            assertEquals(200, setup.statusCode());
            String session = setup.body();

            var read = post(http, "/data-dir", "", session);
            assertEquals(200, read.statusCode());
            assertEquals(data.toAbsolutePath().toString(),
                    JsonParser.parseString(read.body()).getAsJsonObject().get("path").getAsString());

            // Opening is session gated; without a session it must not launch anything.
            assertEquals(401, post(http, "/data-dir/open", "", null).statusCode());
        }
    }

    @Test void changingAGroupRootReusesThePickerAndRequiresAFreshChoice() throws Exception {
        Path data = temp.resolve("data");
        var config = DesktopConfig.create(data, List.of(), freePort(), "", Duration.ofSeconds(30));
        var archiveRoot = java.nio.file.Files.createDirectory(temp.resolve("archive")).toRealPath();
        var movedRoot = java.nio.file.Files.createDirectory(temp.resolve("moved")).toRealPath();
        var choice = new java.util.concurrent.atomic.AtomicReference<>(archiveRoot);
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(data), service,
                     () -> java.util.concurrent.CompletableFuture.completedFuture(choice.get()))) {
            var setup = post(http, "/setup", UUID.randomUUID().toString(), null);
            assertEquals(200, setup.statusCode());
            String session = setup.body();
            assertEquals(202, post(http, "/root/pick", "", session).statusCode());
            var create = post(http, "/groups/create", "Archive", session);
            assertEquals(200, create.statusCode());
            GroupId group = GroupId.parse(create.body());
            String rootPath = "/groups/" + group.value() + "/root";

            assertEquals(401, post(http, rootPath, "", null).statusCode());
            assertEquals(404, post(http, "/groups/missing1/root", "", session).statusCode());
            // No picker was opened, so there is no root to apply.
            assertEquals(409, post(http, rootPath, "", session).statusCode());

            choice.set(movedRoot);
            assertEquals(202, post(http, "/root/pick", "", session).statusCode());
            var moved = post(http, rootPath, "", session);
            assertEquals(200, moved.statusCode());
            var movedBody = JsonParser.parseString(moved.body()).getAsJsonObject();
            assertEquals(movedRoot.toString(), movedBody.get("root").getAsString());
            assertTrue(movedBody.get("appliesOnRestart").getAsBoolean());
            assertEquals(movedRoot, DesktopConfig.load(data).groups().get(0).root());
            // The choice is consumed: the same call cannot be replayed.
            assertEquals(409, post(http, rootPath, "", session).statusCode());
            // The old directory keeps its files.
            assertTrue(java.nio.file.Files.isDirectory(archiveRoot));
        }
    }

    @Test void statusAndEnabledRoutesReportTheGroupWithoutClaimingALiveChange() throws Exception {
        Path data = temp.resolve("data");
        var config = DesktopConfig.create(data, List.of(), freePort(), "", Duration.ofSeconds(30));
        var root = java.nio.file.Files.createDirectory(temp.resolve("archive")).toRealPath();
        var choice = new java.util.concurrent.atomic.AtomicReference<>(root);
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(data), service,
                     () -> java.util.concurrent.CompletableFuture.completedFuture(choice.get()))) {
            var setup = post(http, "/setup", UUID.randomUUID().toString(), null);
            assertEquals(200, setup.statusCode());
            String session = setup.body();
            assertEquals(202, post(http, "/root/pick", "", session).statusCode());
            var create = post(http, "/groups/create", "Archive", session);
            assertEquals(200, create.statusCode());
            GroupId group = GroupId.parse(create.body());

            assertEquals(401, post(http, "/status", "", null).statusCode());
            assertEquals(401, post(http, "/status/" + group.value(), "", null).statusCode());
            assertEquals(404, post(http, "/status/missing1", "", session).statusCode());

            var status = post(http, "/status/" + group.value(), "", session);
            assertEquals(200, status.statusCode());
            var body = JsonParser.parseString(status.body()).getAsJsonObject();
            assertEquals(group.value(), body.get("group").getAsString());
            assertTrue(body.get("running").getAsBoolean());
            assertEquals(root.toString(), body.get("root").getAsString());
            assertTrue(body.get("fingerprint").getAsString().length() > 0);

            // The installation-wide status has no group but still reports the node.
            var overall = post(http, "/status", "", session);
            assertEquals(200, overall.statusCode());
            assertTrue(JsonParser.parseString(overall.body()).getAsJsonObject()
                    .get("fingerprint").getAsString().length() > 0);

            String enabledPath = "/groups/" + group.value() + "/enabled";
            assertEquals(401, post(http, enabledPath, "false", null).statusCode());
            assertEquals(400, post(http, enabledPath, "no", session).statusCode());
            assertEquals(404, post(http, "/groups/missing1/enabled", "false", session).statusCode());

            var disabled = post(http, enabledPath, "false", session);
            assertEquals(200, disabled.statusCode());
            var disabledBody = JsonParser.parseString(disabled.body()).getAsJsonObject();
            assertFalse(disabledBody.get("enabled").getAsBoolean());
            // The flag is persisted but the change is not live, and the reply says so.
            assertTrue(disabledBody.get("appliesOnRestart").getAsBoolean());
            assertFalse(DesktopConfig.load(data).groups().get(0).enabled());

            // Disabling only takes effect on the next start, so this session keeps serving
            // the group. The status must show both facts rather than pretend it stopped.
            var stillServing = post(http, "/status/" + group.value(), "", session);
            assertEquals(200, stillServing.statusCode());
            var stillBody = JsonParser.parseString(stillServing.body()).getAsJsonObject();
            assertTrue(stillBody.get("running").getAsBoolean());
            assertFalse(DesktopConfig.load(data).groups().get(0).enabled());

            // Re-enabling persists too, so a later start mounts it again.
            var reenabled = post(http, enabledPath, "true", session);
            assertEquals(200, reenabled.statusCode());
            assertTrue(DesktopConfig.load(data).groups().get(0).enabled());
        }
    }

    @Test void historyAndRuleRoutesServeOnlyTheNamedGroup() throws Exception {
        Path data = temp.resolve("data");
        var config = DesktopConfig.create(data, List.of(), freePort(), "", Duration.ofSeconds(30));
        var root = java.nio.file.Files.createDirectory(temp.resolve("archive")).toRealPath();
        var choice = new java.util.concurrent.atomic.AtomicReference<>(root);
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(data), service,
                     () -> java.util.concurrent.CompletableFuture.completedFuture(choice.get()))) {
            var setup = post(http, "/setup", UUID.randomUUID().toString(), null);
            assertEquals(200, setup.statusCode());
            String session = setup.body();
            assertEquals(202, post(http, "/root/pick", "", session).statusCode());
            var create = post(http, "/groups/create", "Archive", session);
            assertEquals(200, create.statusCode());
            GroupId group = GroupId.parse(create.body());

            // History: authorized, group scoped, empty before any sync.
            assertEquals(401, post(http, "/history/" + group.value(), "", null).statusCode());
            assertEquals(404, post(http, "/history/missing1", "", session).statusCode());
            var history = post(http, "/history/" + group.value(), "", session);
            assertEquals(200, history.statusCode());
            assertEquals(0, JsonParser.parseString(history.body()).getAsJsonObject()
                    .getAsJsonArray("items").size());
            assertEquals(404, post(http, "/versions/" + group.value() + "/item-1", "", session)
                    .statusCode());

            // Rules: empty, then add an alarm from the codec's own JSON, toggle, delete.
            String rulesPath = "/rules/" + group.value();
            assertEquals(401, post(http, rulesPath, "", null).statusCode());
            assertEquals(404, post(http, "/rules/missing1", "", session).statusCode());
            var empty = post(http, rulesPath, "", session);
            assertEquals(200, empty.statusCode());
            assertEquals(0, JsonParser.parseString(empty.body()).getAsJsonObject()
                    .getAsJsonArray("rules").size());

            String alarm = "{\"type\":\"alarm\",\"days\":[\"MONDAY\"],\"time\":\"07:30\","
                    + "\"zone\":\"UTC\"}";
            assertEquals(400, post(http, rulesPath + "/add", "not json", session).statusCode());
            var added = post(http, rulesPath + "/add", alarm, session);
            assertEquals(200, added.statusCode());
            var addedRules = JsonParser.parseString(added.body()).getAsJsonObject()
                    .getAsJsonArray("rules");
            assertEquals(1, addedRules.size());
            var addedRule = addedRules.get(0).getAsJsonObject();
            assertTrue(addedRule.get("enabled").getAsBoolean());
            assertTrue(addedRule.get("readable").getAsBoolean());
            String ruleId = addedRule.get("id").getAsString();

            String toggle = rulesPath + "/" + ruleId + "/enabled";
            assertEquals(400, post(http, toggle, "maybe", session).statusCode());
            var disabled = post(http, toggle, "false", session);
            assertEquals(200, disabled.statusCode());
            assertFalse(JsonParser.parseString(disabled.body()).getAsJsonObject()
                    .getAsJsonArray("rules").get(0).getAsJsonObject()
                    .get("enabled").getAsBoolean());

            assertEquals(200, post(http, rulesPath + "/" + ruleId + "/delete", "", session)
                    .statusCode());
            assertEquals(0, JsonParser.parseString(post(http, rulesPath, "", session).body())
                    .getAsJsonObject().getAsJsonArray("rules").size());
            assertEquals(404, post(http, rulesPath + "/missing-rule/delete", "", session)
                    .statusCode());
        }
    }

    @Test void conflictRoutesListAndResolveOnlyTheNamedGroup() throws Exception {
        Path data = temp.resolve("data");
        var config = DesktopConfig.create(data, List.of(), freePort(), "", Duration.ofSeconds(30));
        var root = java.nio.file.Files.createDirectory(temp.resolve("archive")).toRealPath();
        var choice = new java.util.concurrent.atomic.AtomicReference<>(root);
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(data), service,
                     () -> java.util.concurrent.CompletableFuture.completedFuture(choice.get()))) {
            var setup = post(http, "/setup", UUID.randomUUID().toString(), null);
            assertEquals(200, setup.statusCode());
            String session = setup.body();
            assertEquals(202, post(http, "/root/pick", "", session).statusCode());
            var create = post(http, "/groups/create", "Archive", session);
            assertEquals(200, create.statusCode());
            GroupId group = GroupId.parse(create.body());

            assertEquals(401, post(http, "/conflicts/" + group.value(), "", null).statusCode());
            assertEquals(404, post(http, "/conflicts/missing1", "", session).statusCode());
            var listed = post(http, "/conflicts/" + group.value(), "", session);
            assertEquals(200, listed.statusCode());
            var listedBody = JsonParser.parseString(listed.body()).getAsJsonObject();
            assertEquals(group.value(), listedBody.get("group").getAsString());
            assertEquals(0, listedBody.getAsJsonArray("conflicts").size());

            String resolve = "/conflicts/" + group.value() + "/conflict-1/resolve";
            assertEquals(401, post(http, resolve, "keep-local", null).statusCode());
            for (String invalid : List.of("", "keep-everything", "KEEP_LOCAL")) {
                assertEquals(400, post(http, resolve, invalid, session).statusCode());
            }
            // A conflict id that does not belong to this group is not found, not silent.
            assertEquals(404, post(http, resolve, "keep-local", session).statusCode());
            assertEquals(404, post(http, "/conflicts/missing1/conflict-1/resolve", "keep-local",
                    session).statusCode());
        }
    }

    @Test void manualSyncRoutesRunOneOrEveryGroup() throws Exception {
        Path data = temp.resolve("data");
        var config = DesktopConfig.create(data, List.of(), freePort(), "", Duration.ofSeconds(30));
        var archiveRoot = java.nio.file.Files.createDirectory(temp.resolve("archive")).toRealPath();
        var workRoot = java.nio.file.Files.createDirectory(temp.resolve("work")).toRealPath();
        var choice = new java.util.concurrent.atomic.AtomicReference<>(archiveRoot);
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(data), service,
                     () -> java.util.concurrent.CompletableFuture.completedFuture(choice.get()))) {
            var setup = post(http, "/setup", UUID.randomUUID().toString(), null);
            assertEquals(200, setup.statusCode());
            String session = setup.body();
            assertEquals(202, post(http, "/root/pick", "", session).statusCode());
            var archive = post(http, "/groups/create", "Archive", session);
            assertEquals(200, archive.statusCode());
            GroupId groupA = GroupId.parse(archive.body());
            choice.set(workRoot);
            assertEquals(202, post(http, "/root/pick", "", session).statusCode());
            GroupId groupB = GroupId.random();
            assertEquals(200, post(http, "/groups/join/" + groupB.value(), "Work", session).statusCode());
            // A file in the root so the run has real work to report.
            java.nio.file.Files.writeString(archiveRoot.resolve("a.txt"), "hello");

            assertEquals(401, post(http, "/groups/" + groupA.value() + "/sync", "", null).statusCode());
            assertEquals(401, post(http, "/sync/all", "", null).statusCode());
            assertEquals(404, post(http, "/groups/missing1/sync", "", session).statusCode());

            // With no trusted peer a run has nothing to report, so an empty array is the
            // correct answer; what matters is that the run was accepted and executed.
            var one = post(http, "/groups/" + groupA.value() + "/sync", "", session);
            assertEquals(200, one.statusCode());
            assertTrue(JsonParser.parseString(one.body()).isJsonArray());

            assertEquals(200, post(http, "/sync/all", "", session).statusCode());

            // A frozen group refuses manual sync instead of running behind the removal.
            assertEquals("READY", JsonParser.parseString(
                    post(http, "/groups/" + groupA.value() + "/removal", "request", session).body())
                    .getAsJsonObject().get("state").getAsString());
            assertEquals(409, post(http, "/groups/" + groupA.value() + "/sync", "", session).statusCode());
            // The other group still syncs while A is frozen.
            assertEquals(200, post(http, "/groups/" + groupB.value() + "/sync", "", session).statusCode());
            post(http, "/groups/" + groupA.value() + "/removal", "cancel", session);
        }
    }

    @Test void deletingOneGroupLeavesTheOthersAndClearsOnlyItsOwnMetadata() throws Exception {
        Path data = temp.resolve("data");
        var config = DesktopConfig.create(data, List.of(), freePort(), "", Duration.ofSeconds(30));
        var archiveRoot = java.nio.file.Files.createDirectory(temp.resolve("archive")).toRealPath();
        var workRoot = java.nio.file.Files.createDirectory(temp.resolve("work")).toRealPath();
        var choice = new java.util.concurrent.atomic.AtomicReference<>(archiveRoot);
        String password = UUID.randomUUID().toString();
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(data), service,
                     () -> java.util.concurrent.CompletableFuture.completedFuture(choice.get()))) {
            var setup = post(http, "/setup", password, null);
            assertEquals(200, setup.statusCode());
            String session = setup.body();
            assertEquals(202, post(http, "/root/pick", "", session).statusCode());
            var archive = post(http, "/groups/create", "Archive", session);
            assertEquals(200, archive.statusCode());
            GroupId groupA = GroupId.parse(archive.body());
            choice.set(workRoot);
            assertEquals(202, post(http, "/root/pick", "", session).statusCode());
            GroupId groupB = GroupId.random();
            assertEquals(200, post(http, "/groups/join/" + groupB.value(), "Work", session).statusCode());

            service.storeManagementDevice(groupA, "device-a", "%064x".formatted(1L));
            service.storeManagementDevice(groupB, "device-b", "%064x".formatted(2L));

            String removal = "/groups/" + groupA.value() + "/removal";
            String delete = "/groups/" + groupA.value() + "/delete";
            assertEquals(401, post(http, removal, "request", null).statusCode());
            assertEquals(401, post(http, delete, "", null).statusCode());
            assertEquals(404, post(http, "/groups/missing1/removal", "request", session).statusCode());
            assertEquals(404, post(http, "/groups/missing1/delete", "", session).statusCode());

            // Never asked for the removal state: deleting a live group must be refused.
            assertEquals(409, post(http, delete, "", session).statusCode());

            var freeze = post(http, removal, "request", session);
            assertEquals(200, freeze.statusCode());
            assertEquals("READY", JsonParser.parseString(freeze.body()).getAsJsonObject()
                    .get("state").getAsString());
            // Freezing stops new runs of that group.
            assertThrows(java.io.IOException.class, () -> service.syncNow(groupA));

            // Cancelling restores the group.
            assertEquals("NONE", JsonParser.parseString(post(http, removal, "cancel", session).body())
                    .getAsJsonObject().get("state").getAsString());
            service.syncNow(groupA);

            assertEquals("READY", JsonParser.parseString(post(http, removal, "request", session).body())
                    .getAsJsonObject().get("state").getAsString());
            assertEquals(204, post(http, delete, "", session).statusCode());

            var groups = JsonParser.parseString(post(http, "/groups", "", session).body()).getAsJsonArray();
            assertEquals(1, groups.size());
            assertEquals(groupB.value(), groups.get(0).getAsJsonObject().get("id").getAsString());
            var persisted = desktopGroups(data);
            assertEquals(1, persisted.size());
            assertEquals(groupB, persisted.get(0).id());
            assertTrue(service.groupRuntimes().containsKey(groupB));
            assertFalse(service.groupRuntimes().containsKey(groupA));
            // The surviving group keeps its own device row; the deleted one lost its metadata.
            assertEquals(200, post(http, "/devices/" + groupB.value(), "", session).statusCode());
            assertEquals(1, JsonParser.parseString(post(http, "/devices/" + groupB.value(), "", session)
                    .body()).getAsJsonObject().getAsJsonArray("devices").size());
            assertEquals(404, post(http, "/devices/" + groupA.value(), "", session).statusCode());
            assertFalse(service.isTrustedForTest(groupA, "%064x".formatted(1L)));
            // The sync root of the deleted group keeps its files.
            assertTrue(java.nio.file.Files.isDirectory(archiveRoot));
        }
    }

    private static List<DesktopGroup> desktopGroups(Path data) throws Exception {
        return DesktopConfig.load(data).groups();
    }

    @Test void trustRouteTogglesOnlyTheNamedDeviceAndRefusesAnUnknownOne() throws Exception {
        Path data = temp.resolve("data");
        var config = DesktopConfig.create(data, List.of(), freePort(), "", Duration.ofSeconds(30));
        var root = java.nio.file.Files.createDirectory(temp.resolve("archive")).toRealPath();
        var choice = new java.util.concurrent.atomic.AtomicReference<>(root);
        String fingerprintA = "%064x".formatted(0xabcL);
        String fingerprintB = "%064x".formatted(0xdefL);
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(new DesktopSecurity(data), service,
                     () -> java.util.concurrent.CompletableFuture.completedFuture(choice.get()))) {
            var setup = post(http, "/setup", UUID.randomUUID().toString(), null);
            assertEquals(200, setup.statusCode());
            String session = setup.body();
            assertEquals(202, post(http, "/root/pick", "", session).statusCode());
            var create = post(http, "/groups/create", "Archive", session);
            assertEquals(200, create.statusCode());
            GroupId group = GroupId.parse(create.body());

            // Two known devices of this group, each pinned to its own certificate.
            service.storeManagementDevice(group, "device-a", fingerprintA);
            service.storeManagementDevice(group, "device-b", fingerprintB);

            String trustA = "/devices/" + group.value() + "/device-a/trust";
            String trustB = "/devices/" + group.value() + "/device-b/trust";
            assertEquals(401, post(http, trustA, "true", null).statusCode());
            assertEquals(400, post(http, trustA, "yes", session).statusCode());

            var granted = post(http, trustA, "true", session);
            assertEquals(200, granted.statusCode());
            var rowA = JsonParser.parseString(granted.body()).getAsJsonObject()
                    .getAsJsonArray("devices").get(0).getAsJsonObject();
            assertEquals("device-a", rowA.get("id").getAsString());
            assertTrue(rowA.get("locallyTrusted").getAsBoolean());
            assertTrue(service.isTrustedForTest(group, fingerprintA));
            assertFalse(service.isTrustedForTest(group, fingerprintB));

            var revoked = post(http, trustA, "false", session);
            assertEquals(200, revoked.statusCode());
            assertFalse(service.isTrustedForTest(group, fingerprintA));

            // A device that is not stored in this group cannot be toggled.
            assertEquals(404, post(http, "/devices/" + group.value() + "/device-z/trust", "true",
                    session).statusCode());
            assertEquals(404, post(http, "/devices/missing1/device-a/trust", "true",
                    session).statusCode());
            assertFalse(service.isTrustedForTest(group, fingerprintB));

            // Trusting a device does not silently grant its sibling.
            assertEquals(200, post(http, trustB, "true", session).statusCode());
            assertTrue(service.isTrustedForTest(group, fingerprintB));
        }
    }

    @Test void setupStorageFailureReturnsAnHttpErrorWithoutIssuingASession() throws Exception {
        var config = DesktopConfig.create(temp.resolve("data"), List.of(), freePort(), "", Duration.ofSeconds(30));
        // A regular file cannot contain the password store, independent of the test user's privileges.
        var security = new DesktopSecurity(java.nio.file.Files.createFile(temp.resolve("not-a-directory")));
        try (var service = DesktopService.open(config, NodeUnlockKey.generate().keystorePassword());
             var http = new ManagementHttp(security, service)) {
            var failed = post(http, "/setup", UUID.randomUUID().toString(), null);
            assertEquals(500, failed.statusCode());
            assertEquals("", failed.body());
            assertEquals("setup", post(http, "/state", "", null).body());
            assertEquals(401, post(http, "/groups", "", null).statusCode());
        }
    }
}
