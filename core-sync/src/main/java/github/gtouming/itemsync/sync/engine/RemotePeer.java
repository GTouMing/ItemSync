package github.gtouming.itemsync.sync.engine;

import github.gtouming.itemsync.domain.identity.BlobHash;
import github.gtouming.itemsync.domain.identity.GroupId;
import github.gtouming.itemsync.domain.identity.NodeId;
import github.gtouming.itemsync.domain.model.ManifestEntry;

import java.io.IOException;
import java.io.InputStream;
import java.util.List;

public interface RemotePeer {

    NodeId nodeId();

    List<ManifestEntry> manifest(GroupId groupId) throws IOException;

    InputStream openBlob(BlobHash hash) throws IOException;
}
