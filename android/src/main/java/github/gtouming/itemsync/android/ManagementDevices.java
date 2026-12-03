package github.gtouming.itemsync.android;

import android.content.Context;

import github.gtouming.itemsync.domain.compat.Compat;
import github.gtouming.itemsync.domain.identity.DeviceId;
import github.gtouming.itemsync.domain.model.GroupDevice;
import github.gtouming.itemsync.sync.trust.PeerTrustCoordinator.PeerView;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;

final class ManagementDevices {
    private final Context context;
    private final AndroidTrustStore trust;

    ManagementDevices(Context context) {
        this.context = context.getApplicationContext();
        this.trust = new AndroidTrustStore(this.context);
    }

    List<ManagementSession.DeviceRow> read(AndroidGroup group) {
        // A stopped or still-starting service has no live peers, but the known devices are
        // still on disk. Returning null here made the page report "device list failed" for a
        // group that simply was not being served; the desktop side reads the same data and
        // shows those devices as offline, so this does too.
        List<PeerView> views = group.enabled() ? SyncForegroundService.managementPeers(group.id()) : List.of();
        if (views == null) views = List.of();
        String database = SyncForegroundService.METADATA_DATABASE;
        var known = new HashMap<DeviceId, GroupDevice>();
        if (context.getDatabasePath(database).isFile()) {
            try (var store = new AndroidSqliteMetadataStore(context, database)) {
                for (var device : store.devices().findByGroup(group.id())) known.put(device.deviceId(), device);
            }
        }
        List<ManagementSession.DeviceRow> rows = new ArrayList<>();
        for (var view : views) {
            var id = view.presence().peer().deviceId();
            var saved = known.remove(id);
            rows.add(new ManagementSession.DeviceRow(id.value(), displayName(id, saved),
                    PeerView.isOffline(view) ? "OFFLINE" : "ONLINE", view.locallyTrusted(), view.remoteTrust().name()));
        }
        for (var device : known.values()) {
            var id = device.deviceId();
            rows.add(new ManagementSession.DeviceRow(id.value(), displayName(id, device),
                    group.enabled() ? "OFFLINE" : "NOT_CHECKED",
                    trust.isTrusted(group.id(), device.certFingerprint()), "UNKNOWN"));
        }
        rows.sort(Comparator.comparing(ManagementSession.DeviceRow::id));
        return rows;
    }

    private static String displayName(DeviceId id, GroupDevice device) {
        return device == null || device.displayName() == null || Compat.isBlank(device.displayName())
                ? id.value() : device.displayName();
    }
}
