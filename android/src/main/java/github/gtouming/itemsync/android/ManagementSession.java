package github.gtouming.itemsync.android;

import github.gtouming.itemsync.domain.identity.GroupId;
import github.gtouming.itemsync.domain.security.LocalPassword;

import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;
import java.util.function.Function;

/** Authorization and pending directory selection for one Android management page. */
final class ManagementSession {
    record Reply(int status, Object body) {
        Reply(int status) { this(status, null); }
    }

    record GroupRow(String id, String name, boolean enabled) {}
    record DeviceRow(String id, String name, String presence, boolean locallyTrusted, String remoteTrust) {}
    record Devices(String group, List<DeviceRow> devices) {}

    private final AndroidSyncConfig config;
    private final File dataDir;
    private long generation;
    private String token;
    private File selectedRoot;

    ManagementSession(AndroidSyncConfig config, File dataDir) {
        this.config = config;
        this.dataDir = dataDir;
    }

    Reply state() {
        return new Reply(200, config.hasLocalPassword() ? "locked" : "setup");
    }

    // The caller runs password derivation off the UI thread. Revocation must not wait for it.
    Reply authenticate(boolean setup, String password) {
        if (password == null || password.isEmpty() || password.length() > 4096) return new Reply(400);
        long attempt;
        synchronized (this) {
            attempt = generation;
        }
        if (setup && config.hasLocalPassword()) return new Reply(409);
        char[] secret = password.toCharArray();
        String hash;
        try {
            hash = setup ? LocalPassword.hash(secret) : null;
            if (!setup && !config.verifyLocalPassword(secret)) return new Reply(401);
        } finally {
            Arrays.fill(secret, '\0');
        }
        synchronized (this) {
            if (attempt != generation) return new Reply(401);
            if (setup) {
                if (config.hasLocalPassword()) return new Reply(409);
                if (!config.setLocalPasswordHash(hash)) return new Reply(500);
            }
            selectedRoot = null;
            token = UUID.randomUUID().toString();
            return new Reply(200, token);
        }
    }

    synchronized boolean isAuthorized(String presented) {
        return token != null && token.equals(presented);
    }

    synchronized void revoke() {
        generation++;
        token = null;
        selectedRoot = null;
    }

    synchronized Reply release(String presented) {
        if (!isAuthorized(presented)) return new Reply(401);
        revoke();
        return new Reply(204);
    }

    synchronized Reply groups(String presented) {
        if (!isAuthorized(presented)) return new Reply(401);
        List<GroupRow> groups = new ArrayList<>();
        for (AndroidGroup group : config.groups()) {
            groups.add(new GroupRow(group.id().value(), group.name(), group.enabled()));
        }
        return new Reply(200, groups);
    }

    Reply devices(String presented, String id, Function<AndroidGroup, List<DeviceRow>> read) {
        if (!isAuthorized(presented)) return new Reply(401);
        if (id == null || !id.matches("[a-z0-9]{8}")) return new Reply(400);
        AndroidGroup group = config.groups().stream().filter(g -> g.id().value().equals(id)).findFirst().orElse(null);
        if (group == null) return new Reply(isAuthorized(presented) ? 404 : 401);
        var rows = read.apply(group);
        if (!isAuthorized(presented)) return new Reply(401);
        return rows == null ? new Reply(503) : new Reply(200, new Devices(id, rows));
    }

    synchronized Reply renameGroup(String presented, String id, String body) {
        if (!isAuthorized(presented)) return new Reply(401);
        AndroidGroup group = find(id);
        if (group == null) return new Reply(404);
        if (body == null || body.length() > 320) return new Reply(400);
        String name = body.trim();
        if (name.isEmpty() || name.length() > 80 || body.chars().anyMatch(Character::isISOControl)) {
            return new Reply(400);
        }
        try {
            config.renameGroup(group.id(), name);
        } catch (IllegalArgumentException invalid) {
            return new Reply(400);
        } catch (IllegalStateException failed) {
            android.util.Log.w("ItemSyncManagement", "Unable to rename a group", failed);
            return new Reply(500);
        }
        return new Reply(200, name);
    }

    synchronized Reply setGroupEnabled(String presented, String id, boolean enabled) {
        if (!isAuthorized(presented)) return new Reply(401);
        AndroidGroup group = find(id);
        if (group == null) return new Reply(404);
        try {
            config.setGroupEnabled(group.id(), enabled);
        } catch (IllegalArgumentException invalid) {
            return new Reply(404);
        } catch (IllegalStateException failed) {
            android.util.Log.w("ItemSyncManagement", "Unable to change a group flag", failed);
            return new Reply(500);
        }
        // The service is restarted by the activity; say so instead of implying it is live.
        return new Reply(200, new Flip(id, enabled, true));
    }

    /**
     * Toggles one known device's pin for one group. The decision is local, so an offline
     * device can be trusted or revoked; the fingerprint comes from the stored device row.
     */
    synchronized Reply setTrust(String presented, String id, String deviceId, boolean trusted,
                                android.content.Context context) {
        if (!isAuthorized(presented)) return new Reply(401);
        AndroidGroup group = find(id);
        if (group == null) return new Reply(404);
        if (deviceId == null || deviceId.length() > 64) return new Reply(400);
        String fingerprint;
        try (var store = new AndroidSqliteMetadataStore(context,
                SyncForegroundService.METADATA_DATABASE)) {
            var device = store.devices().findByGroup(group.id()).stream()
                    .filter(candidate -> candidate.deviceId().value().equals(deviceId))
                    .findFirst().orElse(null);
            if (device == null) return new Reply(404);
            fingerprint = device.certFingerprint();
        }
        if (fingerprint == null || fingerprint.isEmpty()) return new Reply(409);
        try {
            var trust = new AndroidTrustStore(context);
            if (trusted) trust.trust(group.id(), fingerprint);
            else trust.untrust(group.id(), fingerprint);
        } catch (IOException failed) {
            android.util.Log.w("ItemSyncManagement", "Unable to change device trust", failed);
            return new Reply(500);
        }
        return new Reply(200, new TrustFlip(id, deviceId, trusted));
    }

    record TrustFlip(String group, String device, boolean locallyTrusted) {}

    record Status(String group, String name, String root, boolean enabled, boolean running,
                  String fingerprint) {}

    /**
     * One group's state. Android has no per-group run record to report, so this is the
     * configuration plus whether the service is currently serving anything.
     */
    synchronized Reply status(String presented, String id) {
        if (!isAuthorized(presented)) return new Reply(401);
        AndroidGroup group = find(id);
        if (group == null) return new Reply(404);
        boolean running = SyncForegroundService.isRunningAndReady() && group.enabled();
        return new Reply(200, new Status(id, group.name(), group.rootPath(), group.enabled(),
                running, config.fingerprint()));
    }

    /** Moves one group to a root the native picker supplied, never one the page named. */
    synchronized Reply changeRoot(String presented, String id, android.content.Context context) {
        if (!isAuthorized(presented)) return new Reply(401);
        AndroidGroup group = find(id);
        if (group == null) return new Reply(404);
        if (selectedRoot == null) return new Reply(409);
        try {
            config.changeRoot(group.id(), selectedRoot.getAbsolutePath());
        } catch (IllegalArgumentException invalid) {
            return new Reply(400);
        } catch (IllegalStateException failed) {
            android.util.Log.w("ItemSyncManagement", "Unable to change a group root", failed);
            return new Reply(500);
        }
        selectedRoot = null;
        // The group is mounted on the root it started with, so this needs a service restart.
        return new Reply(200, new Status(id, group.name(), group.rootPath(), group.enabled(),
                SyncForegroundService.isRunningAndReady() && group.enabled(), config.fingerprint()));
    }

    record RuleRow(String id, boolean enabled, String kind, Object config, boolean readable) {}

    record Rules(String group, List<RuleRow> rules) {}

    /**
     * The rules of one group, decoded so the page does not parse the stored JSON. An
     * unreadable rule still appears so the page can offer to delete it.
     */
    synchronized Reply rules(String presented, String id) {
        if (!isAuthorized(presented)) return new Reply(401);
        AndroidGroup group = find(id);
        if (group == null) return new Reply(404);
        var service = SyncForegroundService.live();
        if (service == null) return new Reply(409);
        return new Reply(200, new Rules(id, decode(service.triggers(group.id()))));
    }

    synchronized Reply addRule(String presented, String id, String body) {
        if (!isAuthorized(presented)) return new Reply(401);
        AndroidGroup group = find(id);
        if (group == null) return new Reply(404);
        if (body == null || body.length() > 4096) return new Reply(400);
        github.gtouming.itemsync.sync.trigger.TriggerConfig config;
        try {
            config = github.gtouming.itemsync.sync.trigger.TriggerConfigCodec.decode(body);
        } catch (RuntimeException invalid) {
            return new Reply(400);
        }
        var service = SyncForegroundService.live();
        if (service == null) return new Reply(409);
        try {
            service.addTrigger(group.id(), config);
        } catch (IllegalStateException notStarted) {
            return new Reply(409);
        } catch (IOException failed) {
            android.util.Log.w("ItemSyncManagement", "Unable to add a rule", failed);
            return new Reply(500);
        }
        return new Reply(200, new Rules(id, decode(service.triggers(group.id()))));
    }

    synchronized Reply setRuleEnabled(String presented, String id, String ruleId, boolean enabled) {
        if (!isAuthorized(presented)) return new Reply(401);
        AndroidGroup group = find(id);
        if (group == null) return new Reply(404);
        var service = SyncForegroundService.live();
        if (service == null) return new Reply(409);
        try {
            service.setTriggerEnabled(group.id(),
                    new github.gtouming.itemsync.domain.identity.TriggerId(ruleId), enabled);
        } catch (IOException missing) {
            return new Reply(404);
        }
        return new Reply(200, new Rules(id, decode(service.triggers(group.id()))));
    }

    synchronized Reply deleteRule(String presented, String id, String ruleId) {
        if (!isAuthorized(presented)) return new Reply(401);
        AndroidGroup group = find(id);
        if (group == null) return new Reply(404);
        var service = SyncForegroundService.live();
        if (service == null) return new Reply(409);
        try {
            service.deleteTrigger(group.id(),
                    new github.gtouming.itemsync.domain.identity.TriggerId(ruleId));
        } catch (IOException missing) {
            return new Reply(404);
        }
        return new Reply(200, new Rules(id, decode(service.triggers(group.id()))));
    }

    private static List<RuleRow> decode(List<github.gtouming.itemsync.domain.model.Trigger> triggers) {
        List<RuleRow> rows = new ArrayList<>(triggers.size());
        for (var trigger : triggers) {
            Object config = null;
            boolean readable = false;
            try {
                config = com.google.gson.JsonParser.parseString(
                        github.gtouming.itemsync.sync.trigger.TriggerConfigCodec.encode(
                                github.gtouming.itemsync.sync.trigger.TriggerConfigCodec.decode(
                                        trigger.configJson())));
                readable = true;
            } catch (RuntimeException unreadable) {
                // Keep the row so a broken rule can still be deleted from the page.
            }
            rows.add(new RuleRow(trigger.id().value(), trigger.enabled(),
                    trigger.type().name(), config, readable));
        }
        return rows;
    }

    /**
     * Deletes one group: its metadata, its trust pins and its configuration entry. The
     * caller must have stopped the sync service first, because deleting the metadata while a
     * group runtime is writing it would race that runtime.
     */
    synchronized Reply removeGroup(String presented, String id, android.content.Context context) {
        if (!isAuthorized(presented)) return new Reply(401);
        AndroidGroup group = find(id);
        if (group == null) return new Reply(404);
        if (SyncForegroundService.isRunning()) return new Reply(409);
        try (var store = new AndroidSqliteMetadataStore(context,
                SyncForegroundService.METADATA_DATABASE)) {
            github.gtouming.itemsync.store.metadata.GroupDataReset.delete(store, group.id());
        } catch (RuntimeException failed) {
            android.util.Log.w("ItemSyncManagement", "Unable to clear a group's metadata", failed);
            return new Reply(500);
        }
        try {
            config.removeGroup(group.id());
            List<GroupId> remaining = new ArrayList<>();
            for (AndroidGroup existing : config.groups()) remaining.add(existing.id());
            // A deleted group must not leave trust behind for a later re-add.
            new AndroidTrustStore(context).retainOnly(remaining);
        } catch (IllegalArgumentException invalid) {
            return new Reply(404);
        } catch (IOException | IllegalStateException failed) {
            android.util.Log.w("ItemSyncManagement", "Unable to remove a group", failed);
            return new Reply(500);
        }
        return new Reply(204);
    }

    private AndroidGroup find(String id) {
        if (id == null || !id.matches("[a-z0-9]{8}")) return null;
        return config.groups().stream().filter(g -> g.id().value().equals(id)).findFirst().orElse(null);
    }

    record Flip(String group, boolean enabled, boolean appliesOnRestart) {}

    // Only the native directory picker may supply this file, never the page.
    synchronized Reply selectRoot(String presented, File candidate) throws IOException {
        if (!isAuthorized(presented)) return new Reply(401);
        selectedRoot = null;
        if (candidate == null) return new Reply(204);
        File root = candidate.getCanonicalFile();
        var localData = dataDir.getCanonicalFile().toPath();
        if (!root.isDirectory() || !root.canRead() || !root.canWrite()
                || root.toPath().startsWith(localData) || localData.startsWith(root.toPath())) return new Reply(400);
        selectedRoot = root;
        return new Reply(200, root.getAbsolutePath());
    }

    synchronized Reply addGroup(String presented, boolean join, String rawId, String rawName) {
        if (!isAuthorized(presented)) return new Reply(401);
        if (rawName == null || rawName.length() > 320) return new Reply(400);
        String name = rawName.trim();
        if (name.isEmpty() || name.length() > 80 || rawName.chars().anyMatch(Character::isISOControl)
                || (join && (rawId == null || !rawId.matches("[a-z0-9]{8}")))) return new Reply(400);
        if (selectedRoot == null) return new Reply(409);
        if (!selectedRoot.isDirectory() || !selectedRoot.canRead() || !selectedRoot.canWrite()) return new Reply(400);
        GroupId groupId = join ? GroupId.parse(rawId) : GroupId.random();
        List<AndroidGroup> current = config.groups();
        if (current.stream().anyMatch(group -> group.id().equals(groupId))) return new Reply(409);
        if (current.size() >= AndroidSyncConfig.MAX_GROUPS) return new Reply(422);
        try {
            config.addGroup(new AndroidGroup(groupId, name, selectedRoot.getAbsolutePath()));
        } catch (IllegalArgumentException invalid) {
            return new Reply(400);
        } catch (IllegalStateException failed) {
            android.util.Log.w("ItemSyncManagement", "Unable to persist group configuration", failed);
            return new Reply(500);
        }
        selectedRoot = null;
        return new Reply(200, groupId.value());
    }
}
