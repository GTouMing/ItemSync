package github.gtouming.itemsync.desktop;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.channels.FileLock;
import java.nio.channels.OverlappingFileLockException;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;

/** Serializes launches for one data directory and coalesces requests to open its browser page. */
final class DesktopInstance implements AutoCloseable {
    static final String FILE_NAME = "desktop-instance.lock";
    private static final long OWNER = 0;
    private static final long MAILBOX = 1;
    private static final long COUNTER = 2;

    private final FileChannel channel;
    private long seen;

    private DesktopInstance(FileChannel channel, long seen) {
        this.channel = channel;
        this.seen = seen;
    }

    /** Returns null if the running instance handled this launch. */
    static DesktopInstance start(Path dataDir, boolean shouldOpen) throws IOException {
        FileChannel channel = FileChannel.open(dataDir.resolve(FILE_NAME),
                StandardOpenOption.CREATE, StandardOpenOption.READ, StandardOpenOption.WRITE);
        boolean retained = false;
        try {
            // Read the baseline and establish ownership atomically with respect to new requests.
            try (FileLock mailbox = channel.lock(MAILBOX, 1, false)) {
                long counter = readCounter(mailbox.channel());
                if (tryOwn(channel)) {
                    retained = true;
                    return new DesktopInstance(channel, counter);
                }
                if (shouldOpen) {
                    ByteBuffer next = ByteBuffer.allocate(Long.BYTES).putLong(counter + 1).flip();
                    channel.position(COUNTER);
                    while (next.hasRemaining()) {
                        channel.write(next);
                    }
                }
                return null;
            }
        } finally {
            if (!retained) {
                channel.close();
            }
        }
    }

    private static boolean tryOwn(FileChannel channel) throws IOException {
        try {
            // Ownership remains held until this channel closes. Never delete the lock file.
            return channel.tryLock(OWNER, 1, false) != null;
        } catch (OverlappingFileLockException alreadyOwned) {
            return false;
        }
    }

    boolean takeOpenRequest() throws IOException {
        try (FileLock mailbox = channel.lock(MAILBOX, 1, false)) {
            long current = readCounter(mailbox.channel());
            if (seen == current) {
                return false;
            }
            seen = current;
            return true;
        }
    }

    private static long readCounter(FileChannel channel) throws IOException {
        ByteBuffer bytes = ByteBuffer.allocate(Long.BYTES);
        channel.position(COUNTER);
        while (bytes.hasRemaining()) {
            if (channel.read(bytes) < 0) {
                return 0;
            }
        }
        return bytes.flip().getLong();
    }

    @Override
    public void close() throws IOException {
        channel.close();
    }
}
