package github.gtouming.itemsync.android;

import github.gtouming.itemsync.domain.identity.GroupId;

import org.junit.Before;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

import java.io.File;
import java.util.List;

import static org.junit.Assert.assertEquals;

@RunWith(RobolectricTestRunner.class)
@Config(manifest = Config.NONE, sdk = 36)
public class ManagementSessionTest {
    private static final String PASSWORD = "test-only local password";
    @Rule public final TemporaryFolder files = new TemporaryFolder();
    private AndroidSyncConfig config;
    private File data;
    private ManagementSession page;

    @Before public void setUp() throws Exception {
        config = AndroidSyncConfig.of(RuntimeEnvironment.getApplication());
        data = files.newFolder("data");
        page = new ManagementSession(config, data);
    }

    @Test public void setsUpWithoutGroupsAndDoesNotShareAuthorizationWithAnotherPage() {
        assertEquals("setup", page.state().body());
        assertEquals(401, page.groups(null).status());
        String first = setup();
        assertEquals(List.of(), page.groups(first).body());
        assertEquals(409, page.authenticate(true, PASSWORD).status());

        var next = new ManagementSession(config, data);
        assertEquals("locked", next.state().body());
        assertEquals(401, next.groups(first).status());
        assertEquals(401, next.authenticate(false, "incorrect").status());
        var unlocked = next.authenticate(false, PASSWORD);
        assertEquals(200, unlocked.status());
        assertEquals(List.of(), next.groups((String) unlocked.body()).body());
    }

    @Test public void createsAndJoinsOnlyWithNativeSelectionInTheCurrentSession() throws Exception {
        String first = setup();
        File work = files.newFolder("work").getCanonicalFile();
        File archive = files.newFolder("archive").getCanonicalFile();
        assertEquals(400, page.selectRoot(first, data).status());
        assertEquals(409, page.addGroup(first, true, "group001", "Work").status());
        assertEquals(200, page.selectRoot(first, work).status());
        page.revoke();
        assertEquals(401, page.selectRoot(first, archive).status());
        assertEquals(401, page.addGroup(first, true, "group001", "Work").status());
        assertEquals(401, page.groups(first).status());

        var unlocked = page.authenticate(false, PASSWORD);
        assertEquals(200, unlocked.status());
        String next = (String) unlocked.body();
        assertEquals(409, page.addGroup(next, true, "group001", "Work").status());
        assertEquals(200, page.selectRoot(next, work).status());
        assertEquals(204, page.selectRoot(next, null).status());
        assertEquals(409, page.addGroup(next, true, "group001", "Work").status());
        assertEquals(200, page.selectRoot(next, work).status());
        assertEquals(400, page.addGroup(next, true, "bad", "Work").status());
        assertEquals(200, page.addGroup(next, true, "group001", " Work ").status());
        assertEquals(409, page.addGroup(next, false, null, "Archive").status());
        assertEquals(200, page.selectRoot(next, work).status());
        assertEquals(400, page.addGroup(next, false, null, "Archive").status());
        assertEquals(200, page.selectRoot(next, archive).status());
        var created = page.addGroup(next, false, null, "Archive");
        assertEquals(200, created.status());
        String createdId = (String) created.body();
        assertEquals(List.of(new ManagementSession.GroupRow("group001", "Work", true),
                new ManagementSession.GroupRow(createdId, "Archive", true)), page.groups(next).body());
        assertEquals(List.of(new AndroidGroup(GroupId.parse("group001"), "Work", work.getPath()),
                new AndroidGroup(GroupId.parse(createdId), "Archive", archive.getPath())),
                AndroidSyncConfig.of(RuntimeEnvironment.getApplication()).groups());
    }

    @Test public void neverReturnsDeviceRowsFromARevokedSession() throws Exception {
        config.addGroup(new AndroidGroup(GroupId.parse("group001"), "Archive",
                files.newFolder("archive").getAbsolutePath(), false));
        String token = setup();
        assertEquals(401, page.devices(null, "group001", group -> { throw new AssertionError(); }).status());
        assertEquals(404, page.devices(token, "missing1", group -> { throw new AssertionError(); }).status());
        assertEquals(503, page.devices(token, "group001", group -> null).status());
        var rows = List.of(new ManagementSession.DeviceRow("peer", "Peer", "NOT_CHECKED", true, "UNKNOWN"));
        assertEquals(new ManagementSession.Devices("group001", rows), page.devices(token, "group001", group -> rows).body());
        var revoked = page.devices(token, "group001", group -> { page.revoke(); return rows; });
        assertEquals(new ManagementSession.Reply(401), revoked);
    }

    private String setup() {
        var reply = page.authenticate(true, PASSWORD);
        assertEquals(200, reply.status());
        return (String) reply.body();
    }
}
