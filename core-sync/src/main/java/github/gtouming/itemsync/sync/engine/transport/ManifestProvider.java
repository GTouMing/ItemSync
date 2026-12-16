package github.gtouming.itemsync.sync.engine.transport;

import github.gtouming.itemsync.domain.identity.GroupId;
import github.gtouming.itemsync.domain.model.ManifestEntry;

import java.io.IOException;
import java.util.List;

@FunctionalInterface
public interface ManifestProvider {

    List<ManifestEntry> manifest(GroupId groupId) throws IOException;
}
