package github.gtouming.itemsync.android;

import android.app.AlertDialog;
import android.app.KeyguardManager;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.util.Log;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.webkit.WebMessage;
import android.webkit.WebMessagePort;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;

import androidx.activity.ComponentActivity;
import androidx.activity.OnBackPressedCallback;

import com.google.gson.Gson;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import github.gtouming.itemsync.domain.identity.GroupId;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class ManagementActivity extends ComponentActivity {
    private static final String TAG = "ItemSyncManagement";
    private static final Uri ORIGIN = Uri.parse("https://appassets.androidplatform.net");
    private static final String PAGE = ORIGIN + "/android.html";
    private static final int PICK_TREE = 41;
    private static final Map<String, String> ASSETS = Map.of(
            "/android.html", "text/html", "/live.js", "text/javascript", "/live.css", "text/css");

    private final Gson json = new Gson();
    private final ExecutorService requests = Executors.newSingleThreadExecutor();
    private ManagementSession session;
    private ManagementDevices devices;
    private WebView webView;
    private WebMessagePort port;
    private OnBackPressedCallback backCallback;
    private String pickerToken;
    private ManagementSession.Reply pickerResult;
    private boolean pickerOpen;
    private boolean resumed;
    private boolean needsApply;
    private volatile long pageGeneration;

    private final BroadcastReceiver screenOff = new BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) {
            if (Intent.ACTION_SCREEN_OFF.equals(intent.getAction())) revoke();
        }
    };

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        session = new ManagementSession(AndroidSyncConfig.of(this), new File(getApplicationInfo().dataDir));
        devices = new ManagementDevices(this);
        var filter = new IntentFilter(Intent.ACTION_SCREEN_OFF);
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(screenOff, filter, Context.RECEIVER_NOT_EXPORTED);
        else registerReceiver(screenOff, filter);
        registerBackCallback();
        webView = new WebView(this);
        var settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        webView.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) { return true; }

            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                Uri url = request.getUrl();
                String type = url.getPath() == null ? null : ASSETS.get(url.getPath());
                if (type != null && "GET".equals(request.getMethod()) && "https".equals(url.getScheme())
                        && ORIGIN.getAuthority().equals(url.getAuthority()) && url.getQuery() == null) {
                    try {
                        return new WebResourceResponse(type, "UTF-8", 200, "OK",
                                Map.of("Cache-Control", "no-store", "X-Content-Type-Options", "nosniff"),
                                getAssets().open(url.getPath().substring(1)));
                    } catch (IOException unavailable) {
                        Log.e(TAG, "Management asset unavailable", unavailable);
                    }
                }
                return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", Map.of(), null);
            }

            @Override public void onPageFinished(WebView view, String url) {
                // Every load of the page needs its own channel: a reload discards the old port
                // with the document, so keeping the old value would leave the new page without
                // a channel and every request would sit unanswered.
                if (PAGE.equals(url)) connect(view);
            }
        });
        var content = new FrameLayout(this);
        content.addView(webView, new FrameLayout.LayoutParams(-1, -1));
        if (Build.VERSION.SDK_INT >= 35) {
            content.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets safe = insets.getInsets(WindowInsets.Type.systemBars()
                        | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                view.setPadding(safe.left, safe.top, safe.right, safe.bottom);
                return WindowInsets.CONSUMED;
            });
        }
        setContentView(content);
        webView.loadUrl(PAGE);
    }

    private void connect(WebView view) {
        // A reload replaced the document, so the previous channel has no peer left.
        if (port != null) {
            port.close();
            port = null;
        }
        var channel = view.createWebMessageChannel();
        port = channel[0];
        port.setWebMessageCallback(new WebMessagePort.WebMessageCallback() {
            @Override public void onMessage(WebMessagePort source, WebMessage message) {
                if (source == port) receive(message.getData());
            }
        });
        view.postWebMessage(new WebMessage("itemsync-management", new WebMessagePort[]{channel[1]}), ORIGIN);
        lifecycle(resumed ? "foreground" : "background");
    }

    private void receive(String data) {
        if (data == null || data.length() > 32768 || isDestroyed()) return;
        int id;
        String path, token, body;
        try {
            JsonObject message = JsonParser.parseString(data).getAsJsonObject();
            JsonElement rawId = message.get("id");
            if (rawId == null || !rawId.isJsonPrimitive() || !rawId.getAsJsonPrimitive().isNumber()) return;
            id = rawId.getAsInt();
            path = string(message, "path");
            token = string(message, "token");
            body = string(message, "body");
            if (id <= 0 || path == null || path.length() > 64 || (token != null && token.length() > 64)) return;
        } catch (IllegalStateException | IllegalArgumentException | com.google.gson.JsonParseException invalid) {
            return;
        }
        if (path.equals("/root/pick") || path.equals("/root/result") || path.equals("/page/close")) {
            uiRequest(id, path, token);
            return;
        }
        if (!path.equals("/release") && (!resumed || isSystemLocked())) {
            reply(id, new ManagementSession.Reply(409)); return;
        }
        long generation = pageGeneration;
        requests.execute(() -> {
            if (generation != pageGeneration) return;
            ManagementSession.Reply result;
            try { result = dispatch(path, token, body); }
            catch (RuntimeException | LinkageError failure) {
                Log.e(TAG, "Management request failed: " + failure.getClass().getSimpleName());
                result = new ManagementSession.Reply(500);
            }
            var completed = result;
            runOnUiThread(() -> {
                if (isDestroyed()) return;
                // A group change takes effect by restarting the service with the new config.
                boolean changed = completed.status() == 200
                        && (path.equals("/groups/create") || path.startsWith("/groups/join/")
                            || path.matches("/groups/[a-z0-9]{8}/enabled"));
                boolean deleted = completed.status() == 204
                        && path.matches("/groups/[a-z0-9]{8}/delete");
                if (changed || deleted) {
                    needsApply = true;
                    applyConfiguration();
                }
                // A delete only succeeds with the service stopped, so bring it back for the
                // groups that remain rather than leaving sync off without saying so.
                if (deleted && AndroidSyncConfig.of(this).hasEnabledGroups()) {
                    try {
                        startForegroundService(new Intent(this, SyncForegroundService.class));
                    } catch (RuntimeException failure) {
                        Log.w(TAG, "Unable to restart the sync service after a delete", failure);
                    }
                }
                if (generation != pageGeneration) return;
                if (path.equals("/release") || path.equals("/setup") || path.equals("/unlock") || path.equals("/state")
                        || session.isAuthorized(token)) reply(id, completed);
                else reply(id, new ManagementSession.Reply(401));
            });
        });
    }

    private ManagementSession.Reply dispatch(String path, String token, String body) {
        return switch (path) {
            case "/state" -> session.state();
            case "/setup" -> session.authenticate(true, body);
            case "/unlock" -> session.authenticate(false, body);
            case "/groups" -> session.groups(token);
            case "/groups/create" -> session.addGroup(token, false, null, body);
            case "/release" -> session.release(token);
            default -> {
                if (path.matches("/groups/join/[a-z0-9]{8}")) yield session.addGroup(token, true, path.substring(13), body);
                if (path.matches("/devices/[a-z0-9]{8}")) yield session.devices(token, path.substring(9), devices::read);
                if (path.matches("/groups/[a-z0-9]{8}/rename")) yield session.renameGroup(token, groupOf(path), body);
                if (path.matches("/groups/[a-z0-9]{8}/enabled")) {
                    yield session.setGroupEnabled(token, groupOf(path), "true".equals(body));
                }
                if (path.matches("/groups/[a-z0-9]{8}/delete")) {
                    // Deleting the metadata races a running group runtime, so stop the
                    // service first; the reply path restarts it for the remaining groups.
                    if (!session.isAuthorized(token)) yield new ManagementSession.Reply(401);
                    stopService(new Intent(this, SyncForegroundService.class));
                    yield session.removeGroup(token, groupOf(path), getApplicationContext());
                }
                if (path.matches("/groups/[a-z0-9]{8}/removal")) {
                    if (!session.isAuthorized(token)) yield new ManagementSession.Reply(401);
                    // Stopping the service is what makes deletion safe here, so "request"
                    // does exactly that and reports readiness straight away; "cancel" is a
                    // no-op because the service restart covers it.
                    if ("request".equals(body) && SyncForegroundService.isRunning()) {
                        stopService(new Intent(this, SyncForegroundService.class));
                    }
                    yield new ManagementSession.Reply(200, java.util.Map.of("state", "READY"));
                }
                if (path.matches("/devices/[a-z0-9]{8}/[A-Za-z0-9-]{1,64}/trust")) {
                    String[] parts = path.split("/");
                    yield session.setTrust(token, parts[2], parts[3], "true".equals(body),
                            getApplicationContext());
                }
                if (path.matches("/groups/[a-z0-9]{8}/sync")) {
                    yield requestSync(token, groupOf(path));
                }
                if (path.equals("/sync/all")) yield requestSyncAll(token);
                if (path.matches("/status/[a-z0-9]{8}")) yield session.status(token, groupOf(path));
                if (path.matches("/groups/[a-z0-9]{8}/root")) {
                    ManagementSession.Reply moved = session.changeRoot(token, groupOf(path),
                            getApplicationContext());
                    if (moved.status() == 200) { needsApply = true; applyConfiguration(); }
                    yield moved;
                }
                if (path.matches("/rules/[a-z0-9]{8}")) yield session.rules(token, groupOf(path));
                if (path.matches("/rules/[a-z0-9]{8}/add")) {
                    yield session.addRule(token, groupOf(path), body);
                }
                if (path.matches("/rules/[a-z0-9]{8}/[^/]{1,64}/enabled")) {
                    String[] parts = path.split("/");
                    yield session.setRuleEnabled(token, parts[2], parts[3], "true".equals(body));
                }
                if (path.matches("/rules/[a-z0-9]{8}/[^/]{1,64}/delete")) {
                    String[] parts = path.split("/");
                    yield session.deleteRule(token, parts[2], parts[3]);
                }
                yield new ManagementSession.Reply(404);
            }
        };
    }

    private void uiRequest(int id, String path, String token) {
        if (path.equals("/page/close")) { finish(); return; }
        if (!session.isAuthorized(token)) { reply(id, new ManagementSession.Reply(401)); return; }
        if (path.equals("/root/result")) {
            if (!token.equals(pickerToken)) reply(id, new ManagementSession.Reply(409));
            else reply(id, pickerOpen ? new ManagementSession.Reply(202) : pickerResult);
            return;
        }
        if (!resumed) { reply(id, new ManagementSession.Reply(409)); return; }
        if (pickerOpen) { reply(id, new ManagementSession.Reply(409)); return; }
        pickerOpen = true;
        pickerToken = token;
        pickerResult = null;
        reply(id, new ManagementSession.Reply(202));
        new AlertDialog.Builder(this).setTitle("选择同步目录")
                .setItems(new String[]{"选择已有目录", "新建应用专用目录"}, (dialog, choice) -> {
                    if (!session.isAuthorized(token)) { completePicker(token, null, 401); return; }
                    if (choice == 0) {
                        var intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
                        try { startActivityForResult(intent, PICK_TREE); }
                        catch (android.content.ActivityNotFoundException missing) { completePicker(token, null, 404); }
                    } else {
                        try {
                            File base = getExternalFilesDir(null);
                            if (base == null) { completePicker(token, null, 400); return; }
                            completePicker(token, Files.createTempDirectory(base.toPath(), "sync-").toFile(), 200);
                        } catch (IOException failure) { completePicker(token, null, 500); }
                    }
                })
                .setNegativeButton("取消", (dialog, which) -> completePicker(token, null, 204))
                .setOnCancelListener(dialog -> completePicker(token, null, 204)).show();
    }

    @Override protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != PICK_TREE) return;
        String token = pickerToken;
        if (!session.isAuthorized(token)) { pickerOpen = false; return; }
        if (resultCode != RESULT_OK || data == null || data.getData() == null) {
            completePicker(token, null, 204);
            return;
        }
        File candidate = ManagementRoots.directDirectory(this, data.getData());
        completePicker(token, candidate, candidate == null ? 400 : 200);
    }

    private void completePicker(String token, File candidate, int status) {
        if (token == null || !token.equals(pickerToken)) return;
        pickerOpen = false;
        try {
            var selected = session.selectRoot(token, candidate);
            pickerResult = status == 200 || selected.status() == 401 ? selected : new ManagementSession.Reply(status);
        } catch (IOException failure) {
            Log.w(TAG, "Unable to verify sync directory", failure);
            pickerResult = new ManagementSession.Reply(500);
        }
    }

    /**
     * Asks the running service to sync. Android has no synchronous run result to report, so
     * the answer is an accepted-and-started reply rather than counters the page could trust.
     */
    private ManagementSession.Reply requestSync(String token, String id) {
        if (!session.isAuthorized(token)) return new ManagementSession.Reply(401);
        GroupId group;
        try {
            group = GroupId.parse(id);
        } catch (IllegalArgumentException invalid) {
            return new ManagementSession.Reply(404);
        }
        if (AndroidSyncConfig.of(this).groups().stream().noneMatch(g -> g.id().equals(group))) {
            return new ManagementSession.Reply(404);
        }
        // A stopped or still-starting service cannot be asked; a silent no-op would look like
        // a completed sync, so say the service is not ready instead.
        if (!SyncForegroundService.requestSyncIfReady(group)) {
            return new ManagementSession.Reply(409);
        }
        return new ManagementSession.Reply(202);
    }

    private ManagementSession.Reply requestSyncAll(String token) {
        if (!session.isAuthorized(token)) return new ManagementSession.Reply(401);
        if (!SyncForegroundService.requestSyncAllIfReady()) {
            return new ManagementSession.Reply(409);
        }
        return new ManagementSession.Reply(202);
    }

    /** The 8-character group id at the second segment of a path like /groups/abcd1234/rename. */
    private static String groupOf(String path) {
        return path.split("/")[2];
    }

    private static String string(JsonObject message, String key) {
        JsonElement value = message.get(key);
        return value != null && value.isJsonPrimitive() && value.getAsJsonPrimitive().isString() ? value.getAsString() : null;
    }

    private void reply(int id, ManagementSession.Reply reply) {
        var response = new JsonObject();
        response.addProperty("id", id);
        response.addProperty("status", reply.status());
        response.add("body", json.toJsonTree(reply.body()));
        send(response);
    }

    private void lifecycle(String event) {
        var message = new JsonObject();
        message.addProperty("event", event);
        send(message);
    }

    private void send(JsonObject message) {
        if (port != null) port.postMessage(new WebMessage(json.toJson(message)));
    }

    private void revoke() {
        pageGeneration++;
        session.revoke();
        pickerResult = null;
        lifecycle("locked");
    }

    private void applyConfiguration() {
        if (!resumed || !needsApply) return;
        try {
            startForegroundService(SyncForegroundService.configurationChanged(this));
            needsApply = false;
        } catch (RuntimeException failure) { Log.w(TAG, "Unable to apply new group to the sync service", failure); }
    }

    private boolean isSystemLocked() {
        return getSystemService(KeyguardManager.class).isKeyguardLocked();
    }

    @Override protected void onResume() {
        super.onResume();
        resumed = true;
        if (isSystemLocked()) revoke();
        applyConfiguration();
        lifecycle("foreground");
    }

    @Override protected void onPause() {
        resumed = false;
        lifecycle("background");
        super.onPause();
    }

    /**
     * The page owns what back means: with a group open it returns to the group list, and on
     * the list it asks the page to close.
     */
    private void handleBack() {
        if (port == null) finish();
        else lifecycle("back");
    }

    /**
     * The AndroidX dispatcher is the route a back gesture takes on every supported version,
     * including Android 16 where {@code onBackPressed} is no longer called at all.
     */
    private void registerBackCallback() {
        backCallback = new OnBackPressedCallback(true) {
            @Override public void handleOnBackPressed() { handleBack(); }
        };
        getOnBackPressedDispatcher().addCallback(this, backCallback);
    }

    @Override protected void onDestroy() {
        unregisterReceiver(screenOff);
        pageGeneration++;
        session.revoke();
        requests.shutdownNow();
        if (backCallback != null) {
            backCallback.remove();
            backCallback = null;
        }
        if (port != null) { port.close(); port = null; }
        webView.destroy();
        super.onDestroy();
    }
}
