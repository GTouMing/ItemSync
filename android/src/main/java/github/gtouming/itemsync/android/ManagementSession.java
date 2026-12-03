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
