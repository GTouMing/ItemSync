package github.gtouming.itemsync.android;

import android.content.Context;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.os.storage.StorageManager;
import android.provider.DocumentsContract;

import java.io.File;
import java.io.IOException;

final class ManagementRoots {
    private ManagementRoots() {}

    // The sync engine uses normal File I/O; a document URI grant alone is not a filesystem grant.
    static File directDirectory(Context context, Uri tree) {
        if (!"content".equals(tree.getScheme()) || !"com.android.externalstorage.documents".equals(tree.getAuthority())
                || !DocumentsContract.isTreeUri(tree)) return null;
        String id = DocumentsContract.getTreeDocumentId(tree);
        int separator = id.indexOf(':');
        if (separator <= 0) return null;
        String volumeId = id.substring(0, separator);
        File base = null;
        if ("primary".equalsIgnoreCase(volumeId)) base = Environment.getExternalStorageDirectory();
        else if (Build.VERSION.SDK_INT >= 30) {
            for (var volume : context.getSystemService(StorageManager.class).getStorageVolumes()) {
                if (volumeId.equalsIgnoreCase(volume.getUuid())) { base = volume.getDirectory(); break; }
            }
        }
        if (base == null) return null;
        String relative = id.substring(separator + 1);
        if (relative.isEmpty() || relative.startsWith("/")) return null;
        try {
            File directory = new File(base, relative).getCanonicalFile();
            return directory.toPath().startsWith(base.getCanonicalFile().toPath()) ? directory : null;
        } catch (IOException failure) { return null; }
    }
}
