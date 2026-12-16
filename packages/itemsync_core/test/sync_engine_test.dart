import 'dart:io';

import 'package:itemsync_core/itemsync_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final class _NodeFixture {
  final Directory root;
  final FileSystemBlobStore blobs;
  final SqliteMetadataStore store;
  final LocalReconciler reconciler;
  final LocalApplier applier;
  final ConflictResolver conflicts;
  final VersionHistoryService history;
  final SyncEngine engine;
  final NodeId nodeId;

  _NodeFixture._({
    required this.root,
    required this.blobs,
    required this.store,
    required this.reconciler,
    required this.applier,
    required this.conflicts,
    required this.history,
    required this.engine,
    required this.nodeId,
  });

  static Future<_NodeFixture> create(
    Directory base, {
    required GroupId groupId,
    required NodeId nodeId,
    required DeviceId deviceId,
    required DateTime Function() clock,
  }) async {
    final root = await Directory(p.join(base.path, 'root')).create(recursive: true);
    final blobs = FileSystemBlobStore(Directory(p.join(base.path, 'data')));
    final store = SqliteMetadataStore.inMemory();
    final reconciler = LocalReconciler(
      syncRoot: root,
      store: store,
      blobs: blobs,
      groupId: groupId,
      localNode: nodeId,
      clock: clock,
    );
    final applier = LocalApplier(
      syncRoot: root,
      store: store,
      blobs: blobs,
      groupId: groupId,
      localNode: nodeId,
      localDevice: deviceId,
      clock: clock,
    );
    final conflicts = ConflictResolver(
      syncRoot: root,
      store: store,
      blobs: blobs,
      groupId: groupId,
      localNode: nodeId,
      clock: clock,
    );
    final history = VersionHistoryService(
      syncRoot: root,
      store: store,
      blobs: blobs,
      groupId: groupId,
      localNode: nodeId,
      clock: clock,
    );
    final engine = SyncEngine(reconciler: reconciler, applier: applier);
    return _NodeFixture._(
      root: root,
      blobs: blobs,
      store: store,
      reconciler: reconciler,
      applier: applier,
      conflicts: conflicts,
      history: history,
      engine: engine,
      nodeId: nodeId,
    );
  }

  Future<void> write(String relPath, String content) async {
    final file = File(p.joinAll([root.path, ...relPath.split('/')]));
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }

  Future<String> read(String relPath) =>
      File(p.joinAll([root.path, ...relPath.split('/')])).readAsString();

  Future<bool> exists(String relPath) =>
      File(p.joinAll([root.path, ...relPath.split('/')])).exists();

  Future<void> delete(String relPath) =>
      File(p.joinAll([root.path, ...relPath.split('/')])).delete();

  RemotePeer asRemote() => _InMemoryPeer(this);

  void close() => store.close();
}

final class _InMemoryPeer implements RemotePeer {
  final _NodeFixture _fixture;
  _InMemoryPeer(this._fixture);

  @override
  NodeId get nodeId => _fixture.nodeId;

  @override
  Future<List<ManifestEntry>> manifest(GroupId groupId) => _fixture.reconciler.reconcile();

  @override
  Stream<List<int>> openBlob(BlobHash hash) => _fixture.blobs.openRead(hash);
}

void main() {
  final groupId = GroupId.parse('group001');
  late Directory tempDir;
  late DateTime now;
  late _NodeFixture a;
  late _NodeFixture b;

  setUp(() async {
    now = DateTime.utc(2026, 5, 1, 12, 0, 0);
    tempDir = await Directory.systemTemp.createTemp('itemsync-engine-');
    a = await _NodeFixture.create(
      Directory(p.join(tempDir.path, 'a')),
      groupId: groupId,
      nodeId: NodeId('node-a'),
      deviceId: DeviceId('dev-a'),
      clock: () => now,
    );
    b = await _NodeFixture.create(
      Directory(p.join(tempDir.path, 'b')),
      groupId: groupId,
      nodeId: NodeId('node-b'),
      deviceId: DeviceId('dev-b'),
      clock: () => now,
    );
  });

  tearDown(() async {
    a.close();
    b.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('syncs new files, updates, ignore rules, and deletions bidirectionally', () async {
    await a.write('.isignore', '*.tmp\n');
    await a.write('docs/hello.txt', 'v1');
    await a.write('docs/skip.tmp', 'ignored');

    final r1 = await b.engine.pullOnce(a.asRemote());
    expect(r1.pulled, 3); // .isignore, docs/, docs/hello.txt
    expect(await b.read('docs/hello.txt'), 'v1');
    expect(await b.exists('docs/skip.tmp'), isFalse);

    await b.write('docs/hello.txt', 'v2-from-b');
    final r2 = await a.engine.pullOnce(b.asRemote());
    expect(r2.pulled, 1);
    expect(await a.read('docs/hello.txt'), 'v2-from-b');

    await a.delete('docs/hello.txt');
    final r3 = await b.engine.pullOnce(a.asRemote());
    expect(r3.deleted, 1);
    expect(await b.exists('docs/hello.txt'), isFalse);
  });

  test('creates conflict copy on concurrent edits and resolves with keepLocal', () async {
    await a.write('note.txt', 'base');
    await b.engine.pullOnce(a.asRemote());

    await a.write('note.txt', 'from-a');
    await b.write('note.txt', 'from-b');

    final res = await b.engine.pullOnce(a.asRemote());
    expect(res.conflicts, 1);
    expect(await b.read('note.txt'), 'from-a');

    final open = b.conflicts.open();
    expect(open.length, 1);
    expect(open.first.copyPath, isNotNull);
    expect(await b.read(open.first.copyPath!.value), 'from-b');

    await b.conflicts.resolve(open.first.id, ConflictResolution.keepLocal);
    expect(b.conflicts.open(), isEmpty);
    expect(await b.read('note.txt'), 'from-b');

    // A 拉取后收敛到解决后的版本
    final after = await a.engine.pullOnce(b.asRemote());
    expect(after.pulled, 2); // 更新的 note.txt + 冲突副本
    expect(await a.read('note.txt'), 'from-b');
  });

  test('lists version history and restores an older CAS version as a new version', () async {
    await a.write('doc.txt', 'first');
    await a.reconciler.reconcile();

    now = now.add(const Duration(seconds: 10));
    await a.write('doc.txt', 'second');
    await a.reconciler.reconcile();

    final items = a.history.listItems();
    expect(items.length, 1);
    final versions = a.history.versions(items.first.id);
    expect(versions.length, 2);

    now = now.add(const Duration(seconds: 10));
    await a.history.restore(items.first.id, versions.last.id);
    expect(await a.read('doc.txt'), 'first');
    expect(a.history.versions(items.first.id).length, 3);
  });
}
